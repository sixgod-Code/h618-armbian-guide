# 全志 H618 矿渣盒（TDC-KM-128G / PaiNet-P3）刷 Armbian 与深度护盘优化指南

> 针对市面常见的 **全志 H618 4GB + 128GB eMMC + RTL8211F 千兆网口** PCDN 矿渣盒（如 `TDC-KM-128G` / `PaiNet-P3` 同方案主板），提供 **实测零翻车刷入内置 eMMC 流程、3 大必避内核天坑、深度护盘一键脚本、eMMC 寿命体检工具** 与 **单张 TF 卡多机流水线克隆方案**。

[![Armbian](https://img.shields.io/badge/OS-Armbian%20Debian%2013-orange)](https://github.com/ophub/amlogic-s9xxx-armbian)
[![Kernel](https://img.shields.io/badge/Kernel-6.18%20%2F%206.12%20LTS-blue)](#)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

---

## 目录

1. [硬件特点与实测功耗](#1-硬件特点与实测功耗)
2. [3 个必避天坑（不改必翻车）](#2-3-个必避天坑不改必翻车)
3. [刷机步骤（TF 卡引导 -> 写入 128G eMMC）](#3-刷机步骤tf-卡引导---写入-128g-emmc)
4. [深度护盘与精简一键脚本](#4-深度护盘与精简一键脚本)
5. [矿渣盘 eMMC 寿命体检脚本](#5-矿渣盘-emmc-寿命体检脚本)
6. [多台同款盒子「单卡母版流水线」批量刷机技巧](#6-多台同款盒子单卡母版流水线批量刷机技巧)

---

## 1. 硬件特点与实测功耗

| 项目 | 规格 / 实测表现 |
| :--- | :--- |
| **SoC** | Allwinner H618（4 核 Cortex-A53） |
| **内存 / 存储** | 4GB DDR（约 3.8 GiB 可用）+ 128GB eMMC（常见 ISOCOM 等颗粒，可用 116.5 GiB） |
| **网络** | RTL8211F 原生千兆有线（`1000Mb/s Full Duplex`），无板载 Wi-Fi |
| **空闲功耗 / 温度** | 待机仅 **2–4W**，室温下 CPU 约 **35–43°C**（注：60°C 左右开始温控降频） |
| **推荐定位** | 7×24 低功耗 Docker 宿主机、轻量监控/自动化节点、家宽回连节点（Tailscale / sing-box） |

---

## 2. 3 个必避天坑（不改必翻车）

在 `ophub/amlogic-s9xxx-armbian` 的全志 H618 镜像中，**必须处理以下 3 个点**，否则会出现启动卡死、内核报错刷屏或写入 eMMC 后无法引导：

### 天坑 1：TF 卡 `armbianEnv.txt` 必须指定 `painet-p3.dtb`（且必须 LF 无 BOM）
- 默认 `devboard.dtb` 在该板型上极易触发 `RCU stall` 卡死或网口异常；
- 用支持 **Unix LF（无 BOM）** 的编辑器修改 TF 卡 `BOOT` 分区中的 `armbianEnv.txt`：
  ```ini
  fdtfile=allwinner/sun50i-h618-painet-p3.dtb
  ```

### 天坑 2：`extraargs` 必须屏蔽 `sun8i_ce_driver_init`
- H618 内置 `1904000.crypto` TRNG 驱动在主线高版本内核下容易超时报错；
- 在 `armbianEnv.txt` 的 `extraargs` 末尾加上：
  ```ini
  initcall_blacklist=sun8i_ce_driver_init
  ```
- **无性能损失**：ARMv8 CPU 自带硬件 AES/SHA 指令集，屏蔽该内核加密引擎模块后系统更稳、零报错。

### 天坑 3：写 eMMC 前必须先修正 `/etc/ophub-release`
- `armbian-install` 在复制引导分区时会读取 `/etc/ophub-release` 中的 `FDTFILE` 覆写配置；
- 若未提前修正，写入 eMMC 后会被强制改回默认 dtb 导致无法开机！
- 写入前确保 `/etc/ophub-release` 包含：
  ```sh
  FDTFILE='sun50i-h618-painet-p3.dtb'
  ```

---

## 3. 刷机步骤（TF 卡引导 -> 写入 128G eMMC）

1. **下载镜像**：前往 [ophub/amlogic-s9xxx-armbian](https://github.com/ophub/amlogic-s9xxx-armbian/releases) 下载适配全志 H618（`painet-p3` / `allwinner_h618`）的 Debian 13 (Trixie) 或 Debian 12 镜像。
2. **烧录 TF 卡**：使用 Rufus / BalenaEtcher 烧录到 ≥ 8GB 的高速 TF 卡（**H618 引导优先用 TF 卡，不要用 U 盘**）。
3. **改 `armbianEnv.txt`**：按上方「天坑 1 & 2」改好 `fdtfile` 与 `extraargs`（确保 LF 无 BOM）。
4. **插卡开机 & 检查 eMMC 寿命**：
   - 将 TF 卡插入卡槽，接上网线通电，30–40 秒后在路由器 DHCP 列表找到新 IP 并 SSH 登录；
   - 运行 [`scripts/check-emmc-health.sh`](scripts/check-emmc-health.sh) 先测内置 eMMC 寿命！
   - **强烈建议**：磨损 ≤ 50% 且 `pre_eol_info=0x01` 的健康盘再写入 eMMC；磨损 ≥ 80% 的矿渣残血盘直接用 TF 卡跑即可。
5. **写入内置 128G eMMC**：
   ```sh
   # 先确认 /etc/ophub-release 中 FDTFILE='sun50i-h618-painet-p3.dtb'
   grep FDTFILE /etc/ophub-release

   # 执行写入，提示选择文件系统时输入 1 (ext4)
   echo 1 | armbian-install
   ```
6. **验证并拔卡冷启动**：
   - 写完执行 `sync && poweroff`，彻底断电并**拔出 TF 卡**，重新插电即可从内置 128G eMMC 启动。

---

## 4. 深度护盘与精简一键脚本

矿渣盒 eMMC 最怕高频小日志写入。运行 [`scripts/h618-emmc-optimize.sh`](scripts/h618-emmc-optimize.sh) 可一键完成以下实测优化（全部自动留 `.bak` 备份）：

- **内存日志与 ZRAM 护盘**：启用 `armbian-zram-config`（1.9GB ZRAM Swap）+ `armbian-ramlog`（`/var/log` 扩容至 `128M` 内存盘）+ `systemd-journald` 纯内存模式（`Storage=volatile`, `RuntimeMaxUse=24M`）+ 停用 `rsyslog`；
- **内核脏页刷写调优**（`/etc/sysctl.d/99-emmc-tune.conf`）：`dirty_background_ratio=8`、`dirty_ratio=20`、`swappiness=60`；
- **停用无用服务与定时任务**：关闭无 Wi-Fi 机型的 `wpa_supplicant`，以及 `rpcbind` / `nfs-blkmap` / `openvpn` / `unattended-upgrades` / `apt-daily*.timer`；关闭 `5355 (LLMNR)`；归档移除 3 个无用 Armbian cron（保留 `fake-hwclock`）。

---

## 5. 矿渣盘 eMMC 寿命体检脚本

直接运行 [`scripts/check-emmc-health.sh`](scripts/check-emmc-health.sh)，输出内置 eMMC 厂商、生产日期、磨损度与健康预警：

```sh
bash scripts/check-emmc-health.sh
```

**数值对照表**：
- `life_time`：`0x01`=0–10%、`0x02`=10–20%、`0x03`=20–30%、`0x04`=30–40%、`0x05`=40–50% ... `0x0a`=90–100%、`0x0b`=超出标称寿命；
- `pre_eol_info`：`0x01`=Normal（正常）、`0x02`=Warning（备用块消耗 ≥ 80%）、`0x03`=Urgent（随时可能变只读）。

---

## 6. 多台同款盒子「单卡母版流水线」批量刷机技巧

如果你手里有多台同款 H618 盒子，**只需 1 张 TF 卡就能极速批量搞定**：
1. 在第 1 台盒子从 TF 卡启动后，**先直接在 TF 卡上跑一遍 `h618-emmc-optimize.sh` + 写入你的 SSH 公钥 + 保持 NetworkManager 为纯 DHCP（不绑 MAC）**；
2. 此时 TF 卡本身就是「优化完成的标准母版」；
3. 接下来每台盒子只需：**插卡开机 → 测 eMMC 寿命 → `echo 1 | armbian-install` → 挂载 `/dev/mmcblk2p2` 改一下各自的主机名（如 `armbian-3`/`armbian-4`）→ 软关机拔卡换下一台**；
4. 所有盒子保持纯 DHCP，在主路由器按 MAC 统一分配固定 IP，维护零负担。

---

## License

[MIT License](LICENSE)
