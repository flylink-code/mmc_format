# Zynq-7020 MMC / SD / TF Card Formatter

> 中文版：[README.md](README.md)

## Purpose
Prepare a boot card for Xilinx **Zynq-7020**. Formats an MMC / SD / TF
card into the following layout:

| Partition | Size | Filesystem | Type | Label | Purpose |
|---|---|---|---|---|---|
| p1 | 256M (default) | FAT32 | `c` (W95 FAT32 LBA) | `boot` | `BOOT.BIN`, `image.ub`, device tree, etc. |
| p2 | remaining | ext4 | `83` (Linux) | `rootfs` | Root filesystem |

p1 is flagged bootable, matching the Zynq FSBL requirement for SD boot.

## Dependencies
```
bash 4+, fdisk, mkfs.vfat, mkfs.ext4, lsblk, wipefs, partprobe
```

## Basic Usage

```bash
# Minimal
sudo ./mmc_format.sh /dev/sdb

# Custom boot partition size (e.g. larger bitstream)
sudo ./mmc_format.sh --boot-size 512M /dev/sdb

# Non-interactive (CI / batch flashing)
sudo ./mmc_format.sh --yes /dev/mmcblk0

# Skip the removable check (for non-removable disks)
sudo ./mmc_format.sh --force /dev/sdb

# Allow /dev/sda (blocklisted by default)
sudo ./mmc_format.sh --allow-sda /dev/sda
```

## Options

| Option | Description |
|---|---|
| `--boot-size SIZE` | Boot partition size, e.g. `256M`, `512M`. Default `256M` |
| `--yes` / `-y` | Non-interactive, skip YES confirmation |
| `--force` | Skip the removable-disk check |
| `--allow-sda` | Remove `/dev/sda` from the blocklist |
| `-h` / `--help` | Show help |

## Environment Variables

Every variable at the top of the script can be overridden via env:

```bash
BOOT_SIZE=512M BOOT_LABEL=BOOT ROOT_LABEL=RFS sudo -E ./mmc_format.sh /dev/sdb
```

Available: `BOOT_SIZE`, `BOOT_LABEL`, `BOOT_FSTYPE`, `BOOT_PART_TYPE`,
`ROOT_LABEL`, `ROOT_FSTYPE`, `PART_TABLE`, `ALIGNMENT`.

## Execution Flow

```
parse_args            Parse command-line arguments
check_root            Require root
check_device          Validity, blocklist, system disk, removable
show_device_info      Print model / size / current partition table
confirm               Require YES confirmation
unmount_all           Unmount every partition on the device
wipe_partition_table  wipefs + dd zero first 4 MB
create_partitions     fdisk: MBR + two partitions
format_boot           mkfs.vfat -F 32
format_root           mkfs.ext4
sync_and_report       sync, print lsblk / parted output
```

## After Formatting

Copy the Zynq boot artifacts to the boot partition:

```bash
sudo mount /dev/sdb1 /mnt/boot
sudo cp BOOT.BIN image.ub /mnt/boot/
sudo umount /mnt/boot
```

Root filesystem:

```bash
sudo mount /dev/sdb2 /mnt/rootfs
sudo tar -xpf rootfs.tar -C /mnt/rootfs
sudo umount /mnt/rootfs
```

## Testing

Rehearse on a loop device first:

```bash
dd if=/dev/zero of=test.img bs=1M count=2048
sudo losetup /dev/loop0 test.img
sudo ./mmc_format.sh --force --yes /dev/loop0
sudo losetup -d /dev/loop0
```

## Safety Warning

⚠️ **All data on the target device will be erased.** Always verify the
device path with `lsblk` before running.
