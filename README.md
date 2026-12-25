# Xiaomi BE5000 (Airoha AN7563) on ImmortalWrt

本目录是 [pabragin/xiaomi-be5000-openwrt](https://github.com/pabragin/xiaomi-be5000-openwrt) 的 ImmortalWrt 版本：
同样的引导器、刷机流程、安装/恢复脚本，但固件改成从 **ImmortalWrt** 源码树构建
（默认包更多、面向国内用户）。

## 内容

| 目录/文件 | 说明 |
|---|---|
| `patches/` | pabragin 的 162 块 BE5000 补丁（原针对 OpenWrt main 2026-11-20），`build.sh` 应用到 immortalwrt 上 |
| `config/diffconfig` | 构建配置：BE5000 设备 + VPN/LuCI 应用（passwall、openclash、nikki、podkop、sing-box 等） |
| `build.sh` | 一键构建：打补丁 → feeds → make → 收镜像到 `firmware/immortalwrt/` |
| `install.sh` / `install.bat` | 电脑上一步安装：检查闪存芯片、全量备份、写校准和引导器（原 pabragin 脚本，图片来源改成本地） |
| `firmware/bootloader/` | 引导器二进制（BL2 57 芯片表 + BL31 + U-Boot 2026.01），与固件无关，直接复用 |
| `scripts/` | 路由器端安装脚本、PC 端备份/UART 恢复/引导器检查（原 pabragin 脚本，直接复用） |

## 构建

前置：Linux 或 WSL（immortalwrt 不支持 Cygwin/Windows 原生），依赖和磁盘/内存要求见
[immortalwrt README](https://github.com/immortalwrt/immortalwrt#development)。

```sh
# immortalwrt 源码与本目录同级
git clone --depth 1 https://github.com/immortalwrt/immortalwrt.git
cd xiaomi-be5000-immortalwrt
sh build.sh            # 默认 ../immortalwrt，也可传路径
```

`build.sh` 做的事：

1. 在 immortalwrt 上开分支 `be5000-immortal`，顺序 `git am` 应用 162 块补丁；
2. feeds 用 immortalwrt 自带的 packages/luci，另加 7 个第三方源（passwall、openclash、nikki、podkop、youtubeUnblock，与 pabragin 的 `feed-sources.txt` 一致）；
3. `config/diffconfig` 生成 `.config`，`make` 编译；
4. 镜像和 `SHA256SUMS` 复制到 `firmware/immortalwrt/`。

## 安装

与 pabragin 版完全相同（引导器、分区布局、校准位置都一致）：

```sh
sh install.sh root@192.168.31.1      # 路由器是小米原生固件时（需先拿 root SSH，参考 XMiR-Patcher）
# 浏览器上传：http://192.168.1.1 选择 firmware/immortalwrt/ 下 build.sh 生成的镜像
```

详细步骤、UART 救砖、读 only/READ-ONLY 情况：看 pabragin 仓库的
[install-ssh.md](https://github.com/pabragin/xiaomi-be5000-openwrt/blob/main/docs/en/install-ssh.md) 和
[recovery-uart.md](https://github.com/pabragin/xiaomi-be5000-openwrt/blob/main/docs/en/recovery-uart.md)、
[technical.md](https://github.com/pabragin/xiaomi-be5000-openwrt/blob/main/docs/en/technical.md)
（这些文档描述的是硬件和引导链，与固件发行版无关，直接适用）。

从 pabragin 的 OpenWrt 版升级过来：`sysupgrade` 直接刷本目录构建的镜像（配置保留）。

## 与 pabragin 版的差别

- **包来源**：immortalwrt 的 packages/luci feed（默认包更多）+ 上述 7 个第三方源；
  pabragin 版里 passwall 等是预编译 apk 放在他的 GitHub Pages feed，这里全部源码编译。
- **kmod 匹配**：`patches/0054` 把路由器目标 feed 指向 pabragin 的 GitHub Pages。
  两边的内核版本相同（6.18.x）但 vermagic 哈希不同，`apk add kmod-*` 会失败。
  想装 kmod 需要：自己发布同 kernel/vermagic 的 feed，或改
  `target/linux/airoha/an7563/base-files/etc/uci-defaults/10_xiaomi-be5000-kmod-feed`。
  纯用户态包不受影响。
- **构建基线**：补丁系列基于 OpenWrt main 2026-11-20。immortalwrt main 与 OpenWrt main
  同源、内核同为 6.18，第 1 块补丁已验证可干净应用；后面的补丁如有冲突，
  `build.sh` 会停下并提示 `git am --continue` 前需要手动解决。

## 风险（未在本环境验证）

### 防变砖检查链（哪些是照抄 pabragin 已测试的，哪些是新的）

| 环节 | 状态 |
|---|---|
| 引导器二进制（57 芯片 BL2，W25N01KV 支持） | 与 pabragin release **逐字节相同**，已在真机验证 |
| `install.sh` 写闪存前流程 | 原脚本未改逻辑：先查芯片（不支持即停）→ 全量备份到 `be5000-backup-*` → 输入 YES 才写 |
| UART 救砖（GPIO0 + XMODEM 两阶段） | 脚本原样复用，任何固件问题都能走这条路 |
| **immortalwrt 固件镜像本身** | **全新构建，未经真机验证**——这是唯一的新风险面 |

建议顺序（把新风险压到最小）：

1. 构建成功后先用 **initramfs 镜像**（`openwrt-…-initramfs-kernel.bin`，如果 build.sh 收集到了）：
   U-Boot 里 `tftpboot 0x84000000 <file>; bootm 0x84000000`，全程不写闪存，
   验证内核、驱动、Wi-Fi、NPU 正常；
2. 确认路由器端正常后，再走 `install.sh`（备份在第一步已生成，出问题可整体还原小米原厂）；
3. 万一变砖：断电后 GPIO0 短接 GND 上电，`python3 scripts/pc/be5000-uart-recover.py`，详见 pabragin 的 recovery-uart.md。

**已知未验证项**
- 162 块补丁整体未在此环境构建验证（Windows 主机不能直接编译，需 WSL/Linux）；

- 162 块补丁整体未在此环境构建验证过，冲突需手动解决（概率低：同源同内核）。
- `diffconfig` 里个别包（如 `luci-app-v2raya`、`byedpi`）依赖 immortalwrt/第三方 feed
  里同名包；`make defconfig` 对找不到的包只告警跳过，镜像照常生成，只是少了那些包。
- 引导器/校准/分区这些硬件相关内容原样复用 pabragin 的，未经修改。
