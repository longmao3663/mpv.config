# 一套开箱即用的 MPV 播放器配置, 多种 UI 主题皮肤, 常用插件, 插帧超分等功能, 支持 Windows / macOS / Linux。

> [!TIP]
>
> - A feature-rich mpv player configuration with a modern UI, supports Windows, macOS, and Linux, a consistent context menu feature across all platforms, **multiple menu styles available**.
> - 全平台带有一致的右键菜单功能，**多种菜单样式可选**

![主页](./docs/images/main.png)

<p align="center">
  <img alt="mpv 0.40+" src="https://img.shields.io/badge/mpv-0.40%2B-2c4564?style=flat-square&labelColor=8934D9">
  <img alt="Windows, macOS, Linux" src="https://img.shields.io/badge/platform-Windows%20%C2%B7%20macOS%20%C2%B7%20Linux-2c4564?style=flat-square&labelColor=008040">
  <img alt="License LGPL-2.1" src="https://img.shields.io/badge/license-LGPL--2.1-2c4564?style=flat-square&labelColor=C7690C">
  <a href="https://github.com/akFace/mpv.config/releases" target="_blank"><img alt="Releases" src="https://img.shields.io/github/downloads/akface/mpv.config/total?style=flat-square&labelColor=088cac&color=2c4564"></a>
  <a href="https://discord.gg/w57t6m6jWu" target="_blank"><img alt="Discord" src="https://img.shields.io/badge/Discord-blue?logo=discord&style=flat-square&labelColor=5966F3&logoColor=ffffff&color=2c4564"></a>
  <a href="https://pd.qq.com/s/cp5zsp7a4?b=9" target="_blank"><img alt="Discord" src="https://img.shields.io/badge/QQ频道-blue?logo=qq&style=flat-square&labelColor=00BFE0&logoColor=ffffff&color=2c4564"></a>
</p>

### 🌏 中文 | [English](https://github.com/akFace/mpv.config/blob/main/README_en.md)

## 使用教程

- [查看详细使用教程](https://mpvConfig.github.io/docs/install.html)
- To check out docs, visit [Installation Guide](https://mpvConfig.github.io/docs/en)

- 下载最新版

  <a href="https://github.com/akFace/mpv.config/releases/latest"><img alt="Releases" src="https://img.shields.io/github/v/release/akface/mpv.config.svg?style=for-the-badge&labelColor=140B2D&label=%E2%86%93%20Download&color=00B8D4"></a>

## 媒体库登录

点击播放器控制栏的「媒体库」，或者按 `Ctrl+Alt+L`。添加账号时选择 Emby 或飞牛影视，填写服务器地址、用户名和密码。默认记住服务器与用户名。Linux 安装 `secret-tool`（Debian/Ubuntu 的 `libsecret-tools`）并启用系统凭据库后，可以勾选「下次自动登录」。媒体库支持分类、搜索、继续观看、海报窗口和播放进度同步。

飞牛请填写能直接访问影视服务的完整 URL。首版支持能完成普通 NAS 登录的服务版本和同源原画流。访问码、OAuth 云登录、要求额外授权的版本、跨源 STRM 和带签名的直链按兼容性另行验证。飞牛功能已用模拟 NAS 验证，真实设备兼容性需要在你的 NAS 上确认。使用 Linux 便携包需系统提供 `curl` 和 Python 3.9+（保存账号和海报窗口）。剪贴板后端不可用时，可安装 `wl-clipboard`（Wayland）或 `xclip`（X11）用于粘贴链接。

[软件架构与验收方案](docs/mpv-emby-fnos-design.md)

## Emby 媒体库

按 `Ctrl+Alt+E`，或从右键菜单的「打开 → Emby 媒体库」进入。选择「添加服务器账号」，输入完整地址（例如 `https://nas.example.com:8920`）、用户名和密码。公共网络请使用 HTTPS。播放器将地址和用户名写入配置，登录令牌只保留在进程内存中。

可按分类、搜索或继续观看进入片库，按季选集，播放原片及支持的文本外挂字幕。进度同步到 Emby 账号。所选剧集会从对应位置加入本季队列。

### 海报媒体库

按 `Ctrl+Alt+B`，或从「打开 → Emby 海报媒体库」选择账号。也可以在已登录的 Emby 菜单中选择「打开海报媒体库」。窗口提供海报网格、继续观看、搜索、题材及观看状态筛选、演员信息和按季选集。选择「在 mpv 播放」后，媒体库会等播放器确认载入。关闭影片详情可回到原列表位置。

海报窗口需要 **Python 3.9 或更新版本**。装有 Chrome、Edge 或 Chromium 时会使用独立应用窗口，其他情况会交给默认浏览器。若 Python 不在 PATH 中，可在 `script-opts/emby-library.conf` 中用 `python=/path/to/python3` 指定。窗口复用本次 mpv 登录，使用本机回环连接，随播放器退出关闭连接。

Emby 功能需要支持原生 libcurl 后端的 mpv（使用 `mpv --list-options` 确认有 `curl-max-redirects`）。播放器内列表的 API 请求在 Linux 和 macOS 使用 `curl`，在 Windows 使用系统 PowerShell。当前取流范围为 Emby 同源直放。

## 主页

- 🎉 网站主页：[https://mpvconfig.github.io](https://mpvConfig.github.io/)
- 📔 文档主页：[https://mpvconfig.github.io/docs](https://mpvconfig.github.io/docs/)

## 主要功能

- 主题皮肤`modernz`、`uosc`、`ModernGlass`，漂亮的现代化 UI 无边框设计
- 使用原生 mpv 播放器，配置/播放器分离，无需担心播放器无法更新到最新版
- 集成进度条缩略图预览
- 集成在线中文字幕搜索，全网弹幕在线加载
- 集成 Anime4K 超分画质，实时提升画质
- 支持多种视频着色器滤镜 ⇢ [shaders 滤镜说明指南](https://mpvConfig.github.io/docs/shaders.html)
- 支持插帧模式功能 ⇢ [实时插帧/补帧功能说明](https://mpvconfig.github.io/docs/Interpolation.html)
- 视频滤镜/Anime4K/FSRCNNX/CuNNy/ArtCNN 等，可右键菜单按需加载
- 支持 360°VR 全景视频
- 可视化调节 eq 均衡器、声道切换、自动 HDR、解码切换、调色等常用功能
- 实时切换主题配色
- 自动跳过片头片尾
- 音乐可视化频谱
- Windows、macOS、Linux 全平台一致的强大右键菜单功能
- 轻量级，超简单，只需简单几步骤即可完成享用

## 主题预览截图

### 主题皮肤 modernz

![image](./docs/images/Snipaste_2026-03-16_20-32-59.jpg)

### 主题皮肤 uosc

![image](./docs/images/Snipaste_2026-08-24_03-00-53.jpg)

### 主题皮肤 modern_glass

![image](./docs/images/Snipaste_2026-10-13_21-06-43.jpg)

### 功能强大的右键菜单

> [!IMPORTANT]
>
> **Multiple menu styles available**  
> **多种菜单样式可选**  
> 切换主题配色方法：播放器内右键 > 工具 > 主题 选择对应的名称即可

![image](./docs/images/preview.gif)

### 音乐可视化频谱

![image](./docs/images/visualizer.gif)

🍭 更多特性： [https://mpvconfig.github.io](https://mpvConfig.github.io/)

## Open-source project

See also:

- [equalizer-gui](https://github.com/akFace/equalizer-gui)
- [mpv-visualizer](https://github.com/mpvConfig/mpv-visualizer)
- [mpv-menu-plugin-next](https://github.com/mpvConfig/mpv-menu-plugin-next)
- [switch-opts](./src/common/scripts/switch-opts.lua)
- [interp_switch](./src/common/scripts/interp_switch.lua)
- [skip-intro](./src/common/scripts/skip-intro.lua)
- [merge-input](./src/common/scripts/merge-input.lua)
- [play-with-mpv](https://github.com/akFace/play-with-mpv)
- [scheme-handler-cross](https://github.com/akFace/scheme-handler-cross)

---

Thanks to the following open-source projects for making this possible:

- [mpv](https://github.com/mpv-player/mpv)
- [thumbfast](https://github.com/po5/thumbfast)
- [celebi](https://github.com/po5/celebi)
- [uosc](https://github.com/tomasklaen/uosc)
- [ModernZ](https://github.com/Samillion/ModernZ)
- [ModernGlass](https://github.com/Demetter/ModernGlass)
- [mpv-sub-assrt](https://github.com/dyphire/mpv-sub-assrt)
- [uosc_danmaku](https://github.com/Tony15246/uosc_danmaku)
- [Anime4K](https://github.com/bloc97/Anime4K)
- [CuNNy](https://github.com/funnyplanter/CuNNy)
- [ArtCNN](https://github.com/Artoriuz/ArtCNN)
- [mpv360](https://github.com/kasper93/mpv360)
- [recent-menu](https://github.com/natural-harmonia-gropius/recent-menu)
- [awesome-mpv](https://github.com/stax76/awesome-mpv)
- [dyphire/mpv-config](https://github.com/dyphire/mpv-config)
- [mpv_PlayKit](https://github.com/hooke007/mpv_PlayKit)
- [mpv guide](https://hooke007.github.io/official_man/index.html)
