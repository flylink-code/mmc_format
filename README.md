# MMC / SD / TF 卡格式化脚本集

> English version: [README.en.md](README.en.md)

## 简介
本仓库收录用于 ARM 嵌入式平台制卡的 Bash 脚本。
脚本在 **Linux 主机**上运行，将 MMC / SD / TF 卡格式化为标准的
"FAT32 引导分区 + ext4 根分区"双分区结构，用于启动 ARM SoC 系统。

## 目录结构

```
mmc_format/
├── README.md          本文档（中文）
├── README.en.md       English version
├── task.md            基线版本任务规划与派生版本路线
└── zynq7020/          Xilinx Zynq-7020 平台制卡脚本
    ├── README.md
    ├── README.en.md
    └── mmc_format.sh
```

每个子目录对应一个具体 SoC / 平台变体。所有变体共享 [task.md](task.md)
中定义的函数拆分结构与安全检查模块，仅替换分区大小、分区类型等具体步骤。

## 可用版本

| 版本 | 平台 | 引导分区 | 根分区 | 说明 |
|---|---|---|---|---|
| [zynq7020](zynq7020/) | Xilinx Zynq-7020 | 256M FAT32 (`boot`) | 剩余 ext4 (`rootfs`) | bitstream 较大故引导分区设为 256M |

## 共同特性

- **安全护栏**：root 权限检查、设备黑名单、系统盘保护、removable 检查、二次确认
- **自动卸载**：执行前自动 `umount` 目标设备上所有挂载的分区
- **设备名兼容**：自动处理 `/dev/sdX1` 与 `/dev/mmcblkXp1` 两种命名
- **函数化结构**：每个步骤独立函数，便于派生新平台版本
- **可配置变量**：分区大小、卷标、文件系统类型集中在脚本顶部

## 通用依赖

`bash 4+`、`fdisk`、`mkfs.vfat`、`mkfs.ext4`、`lsblk`、`wipefs`、`partprobe`

## 快速使用

```bash
# Zynq-7020 示例
cd zynq7020
sudo ./mmc_format.sh /dev/sdb
```

详细参数请阅读对应子目录的 README。

## 派生新平台版本

1. 复制最相近的子目录，例如 `cp -r zynq7020 my_soc`
2. 修改 `my_soc/mmc_format.sh` 顶部配置段（`BOOT_SIZE`、`BOOT_LABEL` 等）
3. 如需特殊步骤（如预留 u-boot raw 区、三分区方案），仅替换对应函数
4. 编写 `my_soc/README.md`

派生方向建议参见 [task.md](task.md) 第八节。

## 安全警告

⚠️ **本脚本会清除目标设备上的所有数据。**
请务必确认设备路径正确，建议先用 `lsblk` 核对再执行。
默认黑名单中包含 `/dev/sda`，并会拒绝操作当前系统根分区所在磁盘。
