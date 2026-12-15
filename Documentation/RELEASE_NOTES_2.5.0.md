# SilkPlayer 2.5.0 更新说明 / Release Notes

## 版本概括 / Overview
SilkPlayer 2.5.0 是面向多元观影场景与国际用户的一次重要更新。本次版本正式推出 Pro 专属网络串流与 IPTV「直播」中心，完成 6 语种全面多语言适配，并对播放界面 HUD、OSD 反馈及多处界面细节进行了细致打磨，带来更连贯、更纯粹的使用体验。

SilkPlayer 2.5.0 is a major release designed for broader viewing scenarios and international users. It introduces Pro-exclusive network streaming and an IPTV Live center, adds full 6-language localization, and refines the playback HUD, OSD feedback, and interface details for a smoother, cleaner viewing experience.

---

## 更新 / What's New
- **Pro 专属网络串流直连 / Pro Network Streaming**：
  - **中文**：新增网络串流入口（`Cmd+U`），支持直接输入常见流媒体链接起播，也可一键保存为自建频道，满足日常直播与在线流播放需求。
  - **English**：Adds a network stream entry (`Cmd+U`) to play common streaming URLs directly and save frequently used links as custom channels.
- **Pro IPTV「直播」中心与订阅管理 / Pro IPTV Live Center & Subscription Management**：
  - **中文**：媒体库新增独立「直播」板块，支持远程订阅链接、本地列表文件（M3U / M3U8 / TXT）与单条频道的导入、刷新与分组管理。提供收藏、最近观看与快捷搜索，支持在紧凑卡片与单行列表视图间切换。注：本应用仅提供播放与管理入口，不预置任何直播源或频道内容，用户自行添加的内容所涉及的版权及法律纠纷均与本应用无关。
  - **English**：Adds a dedicated Live section in the Media Library supporting remote subscription URLs, local playlist files (M3U / M3U8 / TXT), and individual channel import, refresh, and group management, with favorites, recents, quick search, and compact card/list views. Note: SilkPlayer only provides playback and management tools and does not bundle or pre-populate any streams or channels; SilkPlayer assumes no responsibility for any copyright or legal disputes arising from user-added content.
- **多线路聚合与无缝换台体验 / Multi-Source Aggregation & Seamless Channel Switching**：
  - **中文**：自动识别并聚合同名频道的多条线路，记住上次成功起播的偏好线路；遇超时或断流时可自动切换备用线路并给出轻提示。支持台标显示、手动替换与默认字标兜底，并可借助右侧换台抽屉或快捷键快速盲切上一台 / 下一台。
  - **English**：Automatically groups multiple sources under the same channel and remembers the last working stream. Falls back to backup sources automatically with a subtle prompt on timeout or interruption, supports channel logos with custom replacement and fallback badges, and enables fast switching via the right-side drawer or keyboard shortcuts.
- **6 语种全面多语言支持 / Full 6-Language Localization**：
  - **中文**：现已正式支持简体中文、繁体中文、英语、西班牙语、法语及德语。应用内切换语言即可实时生效、无需重启，覆盖顶部菜单栏、播放界面、设置页、快捷键说明、Pro 媒体库、音乐模式及影片资料刮削。
  - **English**：Adds full support for Simplified Chinese, Traditional Chinese, English, Spanish, French, and German. Switching languages inside the app takes effect immediately without restarting across the menu bar, player, settings, shortcut guide, Pro Media Library, Music Mode, and metadata scraping.

---

## 优化 / Improvements
- **播放界面 HUD 交互升级 / Refined Playback HUD**：
  - **中文**：针对直播场景重做底部播控栏，展示实时直播状态、频道名称与当前线路胶囊，点击即可原地切换线路，并保留原有窗口尺寸与画质增强状态。
  - **English**：Redesigns the bottom control bar for live playback with a live indicator, channel title, and inline source switcher pill while preserving window size and picture enhancement settings across switches.
- **OSD 提示更加克制清晰 / Cleaner OSD Feedback**：
  - **中文**：统一优化换台、线路自动切换、重连及日常操作时的屏幕提示样式与停留时长，信息一目了然，尽量减少对观影画面的干扰。
  - **English**：Standardizes on-screen feedback styling and duration for channel switching, automatic failover, reconnection, and everyday actions to stay clear and unobtrusive.
- **多语种排版与界面质感打磨 / Multilingual Layout & Interface Polish**：
  - **中文**：针对德语、法语、西班牙语等长文本语种，全面优化工具栏、弹出面板、播放列表抽屉与媒体库详情页的排版弹性，减少文字截断与拥挤。
  - **English**：Improves layout flexibility across toolbars, popovers, the playlist drawer, and Media Library detail views to avoid truncation and crowding in longer languages such as German, French, and Spanish.
- **影片资料刮削与更新体验 / Metadata Scraping & Update Experience**：
  - **中文**：影片信息与标题标志刮削现可按当前界面语言智能优先匹配；同步加强应用内自动更新下载的安全性检查，提升升级可靠性。
  - **English**：Prioritizes metadata and ClearLogo matching for the selected app language and strengthens integrity verification for in-app update downloads.

---

## 修复 / Bug Fixes
- **稳定性与体验修复 / Stability & Experience Fixes**：
  - **中文**：修复后台窗口点击切至前台时误触发暂停、部分异常音频文件可能导致崩溃等若干已知稳定性与体验问题。
  - **English**：Fixes several stability and usability issues, including accidental pause when clicking an inactive window to focus it and potential crashes when opening malformed audio files.

---

## 系统要求 / Requirements
- **macOS**：macOS 14.0 (Sonoma) 或更高版本 / macOS 14.0 (Sonoma) or later
- **架构 / Architecture**：Universal 通用二进制（支持 Apple Silicon 与 Intel 64 位） / Universal binary (Apple Silicon & Intel 64-bit)

---

## 安装方式 / Installation

### 中文安装说明
1. 下载 `SilkPlayer-2.5.0-universal.dmg` 安装镜像。
2. 双击打开后将 `SilkPlayer.app` 拖入 `Applications` 文件夹，勿直接在镜像内运行。
3. 如首次启动遇到系统安全提示，可在终端执行 `sudo xattr -rd com.apple.quarantine /Applications/SilkPlayer.app`，或在「访达 → 应用程序」按住 `Control` 键右键「打开」。

### English Installation
1. Download `SilkPlayer-2.5.0-universal.dmg`.
2. Open the disk image and drag `SilkPlayer.app` into `Applications`. Do not run directly from the mounted DMG.
3. If macOS Gatekeeper warns on first launch, Control-click `SilkPlayer` in `Applications` and choose "Open", or run `sudo xattr -rd com.apple.quarantine /Applications/SilkPlayer.app`.

### 校验和 / Checksum
- **SHA-256**：`b46f92dcee554c72115b2bdb9e1df407d033ed15e263d41dc4c8858f5f9aef28`
