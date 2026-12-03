# SilkPlayer 2.3.0 更新说明 / Release Notes

## 版本概览 / Overview
SilkPlayer 2.3.0 启用了新版应用与界面图标，重点强化了 Pro 版高阶体验：升级 **Pro 媒体库独享的多季嵌套目录识别与跨文件夹剧集自动合并**能力，优化 **Pro 画质增强**对肤色与纯白字幕的保护，并为 **Pro 音乐模式**新增状态栏双击唤出与播放列表记忆；同时通过设置页统一的 `PRO` 徽章清晰呈现与免费版的功能边界（空间音频与源码直通仍面向所有用户免费开放）。此外，本版本提升了起播切换速度、局域网 4K/8K 播放拖动流畅度及退播内存释放效率，并修复了多窗口、网络共享及字幕显示等方面的稳定性问题。

SilkPlayer 2.3.0 introduces refreshed app and UI icons while expanding Pro-exclusive capabilities: smarter **Pro Media Library multi-season nested folder parsing and cross-folder series merging**, improved skin-tone and pure-white subtitle protection for **Pro Picture Enhancement**, and menu bar double-click restore plus playlist memory for **Pro Music Mode**. Unified `PRO` badges in Settings clearly distinguish Free and Pro features (while Spatial Audio and Bitstream Passthrough remain free for all users). This release also improves playback startup, track switching, LAN 4K/8K playback and seek smoothness, post-playback memory release, and overall stability across multi-window handling, network shares, and subtitle rendering.

---

## 更新与重点功能 / What's New & Highlights
- **Pro 版专属能力与画质增强（对比免费版） / Pro Features & Picture Enhancement (Free vs. Pro)**：
  - **中文**：免费版持续免费提供完整本地/网络视频播放、空间音频与源码直通等基础功能；升级 **Pro 版**可解锁 **Pro 画质增强**、**Pro 独立音乐模式**、**Pro 媒体库海报墙与智能刮削**等高阶能力。本次在设置页为 4 项 Pro 功能统一常显 `PRO` 徽章并区分激活状态；**Pro 画质增强**进一步保护人物肤色与纯白硬字幕，在提升画面通透度时避免偏色。
  - **English**：The Free edition continues to include full local and network video playback, Spatial Audio, and Bitstream Passthrough at no cost. Upgrading to **Pro** unlocks **Pro Picture Enhancement**, **Pro Music Mode**, **Pro Media Library & smart scraping**, and more. Settings now displays persistent `PRO` badges across the 4 Pro-gated options to clearly indicate activation status, while **Pro Picture Enhancement** adds stronger protection for skin tones and pure-white hardsubs to avoid color shift.
- **Pro 媒体库剧集智能识别与跨目录合并（Pro 独享） / Pro Media Library Smart Series Parsing & Cross-Folder Merging (Pro Exclusive)**：
  - **中文**：针对多季并列及多层嵌套子目录（如压制组、分集打包文件夹），可更准确地提取统一剧名与季号；同一部剧即使存放在中英文或不同命名的多个文件夹中，也能自动关联并合并为同一个剧集条目和连续分集列表，省去手动翻找与重命名整理的麻烦。
  - **English**：Accurately resolves series titles and season numbers across multi-season layouts and nested release or episode subdirectories. Even when episodes of the same show are split across differently named or bilingual folders, Pro Media Library automatically matches and merges them into one unified series entry and continuous episode list without manual renaming.
- **Pro 音乐模式状态栏快速唤出（Pro 独享） / Pro Music Mode Menu Bar Quick Restore (Pro Exclusive)**：
  - **中文**：收起至顶部状态栏后显示官方图标，支持左键单击控播，以及双击快速唤出窗口。
  - **English**：Displays the official SilkPlayer icon in the menu bar when minimized, supporting left-click playback controls and double-click to quickly bring the window back.
- **Pro 音乐模式播放列表记忆（Pro 独享） / Pro Music Mode Playlist Memory (Pro Exclusive)**：
  - **中文**：新增播放列表记忆功能，自动记录当前播放队列、曲目与播放进度，再次打开可接着播放。
  - **English**：Automatically saves your active playlist queue, current track, and playback position so you can pick up right where you left off when reopening it.
- **新版应用与界面图标 / Refreshed App & UI Iconography**：
  - **中文**：启用全新标准版与 Pro 版应用图标，更新播放控制、设置、媒体库及音乐模式的界面图标，并统一返回按钮样式。
  - **English**：Introduces updated Standard and Pro app icons along with refreshed UI icons across playback controls, Settings, Media Library, and Music Mode, and unifies return button styling.
- **媒体信息面板升级 / Upgraded Media Inspector**：
  - **中文**：分为「概览」「流信息」「状态」三栏展示，支持 `Cmd + I` 快捷查看及一键复制媒体参数。
  - **English**：Organized into `Overview`, `Streams`, and `Stats` tabs, with `Cmd + I` quick access and one-click plain-text copy of media specifications.

---

## 优化 / Improvements
- **起播、切轨与页面切换 / Playback Startup, Track Switching & Navigation**：
  - **中文**：打开视频、切换音轨或字幕以及返回媒体库时响应更快，画面过渡更流畅。
  - **English**：Faster response and smoother transitions when opening media, switching audio or subtitle tracks, and returning to the library.
- **局域网 4K/8K 播放与拖动 / LAN 4K/8K Playback & Seeking**：
  - **中文**：远程观看高码率影片起播更稳，拖动进度条后能更快恢复正常播放，减少中途卡顿。
  - **English**：More reliable startup on high-bitrate remote streams and faster playback recovery after seeking, with fewer mid-stream stalls.
- **退播内存占用 / Post-Playback Memory Usage**：
  - **中文**：退出播放返回媒体库后，内存占用回落更快，长时间使用更轻快。
  - **English**：Memory usage drops back more quickly after closing playback and returning to the library, keeping long sessions responsive.
- **字幕控制与外挂加载 / Subtitle Controls & External Loading**：
  - **中文**：在播放栏和菜单加入字幕时间微调（`±0.1s / ±0.5s / ±1.0s`）与字号调节，支持更多外挂目录及 WebDAV 自动加载，改善中日韩字符显示效果，减少乱码。
  - **English**：Adds subtitle timing offset (`±0.1s / ±0.5s / ±1.0s`) and font scaling to the player bar and menu bar, expands external subtitle directory and WebDAV discovery, and improves CJK character rendering to reduce missing-glyph boxes.

---

## 修复 / Bug Fixes
- **中文**：修复特定环境下的应用启动与多窗口打开异常。
  - **English**：Fixes launch and multi-window opening issues under certain system environments.
- **中文**：修复媒体源移除、重挂载及刷新期间的菜单交互问题。
  - **English**：Fixes menu interaction issues when removing, remounting, or refreshing media sources.
- **中文**：修复 PGS 图形字幕显示不全、未及时消失及多条字幕重叠问题。
  - **English**：Fixes incomplete rendering, lingering frames, and overlapping positioning for PGS bitmap subtitles.
- **中文**：修复多条文字字幕同时显示时的位置跳动，完善顶部字幕定位与行距排版。
  - **English**：Fixes vertical line jumping when multiple text subtitles overlap, and improves top-aligned positioning and line spacing.
- **中文**：修复网络共享目录扫描断连时的记录保护问题。
  - **English**：Protects existing library entries when a network share disconnects during a scan.
- **中文**：修复局域网视频长时间暂停后的恢复播放兼容性。
  - **English**：Improves playback resumption compatibility on LAN media after extended pauses.
- **中文**：修复连续拖动进度条或网络波动后的音画同步偏差。
  - **English**：Fixes audio/video sync drift after rapid seeking or brief network fluctuations.
- **中文**：修复部分老旧 H.264 视频拖动后的硬解兼容性问题，异常时可自动切换软解继续播放。
  - **English**：Improves seek compatibility on certain legacy H.264 streams by automatically switching to software decoding if hardware decoding encounters repeated errors.

---

## 系统要求 / Requirements
- **macOS**：macOS 14.0 (Sonoma) 或更高版本 / macOS 14.0 (Sonoma) or later
- **架构 / Architecture**：Universal 通用二进制（支持 Apple Silicon 与 Intel 64 位） / Universal binary (Apple Silicon & Intel 64-bit)

---

## 安装方式 / Installation

### 中文安装说明
1. 下载 `SilkPlayer-2.3.0-universal.dmg` 安装镜像。
2. 双击打开后将 `SilkPlayer.app` 拖入 `Applications` 文件夹，勿直接在镜像内运行。
3. 如首次启动遇到系统安全提示，可在终端执行 `sudo xattr -rd com.apple.quarantine /Applications/SilkPlayer.app`，或在「访达 → 应用程序」按住 `Control` 键右键「打开」。

### English Installation
1. Download `SilkPlayer-2.3.0-universal.dmg`.
2. Open the disk image and drag `SilkPlayer.app` into `Applications`. Do not run directly from the mounted DMG.
3. If macOS Gatekeeper warns on first launch, Control-click `SilkPlayer` in `Applications` and choose "Open", or run `sudo xattr -rd com.apple.quarantine /Applications/SilkPlayer.app`.

### 校验和 / Checksum
- **SHA-256**：`25889b86782dd5715659ad3af1972eda6495ea2751bc56c6addf7a023108808e`
