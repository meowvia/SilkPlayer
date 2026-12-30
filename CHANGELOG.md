# Changelog

All notable changes to **SilkPlayer** are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.6.0] - 2026-12-22

### Added
- **7 天全功能 SilkPlayer Pro 免费体验**：首次启动免注册自动开启，基于硬件指纹与服务端校验采用单调倒计时；新增居中磨砂 SwiftUI 欢迎与温馨提示卡片窗、左侧边栏一次性呼吸高亮引导与「设置 → 关于」居中倒计时卡片；支持到期前 2 小时提前提醒与错过后下次启动互斥补弹 1 次，到期瞬间撤销全部活跃 Pro 播放能力（含画质增强关闭动效、环境光黑边、Pro 主题、音乐模式及媒体库首页）并完整保留媒体库数据。
- **杜比视界 Profile 7 实时转 8.1 硬解直通 (提案 063)**：在闭源 `SilkCoreKit` 内自研 RPU 转换与增强层剥离（零新增第三方开源依赖），将 UHD 蓝光 Profile 7 实时转为 macOS 原生支持的 Profile 8.1 走 `AVSampleBufferDisplayLayer` 硬解直通，保留异常帧 Metal 回退并在检查器展示转换状态。
- **Pro 媒体库多协议扩展与统一凭证托管 (提案 062)**：左侧媒体源边栏新增 **WebDAV** 直连与 **Jellyfin / Emby** 媒体服务器接入，统一采用单主密钥 AES-GCM 加密的 `SilkCredentialVault` 托管凭证；WebDAV 直连扫描同步识别 `.nfo` 元数据（同目录/父目录 5 级优先级、并发上限 4）及旁挂海报、背景图、ClearLogo 与音频封面；Jellyfin / Emby 支持按源切换「实时浏览」与「本地媒体库」两种模式。
- **Pro 媒体库界面改版**：精简为单行筛选与排序栏并适配 4 套深浅色主题；新增实时浏览首页（含继续观看横排、动态分类、海报评分与快速移除/清空）与目录浏览视图，优化详情页展示与选集浏览体验。
- **IPTV EPG 电子节目单**：在直播中心、底栏播放条、换台抽屉与快捷频道栏展示当前/下一档 EPG 节目信息。
- **外挂 `.sup`（蓝光 PGS）位图字幕支持**：新增 `SilkExternalSUPTrack`（内存映射 + 按需 FFmpeg `pgssub` 解码 + 12 条 LRU 缓存），支持播放中拖入或文件选择器加载外挂 `.sup` 并标识为 `PGS`。
- **播放列表与音乐模式拖动排序**：`SilkPlaylistDrawerView` 与 `SilkMusicModeView` 均支持手动拖动条目排序（兼容双播放列表与单列表统一模式，重映射当前索引/随机队列/历史并持久化，搜索态自动禁用且不冲突外部文件拖入）。
- **影院定制规格徽标系统**：引入 7 枚无框矢量母标（杜比视界、全景声、4K/1080p/720p 分辨率、HDR、无损音频、硬件直通、直播）与 L2 纯文字技术标签，支持深浅外观切换；覆盖左上角起播 3 秒大徽标并动效归位至顶栏胶囊、媒体属性检查器、Pro 详情页及播放顶栏。
- **字幕垂直位置调节 (提案 072)**：在字幕系统新增垂直位置滑块与步进按钮，顶部菜单与播放界面字幕菜单同步补齐上移、下移与重置入口；支持文本、PGS 位图与 ASS 底部对白下移至宽银幕下方黑边区域，控制栏显示时自动上移避让，拖动预览时临时淡化底部进度条。
- **媒体库手动「识别 / 重新匹配」与自动匹配改进 (提案 069，合并原提案 060)**：新增按片名、年份和类型搜索 TMDB 候选替换资料与海报及本地选图覆盖，并改进无结果重试策略与同名剧集海报隔离。

### Changed
- **播放顶栏减法与「媒体属性」弹窗优化 (提案 064 / 065)**：全屏模式下隐藏窗口置顶图钉并禁用快捷键/菜单切换（不改写已保存偏好）；移除顶栏媒体信息按钮并移至播放器右键菜单一级项「媒体属性」（`⌘I`，无二级菜单）；优化 `SilkMediaInspectorView` 半透明层次、边框高光、留白与标签对比度。
- **控制栏隐藏态方向键快进 / 快退优化 (提案 071)**：控制栏隐藏期间使用方向键快进或快退仅刷新左上角提示并累计连续按键秒数及总时长，不再弹出完整控制栏。
- **清理未实装死代码占位 (提案 067)**：移除夜间模式与独立去色带的空占位开关、快捷键提示及未用本地化词条，保留 `SilkCoreKit` 内画质增强 Pro MetalFX 着色器算法。
- **智能片名清洗优化**：优化 `MediaFilenameSanitizer` 规则，去除发布组、编码、音轨、流媒体来源标签和剧集多余年份占位，保留 `Blade Runner 2049` 等真实年份标题；宽窗口左上片名胶囊最大宽度放宽至 `480pt`。
- **启动自动扫描重复刮削去重**：为媒体库记录增加持久化字段 `auto_scrape_attempted_at`，启动自动扫描跳过已确认无 TMDB 结果或演职员表为空的旧条目（网络失败不误标），手动「刮削缺失」与「重新匹配」照常生效。
- **7 天试用期可靠性与刷新优化**：补充系统休眠唤醒后重新同步、启动短暂断网有限重试（`3s` / `10s`）、失效时自动关闭已打开的网络串流弹窗，以及剩余超过 1 小时期间按分钟节流发布倒计时以减少多余界面重绘。
- **性能与交互优化**：为 `SilkCredentialVault` 增加解密快照缓存，优化竖版卡片悬停稳定性及详情页退出时的全局缩略图任务管理，纯音频模式快捷键/滚轮音量限制为 `100%` 上限，修复 `UpdateService.hasPendingUpdate` 状态刷新及更新按钮防连点。

### Fixed
- **杜比视界直通暂停丢包与稳定性加固**：在 `SilkPlayerEngine` 中为 `SilkPacketQueue` 新增 `prepend(_:)` 与队列代数保护，将直通背压等待前移至出队前并在纯暂停时回塞未入队包；拆分 `AVSampleBufferVideoRenderer.requiresFlushToResumeDecoding` 单独走无损关键帧重刷恢复（15 秒窗口内最多 3 次），并对偶发解码错误支持 1 次就地关键帧恢复及连续稳定播放满 30 秒后刷新重试额度。
- **内置软字幕重复叠字修复**：统一规范化 `\r\n` / `\r` 换行符，合并同对齐、同文本且起始时间接近或重叠的相邻 cue，并在渲染前去重。
- **浅色模式下字幕系统与切换直播线路显示修复 (提案 072)**：为 HUD 内 `.popover` 强制锁定深色外观并改用自定义深色按钮样式，解决浅色模式下出现白底白块压白字的问题。
- **快速快进卡住与全屏光标偶发不显示控制栏修复 (提案 068)**：完善 Seek 状态退出清理及全屏活动状态同步，降低连续快速快进与全屏切换时无响应的概率。
- **播放窗口 HUD 指针越界与设置窗穿透唤醒修复**：在 `PlayerHUDView.swift` 与 `VideoView.swift` 收紧指针活动判定（`shouldReportPointerActivity`），排除可见「设置」窗口及播放视图外区域的移动/滚轮事件误唤醒 HUD。
- **外挂 `.sup` 及二进制字幕拖入崩溃修复**：在 `SilkSubtitleParser.parse` 与 `SilkSubtitleModel.addSubtitle` 入口拦截 `.sup`、`.idx`、二进制 `.sub`、`PG` 头、NUL 字节与超大载荷，防止误走文本解码与 `parseSRT` 造成主线程卡死或崩溃。
- **安全性、缓存与播放稳定性修复**：跨源 HTTP 重定向剥离 `Authorization` / `X-Emby-Token` / `Cookie`；远端海报磁盘缓存改用完整 URL FNV-1a 哈希并设置 32 MB 载荷上限；清理废弃 `InsecureTLSDelegate`；修复 `SilkLiveEPGService` 取消处理与持锁写盘；修复非驻留 Dock 模式关窗跳过保存播放列表；恢复 Metal 远程缓冲阈值并兼容空 DM v2 杜比视界头部。
- **CI 双轨测试兼容**：自 `main` 合入 4 个 CI 修复提交（`d8f2689`、`217f6a9`、`468e03c`、`dd34cdf`），保证 GitHub Actions `.xcstrings` 编译与 Mock 测试隔离稳定通过。

## [2.5.0] - 2026-12-14

### Added
- **Pro 专属网络串流与 IPTV「直播 (Live)」中心 (提案 053)**：新增严格限 Pro 的网络串流入口（`Cmd+U`）及媒体库独立 `.live` 板块，支持远程订阅链接、本地 M3U / M3U8 / TXT 文件及单条频道导入管理；内置 `SilkLivePlaylistParser`（兼容 `#EXTINF` / `#EXTVLCOPT` 与同名多线路聚合）、`SilkLiveDatabase`（SQLite 4 表与 FTS5 检索）、`3.5s` 超时自动切源与偏好线路记忆、`SilkLiveLogoCacheService` 轻量台标缓存（20 MB LRU / 128×128 降采样 / 默认字标兜底），以及尾帧保活交叉淡入与防连点串台保护；零预置直播源并展示纯工具合规声明。
- **6 语种全面国际化与实时切语架构 (提案 055)**：基于 `.xcstrings` String Catalog（`Localizable.xcstrings` + `InfoPlist.xcstrings`）及双仓独立资源 Bundle 正式支持 `en`、`zh-Hans`、`zh-Hant`、`es`、`fr`、`de` 六语种应用内实时切换；重构 `SilkMainMenuLocalizer` 为 Selector / Identifier 匹配，并接入 `scripts/validate_xcstrings.py` 自动化校验门禁。
- **左侧统一多协议源边栏底座 (提案 062)**：升级 `SilkLANSourceDrawerView`，顶部整合「媒体源（SMB 2/3 / NFS、本地目录；预留 WebDAV / Jellyfin 扩展点）」与「直播（订阅链接、本地 M3U/TXT、单条频道）」两个原生菜单，支持按域分段管理与增删源后自动对齐激活域。

### Changed
- **播放窗口净化与直播态 HUD / OSD 交互打磨**：移除 `EmptyPlaybackView` Pro 态底部 IPTV 订阅胶囊及强跳直播域拦截，空播放窗口回归极简 Logo + Pro 徽章；针对直播场景重构底部播控栏（`● LIVE` 指示、频道名与原地线路切换胶囊，禁用进度拖拽）、复用右侧抽屉作为直播换台抽屉，并统一换台、切源与重连 OSD 样式及停留时长。
- **多语种排版抗膨胀与语言感知刮削**：针对德、法、西等长文本语种全面优化工具栏、设置页、播放列表抽屉、媒体库详情页与音乐模式的排版弹性；`SilkMetadataScraperService` 按当前界面语言优先匹配影片资料与 ClearLogo；同步清理冗余旧版归档脚本并将历史发布文档收拢至 `Documentation/.archive/`。

### Fixed
- **自动更新 SHA-256 校验与订阅拉取上限加固 (ISSUE-038 / ISSUE-041)**：`UpdateService` 接入 `CryptoKit.SHA256` 对下载 DMG 执行 1 MB 分块流式完整性校验；`SilkLiveLibraryService` 为远程订阅拉取增加 20 MB 流式读取上限。
- **窗口焦点、异常音频与字幕切换稳定性修复**：修复非活跃后台窗口点击切至前台误触发暂停、部分异常音频文件解析崩溃，以及软字幕多次切换丢失与媒体库响应式布局问题。
- **SMB 高规格片源内置软字幕实时切换、冷播音画同步与拖动流畅度优化**：放开 `SilkDemuxer.extractSubtitleWindow` 对 PGS/VobSub 图形字幕的支持与 SMB 网络参数透传，并在 `avformat_open_input` 后立即丢弃非目标流避免大包数早期截断；新增 `SilkLibassSession.appendPackets` 避免重建 `ASS_Track` 闪烁，取消 `SilkSubtitleModel.appendLiveCue` 对全片文本字幕的 300 条裁剪（仅保留图形字幕位图 LRU 上限），并在切轨时立即清屏触发当前位点窗口刷新；同步修复 `SilkPlayerEngine` 本地冷播音频抢跑与 `SilkAudioEngine.hasAudioAnchor` 时钟覆写，收紧 `±0.55s / +0.65s` 音画纠偏阈值，并将 SMB Seek 远程缓冲门限从 48 包 / 2.0s 优化为 20 包 / 0.8s。

## [2.4.0] - 2026-12-08

### Added
- **特效字幕引擎与内嵌字体栈 (提案 054)**：升级底层依赖至 FFmpeg `n8.1.4` (LGPL) 并集成 `libass 0.17.5`、`freetype 2.15.0`、`harfbuzz 15.2.0` 与 `fribidi 1.0.18`（`@rpath` 动态隔离），支持 ASS/SSA 特效排版、动画及视频内嵌字体（`AVMEDIA_TYPE_ATTACHMENT`）自动加载；同步扩展 `SilkSubtitleModel` 支持 `smb://` 挂载卷本地映射自动探测外挂字幕，并在 HUD 新增连续微调 Popover。
- **M 系列 Mac 原生 AV1 硬件加速与动态视界增强 (提案 045)**：基于 FFmpeg 8.1.4 启用 M3/M4+ 原生 AV1 VideoToolbox 硬解，并强化杜比视界与高规格 HDR 片源的动态范围探测及播放管线。
- **Pro 专属海报截图 (提案 051)**：新增一键生成智能九宫格剧照海报截图，自动筛选清晰帧并附带影片规格信息。
- **单集导入自动关联全集 (提案 047)**：打开单个剧集或系列影片时自动识别并导入同文件夹下的同系列全部剧集。

### Changed
- **画质增强 Pro 单一管线重构 (提案 052)**：全面重构并升级 Pro 画质增强管线，提升画面清晰度、细节表现与整体通透感，兼顾自然肤色还原与纯白硬字幕保护。
- **Pro 媒体库详情页视觉与布局升级**：新增影片大海报、ClearLogo 艺术标题与演职员肖像列表展示。
- **底部播控栏布局整改与精简 (提案 050)**：清理冗余低频按钮、重新划分三段式功能分区并微调贴底边距。

### Fixed
- **HDR 识别与渲染路由对齐 (ISSUE-033)**：统一 `SilkColorArbitration` 单一信源，修复 `SilkPlayerEngine` 覆写 `isHDR10`、`SilkMediaTrack` 缺失动态范围标记、首帧 `AVCOL_TRC_UNSPECIFIED` 兜底二次仲裁、远端 SEI 级 HDR10+ 探测与媒体库 `probeStreamHeaders` 绕过仲裁等 5 项缺陷。
- **顶栏标签防碰撞布局 (ISSUE-034)**：引入 `HUDTopBarLayoutEngine` 替换原 `ZStack` 叠层布局，解决长动态范围标签与居中片名胶囊横向重叠遮挡问题。
- **顶部菜单栏多语一致性 (ISSUE-035)**：进程早期及运行期同步 `AppleLanguages`，新增 `SilkMainMenuLocalizer` 并统一 `SilkLanguageHelper` 回退逻辑，解决系统语言与应用内语言不一致时的中英文混杂问题。

## [2.3.1] - 2026-12-06

### Changed
- **端内版本更新限时提示同步**：`UpdateService` 同步接入 2026-12-07 00:00 UTC 前的限时 85 折提示及过期自动回退逻辑。

### Fixed
- **自动起播防熄屏与状态释放**：修复 `PlayerCore.openAsync` 自动起播路径未启用防熄屏断言导致播放期间黑屏的问题；`detectMetadata(for:)` 识别音视频类型后按 `isAudioOnly` 刷新断言，并在 `.paused`、`.playedToTheEnd`、`.error` 状态下及时释放断言。
- **MP4/MOV 内嵌 `MOV_TEXT` (`tx3g`) 字幕解析修复**：`SilkDemuxer` 与 `SilkSubtitleModel` 剥离 2 字节大端长度头及末尾修饰 box 消除乱码，修复空包清屏时间截断与离线预提取/实时解码字幕重复显示问题。

## [2.3.0] - 2026-12-03

### Added
- **三段式媒体检查器与全流信息导出**：重构侧边检查器为「概览 | 流信息 | 状态」，新增 `Cmd + I` 直达流信息页面，暴露视频解码方式、色彩空间/动态范围、音频布局/采样率与实时 Seek/AV 同步指标，支持一键复制完整规格文本。
- **独立音乐模式会话记忆持久化 (提案 043)**：关闭音乐播放器或切换曲目自动记忆当前音频队列、曲目与播放进度；同列表恢复断点续播，新列表按当前循环/随机模式起播，并修复加载期间恢复抢占问题。
- **状态栏官方图标与双击切回前台**：音乐模式最小化到状态栏时展示 SilkPlayer 官方 Logo，支持单击控制菜单与双击图标切回播放器窗口。
- **Liquid Glass 原创定制矢量图标与品牌升级 (提案 041 / 044)**：更新 Glacier Blue / Obsidian-Crimson 品牌图标、统一全端矢量图标与视频/音乐同款返回按钮（`arrow.uturn.backward`），并新增 `stability.log` 稳定性诊断埋点（ISSUE-026）。

### Changed
- **起播响应、SMB 播放让路、远程 4K/8K 缓冲与退播内存回收优化**：将打开/切轨/清屏及目录检查迁移至后台队列并启用预编译 Metal 着色器缓存与按设备管线复用；播片与起播期暂停后台 SMB 扫盘刮削并延后远程字幕探测；为远程起播/定位/重缓冲扩充缓冲垫片并将远程 4K/8K 缓冲上限放宽至 128 MB，消除快速拖动播放态误判欠载；停播返回媒体库时加速释放解码内存、SQLite 页缓存与 `URLCache`，并将海报缓存上限收紧至 96 项 / 32 MB。
- **4K / 高码率 Seek 流畅度与退播内存回收重构**：取消关键帧追赶期间的音频预缓冲同步阻塞，对 4K/AV1 拖动缩略图限制仅解关键帧；退播时按排空工作队列 -> 关闭解码/解复用器 -> 冲刷 `CVPixelBufferPool` -> 卸载 Metal/CI 缓存 -> 全区内存压力归还顺序清理，并收紧海报缓存与详情页悬停重绘开销。
- **Pro 标识与画质增强保护调整**：设置内 4 项 Pro 功能统一常显 `PRO` 徽章并区分锁态（空间音频与源码直通保持免费）；Pro SDR->HDR 逆色调映射加强肤色与纯白硬字幕保护。
- **多季多层嵌套目录解析与同剧集 TMDB ID 自动聚合**：升级 `parseVideo` 对「剧集/季/嵌套子目录」与「通用目录/季/不同剧集子目录」的穿透识别与隔离能力，新增 `SilkSeriesGroupingHelper` 两遍聚类及 `tmdbId` 跨命名变体合并（联动详情页分集队列、连播队列、重命名与移除），消除同剧分裂成多张卡片的问题。

### Fixed
- **媒体库重挂载与刮削期间菜单崩溃修复**：排查崩溃栈确认 `ScrollViewCommitMutation.commit` 期间 `AppKitPopUpAdaptor` 触发 `NSPopUpButtonCell` KVO 约束异常致 `SIGABRT`，在 `SilkProLibraryView` 中以 `SilkNativeMenuButton`（原生 `NSMenu.popUp`）全面替换 7 处内联 `Menu`。
- **启动/多窗口打开视频闪退修复 (ISSUE-028)**：移除 `PlayerWindowRootView.init()` 中的视图创建期状态变更，解决特定系统环境下打开视频瞬间崩溃的问题。
- **重叠字幕行跳动与默认排版微调 (ISSUE-027)**：新增多行底部字幕锚定与 ASS 位置解析，收紧默认字幕行距与底边距。
- **SMB / 媒体库扫盘掉线防误删库保护**：为 `fm.enumerator` 增加 I/O 错误捕获、扫盘结束后复核源路径可达性，并在数据库同步阶段增加记录骤降拦截机制，防止网络挂载中途掉线误清历史片单。
- **双窗口调度、外挂字幕与自适应布局修复 (ISSUE-029–032)**：解除双窗口空闲态 `Cmd+N` 拉起拦截并前置校验上限；补齐 `Subs/<片名>/` 目录与 WebDAV 外挂字幕探测、日韩编码回退及 HUD 延迟/字号菜单；优化 `SilkMediaDetailView` 宽屏断点（980pt / 1280pt）与 `SilkMediaInspectorView` 三档响应式内容自适应布局。
- **连续 Seek 与 SMB 卡顿音画不同步修复**：`performSeek` 期间过滤早于目标 PTS 的 pre-roll 音频包；`startDemuxLoop` 增加 3.0s PTS 跨度背压上限使视频包队列与 `AudioQueue` 水位对齐；`videoLoop` 在 `|diff| > 0.450s` 时以带 3s 冷却的队列重同步替代软件时钟偏移，避免假对齐导致持久不同步。
- **Open-GOP 非 IDR 片源拖动卡死修复**：`SilkVideoDecoder` 在 VideoToolbox 硬解连续报错时先重建 1 次硬解会话，若仍连续失败则立即绕过冷却降级至多线程软件解码并在当前片源期间保持，解决老旧重编码 H.264 片源 Seek 后无限重建硬解死循环卡顿。

## [2.2.0] - 2026-11-27

### Added
- **Pro 媒体库全面打通本地与外置存储**：正式将「局域网」更名升级为「媒体库 / 媒体源」，Pro 用户现可直接导入电脑本地文件夹与外置移动硬盘生成海报墙，并支持一次性多选多个文件夹批量入库。
- **Pro 专属观影氛围扩展：黑边环境光柔化 (提案 026)**：在「设置 → 播放」新增 Pro 专属可选开关（默认关闭）。宽银幕电影存在上下或左右留白黑边时，通过 Metal 下采样双 pass 高斯模糊填充柔和画面延展微光。
- **端内版本更新说明**：更新提示弹窗支持拉取并直接展示官网 `/api/version` 与 GitHub Release 更新亮点。

### Changed
- **Pro 媒体库核心体验打磨**：本机目录选择器检测到访达临时挂载的网络共享卷时主动提示断链风险并引导改用支持自动重连的「SMB / NFS」配置；详情页取消基于文件名的分辨率/编码猜测，改由 FFmpeg（`avformat_open_input` 3 秒超时并落库 SQLite）直接读取音视频实际规格（4K/8K、Dolby Vision、HDR、Dolby Atmos 等），并移除详情页冗余的「从头播放」按钮（保留卡片右键入口）。
- **全屏右侧悬停展开播放列表回归 (提案 037)**：全屏看片时鼠标移至右侧边沿拉手处稍作停留约 100ms 自动展开播放列表，移出约 250ms 自动收起；窗口模式保持手动点击 / `P` 键切换。
- **免费版启动页与设置引导理顺**：免费版启动页底部新增一次性轻引导胶囊（未点过前呼吸微光提示且不可直接关闭，点击前往「设置 → 媒体库」查看过一次后出现 `×` 手动关闭）；未激活状态下设置页所有 Pro 开关统一展示为关闭状态，并在「媒体库 [PRO]」后方提供直达官网价格区的入口。

### Fixed
- **Pro 关闭媒体库后回归基础播放列表逻辑**：已激活 Pro 但关闭「启用媒体库」时，在保留 Pro 启动页视觉的同时，启动页右侧播放列表抽屉与队列持久化记忆完整回归，关闭窗口或退出播放不再丢失队列记录。
- **网络共享盘或流媒体断流 8 秒超时保护 (提案 038)**：为 `SilkDemuxer` 增加 `cancelOpen()` 与非本地卷 8 秒 I/O 超时参数，配合 `SilkPlayerEngine.openAsync` 8 秒看门狗彻底消除弱网或 NAS 断连导致的卡死。

## [2.1.1] - 2026-11-24

### Changed
- **4K 与 8K 超高清播放性能与内存控制**：全面重构了高规格视频的缓冲调度与内存流控机制，大幅降低播放 4K 高码率及 8K 超高清片源时的系统内存与显存占用，彻底杜绝内存随播放时长持续增长，长时间大文件播放更加轻盈稳定。
- **极限高码率播放流畅度与拖拽响应**：优化了硬件解码与渲染管线的衔接效率，面对数百兆码率的极限片源依然保持平稳流畅；大幅提升了进度条任意拖拽（Seek）的响应速度，全程稳定零丢帧。
- **切片与轨道切换资源周转**：提升了切换音轨、字幕或切换下一部视频时的底层资源回收效率，切换过渡干脆利落，消除界面延迟与卡顿感。

### Fixed
- **杜比视界 Profile 8.4 与 HLG 色彩过曝**：修复了 iPhone 录制及特定流媒体 Profile 8.4 视频高光惨白、过曝泛白的问题，准确还原画面原本的明暗层次与色彩细节。
- **色彩与色阶范围误判**：修复了部分视频全色阶（Full Range）暗部发灰以及特定 SDR 片源被误判为 HDR 导致的偏色缺陷，画面黑位与色彩表现更加扎实精准。

## [2.1.0] - 2026-11-23

### Added
- **全画幅自适应几何革新 (提案 033 & 034)**:
  - **横屏 70% 黄金观影比例 (提案 034)**：横屏自适应宽度基准比例由 55% 提升至 70%，大幅优化 13~14 寸便携小屏笔记本的默认观影沉浸感与字幕辨识度，并将上下控制栏 HUD 对画面的遮挡占比从 34% 降至 23%，同时保留大屏 88%/85% 安全呼吸边距。
  - **竖屏 QuickTime 满高体验 (提案 033)**：竖屏视频默认垂直铺满当前屏幕可用高度（100% visible height），最低宽度硬性锁定 280pt 杜绝微型缩略图退化；重构竖屏模式顶部 HUD 为极简置顶返回栏，实现画面主体 100% 无遮挡透出。
- **播放列表侧边抽屉拉手微质感重构 (提案 035)**:
  - 针对非整数倍 Retina 缩放下细微描边与实心箭头混合产生高反差粗糙白斑的问题，静默态透明度大幅收敛至微弱漫反射态（描边 0.22 / 箭头 0.26），并注入 0.18 微弱吸光底色阻断像素白光扩散；增加灵敏悬停呼吸反馈，光标划入时平滑过渡至 0.65 描边与 0.75 箭头，完美融入整套液态毛玻璃视觉语言。

### Fixed
- **外部文件打开与视窗生命周期纯净调度**:
  - 彻底移除 `SilkPlayerApp.swift` 中无意义的 `.handlesExternalEvents` 声明，从根本上杜绝访达（Finder）外部双击/右键打开文件时由 SwiftUI 盲目额外实例化第二视窗的机制缺陷。
  - 加固视窗接入逻辑，对多余/重复视窗实施即刻同步隐形（`window.orderOut(nil)`），根除单窗口模式下先闪现弹出再关闭的视觉瑕疵。
  - 引入双窗口合法准入守卫与同文件播放聚焦保护，只有当主窗口正在播放且存在有效待播媒体任务（或用户明确按 `⌘N`）时才允许实例化第二视窗；当主窗口已在播放同一文件时直接聚焦，彻底终结前台闲置欢迎屏与后台播放并存的现象。
- **媒体库海报卡片右键菜单精简与奥卡姆剃刀收拢**:
  - 彻底剔除电影卡片右键菜单中多余的「重置为未观看」选项，仅保留清晰无歧义的「标记为已看完」，消解视觉与逻辑冗余；
  - 进度归零逻辑完全由继续观看卡片右上角 `X` 移除与清空动作接管，重新打开时默认从头播放，保持交互极简纯粹。
- **媒体库窗口缩放高宽比 HUD 浮层抑制**:
  - 修复在媒体库模式下拉伸或缩放窗口时，画面中央误弹出视频高宽比与分辨率 HUD 提示的缺陷，保持海报墙与详情页浏览的纯净感。
- **全屏转场管线与硬件提交互斥治理 (ISSUE-021)**:
  - 彻底移除退出全屏阶段针对窗口坐标的同步非法改帧（`setFrame`），几何反算完全交由 AppKit 原生异步接管。
  - 在 Metal 渲染视图中引入硬件提交流程互斥锁（`isTransitioningLock`），转场期间安全短路 `layer.nextDrawable()` 提交，结合防重入互斥与 3 秒看门狗复位，根除极端多显示器与高频切换环境下可能引发的系统显示服务（WindowServer）死锁卡顿。

## [2.0.2] - 2026-11-22

### Fixed
- **双击全屏 Space 转场 WindowServer 驱动死锁彻底修复**:
  - 解耦 Metal 主线程 `layout()` / `setFrameSize()` 与同步渲染请求（`renderCurrentFrameImmediately`），布局期间严格仅更新 `layer.drawableSize`，杜绝在 macOS 全屏跨 Space 动画高频插值期间向 `CAMetalLayer` 同步争抢 `nextDrawable()`，彻底终结因此引发的系统级 `WindowServer` 崩溃与强制注销（退回登录界面）缺陷。
- **剔除私有分屏约束竞争**:
  - 在 `toggleFullscreen()` 入口彻底移除调用 macOS 15 内部平铺机制的未公开私有方法 `_doUpdateTilingConstraintsImmediately`，消除全屏前与系统窗口管理器产生的时序竞争。
- **渲染管线几何防御门禁**:
  - 在 Metal 帧提交前加入图层尺寸正值校验，杜绝在零尺寸或过渡脏尺寸下调用 `nextDrawable()`，进一步巩固 ProMotion 120Hz 高刷新率屏幕与多显示器环境下的图形稳定性。
- **字幕同屏防重叠与关闭状态持久化**:
  - 修复 ASS 九宫格位置解析丢失（`\an7` / `\an8` / `\an9` 顶部与 `\an1` / `\an2` / `\an3` 底部）导致角色人名与台词叠字的问题，渲染图层重构为自适应垂直堆叠（`VStack`），实现同屏多字幕分离排版。
  - 引入 `isSubtitleDisabledByUser` 状态锁，修复用户在菜单选择“关闭字幕”后被音轨刷新机制自动回选激活的缺陷，确保关闭字幕后彻底清空画布并停止底层解码。

## [2.0.1] - 2026-11-21

### Fixed
- **AV1 10-bit 核心解码与渲染修复**:
  - 彻底剔除 AV1 的假硬件解码候选与无效硬件格式回调，统一路由至高性能 libdav1d 多线程切片软解，开放 CPU 核心并发池，直通原生 YUV 渲染管线，解决有声无画、黑屏且时间轴停滞问题。
- **音视频主时钟防丢帧死锁**:
  - 重构大时钟差丢帧判定（`diff < -0.250`），增加连续丢帧上限（最多允许丢弃 2 帧追赶时钟），超限立即平滑重锚定音频时钟（`audio.reanchor`），杜绝无限丢帧死循环。
- **冷启动版本更新提示层级与免打扰优化**:
  - 将新版本对话框直接绑定于主视窗，增加全局播放态互斥门控，观影或听歌期间绝不弹窗打扰，仅在静态待机或冷启动就绪时提示，并严格遵循 7 天周期静默期。

## [2.0.0] - 2026-11-16

### 专业版 (Pro Edition)

#### Added
- **独立折叠音乐模式视窗 (Collapsible Two-Stage Music Window - Proposal 024)**:
  - 深度重构音频播放体验，推出两段式独立音乐模式界面（顶层聚焦卡片 + 底部折叠抽屉列表），支持 188pt / 420pt 自由折叠缩放；
  - 搭载全物理惯性平滑旋转黑胶唱片（`FloatingVinylDiscView`）与多频段自适应声学共振光环（`AudioVisualizerHaloView`）；
  - 支持状态栏常驻微型播控与 Dock 图标静默隐匿（Proposal 025），点击状态栏图标即可呼出紧凑音频小窗。
- **全新高质感「冰蓝」与 4 色主题矩阵 (Curated Theme Matrix - Proposal 028)**:
  - 引入全新「冰蓝」（Ice Blue）主题：基于 macOS 原生 `behindWindow` 毛玻璃透光底板，搭配深邃冷青渐变与极光棱镜切光折射边，主点缀色采用液态电光冰青（`#00DCFA`）；
  - 全局文字对比度提升至 WCAG AAA 顶级标准（主文本超亮纯冷白 `#FFFFFF` 对比度达 19.5:1，次级文本通透天青灰 `#A8B8C8` 达 9.4:1）；
  - 提供深灰、冰蓝、暖白、青瓷 4 套高质感色彩矩阵，全局联动主界面、播放播控、设置与局域网媒体库。
- **局域网 SMB / NFS 影视媒体库 (Pro LAN Media Library - Proposal 017 & 029)**:
  - 原生支持局域网 SMB 2/3、NFS 自动服务发现与远程挂载，极速索引 NAS 与私有服务器影视资产；
  - 沉浸式详情页双栏响应式设计（2/3 影视规格/剧情简介/选集 + 1/3 智能关联推荐），结合多维偏好加权算法；
  - 剧集选集播放按键独立放大（30×30 pt），单击即播；
  - 播放器与媒体库物理层级完全解耦，原生自适应窗口比例还原，彻底消除黑边；
  - 播放器右上角退出交互重构为高质感毛玻璃「‹ 返回」胶囊按钮，左上角格式信息清爽通透；
  - 剧集网格全面虚拟化（`LazyVGrid`），彻底根除行内抽屉连击彩虹圈死锁；
  - 影视卡片支持多季剧集智能识别与在架切集抽屉（Season Switcher），折叠式分类（电影/剧集）与进度云端同步。
- **全格式无损音频与多声道输出管线 (Multichannel LPCM Output)**:
  - CoreAudio 渲染管线深度适配多声道 Float32 LPCM 无损直通（5.1 / 7.1 声道），原生保留 TrueHD、Dolby Atmos 与 DTS-HD Master Audio 空间沉浸声场。
- **本地 .NFO 元数据解析引擎 (Local NFO Metadata Engine)**:
  - 兼容 Kodi、Jellyfin、Emby 与 TinyMediaManager 的 XML 规范，自动关联 `<stem>.nfo`、`movie.nfo` 与 `tvshow.nfo`，离线提取海报、剧情简介、年代、评分与流派并持久化至 SQLite 媒体库。

#### Fixed
- 修复影片详情页背景在冰蓝等半透明主题下穿透露出媒体库海报墙的问题，注入 `solidBackgroundBase` 100% 遮罩基底；
- 修复青瓷浅色主题在独立音乐模式和播放进度条中失效退化为深色模式的问题；
- 修复局域网挂载等模态弹窗在弹出时系统默认在取消按钮绘制蓝色焦点框的问题（引入底层 `SilkSheetFocusRingSuppressor`）；
- 修复快捷键速查表与偏好设置激活区硬编码系统强调色的问题，全局对齐主题色与深浅外观；
- 修复影片详情页「从头播放」按钮因未透传参数导致回落读取历史断点的问题；
- 修复详情页按空格无法起播、按 Esc 无法关闭详情的问题（放行全局键盘拦截器并绑定焦点）；
- 修复后台听歌模式下在访达双击视频打开时，Dock 图标与 Cmd+Tab 切换项处于失踪状态的问题；
- 修复在局域网挂载弹窗输入或浏览详情页时按 Cmd+W 误杀主窗口的问题（重构为优先退出弹窗或详情页）；
- 修复海报卡片因并挂单击与双击手势导致的 300~400ms 点击粘滞延迟，解决批量模式下双击复选卡顿问题。

### 免费版 (Standard Edition)

#### Added
- **播放列表 ⌘F 即时搜索与拼音首字母过滤 (Playlist ⌘F Instant Search & Pinyin Initial Matching - Proposal 022)**:
  - 播放列表内置即时过滤，支持文件名原文字符匹配以及完整中文拼音首字母过滤，海量分集秒级定位。
- **外挂字幕 Subs/ 目录深度递归检索 (Recursive Companion Subtitle Discovery - Proposal 008)**:
  - 自动递归扫描影视同级及 `Subs/`、`Subtitles/` 等多级子目录，智能关联提取同名外挂字幕，免除手动拖拽加载繁琐步骤。
- **全格式高清音频解复用 (Full-Format High-Definition Audio Demuxing)**:
  - Universal FFmpeg 编入 `dts`、`dtshd`、`truehd`、`mlp` 完整解复用库，配合 10MB 前置探测缓冲区彻底消除标准 PCM 假阳性误判。
- **播放列表两步清空防误触确认机制 (Two-Step Playlist Clear Confirmation)**。

#### Changed
- **影院级纯透明悬浮播控栏 (Floating Cinema HUD & Gradient Backing Removal - Proposal 021)**:
  - 彻底移除原有底部深灰不透明方框底板，升级为直接融入视频画面的悬浮控制胶囊，观影视觉更加通透无遮挡。
- **多声道立体声下混软限幅防削顶 (Multichannel Stereo Downmixing Soft-Knee Limiter)**:
  - 双声道播放高规格多声道音轨时，自动应用平滑软限幅算法，杜绝音量过大引起的爆音与 DAC 硬件削顶失真。
- **标准音频播放独立解耦 (Decoupled Standard Audio Playback)**:
  - 免费版双击本地音频文件直接流畅播放，支持 1:1 视窗自由缩放吸附、播放列表抽屉快捷唤出与画布空白处点击播放/暂停，不绑定 Pro 音乐模式，保持轻巧纯粹。
- **起手快甩拖拽平滑跟手度调优 (Window Drag Initiation Optimization - ISSUE-017)**。

#### Fixed
- **多屏扩展全屏防光标误唤醒 (ISSUE-021 / GitHub Issue #7)**:
  - 修复多显示器全屏播放时副屏光标移动导致主屏播放控件异常弹出的问题。
- **竖屏短视频关闭后视窗横屏居中复位 (ISSUE-022 / GitHub Issue #9)**:
  - 修复播放竖屏视频后关闭，主窗口未恢复标准横屏比例的问题。
- **冷启动桌面平铺隔离 (Cold-Start Desktop Tiling Fill State Isolation - ISSUE-018)**:
  - 修复冷启动时异常吸附系统分屏磁贴状态的问题。

## [1.6.0] - 2026-11-12

### Added
- **Context Menu Window Size Presets (Proposal 027 / GitHub Issue #6)**
- **Window Live-Resize Precision Dimension HUD (Proposal 023)**
- **Dynamic EDR Tone-Mapping & Rational Highlight Roll-off (Proposal 013)**
- **Smart Silent Update & Lossless In-Place Overwrite Installer (Proposal 020)**
- **Playlist Drawer Handle Border-Flush Redesign (Proposal 019)**
