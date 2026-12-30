# SilkPlayer 核心演进路线图与功能提案 (2.5.0+)

> **历史归档锚点**：1.x 至 2.4.0 全部历史提案（提案 001–049）已完整归档至 [FEATURE_PROPOSALS_ARCHIVE_v1_to_v2.4.md](Documentation/.archive/FEATURE_PROPOSALS_ARCHIVE_v1_to_v2.4.md)。本文档仅保留 `2.5.0-dev` 及后续活跃提案以控制上下文体积。

---

## ~~提案 053: Pro 专属网络串流播放与媒体库「直播 (Live)」IPTV 中心~~ [已在 2.5.0 落地销项]

> 定稿日期：2026-12-05 | 关联模块：`SilkCoreKit/Engine`（`SilkDemuxer.swift`、`SilkPlayerEngine.swift`、`SilkPlayerLayer.swift`）、`SilkCoreKit/Pro`（`SilkProLibraryView.swift`、`SilkMediaLibraryEngine.swift`、`SilkProModels.swift` 及新增 Live 服务与视图）、`SilkPlayer`（`PlayerCore.swift`、`PlayerCommands.swift`、`AppShellView.swift`、`PlayerScrubberView.swift`、`SilkUnifiedDrawerView.swift`、`SilkCoreKitMock.swift`）

### 1. 产品定位、商业化边界与合规红线

1. **商业权益铁律（永久 Pro 专属，绝不下放免费版）**：
   - **免费版（`SilkPlayer`）**：聚焦本地文件高画质硬解播放，**不开任何网络接口，严禁开放网络串流入口、流媒体直连（含 `Cmd+U`）及任何 IPTV 相关功能**；后续新增的网络与流媒体特性同样严格限定于 Pro 体系。
   - **专业版（`SilkPlayer Pro`）**：网络存储（SMB / NFS / WebDAV）、媒体库与**网络串流直连、IPTV「直播 (Live)」中心**统一归属 Pro 专属能力与闭源架构护城河。
   - **闭源边界隔离**：M3U/TXT 解析、SQLite 直播台账、台标缓存、限流探活测速、直播鉴权门控（`SilkProLicenseEngine.shared.isProActive`）及直播媒体库主界面全部收口在闭源 `SilkCoreKit` 内实现；开源壳 `SilkPlayer` 仅保留菜单入口、播控容器桥接与 `SilkCoreKitMock` 桩接口。
2. **法律与平台合规边界**：
   - 应用内、默认数据库、安装包及宣发资产中**零预置任何直播源、示例台表或第三方频道链接**；
   - 播放器仅作为通用媒体工具解析用户显式导入的合法 M3U/M3U8/TXT 源或单条网络串流，直播首页与源管理弹窗均固定展示中立合规声明。

### 2. 现状基准与待补缺口（基于 2026-12-05 代码审计）

1. **已具备基础**：
   - `SilkPlayer_LGPL_Build/build_dual_arch_with_dav1d.sh` 已启用 `--enable-network`、`--enable-protocols`（含 `http`、`https` 走 Apple `SecureTransport`、`hls`、`tls`、`rtmp*`、`rtp/srtp`、`tcp/udp`）及 `hls`/`mpegts`/`rtsp`/`rtp`/`live_flv`/`flv`/`concat` 解复用器（注：因未引入 `libxml2`，`dash_demuxer` 未编入，IPTV 首期以 HLS/TS/FLV/RTSP/RTMP 为主）；
   - `SilkDemuxer.isRemoteOrNetworkPath` 已识别非 `file://` URL 并激活 `SilkPlayerEngine` 远程缓冲策略；`PlayerCore.loadFile(path:)` 已支持 `"://"` 字符串直传。
2. **必须补齐的核心缺口**：
   - **起播探测耗时与点播副作用未旁路**：`SilkDemuxer.open()` 默认 `probesize = 10MB`、`max_analyze_duration = 2.0s`，会导致低码率直播流每次换台慢 3–5 秒；且 `PlayerCore.loadFile()` 默认会触发 `SilkThumbnailEngine` 抽帧、断点进度保存、iCloud 进度推送与格式关联弹窗；
   - **网络建连参数过简与 ATS 核查**：`SilkDemuxer` 当前仅设 `rw_timeout`/`stimeout`/`timeout = 8000000`，缺少 `reconnect`、`reconnect_streamed`、`reconnect_delay_max` 及频道/源级 `user_agent`/`referer`/`headers`；同时 `URLSession` 拉取明文 `http://` 订阅（含局域网 `udpxy`）及台标时需核查 `Info.plist` ATS 放行策略；
   - **直播无时长（`duration <= 0`）逻辑冲突**：`SilkPlayerEngine.startDemuxLoop()` 在 `duration == 0` 断流时会将 `isAudioDone`/`isVideoDone` 立即判为 `true` 并进入 `.ended` 停播；`SilkDemuxer.attemptSilentReconnectUnlocked` 重连后无条件 `seek(to: resumePTS - 0.5)`；`openAsync` 在 `!autoPlay` 时会触发 `showFirstFramePreview()` 并 `seek(to: 0.0)`；`PlayerScrubberView` 将 `0` 渲染为 `00:00` 且未禁用拖拽 `DragGesture`；
   - **壳层入口与零状态耦合**：`PlayerCommands.swift` 缺失「打开网络串流 (`Cmd+U`)」（仅 Pro 激活可用），`AppShellView` / `AppDelegate` / `MediaItem` / `PlaylistManager` 多处强假设 `url.isFileURL`；`SilkProLibraryView` 在 `sources.isEmpty` 时会拦截整页引导添加本地/NAS 目录，`.live` 板块必须独立绕过该拦截。

### 3. 核心功能设计与系统架构

#### 3.1 播放引擎直播加固（`SilkCoreKit/Engine` + `PlayerCore` + `PlayerScrubberView`）
1. **直播态精准判定**：
   - 在 `SilkDemuxer` / `SilkPlayerEngine` 新增 `isLiveStream: Bool` 与 `isSeekable: Bool`，结合 `duration <= 0`、`AVFMT_NOFILE` 及 `pb.pointee.seekable == 0` 综合判定；
   - 向开源壳暴露只读状态 `isLiveStream`，并同步至 `SilkCoreKitMock.swift`。
2. **FFmpeg 直播参数与断流自愈**：
   - 对 `http/https/hls` 等远程流注入 `reconnect=1`、`reconnect_streamed=1`、`reconnect_delay_max=2~5`，支持传入 `userAgent`、`referer`、`customHeaders`（写入 `AVDictionary`）；直播态起播探测将 `probesize` 降为 `1–2MB`、`max_analyze_duration` 降为 `0.6–0.8s`，实现秒级开播与快切；
   - `PlayerCore.loadFile()` 与播放管线检测到 `isLiveStream == true` 时，彻底旁路缩略图引擎抽帧、断点进度保存、iCloud 播放进度同步与默认播放器弹窗；
   - `SilkDemuxer.attemptSilentReconnectUnlocked` 对 `isLiveStream || !isSeekable` **跳过回退 `seek`**，直接清包从新连接边缘续读；
   - `SilkPlayerEngine.startDemuxLoop()` 在 `isLiveStream == true` 时禁止用 `duration == 0` 判完结，断流优先走可控指数退避重连（上限 3 次，失败后抛出明确网络中断提示与「重新连接 / 切换备用线路」操作，不静默退出）；
   - `SilkPlayerEngine.openAsync` 看门狗超时支持直播源放宽至 `12s`，切台时立即触发前路 `cancelOpen()`；`!autoPlay` 跳过首帧预览 `seek(0)`；`requestSeek(to:)` 在 `!isSeekable` 时直接忽略。
3. **直播态 HUD 与原窗口无缝换台（消除黑屏闪烁与串台）**：
   - `PlayerScrubberView` 在 `isLiveStream == true` 时隐藏进度滑块或切换为不可拖拽轨道，右侧显示 `LIVE` 实心圆点与已连续播放时长（或实时码率），彻底禁用 `DragGesture`、键盘 `←/→` 步进、逐帧步进与滚轮快进；
   - **尾帧保活交叉淡入（Zero-Black-Flash）**：切台瞬间保留旧频道最后渲染帧（叠轻度暗化遮罩与居中半透明台标/频道名微加载提示），待新流解码出首帧纹理后再执行 `0.18s` 交叉淡入替换，消除“切台黑屏闪一下”的割裂感；
   - **防连点抢占（120ms Debounce + `cancelOpen()`）**：连续快速切台时对前序未完成的 `SilkDemuxer` 建连立即执行 `cancelOpen()` 并在 `PlayerCore` 维护递增切换代际号（Generation Token），防止旧流异步回调串台出声；
   - **原窗口尺寸与状态保持**：切台不销毁重建 `NSWindow`，完整保留窗口尺寸、全屏状态、画质增强与音频输出路由；
   - **Pro 串流入口 (`Cmd+U`)**：`PlayerCommands.swift` 新增「打开网络串流... (`Cmd+U`)」；未激活 Pro 时弹出 Pro 引导，激活 Pro 后支持输入 `http/https/rtsp/rtmp/udp/rtp` URL（及可选 UA/Referer），放行 `AppShellView` / `MediaItem` / `PlaylistItem` 对远程 URL 的承载。

#### 3.2 多源导入、解析与 SQLite 持久化（`SilkCoreKit/Pro`）
1. **三类导入形态**：
   - **远程 M3U / M3U8 订阅链接**：配置源名称、订阅 URL、刷新策略（手动 / 每次启动静默更新 / 24 小时自动刷新）、可选全局 `User-Agent` 与 `Referer`；
   - **本地列表文件导入**：支持 `.m3u`、`.m3u8`、`.txt`（兼容常见 `分组名称,#genre#` 标题行与 `频道名,URL` 逗号分隔格式）；
   - **单条频道添加**：支持在直播页或 `Cmd+U` 弹窗内将常用单条流保存为自建频道。
2. **强兼容解析器（`SilkLivePlaylistParser`）**：
   - 完整提取 `#EXTINF` 属性：`tvg-id`、`tvg-name`、`tvg-logo`、`group-title`、`catchup`（预留字段），并向下兼容解析 `#EXTVLCOPT:http-user-agent=` 与 `#EXTVLCOPT:http-referrer=` 透传给单条线路；
   - 头部解析 `x-tvg-url` / `url-tvg` 为二期 EPG 预留；
   - **频道清洗、多线路归并与 `3.5s` 自动切源**：去除常见后缀标签（如 `[4K]`、`(1080P)`、`-HD`、全角空格等）提取规范化聚合键 `canonicalKey`，将同名频道的多条流聚合归并为同一频道卡片下的有序线路列表（`线路 1 / 线路 2 / 线路 3`），记忆上次成功线路并优先起播；若 `3.5s` 内握手失败、超时或解码报错，自动静默切换下一条线路并弹出极轻 OSD（如 `线路 1 超时 · 已自动切换至线路 2`），不依赖预先全量测速；
   - **分组规范化**：合并同义分组别名（参考并增强 tvOS 端 `canonicalGroupName` 规则），支持用户手动置顶或隐藏指定分组。
3. **SQLite 持久化表设计（扩展 `SilkMediaLibraryEngine`）**：
   - `live_sources`：源 ID、名称、类型（`remoteM3U` / `localFile` / `manual`）、URL 或书签、默认 UA/Referer、刷新间隔、上次同步时间、`epgUrl`；
   - `live_channels`：频道 ID、所属源 ID、`canonicalKey`、显示名、规范化分组、`tvgId`、`tvgLogoUrl`、本地自定义 `customLogoPath`、收藏标记、隐藏标记、排序权重、最近观看时间；
   - `live_streams`：线路 ID、所属频道 ID、流 URL、线路标签、专用 UA/Referer、最近测速延迟（ms）、探测分辨率（`width x height`）、视频编码、健康状态（`unknown` / `ok` / `timeout` / `failed`）、优先级；
   - `live_fts`：FTS5 虚拟表，支持频道名与拼音首字母毫秒级检索。

#### 3.3 台标三级管理与缓存体系（`SilkLiveLogoCacheService`）
1. **L1 远程台标 + 轻量磁盘 LRU 缓存**：异步下载 `tvg-logo` 图像，按 URL SHA-256 哈希落盘至 `Caches/SilkPlayer/IPTVLogos/`（严格控容量上限 **`20MB`**、30 天 TTL 淘汰），统一降采样至 **`128×128`** 缩略图供列表与抽屉复用；对 404/超时台标 URL 记录 24 小时负缓存，避免列表滚动反复无效请求。
2. **L2 用户手动覆盖**：右键频道提供「自定义本地台标图片」与「重置/隐藏台标」。
3. **L3 统一兜底徽章**：缺失台标或加载失败时，采用当前主题渐变底 + 清晰频道简称字标兜底，确保列表视觉整洁无破图占位。

#### 3.4 选台与播放中轻量交互（`SilkProLiveView` + 复用右侧换台抽屉）
1. **媒体库「直播 (Live)」主界面（独立零状态与工具栏减法）**：
   - 在 `SilkProLibraryView.swift` 的 `SilkLibraryDomain` 枚举新增 `case live`（与 `.video` 影视、`.audio` 音频并列顶部切换胶囊），**并绕过 `sources.isEmpty` 本地/NAS 目录引导拦截**（无订阅时仅展示「粘贴订阅链接」与「导入本地列表」及纯工具合规提示）；
   - 顶部工具栏隐藏无关的「刮削」「批量标签」「SMB 媒体源筛选」，仅保留「源管理」「刷新订阅」「主题」「设置」；复用居中搜索框与拼音首字母索引；
   - 分组导航：`收藏`、`最近观看`、`全部` 及清洗后的各频道分组；
   - 紧凑横向频道卡片（`220–260×64–70pt`，支持切换单行极简列表）：左侧台标（或渐变字标）、中部频道名与微标（`4K` / `多线路`）、右侧悬停收藏星标；右键支持收藏、选线起播、更换台标、隐藏频道。
2. **播放中极简直播 HUD 与零额外浮层换台**：
   - **极简直播态底栏（复用现有底栏）**：隐藏拖拽进度条与总时长，左区展示 `● LIVE + 台标 + 频道名 + 线路胶囊`（点击线路胶囊原地弹小气泡切换 `线路 1/2/3`）；中区保留播控；右区保留画质增强、音轨/字幕、截图、全屏；
   - **复用右侧播放列表抽屉作为「直播换台抽屉」**：`2.5.0` 首发不额外新造底部悬浮横向轨道（Quick Channel Dock），直接复用现有 `P` 键与右侧抽屉拉手展示当前分组频道列表与快搜，点击即换台（零额外悬浮窗冲突与小窗退化包袱；底部横向轨道留作 `2.5.x` 增量可选评估）；
   - **盲切快捷键（避开现有 `[`/`]` 逐帧快捷键）**：直播态复用 **`Cmd + ←` / `Cmd + →`**（原上一集/下一集）及可选 `Shift + ↑` / `Shift + ↓` 盲切上一台/下一台并弹 2 秒极简台标 OSD，`R` 手动重连当前频道（注：`↑`/`↓` 保留音量调节）。

#### 3.5 测速与二期 (`2.5.x`) 增量预留（防止 2.5.0 臃肿）
- **2.5.0 首发不做全量后台测速控制台**：由「`3.5s` 失败自动切源 + 记忆上次成功线路」在起播瞬间无感化解失效线路，避免上千频道全量测速耗时及触发源站 IP 风控封禁；
- **2.5.x 增量预留池**：
  1. **轻量 EPG**：数据结构先保留 `tvgId` 与 `epgUrl`，二期按需仅解析当前/下个节目（24h 内存/磁盘上限）；
  2. **手动单分组检测**：由用户显式触发当前分组探活（4–6 路受控并发 + 短超时 HTTP/FFmpeg 检测 + 一键隐藏失效台）；
  3. **轻量化 iCloud 同步**：复用 `SilkCloudSyncService` 同步订阅源链接与收藏集（仅数 KB），打通多台 Mac 与后续 tvOS 联动；
  4. **Apple TV 风格底部悬浮横向频道轨道**：视 `2.5.0` 右侧抽屉实机手感再决定是否叠加。

### 4. 分阶段推进计划（2.5.0 实施路线图）

1. **阶段 M1 — Pro 门控与播放引擎直播加固**（目标：`SilkCoreKit/Engine` + `SilkPlayer` 播控）
   - 完成 `isLiveStream` / `isSeekable` 判定、直播低阈值探测（`1–2MB / 0.6–0.8s`）、点播副作用旁路（缩略图/断点/iCloud 进度/格式弹窗）、FFmpeg 重连及 UA/Referer 参数注入、断流防误判 `.ended` 修复、`PlayerScrubberView` 直播态改造（`● LIVE` 标 + 禁拖拽）、ATS 明文 HTTP 核查与严格仅限 Pro 的 `Cmd+U` 串流入口（免费版零网络接口）；
   - **阶段验收**：免费版无任何网络接口入口；Pro 版可秒开并稳定播放 HLS / HTTP-FLV / RTSP 直播流 30 分钟不断流闪退，拖拽进度条及方向键不产生错误 Seek。
2. **阶段 M2 — 解析器、SQLite 台账与 `3.5s` 自动切源**（目标：`SilkCoreKit/Pro`）
   - 落地 `SilkLiveModels`、`SilkLivePlaylistParser`（M3U/M3U8/TXT + `#EXTVLCOPT` + 多线路聚合）、`SilkMediaLibraryEngine` 直播 4 表与 FTS5 索引、订阅源增删改查及起播 `3.5s` 失败静默切源 + 上次成功线路记忆；
   - **阶段验收**：通过自动化单测覆盖畸形 M3U/TXT 容错、UA/Referer 提取、同名多线路聚合、数据库读写及多线路故障顺延。
3. **阶段 M3 — 媒体库「直播」页（零状态解耦）与轻量台标缓存**（目标：`SilkProLibraryView` + `SilkProLiveView` + `SilkLiveLogoCacheService`）
   - `SilkLibraryDomain` 扩展 `.live`（独立绕过本地/NAS 零状态拦截），完成工具栏减法、紧凑横向频道卡片（`220–260×64–70pt`）与单行列表切换、分组切换、拼音搜索、`20MB / 128px` 台标缓存与主题渐变字标兜底、多线路选择及源管理弹窗；
   - **阶段验收**：无本地/NAS 目录时亦可独立导入订阅；导入 1000+ 频道列表滚动流畅，台标缓存受控在 `20MB` 内，缺图统一字标兜底。
4. **阶段 M4 — 复用右侧换台抽屉、尾帧防黑屏与防串台保护**（目标：`PlayerHUDView` + `SilkUnifiedDrawerView` + `SilkMetalRenderView`）
   - 落地极简 `● LIVE` 底栏 + 线路原地气泡切换、右侧播放列表抽屉复用为直播换台抽屉、`Cmd+←/→`（及 `Shift+↑/↓`）盲切 OSD、尾帧保活 `0.18s` 交叉淡入 + `120ms` 防连点串台保护；
   - **阶段验收**：连续快速切台 20 次无黑屏闪断、无串台出声、无崩溃或句柄泄漏；小窗自适应不溢出。
5. **阶段 M5 — 开源 Mock 同步、闭源合规审计与真机验收**（目标：全库收口）
   - 同步更新 `SilkCoreKitMock.swift`，执行 `swift build` 与 `swift test`（含 `GITHUB_ACTIONS=true` Mock 路径）全绿验证；
   - 核查所有 Pro 直播代码与资源严格停留在闭源 `SilkCoreKit`，无任何预置测试源与合规风险后合并构建 `SilkCoreKit.xcframework`；
   - **阶段验收**：`SilkCoreKitMock.swift` 桩接口同步完成，`GITHUB_ACTIONS=true` CI Mock 与本地二进制双轨测试 22/22 全绿；全库零预置直播源与商业授权隔离合规审计通过，`SilkCoreKit.xcframework` 双架构动态库完成重编与部署。

---

## ~~提案 054: `libass` 特效字幕引擎集成与系统字体栈构建~~ [已在 2.4.0 落地销项]

- **背景与排期变更（2026-12-07）**：自 `2.3.0` 遗留技术债池拆出单列。当前原生 Swift 字幕解析器已覆盖 SRT / VTT / ASS（含 `\an1`–`\an9` 与 `\pos` 定位）/ MOV_TEXT / PGS 及缺字系统回退链；完整引入 `libass` 需在 `SilkPlayer_LGPL_Build` 交叉编译 `libass` + `freetype` + `harfbuzz` + `fribidi` 全套双架构依赖并重做字幕渲染层与许可证披露。经 2026-12-07 确认，已将本提案从 `2.5.0+` 提升至 `2.4.0` 执行队列，已完成全量代码落地与自动化验证：
  - **依赖栈与协议隔离**：在 [build_libass_dual_arch.sh](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer_LGPL_Build/build_libass_dual_arch.sh) 完成 `arm64 + x86_64` 交叉编译并封装为动态 `Libfribidi.xcframework`（`1.0.18` LGPL-2.1+，`@rpath` 隔离）与 `Libass.xcframework`（`0.17.5` ISC + CoreText 字体后端，静态链接 `freetype 2.15.0` FTL 与 `harfbuzz 15.2.0` MIT），已同步更新 [THIRD_PARTY.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/THIRD_PARTY.md) 与 [THIRD_PARTY_LICENSES.txt](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Resources/THIRD_PARTY_LICENSES.txt)。
  - **引擎与渲染接入**：[SilkLibassEngine.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkLibassEngine.swift) 通过 `internal import Libass` 提供线程安全 `SilkLibassSession`；[SilkDemuxer.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkDemuxer.swift) 提取 `AVMEDIA_TYPE_ATTACHMENT` 内嵌字体与 ASS 流私有头/数据包；[SilkSubtitleModel.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkSubtitleModel.swift)、[PlayerCore.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerCore.swift) 与 [SubtitleOverlayView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/SubtitleOverlayView.swift) 完成外挂 `.ass`/`.ssa` 及内嵌流渲染、时间轴延迟与字号缩放联动；`Scripts/run_tests.sh`（含 `LibassSubtitleTests`）双轨全绿，已签名部署至 `/Applications/SilkPlayer.app`（待实机特效字幕播放复验）。

---

## ~~提案 055: 6 语种 LTR 全面国际化与排版抗膨胀架构方案~~ [已在 2.5.0 落地销项]

> 定稿日期：2026-12-07 | 适用范围：仅 macOS 端（`tvOS` 与 `xcframeworks_tvos` 保持只读不动）| 关联模块：`SilkPlayer`（[Package.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Package.swift)、[Info.plist](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Resources/Info.plist)、[package_app.sh](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/scripts/package_app.sh)、[L10n.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Shared/L10n.swift)、[AppSettings.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Settings/AppSettings.swift)、[SilkMainMenuLocalizer.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/SilkMainMenuLocalizer.swift)、[SilkSettingsView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Settings/SilkSettingsView.swift)、[SilkUnifiedDrawerView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/SilkUnifiedDrawerView.swift)、[PlayerHUDView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerHUDView.swift)、[ShortcutsCheatsheetView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/ShortcutsCheatsheetView.swift) 等）与 `SilkCoreKit`（[Package.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Package.swift)、[build_framework.sh](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/build_framework.sh)、[SilkCoreUIShared.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Shared/SilkCoreUIShared.swift)、[SilkProLibraryView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkProLibraryView.swift)、[SilkMediaDetailView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift)、[SilkMusicModeView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/MusicMode/SilkMusicModeView.swift)、[SilkMetadataScraperService.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMetadataScraperService.swift) 等）

### 1. 目标语种范围与产品边界

1. **6 门核心 LTR 语种（2.5.0 定稿收紧）**：
   - `en`（英语，基准源语言）、`zh-Hans`（简体中文）、`zh-Hant`（繁体中文）、`es`（西班牙语）、`fr`（法语）、`de`（德语）。
   - **明确排除项**：2.5.0 跳过 `ja`（日语）、`ko`（韩语）、`pt-BR`（巴西葡萄牙语）、`it`（意大利语），以及俄语（规避西里尔字母排版与斯拉夫三态复数复杂度）和阿拉伯语/希伯来语等 RTL 语言（避免详情页/进度条/渐变遮罩整套水平镜像改造成本）。
2. **合规与隔离边界**：
   - 闭源内核 `SilkCoreKit` 的翻译词表（`.xcstrings`）与资源 Bundle 仅随二进制 `.xcframework` 及 `.app` 分发，严禁泄露至公开 `SilkPlayer` 仓库；
   - 严禁触碰 `kernel.metal` 着色器参数及 5 分钟试看核心逻辑。

### 2. 源码审计现状与核心缺口（基于 2026-12-07 双仓全量排查）

1. **基础设施停留在中/英二元判断**：
   - **前端 `SilkPlayer`**：[L10n.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Shared/L10n.swift) 定义 104 个属性/方法，全仓 25 个文件内存在 **402 处** `L10n.tr(en, zh)` 调用；`Resources/*.lproj` 仅有 30 个键且从未被代码读取；[AppSettings.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Settings/AppSettings.swift) 中 `hasPrefix("zh")` 会将繁体中文吞并进 `zh-Hans`，其余语种在 [SilkMainMenuLocalizer.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/SilkMainMenuLocalizer.swift) 中全部落回英文；[Info.plist](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Resources/Info.plist) 的 `CFBundleLocalizations` 仅含 `zh-Hans` 与 `en`，且 6 项权限描述为硬编码双语字符串。
   - **内核 `SilkCoreKit`**：存在 **5 套重复**的 `appLanguage == "zh-Hans"` 检查，包括 [SilkCoreUIShared.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Shared/SilkCoreUIShared.swift) 的 `SilkCoreL10n.tr`（共 **355 处**调用：`SilkProLibraryView` 271、`SilkMusicModeView` 51、`SilkMediaDetailView` 25、`SilkLibraryTheme` 4、`SilkMetadataScraperService` 2、`SilkMusicModeHost` 2）以及 `SilkLanguageHelper`、`SilkProLicenseEngine`、`SilkSMBMountService`、`SilkMediaLibraryEngine` 中的内联实现。
   - **静态框架资源打包缺口**：`SilkCoreKit` 通过 [build_framework.sh](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/build_framework.sh) 打包为静态库封装的 `.xcframework`（`Resources/` 目录仅含 `Info.plist`），且两端 `Package.swift` 均未配置 `defaultLocalization` 与 `resources`。运行期静态链接环境下 `Bundle(for:)` 会指向 `Bundle.main`，必须建立独立的 `.bundle` 嵌入与回退查找机制。
2. **硬编码文案、拼接、复数与刮削缺口**：
   - **硬编码绕过**：`PlayerCore.swift`（OSD 状态与提示）、`PlayerOSDView.swift`（`"✓ 截图已保存"`）、`MediaFilenameSanitizer.swift`（`"第%02d集"`）、`UpdateService.swift`（按 `"Settings"`/`"偏好设置"` 匹配窗口标题、仅支持 `notes_zh`/`notes_en`）、`SilkMediaFormatHelper.swift`（管线说明及 `【】` 括号）、`SilkUnifiedDrawerView.swift`（`"LIVE"`/`"PAUSED"`/`"pkts"`）、`SilkPlayerEngine.swift`（中文超时错误）、`SilkProLibraryView.swift`（中文预设分类标签芯片、`items` 硬编码）、`SilkMediaDetailView.swift`（`formattedDuration` 写死 `"%d 小时 %d 分钟"`）、`SilkCoreKitMock.swift`（`SilkLibraryTheme.displayName` 写死中文）。
   - **拼接与复数**：前后端存在大量 `"＋ " + ...`、`"... "`、`"5 " + ...` 拼接及 **20+ 处**计数插值（如 `(s)` 后缀），需全面改为语序参数模板与 `.xcstrings` 复数规则（涵盖法语 `0` 归单数与东亚无复数差异）。
   - **刮削与海报字体**：[SilkMetadataScraperService.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMetadataScraperService.swift) 请求 TMDB 写死 `lang=zh-CN`，且 `localizedSilkGenreTitle` 仅含 22 个中文类型名转英文表；[SilkPosterScreenshotBuilder.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Shared/SilkPosterScreenshotBuilder.swift) 的 `hasCJK` 未包含日文假名（`3040–30FF`）与韩文谚文（`AC00–D7AF`），会导致日韩文本落入 `Georgia-Bold` 退化字体。

### 3. 分阶段实施架构方案

#### 阶段 P1：命令行 `.xcstrings` 编译 PoC 与双仓基础设施改造
1. **最小可行性 PoC（动工迁移前必跑）**：
   - 先使用 2 个测试键在 [SilkCoreKit/Package.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Package.swift) 与 [SilkPlayer/Package.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Package.swift) 配置 `defaultLocalization: "en"` 与 `resources: [.process("Resources")]`，实际验证命令行 `swift build -c release`、`build_framework.sh`（`lipo` 合并）、`package_app.sh` 与 `Scripts/run_tests.sh`（含 `GITHUB_ACTIONS=true` Mock 轨）能否正确产出并读取多语言 `.bundle` 资源，确认无误后再批量迁移 750+ 条文案。
2. **String Catalog（`.xcstrings`）与实时切语内核**：
   - 前端迁移至 `Localizable.xcstrings` + `InfoPlist.xcstrings`（接管 6 项权限描述并在 `Info.plist` 注册全套 6 个 `CFBundleLocalizations`：`en`/`zh-Hans`/`zh-Hant`/`es`/`fr`/`de`）；内核迁移至独立的 `Localizable.xcstrings`。
   - [build_framework.sh](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/build_framework.sh) 将编译产物中的 `SilkCoreKit_SilkCoreKit.bundle` 拷入 `SilkCoreKit.framework/Versions/A/Resources/`；[package_app.sh](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/scripts/package_app.sh) 在打包 `.app` 时同步将内核资源 Bundle 拷入 `SilkPlayer.app/Contents/Resources/`；`SilkCoreKit` 查表依次探测 `Bundle.main.url(forResource:withExtension:)` 与 `Bundle.module`。
   - 保留“应用内切换语言即时生效、无需重启”机制：`L10n` 与 `SilkCoreL10n` 保留静态访问壳层，底层根据当前选定 `AppLanguage` 定位对应 `.lproj` 子 `Bundle` 并通过 `NSLocalizedString(..., bundle: activeBundle, ...)` 取值；同步合并消除内核其余 4 处重复本地化函数及修复 `SilkLanguageHelper` 的 `Locale` 回退。
3. **语种模型与窗口刷新补齐**：
   - [AppSettings.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Settings/AppSettings.swift) 扩展 `AppLanguage` 枚举至上述 6 语种（`en`/`zh-Hans`/`zh-Hant`/`es`/`fr`/`de`），精准区分 `zh-Hans` 与 `zh-Hant`，并对齐 `AppleLanguages`；
   - [UpdateService.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Shared/UpdateService.swift) 改用窗口标识符而非窗口标题查找设置页；[ShortcutsCheatsheetView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/ShortcutsCheatsheetView.swift) 的 `ShortcutsCheatsheetManager.show()` 在窗口复用时强制刷新 `window.title` 并对内容视图挂载 `.id(settings.appLanguage)`。

#### 阶段 P2：文案外置、复数化、格式化与媒体库数据边界
1. **外置全部硬编码字符串与拼接模板**：迁移前端 402 处与内核 355 处调用，及 `PlayerCore`、`PlayerOSDView`、`ShortcutsCheatsheetView`（含 `"␣ Space"`）、右键菜单、`NSOpenPanel`/`NSSavePanel`、`NSAlert` 提示文案；消除所有前后缀字符串拼接，统一改为 `%@` / `%lld` 参数化格式串；内核底层错误（如 `SilkPlayerEngine` 超时）改抛结构化错误类型，由前端或统一错误映射层翻译。
2. **复数规则与 Locale 格式化**：全部 20+ 处计数词接入 `.xcstrings` Plural Variations；时长（`formattedDuration`）、文件体积（`formatBytes`）与评分（`"%.1f"`）统一改为遵循当前选定 `Locale` 的 `DateComponentsFormatter`、`ByteCountFormatter` 与 `NumberFormatter`。
3. **TMDB 刮削与存量数据边界**：
   - [SilkMetadataScraperService.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMetadataScraperService.swift) 请求参数 `lang` 随当前语言映射（无对应译文时回退 `en`）；影片类型胶囊与快捷筛选标签改由规范化 Genre ID / Key 映射到当前界面语言；
   - **存量数据库处理策略**：已落盘于 `ProLibrary.sqlite` 的既有影视标题与剧情简介默认保持原刮削语言（避免切语引发后台全量重刮风暴），同时在设置页或片源菜单提供显式的「按当前语言重新刮削元数据」可选操作。
   - **更新日志与海报字体**：`UpdateService.selectLocalizedNotes` 优先匹配 `notes_<lang>` 并回退 `notes_en`/`notes_zh`；`SilkPosterScreenshotBuilder` 外置 `"CINEMA STILL"` 并补齐 `hasCJK` 对日文假名与韩文谚文码段的识别；同步更新 `SilkCoreKitMock.swift`（如 `SilkLibraryTheme.displayName`）。

#### 阶段 P3：AppKit 系统菜单栏多语化重构
- 改造 [SilkMainMenuLocalizer.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/SilkMainMenuLocalizer.swift) 与 [PlayerCommands.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerCommands.swift)：
  - 废除基于中/英文文本的 `classifyTopLevelMenu`、`contains("Exit") || contains("退出")` 及 `" ✓"` 拼接识别；
  - 顶层宿主菜单与状态切换项（全屏/工具栏/侧边栏/标签栏）全面改为基于 **`NSMenuItem.action` Selector + `state` / `identifier`** 匹配；AppKit 标准菜单映射由双语对 `BilingualPair` 迁移至 `.xcstrings` 6 语种词表。

#### 阶段 P4：长语种（德/法/西）排版抗膨胀定点整改
1. **P0（功能性遮挡、碰撞与溢出，必改）**：
   - [SilkProLibraryView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkProLibraryView.swift)：重构顶部 `Videos/Audio` 居中胶囊的 `width: 200` 拖拽留白与窄断点（防止与右侧工具条碰撞）；`videoBatchFloatingBar` 改为横向自适应滚动或紧凑折叠形态，消除单行 8 按钮越界；放宽或弹性化列表观影状态列（原 `width: 96`）与源菜单标签（原 `maxWidth: 105`）。
   - [SilkUnifiedDrawerView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/SilkUnifiedDrawerView.swift)：`SilkPlaylistDrawerView`（`240 pt`）底部操作按钮取消强硬 `.fixedSize()`，改为允许紧凑缩排或图标/文字分层，防止溢出。
   - [SilkVerticalVolumeBarView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/SilkVerticalVolumeBarView.swift)：解除 `38 pt` 外容器内对文本标签的 `.fixedSize()` 越界渲染（改用悬停 Tooltip 或扩宽容器）。
   - [SilkMediaDetailView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift)：剧集季数筛选栏接入 `ScrollView(.horizontal)`；顶栏返回按钮拖拽避让间隙（原固定 `160 pt`）改用动态按钮宽度测量。
2. **P1（截断与紧凑边界优化）**：
   - [SilkSettingsView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Settings/SilkSettingsView.swift)：适度拓宽主窗（如 `520 pt` -> `560–580 pt`），放宽 `topTabBar`（`352 pt`）、`uniformPickerWidth`（`156 pt`）、分段控制器（`210`/`196`/`156`/`124 pt`）与关于页左列（`148 pt`），移除单行固定 `height: 28` 限制并放开副标题行数。
   - [SilkProLibraryView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkProLibraryView.swift) 弹窗与卡片：`batchTagSheetView`（`380 pt`）预设标签改流式换行；`SilkSMBMountSheet` 标签列（`118 pt`）自适应放宽；`SilkContinueWatchingCard` 与海报卡左上角类型胶囊补齐截断保护。
   - [SilkMusicModeView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/MusicMode/SilkMusicModeView.swift)：核查 `614×224` 紧凑模式下 `Add` 按钮（L748 `.fixedSize`）、`Up Next` 胶囊（L1310 `.fixedSize`）、艺术家列宽（L1813）与顶栏 `58 pt` 占位余量，避免长译文挤压歌名或检索框。
   - [PlayerHUDView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerHUDView.swift)、[HUDControlButtons.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/HUD/HUDControlButtons.swift) 与 [EmptyPlaybackView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/EmptyPlaybackView.swift)：约束右下角解锁 Pro 胶囊、`.hudTooltip`、`HUDSubtitlePopoverContent` 顶栏与拖放引导浮层的 `maxWidth` 及居中折行。

#### 阶段 P5：翻译 QA 门禁与实机验收
1. **自动化翻译校验脚本与单测**：构建前执行 `.xcstrings` 校验（核对 `%@`/`%lld` 占位符数量与顺序一致、拦截空译文、告警超出英文基准 2.2 倍以上的异常长文本）；补充单元测试覆盖 6 语种切换不回退、`AppleLanguages` 同步、复数规则及 `SilkMainMenuLocalizer` Selector 匹配。
2. **伪本地化与实机扫屏**：翻译前先开启 Xcode **Double-Length Pseudolanguage** 过一遍所有界面与窗口档位；灌入 6 语种后重点使用 **德语（长词极限）+ 法语/西班牙语（单复数与重音符）+ 繁中（简繁区分）** 完成实机全链路截图核验。

---

### 4. 分阶段交付节奏建议
- **Milestone 1**：完成阶段 P1（PoC 验证 + 双仓 `.xcstrings` 与静态库 Bundle 基建）。
- **Milestone 2**：完成阶段 P2–P3（750+ 文案外置、复数与格式化、菜单栏 Selector 重构及 QA 门禁脚本）。
- **Milestone 3**：完成阶段 P4–P5（P0/P1 布局抗膨胀整改、伪本地化扫雷、6 语种翻译合入及双轨单测/实机验收）。

---

## 提案 056: 蓝光原盘（BDMV 目录与 ISO 镜像）原生播放与媒体库聚合支持 [2.7.0 规划]

> 建档日期：2026-12-07 | 适用范围：仅 macOS 端（`tvOS` 与 `xcframeworks_tvos` 保持只读不动）| 关联模块：`SilkPlayer_LGPL_Build`、`SilkCoreKit/Engine`（`SilkDemuxer.swift`、`SilkPlayerEngine.swift`）、`SilkCoreKit/Pro`（`SilkMediaLibraryEngine.swift`、`SilkProLibraryView.swift`）、`SilkPlayer`（[PlayerModels.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerModels.swift)、[Info.plist](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Resources/Info.plist)、[THIRD_PARTY.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/THIRD_PARTY.md)）

### 1. 现状缺口与建档背景
- 此前项目文档仅在 `提案 002` 提及蓝光镜像文件关联及 `AUDIO_VIDEO_ROADMAP.md` 候选 5 提及杜比视界 P7 原盘回退边界，未独立建档成案；
- 源码现状核查：目前仅在 [PlayerModels.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerModels.swift#L22-L23) 扩展名白名单列出 `"iso"` 与 `"m2ts"`，[SilkMediaLibraryEngine.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaLibraryEngine.swift#L16) 仅列出 `"m2ts"`，前后端与依赖构建库均未集成 `libbluray` / `libudfread`、`.mpls` 播放列表解析或 `BDMV` 目录聚合逻辑（直接扫盘会将 `BDMV/STREAM/*.m2ts` 误识别为几十条碎片视频，直接打开 `.iso` 也无法解复用）。
- **排期状态**：2026-12-07 确定排入 **2.7.0** 实施（可先期完成详细技术设计）。

### 2. 依赖选型与版权/协议合规边界（2026-12-07 核实）
1. **第三方开源依赖栈**：
   - **`libbluray`（上游 `1.5.1`，`LGPL-2.1+`）**：负责解析 `index.bdmv`、`MOVIEOBJECT.BDM`、`.mpls` 播放列表、章节与音轨/字幕语言索引，并串联无缝分支（Seamless Branching）的连续 `m2ts` 片段流；
   - **`libudfread`（上游 `1.2.0`，`LGPL-2.1+`）**：负责直接读取光学镜像 `.iso` 中的 UDF 文件系统（本地或挂载卷），免去系统手动挂载 `.iso`。
2. **商业闭源与反规避合规红线**：
   - **动态链接隔离**：必须在 `SilkPlayer_LGPL_Build` 为 `arm64 + x86_64` 交叉编译，并封装为动态链接 `@rpath` `.xcframework`（与 `Libfribidi.xcframework` / `FFmpeg` LGPL 隔离架构一致）；引入时同步更新 [THIRD_PARTY.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/THIRD_PARTY.md) 与 `THIRD_PARTY_LICENSES.txt`；
   - **严格排除 DRM 解密组件**：严禁捆绑 `libaacs`、`libbdplus` 或任何解密密钥数据库，仅支持未加密 `BDMV` 目录与 `.iso` 镜像播放；
   - **Dolby Vision P7 合规边界**：延续 `AUDIO_VIDEO_ROADMAP.md` 候选 5 边界，遇到原盘 P7 双层流继续安全回退至 HDR10 基础层播放。

### 3. 核心架构与功能范围
1. **播控与解复用层（Title / Playlist 原生直播模式，一期不上 BD-J）**：
   - **入口识别**：支持双击、拖入、`Cmd+O` 或媒体库点击打开包含 `BDMV/index.bdmv` 的目录及 `.iso` 文件；
   - **无 JVM 轻量解析**：一期通过 `libbluray` 原生标题模式自动识别主片（Main Movie，按有效时长与去重策略优选核心 `.mpls`，规避花絮与重复多角度列表），在播放列表/HUD 中支持切换片内不同 Title（正片/加长版/花絮）与原盘章节跳转、完整透传 PGS 字幕与音轨语种标签，不依赖体积庞大且受沙盒/公证限制的 JVM（BD-J 菜单）；
   - **自定义 AVIO 桥接**：在 `SilkDemuxer` 内通过 `libbluray` 读包回调封装 `AVIOContext` 对接 `mpegts` 解复用器，确保 Seek、多 `.m2ts` 无缝分支跳转、HDR10/音频透传及弱网挂载（SMB）连续读取顺滑无顿挫。
2. **媒体库 `BDMV` 聚合与防碎片入库（`SilkCoreKit/Pro`）**：
   - [SilkMediaLibraryEngine.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaLibraryEngine.swift) 扫盘遇 `BDMV` 目录时，将该目录（以其父电影文件夹名作为刮削片名）注册为**单一影视条目**，跳过内部 `STREAM/*.m2ts`、`BACKUP`、`CLIPINF` 等子文件，避免碎片污染媒体库；
   - 同步将 `.iso` 纳入媒体库扫描扩展名与 [Info.plist](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Resources/Info.plist) 文档关联。

---

## 提案 057: 未完成下载媒体文件（边下边播临时文件）容错播放与缓冲区间显示 [待定 / 未排期]

> 建档日期：2026-12-12 | 排期状态：用户确认有意向推进，暂不设时间表（待定，不阻塞 2.5.0 发版与既定路线图）| 关联模块：`SilkCoreKit/Engine`（`SilkDemuxer.swift`、`SilkPlayerEngine.swift`、`SilkThumbnailEngine.swift`）、`SilkPlayer`（`PlayerModels.swift`、`PlayerCore.swift`、`PlayerScrubberView.swift`、`AppShellView.swift`）

### 1. 需求背景与预期体验
- 参考 IINA（mpv）等播放器处理迅雷或 BT 尚未下载完毕的影片文件时的体验：
  1. 允许直接拖入或打开未完成下载的常见临时媒体文件（例如 `.xltd`、`.bt.td`、`.part` 等）；
  2. 播放至尚未下载完成的字节区域时保持当前会话存活（定格/等待而非直接报错退出或结束），当用户将进度条拖回已下载有效区段时可立即重新定位并续播；
  3. 进度条提供已缓存/已探测可读区间的视觉底轨提示，辅助用户直观判断可播放区间。

### 2. 技术可行性与架构边界
1. **入口放行与容器前提**：
   - 在打开/拖放过滤层放行常见下载临时扩展名（或基于文件头探测），但仍受容器物理结构制约（例如索引原子 `moov` 位于尾部且尚未下载的 MP4 无法直接解封装）。
2. **解封装与解码保活（核心改造）**：
   - **提前 EOF 保活**：在 `SilkDemuxer` / `SilkPlayerEngine` 中区分「正常播完」与「读取偏移远小于容器总时长且提前遇到 EOF」，保持播放器处于等待态而不销毁上下文，确保向回 `seek` 后通过 `avformat_flush` 与解码器复位恢复播放；
   - **预分配全 0 空洞熔断**：针对下载器预先占位写 0 的稀疏/预分配文件，在连续读包无效或解码连续失败达到阈值时停止空转并保持尾帧等待，同时处理文件尺寸动态增长后的 `avio_size` / 上下文重定位；
   - **悬停缩略图联动**：确保 `SilkThumbnailEngine` 鼠标悬停命中空洞或提前 EOF 时快速静默返回，不阻塞常规缩略图预算。
3. **进度条可播区间渲染边界**：
   - **推荐一期方案**：在 `PlayerScrubberView` 增加类似流媒体的缓冲/可读区间浅色底轨，展示播放内核当前已预读缓存或顺序已到达的有效时间范围；
   - **非目标项**：不逆向解析迅雷等第三方客户端私有任务元数据（如 `.xltd.cfg`），也不执行全文件扫描探测离散分片（避免产生高磁盘 I/O 干扰正常播放与下载）。

---

## 提案 058: 画质增强 Pro 二期升级与截图所见即所得改造 [2.7.0 延后规划]

> 原设计文档：`SilkPlayer_2.5.0_画质增强Pro二期升级与截图所见即所得改造方案.md`（2026-12-11）| 排期调整：2026-12-13 经定稿确认，从 `2.5.0` 延后至 **`2.7.0`** 规划实施，不阻塞 `2.5.0` 国际版交付。

- **核心方向**：场景感知全动态范围光影重塑（CPU 三指标采样 `apl` / `shadowRatio` / `highlightRatio` + 暗部双边降噪去色带、防背光高光过冲、肤色/硬字幕保护）及内置截图接入 Metal 画质增强输出管线（与 `提案 056` 同属 `2.7.0` 队列）。

---

## ~~提案 059: 媒体库影片与剧集「地区」单标签下拉筛选~~ [已在 2.6.0 落地销项]

> 建档日期：2026-12-13 | 排期状态：小功能优化，已定稿交互与归类方案，顺延至 `2.6.0` 实施（`2.5.0` 已本地定稿） | 关联模块：`SilkCoreKit/Pro`（`SilkProModels.swift`、`SilkMediaLibraryEngine.swift`、`SilkMetadataScraperService.swift`、`SilkProLibraryView.swift`）

### 1. 筛选交互与归类标准
- **交互形式**：在现有媒体库筛选栏增加单个紧凑的「全部地区 ▾」下拉菜单，不新增整行标签，不挤占现有类型胶囊空间；支持与类型、`4K HDR`、搜索框及排序逻辑叠加筛选。
- **固定选项（7 项）**：
  - `全部地区`（默认）
  - `中国大陆`（`CN`）
  - `中国香港`（`HK`）
  - `中国台湾`（`TW`）
  - `日韩`（`JP`、`KR`）
  - `欧美`（`US`、`CA`、`GB`、`FR`、`DE`、`IT`、`ES`、`AU`、`NZ` 及欧洲主要国家代码）
  - `其他`（其余地区代码及暂未刮削出地区的条目）

### 2. 数据与匹配规则
- **数据来源**：零额外请求，直接复用现有刮削元数据中的国家/地区字段（电影 `production_countries`、剧集 `origin_country`）以及本地 `.nfo` 的 `<country>` 标签。
- **持久化策略**：数据库新增可空字段保存原始国家/地区代码，兼容存量片库；旧条目在「刷新/重新刮削」时自动补齐；归类映射放在界面层，后续调整分组无需改库。
- **合拍片匹配**：多地区条目命中任一所选分类即展示。

---

## ~~提案 060: 详情页与海报卡片支持「更换海报」~~ [已并入提案 069 销项]

> 建档日期：2026-12-13 | 销项日期：2026-12-27 | 结论：已由提案 069「识别 / 重新匹配」（含 TMDB 候选匹配与本地图片覆盖）覆盖，无需单独保留独立入口。 | 关联模块：`SilkCoreKit/Pro`（`SilkMetadataScraperService.swift`、`SilkMediaLibraryEngine.swift`、`SilkMediaDetailView.swift`、`SilkProLibraryView.swift`）

### 1. 需求背景
- TMDB 默认返回的 `poster_path` 受社区投票与语言优先级影响，部分影片/剧集（尤其是新片与多地区发行片）抓取到的主海报可能与用户偏好的官方主视觉不一致。

### 2. 预期功能范围
- **入口**：详情页及海报卡片右键菜单提供「更换海报...」操作。
- **候选来源**：
  1. 按当前条目 `tmdbId` 拉取候选海报列表（支持中文 / 英文 / 无字版），网格预览并点击即选；
  2. 支持从本地选择自定义图片文件作为海报覆盖。
- **持久化与刷新保护**：用户手动选定的海报标记为自定义锁定状态，后续常规刷新/重新刮削默认不覆盖，仅在用户点击「恢复默认海报」或再次手动更换时更新。

---

## ~~提案 061: 点击关闭按钮留存 Dock 与分层缓存快速唤醒开关~~ [已在 2.6.0 落地销项]

> 建档日期：2026-12-14 | 排期状态：方案已拟定，待后续版本执行修改（不阻塞 `2.5.0` 发版）| 关联模块：`SilkPlayer`（`AppDelegate.swift`、`PlayerWindowManager.swift`、`AppShellView.swift`、`AppSettings.swift`、`SilkSettingsView.swift`、`PlayerCore.swift`、`PlaylistManager.swift`、`L10n.swift`）、`SilkCoreKit`（播放内核释放与媒体库/封面缓存上限管理）

### 1. 需求背景与产品决策边界
- **解决痛点**：当前点击主窗口红绿灯关闭按钮（`×`）或 `⌘W` 后即销毁资源并退出应用，虽满足“轻量即时退出”定位，但对高频往返媒体库或间歇观影用户不够顺手；在现有冷启动已足够快的前提下，本特性重点提供**保留媒体库上下文的秒级切回**。
- **不强制占用 Dock 槽位（2026-12-14 决策记录）**：不在 `.dmg` 安装或首次启动时修改 `com.apple.dock.plist` 强制固定应用图标到 Dock（规避重载 Dock 闪烁打断用户、沙盒/系统审计兼容性及社区负面观感）；长期常驻需求由用户按需自行在 Dock 右键「在程序坞中保留」即可。

### 2. 核心设计方案（「热壳冷核」分层控制）
1. **设置项与默认策略**：
   - 在通用设置新增开关：**「关闭窗口时保留在程序坞（Dock）」**，**默认关闭**（保持当前版本默认“关窗即释放退出”的轻量定位，不与现有官网承诺冲突）；
   - 副说明明确提示：开启后点击关闭按钮仅收起窗口并释放播放内核，保留界面与列表缓存以便快速唤醒；`⌘Q` 仍执行彻底退出。
2. **生命周期拦截与分层释放**：
   - `AppDelegate` 的 `applicationShouldTerminateAfterLastWindowClosed(_:)` 依据该设置动态返回布尔值（关闭时返回 `true`，开启时返回 `false`）。
   - 开启状态下关闭最后一个主窗口时执行分层回收：
     - **必须立即销毁**：停止当前播放、断开直播/网络流、释放播放器内核（音视频解码器、GPU/Metal 渲染缓冲、音频输出设备占用），确保关窗后 CPU 接近 0%、无后台出声、不阻止系统休眠；
     - **有条件保留的轻量热缓存**：保留应用进程与已加载的媒体库索引、播放列表状态及最近播放位置等纯内存元数据；封面/缩略图缓存限制在固定 LRU 上限内（如 50–100 MB），并在收到系统内存压力警告时主动清理。
3. **Dock 点击唤醒与彻底退出边界**：
   - 实现 `applicationShouldHandleReopen(_:hasVisibleWindows:)`，当 `hasVisibleWindows == false` 且用户点击 Dock 图标时，立即重建并前置主窗口；
   - 拉起后恢复至媒体库/列表界面或就绪暂停态，禁止拉起窗口后自动恢复播放出声；
   - `⌘Q`、菜单栏退出及 Dock 右键「退出」始终直接执行彻底退出与全量资源销毁，不受该开关影响。

### 3. 验收标准
- 开关关闭时：点击红绿灯 `×` 与 `⌘W` 仍维持原彻底退出行为；
- 开关开启时：播放本地 4K 或网络流过程中点击 `×`，确认应用图标留驻 Dock 且活动监视器 CPU 占用回落至接近 0%、音频停止、显存与解码器释放；点击 Dock 图标可快速拉起窗口并保留列表状态且不自动出声；按 `⌘Q` 确认进程完全退出。

---

## ~~提案 062: 左侧媒体源边栏统一多协议扩展与播放窗口净化~~ [已在 2.6.0 落地销项]

> 建档日期：2026-12-14 | 定稿日期：2026-12-20 | 排期状态：`2.5.0` 完成播放窗口净化与左侧边栏底座重构；`2.6.0` 已落地 `WebDAV` 与 `Jellyfin / Emby` 媒体服务器多协议接入 | 关联模块：`SilkPlayer`（`EmptyPlaybackView.swift`、`AppShellView.swift`、`SilkCoreKitMock.swift`）、`SilkCoreKit`（`SilkProLibraryView.swift`、`SilkProLiveView.swift`、`SilkSMBMountService.swift`、`SilkWebDAVClient.swift`、`SilkMediaServerClient.swift`、`SilkMediaLibraryEngine.swift`）

### 1. 架构原则与界面分工
1. **播放窗口极简边界**：
   - `EmptyPlaybackView`（Pro 态）彻底移除底部 IPTV 诱导胶囊，保持居中 Logo + Pro 徽章的纯洁空画布；
   - `AppShellView` 仅以“实际已配置源数量非空”（`!sources.isEmpty || !liveSources.isEmpty`）进入媒体库，空源时稳定停留于播放窗口。
2. **左侧边栏统一收口所有数据源（`SilkLANSourceDrawerView`）**：
   - 取消跳转按钮，直接在左侧抽屉顶部分为「媒体源（SMB 2/3 / NFS、本地目录）」与「直播（订阅链接、本地 M3U/TXT、单条频道）」两个原生下拉菜单，并在列表区按分区展示、支持编辑、刷新、子目录筛选与移除；
   - 新增或删除任意源后自动对齐当前媒体库激活域（仅直播源时默认落入 `.live`，仅文件源时落入 `.video`）。

### 2. 2.6.0+ 新协议接入规划（WebDAV / Jellyfin 等）
1. **文件存储类协议（WebDAV）**：
   - 并入左侧边栏「媒体源」下拉菜单与通用挂载表单协议选择项，复用 Keychain 凭证托管、目录浏览与既有刮削入库管线，无需改动播放窗口。
2. **媒体服务器类协议（Jellyfin / Emby / Plex）**：
   - 在左侧边栏「媒体源」下拉菜单新增媒体服务器入口与独立连接认证页，直连服务端元数据与播放流，复用现有列表与播控容器，与本地文件刮削互不干扰。

---

## ~~提案 063: 杜比视界 Profile 7（UHD 蓝光）实时转 Profile 8.1 硬解直通~~ [已在 2.6.0 落地销项]

> 建档日期：2026-12-15 | 定稿日期：2026-12-20 | 排期状态：已在 `2.6.0` 完成闭源自研 RPU 转换、`AVSampleBufferDisplayLayer` 硬解直通与检查器透出并验证通过 | 关联模块：`SilkCoreKit/Engine`（`SilkDemuxer.swift`、`SilkDolbyVisionRPUConverter.swift`、`SilkDynamicVisionPackager.swift`、`SilkPlayerEngine.swift`、`SilkMediaFormatHelper.swift`）、`SilkPlayer`（媒体检查器与 Mock 桩同步）

### 1. 需求背景与问题边界
- **蓝光原盘与 REMUX 痛点**：UHD 蓝光原盘（M2TS / MKV REMUX）中的杜比视界多为 Profile 7（双层 BL + EL + RPU）。macOS `AVSampleBufferDisplayLayer` 仅原生支持单层 Profile 5 / 8.1 / 8.4 硬件直通，无法直接消费 Profile 7 增强层，导致目前只能降级播放 HDR10 基础层或走高功耗软解路线。
- **目标**：在帧级封装前由闭源内核独立完成 Profile 7 RPU 到 Profile 8.1 的实时转换，在保留 XDR 屏幕硬件直通低功耗优势的同时，正确激活杜比视界动态元数据。

### 2. 闭源自研与零外部依赖边界
- **纯闭源自研实现**：全部探测、RPU 位流改写与增强层剥离逻辑完全在闭源内核 `SilkCoreKit` 内以原生 Swift/C 自主实现（基于公开的 HEVC / ISO BMFF / Dolby Vision 码流格式规范）。
- **零第三方开源新增依赖**：不引入 `libdovi` / Rust 构建链，严禁参考、引用或移植任何开源播放器源码，不增加额外外部动态库体积与交叉编译负担。

### 3. 技术方案与核心链路
1. **容器探测与配置改写（`SilkDemuxer` + `SilkDynamicVisionPackager`）**：
   - 探测 `dvcC` / `dvvC` 与 `AV_PKT_DATA_DOVI_CONF`，识别 `dv_profile == 7`（区分 MEL / FEL）；
   - 将输出给 `AVSampleBufferDisplayLayer` 的 `CMVideoFormatDescription` 中的杜比视界配置记录改写为 Profile 8.1 兼容描述（`dv_profile = 8`、`dv_bl_signal_compatibility_id = 1`）。
2. **帧级 NAL 过滤与自研 RPU 转换（`packageHEVCSamplePayload`）**：
   - 解析单帧 HEVC Annex-B / HVCC NAL 单元：剔除系统直通不支持的增强层（EL，NAL type 63）单元，提取 RPU（UNSPEC62 / NAL type 62）；
   - 由 `SilkDynamicVisionPackager` 内自研位流转换器按 Profile 8.1 规范重写 RPU 头/兼容映射字段并保留动态元数据，写回输出 SampleBuffer 送入硬解直通队列。
3. **容灾兜底与检查器透出**：
   - 保留既有 `triggerPassthroughFallbackToMetal` 自动回退机制，遇异常码流立即切往 Metal 基础层渲染，保障播放连续性；
   - `SilkMediaFormatHelper` 与媒体检查器准确展示源格式与转换管线状态（如 `Dolby Vision P7 -> P8.1`）。

### 4. 验收标准
- 使用 Profile 7 MEL 与 FEL 测试样片（MKV / M2TS）在 XDR 屏幕实机验证：成功激活系统级杜比视界直通且色彩/亮度曲线正常，CPU 占用接近常规 Profile 8.1 硬解水平；
- 确认零新增第三方开源依赖、`@rpath` 依赖审计、双架构编译及异常帧 Metal 回退全通过。

---

## ~~提案 064: 全屏模式下隐藏窗口置顶图钉与顶栏自适应减法~~ [已在 2.6.0 落地销项]

> 建档日期：2026-12-20 | 定稿日期：2026-12-20 | 排期状态：已在 `2.6.0` 落地 | 关联模块：`SilkPlayer`（`PlayerHUDView.swift`、`HUDControlButtons.swift`、`PlayerWindowManager.swift`、`PlayerCommands.swift`）

### 1. 需求背景与目标
- macOS 原生全屏窗口独占独立 Space，不存在与桌面其他普通窗口叠层竞争的「窗口置顶」语义；当前全屏态顶栏仍常驻显示图钉按钮，属于当前态无视觉反馈、仅在退回窗口后才生效的冗余控件。
- 在全屏模式下隐藏置顶图钉按钮，使顶栏视觉更克制专业，退回普通窗口模式后恢复显示与原有的置顶偏好状态。

### 2. 交互与布局要求
1. **全屏态隐藏，窗口态恢复**：
   - 处于全屏模式（`isFullscreen == true`）时隐藏顶栏右侧窗口置顶图钉按钮；退出全屏回到普通窗口模式后恢复显示图钉按钮，不清除、不改写用户已保存的 `keepWindowOnTop` 偏好状态。
   - 建议同步在全屏期间静默忽略/禁用窗口置顶快捷键触发，避免 UI 隐藏期间误改后台偏好。
2. **顶栏自适应防碰撞同步**：
   - 同步更新 `HUDTopBarLayoutEngine` 的右侧预留宽度测算，在全屏态扣除图钉按钮占位，使「返回」按钮与居中媒体信息/标题胶囊自然贴边自适应，不残留隐形空白占位。

### 3. 验收标准
- 进入全屏后顶栏仅保留返回与媒体信息等有效控件，居中胶囊与右侧控件间距紧凑自然；
- 窗口模式下先开启置顶再进入全屏、随后退出全屏：全屏内不显示图钉，退回普通窗口后图钉按钮与置顶悬浮状态完整恢复。

---

## ~~提案 065: 移除顶栏媒体信息按钮并收口至右键「媒体属性」菜单及弹窗视觉优化~~ [已在 2.6.0 落地销项]

> 建档日期：2026-12-20 | 定稿日期：2026-12-20 | 排期状态：已在 `2.6.0` 落地 | 关联模块：`SilkPlayer`（`PlayerHUDView.swift`、`HUDControlButtons.swift`、`VideoView.swift`、`SilkUnifiedDrawerView.swift`）

### 1. 需求背景与目标
- 移除顶栏独立媒体信息按钮，进一步精简播放态顶栏元素；不采用“点击左上角片名触发”的隐藏交互方案，避免与窗口拖拽、双击缩放职责冲突且降低发现成本。
- 改为在播放器右键菜单直接新增单层「媒体属性」菜单项（不设二级菜单），并顺带优化媒体属性弹出界面的透明度与信息呈现，提升整体视觉精致度与可读性。

### 2. 交互与界面要求
1. **顶栏移除与布局同步**：
   - 移除播放态顶栏媒体信息按钮；
   - 同步更新 `HUDTopBarLayoutEngine` 预留宽度测算，避免移除按钮后残留隐形空白占位。
2. **右键菜单单层入口**：
   - 在 `VideoView` 右键 `NSMenu` 中直接新增一级菜单项「媒体属性」，不增加二级子菜单；
   - 若既有系统菜单栏或快捷键已绑定媒体信息开关，保持文案与快捷键映射一致，不破坏原有快捷键语义。
3. **媒体属性弹窗视觉优化**：
   - 适当优化 `SilkMediaInspectorView` 的背景透明度、材质层次、间距与信息分组排版，确保在明暗不同视频画面背景下仍具备清晰对比度与克制观感。

### 3. 验收标准
- 播放态顶栏不再显示媒体信息按钮，左上角片名维持纯展示与窗口拖拽/双击缩放行为；
- 右键菜单可直接点击一级项「媒体属性」呼出或切换弹窗（无二级子菜单），已有快捷键与系统菜单项工作正常；
- 媒体属性弹窗在亮色、暗色及高动态画面背景下均保持舒适的透明度与清晰的层级信息呈现。

---

## 提案 066: 基础版播放列表原生边界调整（片名智能清洗与剧集自动展开/语义排序归入 Pro） [2.7.0 规划]

> 建档日期：2026-12-22 | 排期状态：已排入 2.7.0 规划（2026-12-27 确认） | 关联模块：`SilkPlayer`（`MediaFilenameSanitizer.swift`、`PlaylistManager.swift`、`AppShellView.swift`、`SilkUnifiedDrawerView.swift`）

### 1. 需求背景与产品边界
- 免费基础版聚焦核心播放体验，保持与其他 macOS 原生播放器一致的默认行为；
- 不在设置页新增额外开关，由 Pro 授权态（含体验期）自动切换，到期切回基础版时同步回退。

### 2. 基础版与 Pro 能力划分
1. **智能清洗片名**：
   - 基础版直接展示原始文件名（不做发布组/分辨率/编码杂讯清理与双语折叠）；
   - Pro 态默认自动启用 `MediaFilenameSanitizer` 完整清洗与折叠规则。
2. **播放列表排序与剧集展开**：
   - 基础版关闭「打开单文件自动扫描同目录展开整季」及跨命名规范的剧集语义重排；多选文件或导入目录时仅按 macOS Finder 原生文件名序（`localizedStandardCompare`）保持文件在文件夹中的自然先后顺序不被系统传参打乱；
   - Pro 态默认自动启用同目录剧集自动发现展开连播与全局剧集语义排序（支持 `S01E02` / `EP02` / `第2集` / `SP` / `OVA` 及多目录归序）。

### 3. 后续扩展预留
- 本提案作为「基础版功能边界精简计划」首批记录，后续如补充其他基础版/Pro 差异化项可继续在本提案下追加并在敲定完整清单后统一排期实施与同步回归测试。

---

## ~~提案 067: 清理未实装的夜间模式与独立去色带死代码占位~~ [已在 2.6.0 落地销项]

> 建档日期：2026-12-22 | 销项日期：2026-12-27 | 排期状态：已在 `2.6.0` 清理完成并移除对应测试与未用词条（保留 `SilkCoreKit` 内画质增强 Pro MetalFX 着色器算法） | 关联模块：`SilkPlayer`（`PlayerCore.swift`、`PlayerModels.swift`、`PlayerWindowManager.swift`、`AppSettings.swift`、`ShortcutsCheatsheetView.swift`、`L10n.swift`、`Localizable.xcstrings`）

### 清理范围
1. **夜间模式空占位代码**：移除 `AppSettings.nightModeDialogueBoost`、`PlayerWindowManager.applyNightMode(_:)`、`PlayerControllable.setNightModeEnabled(_:)` 及 `PlayerCore.setNightModeEnabled(_:)` 空实现与相关测试引用。
2. **独立去色带空开关代码**：移除 `PlayerCore.isDebandEnabled` / `toggleDeband()`、`PlayerControllable` 对应协议成员、`PlayerWindowManager` 中的联动调用、`ShortcutsCheatsheetView` 中的 `D` 键提示以及 `L10n.toggleDeband` / `Localizable.xcstrings` 中不再使用的 `silk.l10n.toggle_deband`、`silk.osd.deband` 词条。
3. **保留边界**：严禁改动 `SilkCoreKit` 内画质增强 Pro（MetalFX Pass 1 着色器）已实装生效的去色带算法。

---

## ~~提案 068: 修复快速快进卡住与全屏光标偶发无法唤醒 HUD 两个待修 Bug~~ [已在 2.6.0 落地销项]

> 建档日期：2026-12-23 | 销项日期：2026-12-27 | 排期状态：已在 `2.6.0` 修复完成（待正式发版前回归测试） | 关联模块：`SilkCoreKit`（`SilkPlayerEngine.swift`、`SilkPlayerLayer.swift`）、`SilkPlayer`（`PlayerHUDView.swift`、`VideoView.swift`、`PlayerWindowManager.swift`、`PlayerCore.swift`）

### 1. Bug A：快速快进时播放/暂停无法即时唤醒，拖动进度条可恢复
- **现象**：连续快速快进后可能出现画面/播放卡住，点击播放/暂停或按空格无法即时恢复，而拖动进度条松手后可恢复正常播放。
- **已核实根因**：
  1. **`isSeeking` / `SeekMailbox.workerRunning` 缺少退出兜底**：`requestSeek(to:exact:true)`（`SilkPlayerEngine.swift:2157-2176`）在 `isEnginePlaying == true` 时不派发 `seekWorker()`，完全依赖 `demuxLoop`（`SilkPlayerEngine.swift:2809-2815`）消费。若 `pause()` 与 `demuxLoop` 退出竞态或 `performExactSeek` 因 `isSuperseded(gen)` 提前返回（第 2465–2703 行），`demuxLoop` 缺少 `seekWorker()` 同款的 `isSeeking = false` 兜底（第 2188–2192 行），`workerRunning` 也可能滞留为 `true`，致使 `startVideoRenderLoop`（第 3036–3043 行）持续空转等待。`pause()` / `play()`（第 1475–1500 / 1401–1473 行）均未清理滞留的 `isSeeking`、`preRollTargetPts`、`pendingAudioPlayAfterPreRoll` 与 `seekMailbox`。
  2. **播放态 `pendingAudioPlayAfterPreRoll` 空队列死等**：`performExactSeek`（第 2597–2618 行）在追帧未到位时置 `preRollTargetPts` 与 `pendingAudioPlayAfterPreRoll = true`；队列排空但 `!isEOF` 且 `pendingPreRoll == true` 时，`startVideoRenderLoop`（第 3161–3175 行）既不进入 rebuffer 也不释放音频，仅 `usleep(4_000)` 等待。
  3. **暂停态 `performExactSeek` 追帧循环无上限**：`SilkPlayerEngine.swift:2643-2687` 的 `while !reachedTarget` 仅每 16 包检查一次 `isSuperseded`，慢解码或长 GOP/异常流时会阻塞 `demuxQueue`，后续 `play()` 排在其后。
  - 拖动进度条可恢复的原因：`updateScrubbing` 走 `performScrubSeek`（第 2217–2349 行），会清空上述 5 个标志位并覆盖旧请求；`finishScrubbing` 先 `playerLayer?.play()` 再发 `requestSeek(exact: true)`。
- **建议最小修复**：补齐 `demuxLoop` 退出时的 `isSeeking` 兜底清理与 `workerRunning` 竞态处理；在 `play()`/`pause()` 妥善处置滞留 seek 状态；给 `emptyQueue` 的 `pendingPreRoll` 增加超时兜底释放；为暂停态 exact seek 追帧循环增加安全包数上限。

### 2. Bug B：全屏下极低概率移动光标无法唤醒进度条和 HUD，双击后恢复
- **现象**：全屏播放时极低概率出现移动鼠标无法唤醒进度条和 HUD，双击屏幕退出全屏后恢复。
- **已核实根因**：
  1. **双布尔状态源撕裂**：`PlayerHUDView.swift:427` 使用 `isHUDActive = isControlsVisible && player.isHUDVisible`，`idleTask`（第 1474–1479 行）同时将二者置 `false` 并隐藏光标；但 `VideoView.swift:507-526` 的 `mouseMoved` / `mouseEntered` 仅调用 `playerCore?.reportUserActivity()`，只将 `player.isHUDVisible` 置 `true`，未同步 `isControlsVisible` 和 `showCursor()`；`PlayerHUDView.swift:530-571` 亦无 `onChange(of: player.isHUDVisible)` 或 `onChange(of: player.isFullscreen)` 反向同步。
  2. **全屏事件监控与窗口刷新缺口**：`PlayerHUDView.swift:1364-1380` 的 local event monitor 若 `event.window !== hostWin`（如全屏顶部覆盖窗口）或 `hostWin.frame.contains(NSEvent.mouseLocation)` 短暂失配会丢弃事件；`PlayerWindowManager.swift:2143-2157` 的 `windowDidEnterFullScreen` 未重新确认 `window.acceptsMouseMovedEvents = true`（仅 `AppShellView.swift:1529` 初始化时设置过一次）。
  3. **系统侧因素**：macOS 全屏 Space 切换或失焦切回时可能偶发 `mouseMoved` 派发暂停或 `NSCursor.setHiddenUntilMouseMoves(true)` 同步异常，但上述播放器缺口会将其放大为持续无法唤醒。
- **建议最小修复**：在 `PlayerHUDView` 增加 `onChange(of: player.isHUDVisible)`（置 `true` 时同步 `isControlsVisible = true` 与 `showCursor()`）与 `onChange(of: player.isFullscreen)`；在 `windowDidEnterFullScreen` 重新确认 `window.acceptsMouseMovedEvents = true`；放宽/修正 `setupMouseMonitor` 对全屏覆盖窗口的过滤条件。

---

## ~~提案 069: 同名影片海报串图与部分视频无法匹配海报优化（Pro 用户反馈）~~ [已在 2.6.0 落地销项]

> 建档日期：2026-12-23 | 销项日期：2026-12-27 | 来源：Pro 付费用户反馈（Wayne hong） | 排期状态：已在 `2.6.0` 实施完成（含并入的提案 060 本地图片替换能力） | 关联模块：`SilkCoreKit`（`SilkMetadataScraperService.swift`、`SilkMediaLibraryEngine.swift`、`SilkProLibraryView.swift`、`SilkMediaDetailView.swift`）、`Website/functions/api/tmdb.js`

### 1. 用户反馈原文
> 我买了 pro。同名影片的照片海报会引用错误，有些视频匹配不了海报。

### 2. 已核实代码根因
1. **TMDB 搜索仅盲取首条结果**：`SilkMetadataScraperService.swift:454-459` 直接使用 `decoded.results.first`，未按标题精确度、原名、年份差、是否有 `poster_path` 及热度做候选打分；遇到同名翻拍、重名影片或首条结果缺海报时极易错配或空图。
2. **重新刮削无法纠正已绑定的错 `tmdbId`，且缺手动重匹配入口**：`SilkMetadataScraperService.swift:426-429` 只要 `record.tmdbId > 0` 就跳过 search 直接复用旧 ID，即使 `forceAll: true` 也无法纠正；UI 侧暂无“手动搜索并从候选列表中指定正确影片（含年份与海报缩略图）”入口。
3. **同名剧集跨目录无条件合并传播**：`SilkMediaLibraryEngine.swift:2218-2238` 用 `WHERE kind = 'seriesEpisode' AND source_id = ? AND (series_name = ? OR custom_series_name = ? OR tmdb_id = ?)` 整源回写元数据与海报，`SilkMetadataScraperService.swift:596-614` 批刮削去重键也仅按 `sourceId::seriesName`（不含目录路径与年份），同一媒体源内不同目录下的同名剧集会互相串图。
4. **本地海报解析未优先匹配文件名前缀**：`SilkMediaLibraryEngine.swift:4527-4542` 的 `resolveArtworkInMemory` 仅按通用名（`poster.jpg`、`cover.jpg`、`folder.jpg` 等）查找当前目录及父目录，未优先匹配 `<stem>-poster.<ext>` / `<stem>.<ext>`；多部影片同目录放置时易共享同一张错误海报。
5. **部分视频匹配失败缺少多级回退策略**：
   - `sanitizeSearchQuery`（`SilkMetadataScraperService.swift:374-414`）正则提取首个 `19xx`/`20xx` 作为严格 `year` 参数传给 TMDB（易误抓片名数字如 `2001`/`2049` 或与 TMDB 首映年差 1 年），返回空结果后未“去掉 `year` 参数重试”；
   - 缺少中英文双语混合标题拆词重试、无结果时的 `movie ↔ tv` 跨类型回退；
   - 顺带记录：`SilkMetadataScraperService.swift:448` 请求头 `User-Agent` 仍硬编码 `SilkPlayer-Client/2.4.0`。

### 3. 建议优化方案（分两步落地）
1. **自动匹配与本地海报隔离加固（高优先级）**：
   - **候选打分器**：在 `SilkMetadataScraperService` 增加综合打分（标题/原名精确匹配 > 年份一致/±1 年 > 有 `poster_path` > 投票数与热度），避免盲取 `results.first`；
   - **逐级放宽条件重试**：首轮「标题 + 年份」无结果时，依次尝试：① 去掉 `year` 参数（尤其防片名含四位数字误截断）；② 拆开中英文混合标题检索；③ `movie ↔ tv` 类型回退（必要时补齐 `NFO` 显式 `tmdbid` / `imdbid` 识别）；
   - **本地海报与同名剧集隔离**：`resolveArtworkInMemory` 优先匹配 `<stem>-poster.<ext>` 与 `<stem>.<ext>`，单电影同目录禁止盲继承父目录 `folder.jpg`/`poster.jpg`；剧集批刮削去重键与回写条件纳入父目录/剧集根目录与年份（除非用户显式合并或共享同一 `tmdb_id`）；
   - **强制重刮削逻辑修正**：单条或 `forceAll` 触发「重新匹配」时允许清空旧 `tmdbId` 重新搜索。
2. **手动“识别/修正匹配”弹窗（彻底兜底同名影片）**：
   - 在影片右键菜单与详情页提供「重新匹配 / 识别影片」入口，展示 TMDB 多候选卡片（海报缩略图、中/原名、年份、类型、简介），支持修改搜索词与年份即时重搜，并支持手动粘贴本地图片覆盖海报。

---

## ~~提案 070: 下次修改前移除误内置的个人 IPTV 订阅（合规阻塞项）~~ [已核查销项]

> 建档日期：2026-12-23 | 销项日期：2026-12-27 | 排期状态：已全仓排查 `SilkPlayer` 与 `SilkCoreKit` 源码、资源及构建脚本，确认无任何内置个人 IPTV 订阅地址或预置 `.m3u` / `.sqlite` / `.db` 文件，符合提案 053 合规要求。

- 用户提示当前版本误内置了个人 IPTV 订阅。下次修改前需全仓排查并彻底移除预置订阅配置/数据，重新确认应用内、默认数据库及安装包零预置直播源，符合提案 053 合规红线。

---

## ~~提案 071: HUD 自动隐藏期间方向键快进/快退不唤醒完整进度条与 HUD~~ [已在 2.6.0 落地销项]

> 建档日期：2026-12-23 | 销项日期：2026-12-27 | 排期状态：已在 `2.6.0` 实施完成（控制栏隐藏态按方向键仅显示左上角跳转提示与总时长并累计连续按键秒数） | 关联模块：`SilkPlayer`（`PlayerCore.swift`、`PlayerHUDView.swift`、`PlayerOSDView.swift` / 键盘事件入口）

### 方案要点
1. **按当前 HUD 可见态分流**：
   - **HUD 已自动隐藏时**：使用键盘 `←`/`→` 快进/快退时，仅执行跳转并刷新左上角进退 OSD，**不**唤醒进度条与完整 HUD、**不**显示光标和窗口交通灯；用户需要查看精确位置或拖拽时，移动鼠标/点击窗口即可唤醒 HUD。
   - **HUD 当前已展开时**（含暂停态）：进度条随跳转正常更新，并延续现有自动隐藏倒计时。
2. **左上角进退 OSD 增强**：展示步进增量与当前/目标时间（如 `+5s · 01:23 / 02:10`），连续按键时叠加跳转秒数（`+10s`、`+15s`）并刷新消失计时。
3. **音量快捷键确认定稿（2026-12-27）**：经实机核对，音量 `↑`/`↓` 与静音 `M` 当前在控制栏隐藏时已是不弹出控制栏、仅显示音量提示，维持现行行为定稿。

---

## ~~提案 072: 字幕弹窗浅色模式白块修复与字幕垂直位置调节（用户反馈）~~ [已在 2.6.0 落地销项]

> 建档日期：2026-12-26 | 销项日期：2026-12-27 | 来源：用户反馈（看到月亮的金鱼） | 排期状态：已在 `2.6.0` 完成（修复字幕与直播线路弹窗浅色模式白底白字，并支持文本、PGS 位图及 ASS 底部对白垂直位置调节与黑边下移，控制栏显示时自动上移避让） | 关联模块：`SilkPlayer`（`HUDControlButtons.swift`、`PlayerScrubberView.swift`、`SubtitleOverlayView.swift`、`PlayerHUDView.swift`、`PlayerCore.swift`、`PlayerModels.swift`、`AppSettings.swift`、`L10n.swift`、`Localizable.xcstrings`）

### 1. 用户反馈摘要
1. 希望支持调节字幕垂直位置，能将字幕下移到宽银幕视频下方的黑边区域，不遮挡画面内容。
2. 字幕设置弹窗出现白色色块、部分按钮与文字看不清。
3. **已评估不处理**：字幕弹出框位于画面区域内属于正常权衡（放在其他位置同样会遮挡画面），不调整弹出位置。

### 2. 子项一：字幕设置弹窗白色色块与浅底白字 Bug
- **已核实根因**：免费用户选择浅色（或跟随系统浅色）模式、或 Pro 使用浅色主题时，`AppSettings.swift` 与 `PlayerWindowManager.swift` 会将 `NSApp` 与播放窗口的 `appearance` 设为浅色（Aqua），而 `PlayerContainerView.swift` 对 `PlayerHUDView` 单独覆写了 `.environment(\.colorScheme, .dark)`。`HUDControlButtons.swift` 中的 `.popover` 内 SwiftUI 文字继承深色模式呈白色，但 `NSPopover` 背景和 AppKit 托管的 `.buttonStyle(.bordered)` 按钮底色继承浅色窗口外观，形成白底白块压白字。
- **同源隐患**：`PlayerScrubberView.swift` 内的直播线路切换 `.popover` 同处 `PlayerHUDView` 下，修复时一并处理。
- **修复方向**：为 HUD 内的 `.popover` 显式统一深色 `NSAppearance`（`.darkAqua`）与 `.preferredColorScheme(.dark)`，或改用自定义深色按钮样式，保证在浅色模式和亮色画面下都清晰可读。

### 3. 子项二：字幕垂直位置调节（支持进入底部黑边且不与嵌入式进度条冲突）
- **现状**：`SubtitleOverlayView.swift` 已铺满含黑边的整个窗口，但当前用 `max(bottomClearance, videoBottomMargin + 18.0)` 将字幕锁在视频画面内，未利用下方黑边空间。
- **与嵌入式进度条共存策略**：拆分「用户设定位置」与「HUD 临时避让底线」——
  - 正常观影（`isHUDVisible == false`）时按用户设定位置显示，下限放开至窗口底边安全距（约 `12~16pt`），有黑边时自然落入底部黑边，无黑边时贴近窗口底边不裁切；
  - 鼠标移入显示进度条（`isHUDVisible == true`）时沿用 `max(userTargetBottom, 92pt)` 动画上移让位，进度条隐藏后回到设定位置；
  - 拖动位置滑块预览期间可临时放开 HUD 避让并适当降低底栏不透明度，便于实时看清落点。
- **交互设计**：在字幕弹窗「字幕字号」下方新增「字幕位置」调节项（`-` / 滑块 / `+` + 重置）并持久化保存，采用相对偏移语义以兼顾窗口与全屏切换及默认向后兼容。
- **三类字幕范围**：
  - **文本字幕（SRT / VTT / tx3g）**与 **PGS / SUP / VobSub 位图字幕**：可直接在前端 `SubtitleOverlayView.swift` 完成；
  - **ASS / SSA 特效字幕**：若要让普通底部对白进入黑边且不拖偏画面内 `\pos` 特效，需在内核 `SilkLibassEngine.swift` 启用 `ass_set_use_margins` + `ass_set_margins` 并同步更新画布映射。





