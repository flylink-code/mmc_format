# Zynq-7020 MMC / SD / TF 卡制卡脚本

> English version: [README.en.md](README.en.md)

## 用途
为 Xilinx **Zynq-7020** 平台准备启动卡，将 MMC / SD / TF 卡格式化为：

| 分区 | 大小 | 文件系统 | 类型 | 卷标 | 用途 |
|---|---|---|---|---|---|
| p1 | 256M（默认） | FAT32 | `c` (W95 FAT32 LBA) | `boot` | 存放 `BOOT.BIN`、`image.ub`、设备树等 |
| p2 | 剩余空间 | ext4 | `83` (Linux) | `rootfs` | 根文件系统 |

p1 设置 bootable 标志，符合 Zynq 一阶段引导加载器 (FSBL) 从 SD 启动的要求。

## 依赖
```
bash 4+, fdisk, mkfs.vfat, mkfs.ext4, lsblk, wipefs, partprobe
```

## 基本用法

```bash
# 最简形式
sudo ./mmc_format.sh /dev/sdb

# 自定义引导分区大小（例如更大的 bitstream）
sudo ./mmc_format.sh --boot-size 512M /dev/sdb

# 非交互模式（CI / 批量制卡）
sudo ./mmc_format.sh --yes /dev/mmcblk0

# 跳过 removable 检查（操作非可移动盘时需要）
sudo ./mmc_format.sh --force /dev/sdb

# 允许操作 /dev/sda（默认黑名单）
sudo ./mmc_format.sh --allow-sda /dev/sda
```

## 命令行选项

| 选项 | 说明 |
|---|---|
| `--boot-size SIZE` | 引导分区大小，如 `256M`、`512M`。默认 `256M` |
| `--yes` / `-y` | 非交互模式，跳过 YES 确认 |
| `--force` | 跳过 removable 检查 |
| `--allow-sda` | 移除 `/dev/sda` 黑名单 |
| `-h` / `--help` | 显示帮助 |

## 环境变量

脚本顶部所有配置变量均可通过环境变量覆盖：

```bash
BOOT_SIZE=512M BOOT_LABEL=BOOT ROOT_LABEL=RFS sudo -E ./mmc_format.sh /dev/sdb
```

可用变量：`BOOT_SIZE`、`BOOT_LABEL`、`BOOT_FSTYPE`、`BOOT_PART_TYPE`、
`ROOT_LABEL`、`ROOT_FSTYPE`、`PART_TABLE`、`ALIGNMENT`。

## 执行流程

```
parse_args            解析命令行参数
check_root            校验 root 权限
check_device          设备合法性、黑名单、系统盘、removable
show_device_info      打印型号 / 容量 / 当前分区表
confirm               输入 YES 二次确认
unmount_all           卸载该设备上所有挂载分区
wipe_partition_table  wipefs + dd 清零前 4MB
create_partitions     fdisk 创建 MBR + 两个分区
format_boot           mkfs.vfat -F 32
format_root           mkfs.ext4
sync_and_report       sync 并打印 lsblk / parted 结果
```

## 制卡后用法

完成后将 Zynq 启动镜像复制到 boot 分区：

```bash
sudo mount /dev/sdb1 /mnt/boot
sudo cp BOOT.BIN image.ub /mnt/boot/
sudo umount /mnt/boot
```

根文件系统：

```bash
sudo mount /dev/sdb2 /mnt/rootfs
sudo tar -xpf rootfs.tar -C /mnt/rootfs
sudo umount /mnt/rootfs
```

## 测试建议

可先用 loop 设备演练：

```bash
dd if=/dev/zero of=test.img bs=1M count=2048
sudo losetup /dev/loop0 test.img
sudo ./mmc_format.sh --force --yes /dev/loop0
sudo losetup -d /dev/loop0
```

## 安全警告

⚠️ **会清除目标设备上的所有数据。** 执行前请用 `lsblk` 仔细核对设备路径。
