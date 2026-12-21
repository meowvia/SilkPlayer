# SilkPlayer 2.6.0 更新说明 / Release Notes

## 版本概括 / Overview
SilkPlayer 2.6.0 重点补齐杜比视界 Profile 7 硬解直通、Pro 多协议媒体库（WebDAV 与 Jellyfin / Emby）、IPTV 电子节目单（EPG）、外挂 `.sup` 蓝光字幕支持以及播放列表/音乐模式手动拖动排序，同时精简播放顶栏并优化媒体属性弹窗视觉体验、安全性与稳定性。

SilkPlayer 2.6.0 adds real-time Dolby Vision Profile 7 to 8.1 hardware passthrough, multi-protocol Pro Media Library support (WebDAV and Jellyfin / Emby), IPTV EPG program guides, external `.sup` Blu-ray PGS subtitle playback, and manual drag-and-drop reordering for playlists and Music Mode, alongside playback HUD refinements, improved visual polish, and stability/security fixes.

---

## 更新 / What's New
- **杜比视界 Profile 7 实时转 8.1 硬解直通 / Dolby Vision Profile 7 -> 8.1 Hardware Passthrough**：
  - **中文**：基于闭源自研的 RPU 位流转换与增强层剥离管线（零新增第三方开源依赖），将 UHD 蓝光原盘 / REMUX 中的 Profile 7 实时转换为 macOS 原生支持的 Profile 8.1 并交由 `AVSampleBufferDisplayLayer` 硬解直通，降低播放功耗并保留动态元数据；异常码流自动回退 Metal 基础层渲染，媒体属性弹窗同步展示转换状态。
  - **English**：Converts Blu-ray / REMUX Dolby Vision Profile 7 streams to Profile 8.1 in real time using an in-house RPU converter (zero new third-party dependencies) for native `AVSampleBufferDisplayLayer` hardware passthrough with dynamic metadata, automatic Metal fallback on malformed frames, and clear pipeline readout in Media Properties.
- **Pro 媒体库多协议扩展与统一凭证托管 / Pro Media Library Multi-Protocol Expansion & Unified Credential Vault**：
  - **中文**：左侧媒体源边栏新增 **WebDAV** 直连与 **Jellyfin / Emby** 媒体服务器接入，统一通过单主密钥 AES-GCM 加密的 `SilkCredentialVault` 托管连接凭证。WebDAV 直连扫描同时支持自动识别同目录/父目录 `.nfo` 元数据与旁挂海报、背景图及 ClearLogo（同名文件与 `poster.*` / `cover.*` / `folder.*`），无需额外重复请求。
  - **English**：Adds direct **WebDAV** and **Jellyfin / Emby** media server sources to the unified sidebar, backed by single-key AES-GCM `SilkCredentialVault` secret storage. Direct WebDAV scans now recognize local `.nfo` metadata and sidecar posters, backdrops, and ClearLogos without extra directory round-trips.
- **IPTV 电子节目单（EPG） / IPTV EPG Program Guide**：
  - **中文**：直播中心、底栏播放条、右侧换台抽屉与快捷频道栏接入当前/下一档 EPG 节目信息展示，并优化取消加载与缓存落盘性能。
  - **English**：Integrates current and upcoming EPG program listings across the Live center, bottom control bar, channel drawer, and quick channel dock, with improved cancellation handling and off-lock disk caching.
- **外挂 `.sup`（蓝光 PGS）位图字幕支持 / External `.sup` (Blu-ray PGS) Subtitle Support**：
  - **中文**：采用内存映射与按需 FFmpeg `pgssub` 解码（带轻量 LRU 缓存），支持播放中拖入或通过文件选择器加载外挂 `.sup` 蓝光位图字幕，并在字幕列表中标记为 `PGS`。
  - **English**：Adds memory-mapped, on-demand FFmpeg `pgssub` decoding (with bounded LRU caching) for external `.sup` Blu-ray PGS bitmap subtitles via drag-and-drop or the file picker, labeled as `PGS` in the subtitle track list.
- **播放列表与音乐模式手动拖动排序 / Playlist & Music Mode Drag-and-Drop Reordering**：
  - **中文**：播放列表抽屉与纯音乐模式播放队列均支持直接拖动条目调整顺序（双播放列表模式与单列表统一模式均生效，保留当前播放索引与随机队列映射并自动持久化，搜索筛选态自动禁用拖动且不与外部文件拖入冲突）。
  - **English**：Adds direct drag-and-drop reordering in both the playlist drawer and the Music Mode queue across dual-category and unified modes, preserving the active playing index, shuffle state, and persisted custom order while leaving external file drop untouched.

---

## 优化 / Improvements
- **播放顶栏精简与「媒体属性」弹窗视觉优化 / Playback Top Bar Refinement & Media Properties Polish**：
  - **中文**：全屏模式下自动隐藏窗口置顶图钉并同步禁用置顶快捷键与菜单项，退回普通窗口后恢复原有偏好；移除顶栏独立媒体信息按钮，收口至播放器右键菜单一级项「媒体属性」（快捷键提示 `⌘I`，不设二级菜单），同时调整弹窗毛玻璃层序、透明度渐变、边框高光、卡片留白与文本对比度，提升不同画面背景下的可读性。
  - **English**：Hides the Always-on-Top pin button in fullscreen (and suppresses its shortcut/menu toggle without altering saved preferences), removes the top bar inspector button in favor of a single-level right-click **Media Properties** item (`⌘I`), and refines the inspector's translucent material layering, spacing, and label contrast.
- **非驻留关闭、海报缓存与更新交互打磨 / Close Behavior, Poster Cache & Update Polish**：
  - **中文**：修复非驻留 Dock 模式下关闭窗口跳过保存播放列表的问题；优化 `CredentialVault` 解密快照缓存、竖版卡片悬停稳定性及详情页退出时的缩略图任务生命周期；修正 `UpdateService.hasPendingUpdate` 界面刷新与设置页更新按钮防连点，并限制纯音频模式下快捷键/滚轮音量上限为 `100%`。
  - **English**：Ensures playlists save on window close when Dock-resident mode is disabled, caches `CredentialVault` decryption snapshots, stabilizes portrait card hover layout, avoids cancelling global thumbnail extraction on detail dismissal, fixes `UpdateService.hasPendingUpdate` UI refresh and update-button debouncing, and caps audio-only volume shortcuts/scroll at `100%`.

---

## 修复 / Bug Fixes
- **修复拖入外挂 `.sup` 及二进制字幕文件导致的崩溃 / Fix Crash When Dropping External `.sup` & Binary Subtitle Files**：
  - **中文**：在字幕解析入口拦截 `.sup`、`.idx`、二进制 `.sub`、带 `PG` 头或包含空字节/超大载荷的文件，避免被误作为文本字幕全文读取与 SRT 解析造成主线程卡死或崩溃。
  - **English**：Rejects `.sup`, `.idx`, binary `.sub`, `PG`-prefixed, NUL-containing, and oversized payloads before text subtitle parsing so malformed or binary subtitle files cannot freeze or crash the main thread.
- **安全性、并发与播放稳定性修复 / Security, Concurrency & Playback Stability**：
  - **中文**：跨源 HTTP 重定向时剥离 `Authorization`、`X-Emby-Token` 与 `Cookie` 请求头；远端海报磁盘缓存文件名改用完整 URL FNV-1a 哈希避免碰撞与路径风险；清理废弃的不安全 TLS 委托并限制单张远端海报载荷上限为 32 MB；修正 `SilkLiveEPGService` 取消处理与持锁写盘问题；恢复 Metal 远程缓冲阈值并兼容空 DM v2 杜比视界头部。
  - **English**：Strips `Authorization`, `X-Emby-Token`, and `Cookie` headers on cross-origin HTTP redirects, switches remote poster disk cache keys to full-URL FNV-1a hashes, removes deprecated insecure TLS delegates, caps remote poster downloads at 32 MB, fixes `SilkLiveEPGService` cancellation and lock contention during disk writes, restores Metal remote buffer thresholds, and handles empty DM v2 Dolby Vision headers safely.

---

## 系统要求 / Requirements
- **macOS**：macOS 14.0 (Sonoma) 或更高版本 / macOS 14.0 (Sonoma) or later
- **架构 / Architecture**：Universal 通用二进制（支持 Apple Silicon 与 Intel 64 位） / Universal binary (Apple Silicon & Intel 64-bit)

---

## 安装方式 / Installation

### 中文安装说明
1. 下载 `SilkPlayer-2.6.0-universal.dmg` 安装镜像。
2. 双击打开后将 `SilkPlayer.app` 拖入 `Applications` 文件夹，勿直接在镜像内运行。
3. 如首次启动遇到系统安全提示，可在终端执行 `xattr -rd com.apple.quarantine /Applications/SilkPlayer.app`，或在「访达 → 应用程序」按住 `Control` 键右键「打开」。

### English Installation
1. Download `SilkPlayer-2.6.0-universal.dmg`.
2. Open the disk image and drag `SilkPlayer.app` into `Applications`. Do not run directly from the mounted DMG.
3. If macOS Gatekeeper warns on first launch, Control-click `SilkPlayer` in `Applications` and choose "Open", or run `xattr -rd com.apple.quarantine /Applications/SilkPlayer.app`.
