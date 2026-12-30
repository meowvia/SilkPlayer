SilkPlayer 2.6.0 更新说明 / Release Notes

版本概括 / Overview
SilkPlayer 2.6.0 新增 WebDAV、Jellyfin、Emby 三大媒体源协议支持并改版媒体库界面，推出 7 天全功能 SilkPlayer Pro 免费体验，同时带来全新的影片规格图标、杜比视界 Profile 7 硬件直通、IPTV 节目单和字幕位置调整等功能，整体播放与使用体验进一步提升。
SilkPlayer 2.6.0 adds WebDAV, Jellyfin, and Emby support with a redesigned Media Library interface, launches a 7-day full-featured SilkPlayer Pro free trial, and introduces redesigned media spec icons, Dolby Vision Profile 7 hardware passthrough, IPTV program guides, subtitle position adjustment, and overall playback improvements.

更新 / What's New
1. 媒体库新增 WebDAV、Jellyfin、Emby 协议（Pro）：左侧媒体源边栏支持直连 WebDAV 及 Jellyfin、Emby 媒体服务器，账号密码加密保存，扫描 WebDAV 时可直接读取本地 NFO 资料与海报；Jellyfin 和 Emby 支持按源切换实时浏览与本地媒体库两种模式。
WebDAV, Jellyfin, and Emby Support (Pro): Connect directly to WebDAV, Jellyfin, and Emby servers from the sidebar with encrypted credentials; WebDAV scans read local NFO files and artwork directly, and Jellyfin and Emby support switching per source between Live Browsing and Local Library modes.

2. 媒体库界面改版（Pro）：精简为单行筛选与排序栏，适配 4 套深浅色主题；新增实时浏览首页（含继续观看横排、动态分类与海报评分展示）、目录浏览视图以及继续观看快速移除与清空操作，详情页浏览与选集交互更清爽。
Redesigned Media Library UI (Pro): Streamlined single-row filter and sort bar adapted across 4 light and dark themes, a live browsing home view (with Continue Watching row, dynamic categories, and poster ratings), folder browsing view, quick Continue Watching removal and clear actions, and a cleaner detail view.

3. 7 天全功能 SilkPlayer Pro 免费体验（Pro）：首次启动免注册自动开启，通过联网校验保障试用期准确且不采集隐私；到期前会提前提醒，到期后自动切回基础版，本地媒体库数据完整保留，日后在设置关于页激活即可恢复。
7-Day Full-Featured SilkPlayer Pro Free Trial (Pro): Starts automatically on first launch with no sign-up required; verified online without collecting personal data, reminds you before expiry, and switches back to the basic edition while keeping local library data intact.

4. 全新的影片规格图标：起播时在左上角放大展示 3 秒规格图标后自动收进标题栏，媒体属性窗口和 Pro 详情页同步焕新，详情页支持随深浅色主题自动换色。
Redesigned Media Spec Icons: Shows enlarged spec icons in the top-left for 3 seconds on playback start before tucking into the title bar; also updated across Media Properties and Pro detail pages with Light and Dark theme support.

5. 杜比视界 Profile 7 硬件直通（Pro）：支持将蓝光原盘和 REMUX 中的 Profile 7 实时转为 Profile 8.1 硬件直通播放，保留动态亮度色彩且更省电，不兼容片源自动切回普通模式。
Dolby Vision Profile 7 Hardware Passthrough (Pro): Converts UHD Blu-ray and REMUX Profile 7 streams to Profile 8.1 in real time for lower-power hardware passthrough, falling back automatically for incompatible files.

6. IPTV 节目单 EPG（Pro）：直播中心、底部播放栏、右侧换台列表和快捷频道栏均可直接显示当前及下一档节目名称。
IPTV Program Guide EPG (Pro): Displays current and next program names in the Live center, bottom bar, channel drawer, and quick channel bar.

7. 字幕系统支持上下位置调整：底栏字幕系统、顶部字幕菜单和右键菜单均新增字幕位置调节，支持把字幕下移至宽银幕下方黑边，控制栏出现时自动上移避让。
Subtitle Vertical Position Adjustment: Adjust subtitle height from the bottom subtitle system, Subtitle menu bar, or context menu to move subtitles into widescreen black bars, lifting automatically when controls appear.

8. 外挂 SUP 蓝光图片字幕：支持播放时拖入或手动载入外挂 SUP 字幕，并在字幕列表中标记为 PGS。
External SUP Blu-ray Subtitles: Drag in or load external SUP image subtitles during playback, labeled as PGS.

9. 播放列表与音乐模式拖拽排序：支持直接拖动调整顺序并持久保存，不打断当前播放，也不影响外部文件拖入。
Playlist and Music Mode Drag Reordering: Drag items to reorder playlists and Music Mode queues with saved order and uninterrupted playback.

10. 媒体库手动重新匹配影片（Pro）：影片右键菜单和详情页支持手动按片名、年份、类型重新搜索匹配资料，也可直接选用本地图片作为海报。
Manual Identify and Rematch (Pro): Search by title, year, and type from card context menus or detail pages to update metadata and posters, or choose a local poster image.

优化 / Improvements
1. 媒体库匹配与扫描优化（Pro）：提高自动匹配准确率，同名剧集按目录隔离海报；启动自动扫描跳过已确认无结果的旧条目，加快扫描速度。
Media Library Matching and Scanning (Pro): Improved automatic matching and folder-isolated series posters; automatic startup scans skip older items already confirmed to have no match.

2. 片名显示优化：更准确地去除文件名中的压制组、编码、音轨和来源标签，保留电影本身年份，大窗口下标题栏更宽。
Cleaner Title Display: Better removal of release, codec, audio, and streaming tags while keeping movie years, with a wider title bar on large windows.

3. 杜比视界与外接功放直通优化：优化 Profile 5 色彩信息显示与硬件直通开关切换速度；外接功放源码直通仅在设备支持时允许开启。
Dolby Vision and External Receiver Passthrough: Refined Profile 5 color info and faster passthrough toggling; external receiver passthrough is only enabled when supported by the output device.

4. 播放界面精简：全屏时自动隐藏窗口置顶按钮，退出后恢复；媒体属性移至右键菜单（快捷键 Cmd+I），并提升窗口文字清晰度。
Cleaner Player Interface: Auto-hides the Always-on-Top pin in fullscreen, moves Media Properties to the right-click menu (Cmd+I), and improves window text clarity.

5. 快进提示与按钮状态优化：控制栏隐藏时按方向键快进或快退仅在左上角显示时间提示并累加秒数，不弹出控制栏；直通开启期间画质增强 Pro 按钮自动变灰提示。
Arrow-Key Seeking and Button State: Seeking while controls are hidden shows only the top-left time indicator with accumulated seconds; Picture Enhance Pro dims while hardware passthrough is active.

6. 网络读取与节目单加载优化（Pro）：加强远程跳转与海报缓存安全，限制单张海报大小，加快节目单加载与取消速度。
Networking and EPG Loading (Pro): Safer remote redirects and poster caching with size limits, plus faster EPG loading and cancellation.

7. 播放控制与音量优化：改善关窗保存播放列表、检查更新状态刷新与快速快进稳定性；纯音频模式下音量上限锁定为 100%，窗口外移动鼠标不再误触发控制栏。
Playback Controls and Audio Volume: Improved playlist saving on close, update checks, and rapid seeking; caps audio-only volume at 100% and ignores cursor movement outside the player window.

修复 / Bug Fixes
1. 修复杜比视界直通看片暂停后再继续播放报错并掉回普通模式的问题，同时支持休眠唤醒、跨屏及偶发异常后自动恢复。
Fixed Dolby Vision passthrough failing and falling back to standard mode after pausing and resuming, with automatic recovery across sleep, wake, display changes, and occasional decode errors.

2. 修复部分影片内置字幕偶尔同时叠出两行相同文字的问题。
Fixed embedded subtitles occasionally displaying two identical lines at the same time.

3. 修复把 SUP 等非文本字幕直接拖入播放窗口时识别出错的问题。
Fixed detection errors when dropping SUP and other non-text subtitle files into the player window.

4. 修复媒体库窗口模式下顶部电影和剧集切换按钮偏左的问题（Pro）。
Fixed off-center Movies and Series switcher alignment in Media Library windowed mode (Pro).

5. 修复浅色模式下底栏字幕系统和切换直播线路菜单出现白底色块、按钮文字看不清的问题。
Fixed white patches and unreadable button text in the bottom subtitle system and live route switcher menus in Light mode.

6. 修复若干其他细节问题。
Fixed several other minor issues.

系统要求 / Requirements
macOS 14.0 及以上版本，通用二进制（支持 Apple Silicon 与 Intel 芯片）。
macOS 14.0 or later, Universal binary (Apple Silicon and Intel).

安装方式 / Installation
1. 下载 SilkPlayer-2.6.0-universal.dmg 安装镜像。
Download SilkPlayer-2.6.0-universal.dmg.

2. 双击打开后将 SilkPlayer.app 拖入 Applications 文件夹，不要直接在镜像内运行。
Open the disk image and drag SilkPlayer.app into Applications instead of running from the DMG.

3. 首次启动如遇系统安全提示，可在应用程序中按住 Control 键右键打开，或在终端执行 xattr -rd com.apple.quarantine /Applications/SilkPlayer.app。
If macOS Gatekeeper warns on first launch, Control-click SilkPlayer in Applications and choose Open, or run xattr -rd com.apple.quarantine /Applications/SilkPlayer.app.
