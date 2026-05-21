# MMC / SD / TF Card Formatting Scripts

> 中文版：[README.md](README.md)

## Introduction
A collection of Bash scripts for preparing boot media for ARM embedded
platforms. Scripts run on a **Linux host** and format MMC / SD / TF cards
into the standard **FAT32 boot + ext4 rootfs** two-partition layout used
to boot ARM SoCs.

## Layout

```
mmc_format/
├── README.md          Chinese version
├── README.en.md       This file (English)
├── task.md            Baseline task spec and derivative roadmap
└── zynq7020/          Xilinx Zynq-7020 formatting script
    ├── README.md
    ├── README.en.md
    └── mmc_format.sh
```

Each subdirectory holds one SoC / platform variant. All variants share
the function-decomposed structure and safety checks defined in
[task.md](task.md); only partition sizes, types, and platform-specific
steps differ.

## Available Variants

| Variant | Platform | Boot | Root | Notes |
|---|---|---|---|---|
| [zynq7020](zynq7020/) | Xilinx Zynq-7020 | 256M FAT32 (`boot`) | rest ext4 (`rootfs`) | Larger boot for bitstream files |

## Common Features

- **Safety guards**: root check, device blocklist, system-disk protection,
  removable check, interactive confirmation
- **Auto unmount**: all mounted partitions on the target are unmounted first
- **Device-name compatibility**: handles both `/dev/sdX1` and `/dev/mmcblkXp1`
- **Function-decomposed**: each step is an independent function, easy to fork
- **Configurable variables**: sizes, labels, filesystems centralized at the top

## Common Dependencies

`bash 4+`, `fdisk`, `mkfs.vfat`, `mkfs.ext4`, `lsblk`, `wipefs`, `partprobe`

## Quick Start

```bash
# Zynq-7020 example
cd zynq7020
sudo ./mmc_format.sh /dev/sdb
```

See the README inside each subdirectory for full options.

## Deriving a New Platform

1. Copy the closest existing variant, e.g. `cp -r zynq7020 my_soc`
2. Adjust the configuration block at the top of `my_soc/mmc_format.sh`
   (`BOOT_SIZE`, `BOOT_LABEL`, etc.)
3. For special needs (raw u-boot reserve, triple-partition layout, …),
   replace only the affected functions
4. Write `my_soc/README.md`

See section 8 of [task.md](task.md) for suggested directions.

## Safety Warning

⚠️ **These scripts will erase all data on the target device.**
Always double-check the device path with `lsblk` before running.
`/dev/sda` is blocklisted by default, and the script refuses to operate
on the disk hosting the current system root.
