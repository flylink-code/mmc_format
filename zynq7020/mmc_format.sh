#!/usr/bin/env bash
#==============================================================================
# mmc_format.sh - Zynq-7020 MMC/SD/TF 卡分区与格式化
#
# 在 Linux 主机上为 Zynq-7020 制卡，创建标准双分区：
#   p1: FAT32 (boot)  - FSBL / bitstream / u-boot 等
#   p2: ext4  (rootfs) - 根文件系统
#
# 用法:
#   sudo ./mmc_format.sh /dev/sdb
#   sudo ./mmc_format.sh --force /dev/mmcblk0
#   sudo ./mmc_format.sh --boot-size 512M /dev/sdb
#   sudo ./mmc_format.sh --yes /dev/mmcblk0
#
# 依赖: fdisk, mkfs.vfat, mkfs.ext4, lsblk, wipefs, partprobe
# 要求: bash 4+, root 权限
#==============================================================================

set -euo pipefail

# --- Zynq-7020 默认配置（派生变体时主要改此处） ---
BOOT_SIZE="${BOOT_SIZE:-256M}"          # Zynq bitstream 较大，默认 256M
BOOT_LABEL="${BOOT_LABEL:-boot}"
BOOT_FSTYPE="${BOOT_FSTYPE:-vfat}"
BOOT_PART_TYPE="${BOOT_PART_TYPE:-c}"   # W95 FAT32 LBA
ROOT_LABEL="${ROOT_LABEL:-rootfs}"
ROOT_FSTYPE="${ROOT_FSTYPE:-ext4}"
PART_TABLE="${PART_TABLE:-mbr}"
ALIGNMENT="${ALIGNMENT:-2048}"
FORCE=0
INTERACTIVE=1

# 安全：默认拒绝操作的块设备（可用 --allow-sda 覆盖）
BLOCKLIST=("/dev/sda")

# --- 颜色日志 ---
if [[ -t 1 ]]; then
    C_INFO='\033[0;36m'
    C_WARN='\033[0;33m'
    C_ERR='\033[0;31m'
    C_OK='\033[0;32m'
    C_RST='\033[0m'
else
    C_INFO= C_WARN= C_ERR= C_OK= C_RST=
fi

log_info()  { echo -e "${C_INFO}[INFO]${C_RST} $*"; }
log_warn()  { echo -e "${C_WARN}[WARN]${C_RST} $*"; }
log_error() { echo -e "${C_ERR}[ERROR]${C_RST} $*" >&2; }
log_ok()    { echo -e "${C_OK}[OK]${C_RST} $*"; }

die() { log_error "$*"; exit 1; }

DEVICE=""

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --force)
                FORCE=1
                shift
                ;;
            --yes|-y)
                INTERACTIVE=0
                shift
                ;;
            --boot-size)
                [[ $# -ge 2 ]] || die "--boot-size 需要参数，如 256M"
                BOOT_SIZE="$2"
                shift 2
                ;;
            --allow-sda)
                BLOCKLIST=()
                shift
                ;;
            -h|--help)
                sed -n '2,14p' "$0" | sed 's/^# \?//'
                exit 0
                ;;
            --)
                shift
                break
                ;;
            -*)
                die "未知选项: $1"
                ;;
            *)
                if [[ -z "$DEVICE" ]]; then
                    DEVICE="$1"
                else
                    die "只能指定一个设备: 已有 $DEVICE，多余参数 $1"
                fi
                shift
                ;;
        esac
    done

    if [[ -z "$DEVICE" ]]; then
        die "用法: sudo $0 [--force] [--yes] [--boot-size SIZE] <设备路径>"
    fi

    # 规范化：去掉尾部斜杠，补全 /dev/ 前缀
    DEVICE="${DEVICE%/}"
    if [[ "$DEVICE" != /dev/* ]]; then
        DEVICE="/dev/$DEVICE"
    fi
}

check_root() {
    if [[ "$(id -u)" -ne 0 ]]; then
        die "需要 root 权限，请使用: sudo $0 ..."
    fi
}

# 将 BOOT_SIZE 转为 fdisk 可用的 +NNM 形式
boot_size_fdisk() {
    local size="$1"
    if [[ "$size" =~ ^[0-9]+$ ]]; then
        echo "+${size}"
        return
    fi
    if [[ "$size" =~ ^([0-9]+)([KkMmGg])$ ]]; then
        local num="${BASH_REMATCH[1]}"
        local unit="${BASH_REMATCH[2]}"
        unit="${unit^^}"
        echo "+${num}${unit}"
        return
    fi
    die "无效的 BOOT_SIZE: $size（示例: 100M, 256M, 512M）"
}

get_part_name() {
    local dev="$1"
    local num="$2"
    if [[ "$dev" =~ mmcblk|loop|nvme|md ]]; then
        echo "${dev}p${num}"
    else
        echo "${dev}${num}"
    fi
}

# 根分区所在磁盘（与传入设备比较）
root_disk_of_system() {
    local root_src
    root_src="$(findmnt -n -o SOURCE / 2>/dev/null || true)"
    [[ -n "$root_src" ]] || return 1
    lsblk -no PKNAME "$root_src" 2>/dev/null | head -1
}

normalize_disk_name() {
    local name="$1"
    if [[ "$name" =~ ^mmcblk[0-9]+$ ]]; then
        echo "/dev/$name"
    elif [[ "$name" =~ ^(sd[a-z]|nvme[0-9]+n[0-9]+|vd[a-z])$ ]]; then
        echo "/dev/$name"
    elif [[ "$name" == /dev/* ]]; then
        echo "$name"
    else
        echo "/dev/$name"
    fi
}

check_device() {
    [[ -b "$DEVICE" ]] || die "不是块设备或不存在: $DEVICE"

    local base
    base="$(basename "$DEVICE")"
    if [[ "$base" =~ ^(mmcblk|nvme|loop)[0-9]+p[0-9]+$ ]] || [[ "$base" =~ ^sd[a-z][0-9]+$ ]]; then
        die "请传入整盘设备（如 /dev/sdb、/dev/mmcblk0），不要传分区: $DEVICE"
    fi

    for blk in "${BLOCKLIST[@]}"; do
        if [[ "$DEVICE" == "$blk" ]]; then
            die "拒绝操作黑名单设备: $DEVICE（使用 --allow-sda 可覆盖）"
        fi
    done

    local sys_disk pk
    sys_disk="$(root_disk_of_system || true)"
    if [[ -n "$sys_disk" ]]; then
        pk="$(normalize_disk_name "$sys_disk")"
        if [[ "$DEVICE" == "$pk" ]]; then
            die "拒绝操作当前系统根分区所在磁盘: $DEVICE"
        fi
    fi

    if [[ "$FORCE" -eq 0 ]]; then
        local rm_val
        rm_val="$(cat "/sys/block/${base}/removable" 2>/dev/null || echo 0)"
        if [[ "$rm_val" != "1" ]]; then
            die "设备 $DEVICE 非 removable（加 --force 强制继续）"
        fi
    else
        log_warn "已跳过 removable 检查 (--force)"
    fi
}

show_device_info() {
    log_info "目标设备: $DEVICE (Zynq-7020 制卡)"
    log_info "计划: p1=${BOOT_SIZE} ${BOOT_FSTYPE} (${BOOT_LABEL}), p2=剩余 ${ROOT_FSTYPE} (${ROOT_LABEL})"

    if command -v lsblk &>/dev/null; then
        lsblk -o NAME,SIZE,TYPE,MODEL,TRAN,RM "$DEVICE" 2>/dev/null || lsblk "$DEVICE"
    fi

    if command -v fdisk &>/dev/null; then
        echo "--- 当前分区表 ---"
        fdisk -l "$DEVICE" 2>/dev/null || true
    fi
}

confirm() {
    if [[ "$INTERACTIVE" -eq 0 ]]; then
        log_warn "非交互模式 (--yes)，跳过确认"
        return 0
    fi
    echo
    log_warn "将清除 $DEVICE 上所有数据并重建分区表！"
    read -r -p "输入 YES 继续: " ans
    [[ "$ans" == "YES" ]] || die "用户取消"
}

unmount_all() {
    local parts=()
    mapfile -t parts < <(lsblk -ln -o NAME "$DEVICE" 2>/dev/null | tail -n +2 || true)
    local p base
    base="$(basename "$DEVICE")"
    for p in "${parts[@]}"; do
        [[ -n "$p" ]] || continue
        if mountpoint -q "/dev/$p" 2>/dev/null || findmnt "/dev/$p" &>/dev/null; then
            log_info "卸载 /dev/$p"
            umount "/dev/$p" 2>/dev/null || umount -l "/dev/$p" 2>/dev/null || die "无法卸载 /dev/$p"
        fi
    done
    # 按挂载点匹配（部分系统显示 LABEL 路径）
    while IFS= read -r mnt; do
        [[ -n "$mnt" ]] || continue
        log_info "卸载 $mnt"
        umount "$mnt" 2>/dev/null || umount -l "$mnt" 2>/dev/null || true
    done < <(findmnt -rn -S "$DEVICE" -o TARGET 2>/dev/null || true)
}

wipe_partition_table() {
    log_info "清除分区表与文件系统签名"
    if command -v wipefs &>/dev/null; then
        wipefs -a "$DEVICE" || true
    fi
    dd if=/dev/zero of="$DEVICE" bs=1M count=4 conv=fsync status=none 2>/dev/null || \
        dd if=/dev/zero of="$DEVICE" bs=512 count=2048 conv=fsync 2>/dev/null
}

create_partitions() {
    local boot_sz
    boot_sz="$(boot_size_fdisk "$BOOT_SIZE")"

    log_info "创建 MBR 分区: boot=${BOOT_SIZE}, root=剩余"

    # fdisk 非交互序列
    # o: DOS 分区表  n p1 默认起始 +大小  t c  a  n p2 默认  w
    fdisk "$DEVICE" <<EOF
o
n
p
1

${boot_sz}
t
${BOOT_PART_TYPE}
a
n
p
2



w
EOF

    if command -v partprobe &>/dev/null; then
        partprobe "$DEVICE" 2>/dev/null || true
    fi
    sleep 1
}

format_boot() {
    local p1
    p1="$(get_part_name "$DEVICE" 1)"
    [[ -b "$p1" ]] || die "引导分区不存在: $p1"

    log_info "格式化 $p1 -> vfat (${BOOT_LABEL})"
    mkfs.vfat -F 32 -n "$BOOT_LABEL" "$p1"
    log_ok "引导分区完成: $p1"
}

format_root() {
    local p2
    p2="$(get_part_name "$DEVICE" 2)"
    [[ -b "$p2" ]] || die "根分区不存在: $p2"

    log_info "格式化 $p2 -> ext4 (${ROOT_LABEL})"
    mkfs.ext4 -F -L "$ROOT_LABEL" "$p2"
    log_ok "根分区完成: $p2"
}

sync_and_report() {
    sync
    log_ok "全部完成"
    echo
    log_info "块设备概览:"
    lsblk "$DEVICE" 2>/dev/null || true
    if command -v parted &>/dev/null; then
        echo
        log_info "parted 分区表:"
        parted -s "$DEVICE" print 2>/dev/null || true
    fi
    echo
    log_info "Zynq-7020 典型用法: 将 BOOT.BIN、image.ub 等放入 $(get_part_name "$DEVICE" 1)"
}

main() {
    parse_args "$@"
    check_root
    check_device
    show_device_info
    confirm
    unmount_all
    wipe_partition_table
    create_partitions
    format_boot
    format_root
    sync_and_report
}

main "$@"
