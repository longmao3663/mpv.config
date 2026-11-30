# The configuration file of the mpv player with modern themes and supports Windows, macOS, Linux

<p align="center">
  <img alt="mpv 0.40+" src="https://img.shields.io/badge/mpv-0.40%2B-2c4564?style=flat-square&labelColor=8934D9">
  <img alt="Windows, macOS, Linux" src="https://img.shields.io/badge/platform-Windows%20%C2%B7%20macOS%20%C2%B7%20Linux-2c4564?style=flat-square&labelColor=008040">
  <img alt="License LGPL-2.1" src="https://img.shields.io/badge/license-LGPL--2.1-2c4564?style=flat-square&labelColor=C7690C">
  <a href="https://github.com/akFace/mpv.config/releases" target="_blank"><img alt="Releases" src="https://img.shields.io/github/downloads/akface/mpv.config/total?style=flat-square&labelColor=088cac&color=2c4564"></a>
  <a href="https://discord.gg/w57t6m6jWu" target="_blank"><img alt="Discord" src="https://img.shields.io/badge/Discord-blue?logo=discord&style=flat-square&labelColor=5966F3&logoColor=ffffff&color=2c4564"></a>
</p>

#### 🌏 [中文](https://github.com/akFace/mpv.config/blob/main/README.md) | English

- Note: This document was translated by `AI-translated` and may contain some inaccuracies.

## Installation

- 🎯 To check out docs, visit [Installation Guide](https://mpvConfig.github.io/docs/en/install.html)

- Download the latest version

  <a href="https://github.com/akFace/mpv.config/releases/latest"><img alt="Releases" src="https://img.shields.io/github/v/release/akface/mpv.config.svg?style=for-the-badge&labelColor=140B2D&label=%E2%86%93%20Download&color=00B8D4"></a>

## Media library sign-in

Click **Media library** in the mpv controls or press `Ctrl+Alt+L`. Choose Emby or fnOS Media, then enter the server URL, username, and password. The player remembers the address and username by default. For automatic sign-in on Linux, enable the system keyring and install `secret-tool` (the `libsecret-tools` package on Debian/Ubuntu).

The fnOS preview supports NAS password authentication and same-origin original streams on compatible servers. It has been exercised with a local protocol fixture. The target NAS release still needs hardware verification. Python 3.9+ is used for storing profiles on Linux and opening the poster window. API requests use the system `curl`.

## Emby media library

Press `Ctrl+Alt+E` or choose **Open → Emby media library**. Add a server account with its full URL (for example, `https://nas.example.com:8920`), username, and password. Use HTTPS over public networks. mpv saves the URL and username and keeps the sign-in token in memory for the current run.

Browse libraries, search titles, resume playback, and select episodes by season. mpv plays the original file with available text subtitles and syncs viewing progress to Emby. Picking an episode starts it within the season queue.

### Poster library

Press `Ctrl+Alt+B` or choose **Open → Emby poster library**, then select an account. You can also choose **Open poster library** in the signed-in menu. Browse posters, search, filter by genre and viewing status, see cast profiles, and select episodes by season. **Play in mpv** waits for mpv to confirm the file loaded. Closing a detail view returns you to the same position in the list.

The poster library needs **Python 3.9 or newer**. Chrome, Edge or Chromium opens it in an app window when available. Other systems use the default browser. If Python is outside PATH, set `python=/path/to/python3` in `script-opts/emby-library.conf`. The window uses your current mpv login over loopback and disconnects when mpv exits.

Emby requires mpv's native libcurl backend. Check for `curl-max-redirects` in `mpv --list-options`. The in-player lists use `curl` on Linux and macOS and system PowerShell on Windows. Playback currently uses same-origin Emby direct streams.

## Home Pages

- 🎉 Official website: [https://mpvconfig.github.io](https://mpvConfig.github.io/)
- 📔 Documentation: [https://mpvconfig.github.io/docs](https://mpvconfig.github.io/docs/en)

## Feature

- **Modern, Borderless UI** — Beautiful themes including `ModernZ`, `uosc`, and `ModernGlass`.
- **Native mpv Player** — Player and configuration are kept separate, so you can update mpv independently.
- **Timeline Thumbnail Previews** — Preview video frames directly on the seekbar.
- **Online Subtitles & Danmaku** — Built-in online Chinese subtitle search and danmaku loading from multiple sources.
- **Anime4K Upscaling** — Enhance video quality in real time with Anime4K.
- **Multiple Video Shaders** — Supports a wide range of video shaders and filters. ⇢ [View the Shader Guide](https://mpvConfig.github.io/docs/en/shaders.html).
- **Frame Interpolation** — Enjoy smoother playback with multiple interpolation modes. ⇢ [Frame Interpolation Guide](https://mpvconfig.github.io/docs/en/Interpolation.html)
- **On-Demand Video Filters** — Load Anime4K, FSRCNNX, CuNNy, ArtCNN, and other filters directly from the right-click menu.
- **360° VR Support** — Supports 360° VR panoramic videos.
- **Visual Audio & Video Controls** — Easily adjust the EQ, switch audio channels and decoding methods, enable automatic HDR, and fine-tune colors.
- **Live Theme Customization** — Switch theme color schemes on the fly.
- **Automatic Intro & Outro Skipping** — Skip video intros and outros automatically.
- **Audio Visualizer** — Visualize audio in real time.
- **Cross-Platform Menus** — Consistent, feature-rich right-click menus on Windows, macOS, and Linux.
- **Lightweight & Easy to Set Up** — Get started in just a few simple steps.

## Preview

> [!TIP]
>
> You can switch the theme color in the player: Right click, Tools > Theme > Select Theme

![image](./docs/images/Snipaste_2026-09-02_22-25-41.jpg)
![image](./docs/images/Snipaste_2026-10-10_15-08-58.jpg)
**modern_glass** ⇣
![image](./docs/images/Snipaste_2026-10-13_21-06-43.jpg)
**modernz** ⇣
![image](./docs/images/Snipaste_2026-09-02_22-31-00.jpg)
**uosc** ⇣
![image](./docs/images/Snipaste_2026-08-24_03-00-53.jpg)

### Audio Visualizer

![image](./docs/images/visualizer.gif)

## Open-source-project

Thanks to the following open-source projects for making this possible:

⇢ [open-source-project](https://github.com/akFace/mpv.config#open-source-project)
