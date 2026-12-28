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
| 串口设备 | 自动选择外接串口 | 内置 4G 模块占用 `ttyUSB0`~`ttyUSB4`，「自动选择」会跳过它们；也可从下拉直接选实际外接端口（常为 `ttyACM0` 或 `ttyUSB5` 起） |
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

1. 网线接 GL-MiFi 的 **LAN 口**，在网页 **网络 → 接口 → LAN** 把 IPv4 地址改到 PLC 同网段（如 PLC 为 `192.168.2.10`，则设 GL-MiFi 为 `192.168.2.1`），保存并应用。
2. 电脑连上 GL-MiFi 的 Wi-Fi（`GL.iNet` / `goodlife`），Wi-Fi 与 LAN 口同属 LAN 桥接，直接在 TIA Portal / Modbus Poll（Modbus TCP）中填 PLC 的 IP。设备另有独立 **WAN 口**，可接上级网络；无外网时仍可通过内置 4G 模块联网。

若需要经 4G 远程访问以太网 PLC，请勿把 PLC 调试端口直接暴露到公网（S7 / MC / Modbus TCP 协议均无认证），建议改用上面的串口透传方案，或另配独立的安全接入设备。

⚠️ GL-MiFi 为 AR9331 400MHz / 64MB RAM / 16MB Flash，自带 1 WAN + 1 LAN + 1 个 USB 2.0 口，内置 PCIe 4G 模块会占用 `ttyUSB0`~`ttyUSB4`；16MB Flash 不宜再大量加装软件包。

## RS485 自动扫描（站号 + 串口参数）

**网络 → RS485 自动扫描** 可在网页一键自动识别总线参数与在线从站，全程只读：

1. 选择串口设备（默认「自动选择外接串口」，已跳过内置 4G 占用端口）与探测寄存器（默认 `0x0000`），点 **开始自动扫描**。
2. 后台进程先轮换常见波特率（4800 / 9600 / 19200 / 38400 / 57600 / 115200）× 校验位（无 / 偶 / 奇），用常用站号 1~8 快速锁定总线参数；随后全扫 **1~247** 号站，网页实时显示进度。
3. 有正常响应或 Modbus 异常码（如「非法寄存器地址」）都判定为从站在线；结果表列出站号、波特率、校验位、探测值与状态说明。
4. 可一键把识别到的串口参数应用到「PLC 串口网关 / 通道1 / 通道2」，并可复制「在线站号配方模板」到「变频器批量下载」页粘贴后填写真实寄存器与数值。

扫描仅发 `0x03` 读请求，不写任何参数；期间自动暂停透明透传与采集，结束后恢复；最长 90 秒强制结束并恢复串口服务。仅适用于标准 Modbus RTU 设备，私有协议或寄存器地址识别仍需按对应手册填写配方。

## 变频器批量参数下载（跨品牌通用 Modbus RTU）

固件同时提供**两种**变频器调试方式，都无需命令行：

| 方式 | 菜单位置 | 适用场景 |
| --- | --- | --- |
| **设备端批量写入** | **网络 → 变频器批量下载** | 多台支持标准 Modbus RTU 的变频器，按 CSV 配方逐台批量写参数 |
| **电脑端透明透传** | **网络 → PLC 串口网关** | 非标准/私有协议变频器，或需用原厂调试软件（如信捷 VFD DriveShop）批量下发 |

### 接线（RS485 总线）

> 电脑或 GL-MiFi 的 USB 口 → USB 转 RS485 模块 → 变频器 `A(+)` / `B(-)` 端子（多台变频器 A 并 A、B 并 B）→ 总线最远两端各并一个 **120Ω 终端电阻**，各设备 GND 共地。

各变频器需预先设好**不同站号**（1~247）以及一致的波特率/校验位（常见 9600 8E1 或 19200 8E1）。模块务必是 **RS485（±差分）**，不能买 USB 转 TTL。

### CSV 配方格式

```csv
# 站号,寄存器地址,数值,倍率,功能码(06或10)
# 写入寄存器值 = 数值 × 倍率；# 开头为注释行
station,address,value,scale,func
1,0x0001,50.00,100,06
2,0x0001,50.00,100,06
```

| 列 | 说明 |
| --- | --- |
| `station` | 变频器站号，1~247 |
| `address` | 参数寄存器地址，十进制或 `0x` 十六进制，0~65535 |
| `value` | 工程数值（如 50.00 Hz） |
| `scale` | 倍率（如 100 表示寄存器写 5000）；直接写整数时填 `1` |
| `func` | `06` 写单个保持寄存器，`10` 亦可，省略默认 `06` |

单次最多 200 行。寄存器地址、倍率、参数解锁与写入顺序须按**变频器具体型号手册**核对；不同品牌的参数表不通用，本功能提供的是通用 Modbus 框架与配方表驱动方式。

### 操作步骤（全网页）

1. **网络 → 变频器批量下载**，确认串口设备、波特率、校验位与变频器一致（默认自动沿用「PLC 串口网关」中的设置）。
2. 选本地 CSV 文件（浏览器自动填入文本框）或直接编辑文本框内容。
3. 先点 **仅检测从站（只读，不写入）**：逐个站号发 `0x03` 读请求，确认全部在线、接线与站号正确。
4. 确认无误、电机安全停机后，再点 **开始批量下载参数（写入）**，页面逐行显示成功/失败及失败原因（超时、CRC 错、非法地址、从站异常码等）。

执行期间会自动暂停「PLC 串口网关」以释放同一串口，结束后自动恢复。若某台变频器使用私有协议，请改用透明透传 + 该品牌原厂上位机软件（如信捷 VFD DriveShop 自带多机配方批量下发）。

⚠️ 写错寄存器地址或数值可能导致电机飞车、过流或设备损坏，务必先只读探测并核对手册；批量写参数前请断开机械负载或确保现场安全。

## 变频器信息采集与变化曲线

**网络 → 变频器数据曲线** 提供**双通道只读运行数据监测**与网页实时折线图，不依赖外网 CDN（可在离线现场使用）：

- **2 路独立通道**（ch1~ch2）：按实际使用规模设计，每通道建议 5 个采集项（共 10 项，19200bps 下一轮轮询约 0.4 秒，5 秒周期占用不到 8%）。每路单独配置启用开关、通道名称、串口设备（下拉列出实际端口，自动标注内置 4G 模块占用端口）、波特率、校验位和一份采集项 CSV；同一路 CSV 中还能填写多个不同站号。因此既支持「一路 RS485 总线挂多台变频器」，也支持「两个 USB 转串口分别接两路总线」。
- 采集项 CSV 格式：`station,address,scale,unit,name,func`（`03` 保持寄存器、`04` 输入寄存器；显示值 = 原始寄存器值 × `scale`；单通道最多 40 项），可从本地文件导入。
- 全局参数：采集周期（1~600 秒）、保留点数（20~1000）、响应超时（ms）。勾选总开关与各通道开关，点 **保存并应用** 后按通道顺序轮询。
- 页面每 3 秒自动刷新，可按**查看通道**筛选，显示当前数值表（含通道列）与变化曲线：默认「全部曲线（各自量程归一化）」便于对比趋势，下拉或点击图例可切换单条曲线查看**真实刻度与单位**；鼠标悬停读取任意时刻数值。

默认 `/etc/vfdmon/items.csv`、`items2.csv` 各含 5 项常见变频器示例，寄存器地址为示例值，须按实际变频器手册修改后才会有正确读数。采集全程只读（`0x03` / `0x04`），不写入任何参数；历史数据保存在 `/tmp/vfdmon/history.csv`（内存文件系统，重启清空），不会占满 16MB Flash。

**硬件提醒**：GL-MiFi 的 1 个 USB 2.0 口供外接 USB 转串口使用，内置 4G 模块另走 PCIe/USB 并占用 `ttyUSB0`~`ttyUSB4`（通道1 默认「自动选择」会跳过这些端口）。若要两路独立物理串口，需带外部供电的 USB Hub 接两个转串口器；若只是多台变频器共用一条 RS485 总线，则只需 1 路通道、在 CSV 中用不同站号区分即可，效率也最高。

**串口独占说明**：「PLC 串口网关（透明透传）」「变频器批量下载」「变频器数据曲线」共用串口，同一时刻只能运行一个。启动采集时会自动暂停透明透传，停止采集后自动恢复；执行批量下载时也会临时暂停采集与透传，结束后按配置恢复。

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
