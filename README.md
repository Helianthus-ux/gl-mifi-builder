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
   - `packages`：要打进固件的软件包列表（空格分隔，必须存在于 ImageBuilder 的 `packages/` 中）。留默认即可获得 LuCI 中文界面 + 常见 3G/4G 模块驱动。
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

## 固件文件与刷机

产物位于 `bin/ar71xx/`，常见文件名：

| 文件 | 用途 |
| --- | --- |
| `openwrt-ar71xx-generic-gl-mifi-squashfs-sysupgrade.bin` | 在已运行的 OpenWrt / GL.iNet Web 后台「本地升级」中直接上传；也可用于 U-Boot / 串口 TFTP 恢复（当前 `GL-MIFI` profile 只生成 sysupgrade 镜像，不单独生成 factory 镜像） |
| `sha256sums.txt` | 固件校验值 |

升级时建议**不勾选「保留配置」**，避免新旧版本 UCI 配置不兼容导致无法联网。若刷机后异常，可进入 U-Boot 用 `factory.bin` 救砖。

## 参考

- [GL.iNet GL-MiFi 开发者文档](https://fw.gl-inet.com/download/mifi/english%20MiFi%20instructions-20160204.pdf)
- [gl-inet/imagebuilder-cc-ar71xx](https://github.com/gl-inet/imagebuilder-cc-ar71xx)
- [gl-inet/openwrt-files](https://github.com/gl-inet/openwrt-files)
- [domino-team/openwrt-cc](https://github.com/domino-team/openwrt-cc)（完整源码）
