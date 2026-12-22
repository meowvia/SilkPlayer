<div align="center">

<img src="Resources/AppIcon_Pro_1024.png" alt="SilkPlayer Logo" width="112" />

# SilkPlayer

**简体中文** | [English](README_EN.md)

<p>
  基于 Swift、SwiftUI、AppKit 与 Metal 构建的 macOS 原生播放器与本地媒体库。<br>
  支持 4K/8K 硬件加速、杜比视界（含 Profile 7 实时转 8.1 硬解直通）、多协议海报墙、独立音频模式与 IPTV 直播。
</p>

<p>
  <a href="https://github.com/meowvia/SilkPlayer/releases/latest"><img src="https://img.shields.io/github/v/release/meowvia/SilkPlayer?style=flat-square&label=%E5%8F%91%E8%A1%8C%E7%89%88" alt="最新发行版" /></a>
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-14.0%2B-black?style=flat-square&logo=apple" alt="macOS 14.0+" /></a>
  <a href="https://www.apple.com/mac/"><img src="https://img.shields.io/badge/%E6%9E%B6%E6%9E%84-Apple%20Silicon%20%7C%20Intel%20Universal-orange?style=flat-square&logo=apple" alt="Universal 架构" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF%E8%AF%81-LGPL--3.0-blue?style=flat-square" alt="LGPL-3.0" /></a>
  <a href="https://silkplayer.com"><img src="https://img.shields.io/badge/%E5%AE%98%E7%BD%91-silkplayer.com-2b231c?style=flat-square" alt="官方网站" /></a>
</p>

<p>
  <a href="https://silkplayer.com/api/download">官网直连下载</a> ·
  <a href="https://github.com/meowvia/SilkPlayer/releases/latest">GitHub 发行版</a> ·
  <a href="https://silkplayer.com">产品官网</a> ·
  <a href="https://silkplayer.com/blog/">技术指南</a>
</p>

<img src="Documentation/Screenshots/showcase_library_wall.jpg" alt="SilkPlayer 暗色主题海报墙" width="96%" />

</div>

---

## 1. macOS 原生架构

SilkPlayer 面向 macOS 图形与解码管线原生开发，不依赖跨平台前端框架，无广告、无水印、无后台常驻服务。

- **原生硬件加速**：针对 Apple Silicon 与 Intel 64 位 Universal 构建；4K / 8K 高码率视频稳定硬解，M3 及更新芯片自动启用 AV1 硬件解码，旧款机型平滑回退多线程解码。
- **低占用与及时回收**：冷启动快，静态内存占用克制；关闭播放窗口即释放解码器与缓冲资源。
- **音频直出（Free 免费开放）**：支持空间音频（E-AC-3 JOC）、CoreAudio 独占源码直通（AC-3 / DTS，含防爆音保护），覆盖 FLAC、APE、ALAC、WAV、DSD、DTS-HD 与 TrueHD 等常见音轨。

---

## 2. 杜比视界与画质引擎

主流第三方播放器在 macOS 上处理杜比视界（尤其 UHD 蓝光原盘 / REMUX 的 Profile 7）时普遍受限于系统硬件接口。SilkPlayer 通过实时位流转换管线，在不提前重编码或重新封装的前提下，保留动态元数据并交由系统硬解输出。

### 主流 macOS 播放器杜比视界支持对比

<div align="center">
  <img src="Documentation/Screenshots/showcase_playback_dv.jpg" alt="SilkPlayer 4K 杜比视界播放界面" width="96%" />
</div>

<br>

| 播放器 | Profile 5（流媒体 / 易偏紫绿） | Profile 7（UHD 蓝光 / REMUX） | Profile 8（8.1 / 8.4） | 图形界面媒体库 / IPTV | 形态 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **SilkPlayer** | 原生硬解直通 | **实时转 8.1 硬解直通**（免重编码，保留动态 RPU） | 原生硬解直通 | 媒体库 + IPTV + 独立音频 | 免费核心 + Pro 买断 |
| **IINA** | 默认发行版未打包 `libdovi`，易偏色 | 不支持 | 部分兼容 | 无 | 免费开源 |
| **mpv（CLI）** | 配合 `gpu-next`/`libplacebo` 可播 | 现代构建支持实验性/自定义 FEL 解码 | 支持 | 无原生 macOS 媒体库 GUI | 免费开源 |
| **VLC 3.x** | 易偏色或降为 SDR | 回退 HDR10 或偏灰 | 部分兼容 | 无 | 免费开源 |
| **Infuse Pro** | 支持 | 回退 HDR10 基础层 | 支持 | 媒体库（无内置 IPTV） | 订阅 / 买断 |
| **VidHub Pro** | 支持 | 依封装/设备常回退 HDR10 | 支持 | 媒体库 + M3U IPTV | 订阅 / 买断 |
| **Movist Pro** | 支持 | 回退 HDR10 基础层 | 支持 | 无（仅单机播放） | 买断 / Setapp |

> **技术边界说明**：受限于 macOS `VideoToolbox` 硬件解码框架，SilkPlayer 对 Profile 7 的处理机制为实时转换为单层 Profile 8.1 RPU 并交由 `AVSampleBufferDisplayLayer` 硬解直通，**而非双层蓝光 FEL 增强层完整重建**；异常码流自动回退 Metal 基础层渲染。上表竞品状态基于 2026 年 12 月公开文档整理，实际表现随各产品后续更新而变化。

- **画质增强 Pro（Pro）**：提供 SDR → HDR 逆色调映射，内置人物肤色与纯白硬字幕防过曝保护；可选开启宽银幕黑边环境光柔和延展。
- **HDR 全链路兼容**：支持 HDR10、HDR10+、HLG 与全色阶判定，在 XDR 与常规 SDR 显示器上执行色调映射。

<details>
<summary>展开查看：媒体检查器（⌘I）实测管道输出</summary>
<br>
<img src="Documentation/Screenshots/showcase_inspector.jpg" alt="SilkPlayer 三页签媒体检查器显示 DV P8.1 与空间音频" width="96%" />
<sub>通过右键菜单「媒体属性」或快捷键 <code>⌘I</code> 查看「概览 / 流信息 / 状态」三栏，核验实际解码器、色彩空间、动态范围与音轨参数，支持一键复制纯文本规格。</sub>
</details>

---

## 3. 私人媒体库、多协议、音频模式与 IPTV

无需部署 Docker 或独立服务端容器，在顶部栏直接切换 **影视 / 音频 / 直播**，索引与刮削均在本机完成。

- **多协议直连与断连保护（Pro）**：统一侧边栏接入本机目录、外置硬盘、局域网自动发现 **SMB / NFS**、**WebDAV** 直连及 **Jellyfin / Emby** 媒体服务器；外置硬盘拔出或 NAS 休眠时拦截记录骤降，避免误清已有索引。凭证经本地 AES-GCM 加密托管。
- **TMDB 刮削、本地 `.nfo` 与多季合并（Pro）**：开箱即用中文刮削，兼容本地与 WebDAV 目录下的 `.nfo` 离线元数据及边车海报/背景图/ClearLogo；自动穿透多季嵌套目录并按 TMDB ID 跨目录合并同一剧集。按 `⌘F` 支持片名与中文拼音首字母检索，可选 iCloud 多台 Mac 观影进度同步。
- **独立音频管理与播放模式（Pro）**：按目录、专辑与全部曲目管理本地及 SMB 音频源，自动标注 WAV / APE / FLAC / MP3 等规格；提供独立黑胶展开队列与极简桌面窗口，收起至状态栏后支持单击播控、双击唤回，并持久化队列与断点。
- **内置 IPTV 直播中心（Pro）**：支持添加 M3U 订阅链接、导入本地 M3U / TXT 列表与单条频道；接入当前/下一档电子节目单（EPG），标注 4K 与多线路状态，支持一键筛选测活、网格/列表切换及 `⌘F` 频道搜索。

<table>
  <tr>
    <td width="50%" align="center"><b>电影详情页与实测规格</b></td>
    <td width="50%" align="center"><b>剧集详情页与多季合并</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/showcase_detail_movie.jpg" alt="电影详情页与实测音画规格" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/showcase_detail_series.jpg" alt="剧集详情页与多季合并" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>实测 4K / HDR / DV 徽章、演职员与关联推荐</sub></td>
    <td align="center"><sub>跨目录自动合并多季剧集，分季切换与逐集断点续播</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center"><b>音频专辑管理视图</b></td>
    <td width="50%" align="center"><b>IPTV 直播频道墙与测活</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/showcase_music_albums.jpg" alt="音频专辑管理视图" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/showcase_iptv_wall.jpg" alt="IPTV 直播频道墙" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>按目录、专辑与曲目分类检索无损音轨</sub></td>
    <td align="center"><sub>分组归类、EPG 节目单与多线路状态标识</sub></td>
  </tr>
</table>

> SilkPlayer 仅提供本地播放与管理入口，不内置、不提供亦不推荐任何影视资源、直播源或第三方内容。

---

## 4. 易用性与简约设置

常用播放参数默认调优，无需手工编写配置文件，核心效率细节均在免费版开放：

- **智能片名清洗**：自动剥离压制组后缀、编码/分辨率/音轨技术标签及站点广告前后缀，将 `Dune.2024.2160p.WEB-DL.x265.DDP5.1-Group.mkv` 等杂乱文件名还原为干净标题。
- **智能双模播放列表**：支持「视频/音频分栏」双播放列表与统一单列表模式切换；导入剧集按 `SxxExx`、`EPxx` 与中英文数字混合自然排序；拖入单集自动识别并关联整季；播放列表抽屉与音乐队列均支持手动拖动排序并保留当前播放项与自定义顺序。
- **字幕兼容与加载**：原生渲染 ASS/SSA 双语特效字幕，支持内存映射按需解码外挂 `.sup`（Blu-ray PGS）位图字幕；自动探测同级目录、`Subs/` 与 WebDAV 同名外挂字幕，支持实时调整延迟（`±0.1s / ±0.5s / ±1.0s`）与字号。
- **收敛的播放交互与简约设置**：全屏自动隐藏窗口置顶按钮，移除顶栏冗余图标并将「媒体属性」（`⌘I`）收口至右键一级菜单；设置面板采用紧凑无滚动四栏布局（通用 / 播放 / 媒体库 / 关于），提供 4 套全局配色主题（深灰、冰蓝、暖白、青瓷）。

<table>
  <tr>
    <td width="50%" align="center"><b>通用设置</b></td>
    <td width="50%" align="center"><b>播放设置</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/showcase_settings_general.png" alt="SilkPlayer 通用设置" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/showcase_settings_playback.png" alt="SilkPlayer 播放设置" width="100%" /></td>
  </tr>
  <tr>
    <td width="50%" align="center"><b>媒体库设置</b></td>
    <td width="50%" align="center"><b>关于与许可</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/showcase_settings_library.png" alt="SilkPlayer 媒体库设置" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/showcase_settings_about.png" alt="SilkPlayer 关于与许可" width="100%" /></td>
  </tr>
</table>
<p align="center"><sub>紧凑无滚动四栏设置界面，统一以 <code>PRO</code> 徽章区分进阶能力</sub></p>

---

## 5. Free 边界与 Pro 买断性价比

免费版与 Pro 版共用同一套音画解码与色彩渲染内核，无广告、无水印、无试用倒计时；同一安装包免费即用，需要进阶媒体库、直播、画质增强与独立音频库时再按需一次性买断激活。

| 软件 | 定价方案（USD，公开参考） | 跨平台 / 设备数 | 杜比视界 Profile 7 | 内置媒体库 / IPTV |
| :--- | :--- | :--- | :--- | :--- |
| **SilkPlayer Free** | **$0**（永久免费） | macOS | 实时转 8.1 硬解直通 | 核心播放 + 清洗 + 双模列表 |
| **SilkPlayer Pro** | **$9.99** 单机 / **$14.99** 多机（一次性买断） | 1 台 / 最多 3 台个人 Mac | 实时转 8.1 硬解直通 | 海报墙 + 多协议 + 音频 + IPTV |
| **Infuse Pro** | $99.99 买断 / $16.99 年付 / $1.99 月付 | Apple 全平台 | 回退 HDR10 | 海报墙（无内置 IPTV） |
| **VidHub Pro** | $149.99 买断 / $69.99 年付 / $9.99 月付 | Apple 全平台 | 依封装/设备常回退 HDR10 | 海报墙 + M3U IPTV |
| **Movist Pro** | $17.99 官网买断（3 台）/ $9.99 App Store 标准版 | macOS | 回退 HDR10 | 无 |

<sub>注：竞品定价整理自 2026 年 12 月各产品公开页面与 App Store 标准定价，不同地区税率与限时折扣可能存在差异；SilkPlayer Pro 购买与地区支付说明请见 <a href="https://silkplayer.com/#pricing">silkplayer.com/#pricing</a>。</sub>

---

## 6. 系统要求与安装

- **系统要求**：macOS 14.0 (Sonoma) 及以上版本
- **架构支持**：Universal 通用二进制（Apple Silicon 与 Intel 64 位）
- **版本与校验**：具体版本号、安装包体积与 `SHA-256` 校验值以 [GitHub 发行版](https://github.com/meowvia/SilkPlayer/releases/latest) 页面为准

### 下载方式

- **官网直连**：[silkplayer.com/api/download](https://silkplayer.com/api/download)
- **GitHub 发行版**：[releases/latest](https://github.com/meowvia/SilkPlayer/releases/latest)
- **Homebrew Cask**：

```bash
brew install --cask meowvia/tap/silkplayer
```

### 手动安装与首次打开提示

1. 双击下载的 `SilkPlayer-*.dmg` 镜像；
2. 将 `SilkPlayer.app` 拖入 `Applications`（应用程序）文件夹，勿直接在挂载镜像内运行；
3. 若首次启动触发 macOS 未公证安全提示，可在「应用程序」中按住 `Control` 键点击应用选择「打开」，或在终端执行：

```bash
xattr -rd com.apple.quarantine /Applications/SilkPlayer.app
```

---

## 许可证与声明

- **开源前端**：本仓库前端宿主代码遵循 [LGPL-3.0](LICENSE) 许可证；第三方依赖详见 [Documentation/THIRD_PARTY.md](Documentation/THIRD_PARTY.md)。
- **专有核心与 Pro 功能**：受 [SILKCOREKIT_LICENSE.md](SILKCOREKIT_LICENSE.md) 约束。
- **商标与素材声明**：Apple、macOS、Apple Silicon、Retina 与 Finder 为 Apple Inc. 注册商标；Dolby 与 Dolby Vision 为杜比实验室（Dolby Laboratories）注册商标。SilkPlayer 为独立项目，与上述实体无附属或代言关系。SilkPlayer 使用 TMDB API 获取元数据，但未经 TMDB 认可或认证。截图中出现的影视海报、剧照与频道图标仅用于软件界面演示，版权归各自权利人所有；本软件不内置、不托管亦不分发任何受版权保护的媒体内容。

> **说明**：文中部分特性（杜比视界 Profile 7 实时转 8.1 硬解直通、WebDAV 与 Jellyfin / Emby 接入、IPTV EPG 电子节目单、外挂 `.sup` 蓝光字幕及播放列表拖动排序）当前处于测试收尾阶段，预计随 `2.6.0` 发行版正式上线。
