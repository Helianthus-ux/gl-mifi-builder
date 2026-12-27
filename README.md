# GL-MiFi 固件云编译

用 GitHub Actions 为 **GL.iNet GL-MiFi**（AR9331 400MHz / 16MB Flash / 64MB RAM）编译 OpenWrt Chaos Calmer 15.05 固件。

## 为什么用 ImageBuilder

GL-MiFi 是 2016 年前后的设备，官方提供的完整源码（`domino-team/openwrt-cc`）和内核补丁停留在 2018 年，直接用新版 Ubuntu 从头编译工具链很容易因旧 GCC / OpenSSL / Python 报错失败。本仓库使用 GL.iNet 官方预编译的 [imagebuilder-cc-ar71xx](https://github.com/gl-inet/imagebuilder-cc-ar71xx)：

- 自带 x86-64 宿主机工具链与 `ar71xx` 全部基础/LuCI/4G 软件包，不依赖宿主 glibc 版本
- 内置 `GL-MIFI` profile（`kmod-usb-core kmod-usb2 kmod-usb-net`）
- 单次编译通常 2～5 分钟，适合云端重复构建

如需改内核驱动或新增源码级软件包，才需要走完整源码路线（`gl-inet/openwrt` 的 `openwrt-18.06.5` / `openwrt-19.07.7` 分支）。

## 触发编译

1. 打开仓库的 **Actions** → **Build GL-MiFi Firmware**。
2. 点 **Run workflow**：
   - `packages`：要打进固件的软件包列表（空格分隔，必须存在于 ImageBuilder 的 `packages/` 中）。**留空即使用 `DEFAULT_PACKAGES`**：LuCI 中文界面、3G/4G 驱动，以及 PLC 串口/协议网关工具。
   - `publish_release`：勾选后同时创建 GitHub Release，方便长期保存下载链接。
3. 编译完成后，在本次运行页面底部的 **Artifacts** 下载 `gl-mifi-firmware`（含 `sha256sums.txt`），有效期 90 天。

本仓库已关闭 `push` 自动触发，只有手动点击 **Run workflow** 才会编译。

## 定制固件

**增删软件包**：修改 `.github/workflows/build-mifi.yml` 中的 `DEFAULT_PACKAGES`，或触发时直接填写 `packages` 输入项。可用包名参考 ImageBuilder 的 `packages/base`、`packages/luci`、`packages/packages` 等目录中的 `.ipk` 文件名（去掉版本号和 `_ar71xx.ipk` 后缀）。

GL-MiFi 只有 16MB Flash，包太多会导致 `Image too big` 构建失败，建议保持精简。

**覆盖默认配置**：把要写入固件的文件放到 `overlay/`，路径对应固件根目录。例如：

```
overlay/etc/config/network
overlay/etc/config/wireless
overlay/etc/banner
```

构建时会先合并 [openwrt-files/files-clean-ar](https://github.com/gl-inet/openwrt-files/tree/master/files-clean-ar)（默认 Wi-Fi SSID `GL.iNet`、密码 `goodlife`），再用 `overlay/` 覆盖同名文件。不要把 `.gitkeep` 或 `README*` 放进会覆盖系统配置的目录，它们会被构建脚本忽略。

## PLC 调试网关（全网页操作，无需命令行）

固件内置全中文 LuCI 页面 **网络 → PLC 串口网关**，串口参数与网关启停全部在浏览器里设置，点「保存并应用」立即生效，开机也会按网页里保存的参数自动启动。底层集成 `ser2net`、`socat`、`minicom`、`microcom`、`netcat`、`tcpdump`、`usbutils` 及常见 USB 转串口驱动（CH340、CP210x、FTDI、PL2303、CDC-ACM），并已包含 LuCI 简体中文语言包；若系统菜单仍显示英文，可在 **系统 → 语言（System → Language）** 中选择「简体中文」。

**串口 PLC（RS232/RS485，通用 Modbus RTU）**

1. USB 转串口线一端接 GL-MiFi 的 USB 口，另一端接 PLC 编程/通讯口。
2. 浏览器打开 GL-MiFi 管理页（默认 `http://192.168.1.1`），进入 **网络 → PLC 串口网关**。
3. 按 PLC 实际串口参数填写下表各项，点 **保存并应用**。默认 **19200 8E1**（信捷 XD/XC 系列 Modbus RTU 常用）、TCP 2000，以原始字节流透传，不解析协议，因此同样兼容西门子 PPI、三菱编程口等。
4. 电脑端用虚拟串口软件（HW VSP3 / Moxa NPort Virtual Comm Driver，均为图形界面）把 `GL-MiFi IP:TCP 端口` 映射为本地 COM 口，再用 XDPPro、Step 7-Micro/WIN、GX Works、Modbus Poll 选择该 COM 口调试。

| 网页字段 | 默认值 | 说明 |
| --- | --- | --- |
| 启用网关 | 勾选 | 取消勾选即可关闭网关 |
| 串口设备 | `/dev/ttyUSB0` | USB 转串口多为 `ttyUSB0`，CDC-ACM 为 `ttyACM0` |
| 波特率 | 19200 | 与 PLC 波特率一致；部分信捷老机型为 9600 |
| 校验位 / 数据位 / 停止位 | 偶校验 / 8 / 1 | 即 19200 8E1 |
| TCP 端口 | 2000 | 电脑虚拟串口连接此端口 |
| 空闲超时（秒） | 0 | 0 表示空闲不断开 |

**信捷（XINJE）PLC 专用接线与设置**

- **线材**：XD/XC/XL 系列编程口是 **Mini DIN 8 针圆口（RS232）**，需信捷专用 **XVP 线**（或 DVP 三线线）接到 DB9，再加一根 USB 转 RS232 线接入 GL-MiFi 的 USB 口；不能拿普通 DB9 线直接插 PLC。部分机型（如 XD1/XD2/XL1）的 COM0 是 RS232，其他口可能是 RS485，以面板标注为准。
- **参数**：默认 **19200 / 8 / 偶校验 / 1**；若连不上，在网页改试 **9600 8E1** 或 **9600 8N1**。在 XDPPro 的「选项 → 软件串口设置」中新建 COM 串口（协议 Modbus，站号默认 1），点「自动搜索」可自动探测参数。
- **以太网型信捷 PLC**（如 XD5E/XDME/XDH 带 RJ45 网口）：默认 IP 常为 `192.168.6.6`，走上面「以太网 PLC」的网页直连方式；注意部分信捷 RJ45 形状的接口其实是 RS232/RS485 或 EtherCAT，不是以太网，看面板标注区分。
- 固件内置 CH340/CP210x/FTDI/PL2303 驱动，XVP/DVP 线配的 USB 转 RS232 线即插即用。

**以太网 PLC（网页配置，现场局域网直连）**

1. 网线接 GL-MiFi 唯一的以太网口，在网页 **网络 → 接口 → LAN** 把 IPv4 地址改到 PLC 同网段（如 PLC 为 `192.168.2.10`，则设 GL-MiFi 为 `192.168.2.1`），保存并应用。
2. 电脑连上 GL-MiFi 的 Wi-Fi（`GL.iNet` / `goodlife`），Wi-Fi 与以太网口同属 LAN 桥接，直接在 TIA Portal / Modbus Poll（Modbus TCP）中填 PLC 的 IP。

若需要经 4G 远程访问以太网 PLC，请勿把 PLC 调试端口直接暴露到公网（S7 / MC / Modbus TCP 协议均无认证），建议改用上面的串口透传方案，或另配独立的安全接入设备。

⚠️ GL-MiFi 只有 1 个以太网口（无独立 WAN/LAN），接以太网 PLC 时设备上网依靠 4G 模块；16MB Flash 也不宜再增加大量软件包。

## 固件文件与刷机

产物位于 `bin/ar71xx/`，常见文件名：

| 文件 | 用途 |
| --- | --- |
| `openwrt-ar71xx-generic-gl-mifi-squashfs-sysupgrade.bin` | 在已运行的 OpenWrt / GL.iNet Web 后台「本地升级」中直接上传；也可用于 U-Boot / 串口 TFTP 恢复（当前 `GL-MIFI` profile 只生成 sysupgrade 镜像，不单独生成 factory 镜像） |
| `sha256sums.txt` | 固件校验值 |

升级时建议**不勾选「保留配置」**，避免新旧版本 UCI 配置不兼容导致无法联网。若刷机后异常，可进入 U-Boot 通过串口/TFTP 刷入同一 `sysupgrade.bin` 恢复。

## 参考

- [GL.iNet GL-MiFi 开发者文档](https://fw.gl-inet.com/download/mifi/english%20MiFi%20instructions-20160204.pdf)
- [gl-inet/imagebuilder-cc-ar71xx](https://github.com/gl-inet/imagebuilder-cc-ar71xx)
- [gl-inet/openwrt-files](https://github.com/gl-inet/openwrt-files)
- [domino-team/openwrt-cc](https://github.com/domino-team/openwrt-cc)（完整源码）
