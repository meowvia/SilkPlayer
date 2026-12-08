# SilkPlayer 已知问题与缺陷追踪 (Known Issues & Bug Tracker)

本文档为 SilkPlayer 项目缺陷定点追踪记录表，用于规范登记用户报障、测试复现与内部发现的缺陷。

---

## 缺陷索引表 (Issue Index)

| 缺陷编号 | 缺陷摘要 | 影响模式 / 模块 | 严重程度 | 当前状态 | 发现版本 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| ISSUE-001 | 音频模式下倍速播放未生效 | 纯音频播放 / SilkCoreKit (SilkAudioEngine) | Medium | 已修复 (1.2.0) | 1.1.0 |
| ISSUE-002 | 随机播放无记忆抽样与近距离高频重播缺陷 | 播放列表与音频随机 / SilkPlayer (PlaylistManager) | Medium | 已修复 (1.2.0) | 1.1.0 |
| ISSUE-003 | 音频模式窗口适配不良与垂直重叠穿模 | 界面布局 / SilkPlayer (AudioArtworkView & PlayerHUDView) | Medium | 已修复 (1.2.0) | 1.1.0 |
| ISSUE-004 | 窗口几何与交互状态机重构（解决多处约束冲突） | 核心架构 / PlayerWindowManager & WindowGeometry | High | 已修复 (1.2.0) | 1.1.0 |
| ISSUE-005 | 视频窗口被物理完全遮挡时 Metal 阻塞导致音频断流 | 渲染与解复用 / SilkCoreKit (SilkMetalRenderView & Engine) | Low | 已修复 (1.2.0) | 1.1.0 |
| ISSUE-006 | 局域网 SMB / 外置存储极窄缓冲导致偶发丢帧 PPT 与音画失步 | 引擎解复用与同步 / SilkCoreKit (SilkPlayerEngine) | Medium | 已修复 (1.2.0) | 1.1.0 |
| ISSUE-007 | 暂停态音频拖拽 Seek 时钟偏移与硬件采样单调累加缺陷 | 纯音频播放 / SilkCoreKit (SilkAudioEngine) | High | 已修复 (1.3.0) | 1.2.0 |
| ISSUE-008 | macOS Dock 栏图标边缘暗部与 Dock 底色融合导致视觉偏小 | 视觉设计与图标 / SilkPlayer (Resources) | Medium | 已修复 (1.3.0) | 1.2.0 |
| ISSUE-009 | 外置存储 (ORICO/USB/SMB/NAS) 播放 4K 10-bit HEVC 拖拽后音画不同步与饥饿重锚失效缺陷 | 解复用与主时钟同步 / SilkCoreKit (SilkAudioEngine & SilkPlayerEngine) | High | 已修复 (1.4.0) | 1.3.0 |
| ISSUE-010 | 发布镜像动态链接库绝对路径泄露与 Intel 兼容加载头失配致外部机型闪退 | 构建与打包发布 / SilkPlayer (package_app.sh & Packages) | Critical | 已修复 (1.4.0-fix) | 1.4.0 |
| ISSUE-011 | 音频模式下手动调整播放窗口尺寸引起边框弹跳与高频振荡抖动 | 窗口交互与几何约束 / SilkPlayer (PlayerWindowManager) | Medium | 已修复 (1.5.0) | 1.4.0 |
| ISSUE-012 | 前置图钉浮动层级导致全屏请求被系统静默抛弃与状态机永久死锁 | 窗口交互与状态机 / SilkPlayer (PlayerCore) | High | 已修复 (1.5.0) | 1.4.0 |
| ISSUE-013 | 铺满最大化模式下按 Esc 键误触发退出播放而非缩回原窗口尺寸 | 键盘响应链与窗口管理 / SilkPlayer (PlayerCore & Delegate) | Medium | 已修复 (1.5.0) | 1.4.0 |
| ISSUE-014 | 自动化测试进程抢占全局焦点导致前台播放视窗失焦闪烁 | 窗口调度与测试工程 / SilkPlayer (PlayerWindowManager & PlayerCore) | Medium | 已修复 (1.6.0) | 1.5.0 |
| ISSUE-015 | 音乐模式顶栏右上角按钮精简与提示重叠遮挡问题（原误判 `xmark` 切回主窗口） | 音乐模式顶部栏 / SilkPlayer (MusicModeView) | Medium | 已修复并实机验证 (1.7.0-music-preview) | 1.7.0-music-preview |
| ISSUE-016 | 音乐模式收起态退出后保存 `228pt` 高度（设计目标 `224pt`）及锁屏期实机复测缺口 | 窗口几何与生命周期 / SilkPlayer (AppDelegate & PlayerWindowManager) | Low | 已修复并实机验证 (1.7.0-music-preview) | 1.7.0-music-preview |
| ISSUE-017 | 音乐模式快速拖拽窗口与光标分离（及视频模式/主界面起手快甩偏移待合入 1.7.0 优化） | 窗口拖拽与几何协调 / SilkPlayer (MusicModeView, PlayerCore+WindowGeometry, VideoView, EmptyPlaybackView) | High | 预览版已修复；视频/主界面优化登记待合入 1.7.0 正式版 | 1.7.0-music-preview |
| ISSUE-018 | 冷启动被 `WindowGroup` 桌面平铺状态 (`tilingPosition: 9`) 恢复为铺满屏尺寸 | 窗口生命周期与冷启动几何 / SilkPlayer (SilkPlayerApp, AppShellView, AppDelegate, PlayerCore+WindowGeometry) | High | 预览版已修复；冷启动防平铺隔离登记待合入 1.7.0 正式版 | 1.7.0-music-preview |
| ISSUE-019 | 竖屏/极窄窗口（`.minimal` 档）底栏音量按钮未隐藏导致与“下一首”按钮重叠冲突 | 视频 HUD 底栏 / SilkPlayer (PlayerHUDView, HUDVolumeSlider) | Medium | 已修复 (1.6.0) | 1.6.0 |
| ISSUE-020 | 顶栏双“窗口”菜单重名及「贴合画面尺寸 (100%/200%)」交互失效与冗余问题 | 顶部菜单栏 / SilkPlayer (PlayerCommands, PlayerCore) | Low | 已解决 (1.6.0) | 1.6.0 |
| ISSUE-021 | macOS 多显示器扩展屏全屏播放时，副屏移动鼠标误触发控件唤醒与沉浸态退出 | 全屏与交互 / SilkPlayer (PlayerHUDView) | Medium | 已修复 (1.7.0/2.0.0) | 1.6.0 |
| ISSUE-022 | 播放竖屏视频后关闭，播放窗口未复位为标准横向尺寸导致空状态视窗形状异常 | 窗口几何与生命周期 / SilkPlayer (AppShellView & WindowGeometry) | Medium | 已修复 (1.7.0/2.0.0) | 1.6.0 |
| ISSUE-023 | 多声道（DTS-ES 6.1 等）无损 LPCM 输出在立体声物理设备下引起 DAC 削顶爆音 | 纯音频与多声道播放 / SilkCoreKit (SilkAudioEngine) | High | 已修复 (1.7.0/2.0.0) | 2.0.0-pro |
| ISSUE-024 | AV1 10-bit 编码格式视频播放黑屏有声音且时间轴停滞缺陷 | 解码与主时钟同步 / SilkCoreKit (SilkVideoDecoder & SilkPlayerEngine) | Critical | 已修复 (2.0.1) | 2.0.0 |
| ISSUE-025 | 冷启动版本更新提示在播放视频时弹窗打扰观影缺陷 | 版本更新与窗口交互 / SilkPlayer (UpdateService & AppShellView) | Medium | 已修复 (2.0.1) | 2.0.0 |
| ISSUE-026 | SMB 影片隔夜长暂停并多次进出 Dock 后恢复播放黑屏有声与卡顿缺陷 | 解复用、硬解会话与渲染遮挡 / SilkCoreKit (SilkDemuxer, SilkVideoDecoder, SilkMetalRenderView) | Medium | 已修复并定稿核销 (2.3.0)：合入 `SilkStabilityDiagnostics` (`stability.log`) 与自动重连修复，2026-12-01 实测通过，2026-12-07 确认无复现核销 | 2.2.0 |
| ISSUE-027 | 特定重叠时间轴字幕与未识别顶部标签导致底部字幕两行交替跳动 | 字幕解析与堆叠布局 / SilkCoreKit (SilkSubtitleModel) & SilkPlayer (SubtitleOverlayView) | Low | 2.3.0 已合入 `stabilizedBottomParts` 底部锚定与 ASS 位置解析（待特定双语样本实测） | 2.2.0 |
| ISSUE-028 | 用户反馈 2.1.1 打开视频崩溃 (已回传 Crash Report) 及文本字幕默认行距偏大、底部位置偏高 | 解码启动与字幕排版 / SilkCoreKit & SilkPlayer (PlayerWindowRootView, SubtitleOverlayView) | Medium | 2.3.0 已异步化 `PlayerWindowRootView` 状态初始化并收紧字幕默认行距/底边距，双窗口与启动打开用户实测通过 | 2.1.1 / 2.2.0 |
| ISSUE-029 | 双窗口模式空闲态无法拉起第二窗口与快速关窗竞态隐患 | 窗口生命周期 / SilkPlayer (AppShellView, PlayerWindowManager) | Medium | 已修复 (2.3.0)：改为按 `maxConcurrentWindows` (2) 前置与挂载守卫，允许空闲态 `Cmd+N` 拉起第二窗口 | 2.2.0 |
| ISSUE-030 | 外挂字幕自动发现、匹配规则、日韩编码与 HUD 交互优化 | 字幕系统 / SilkCoreKit (SilkSubtitleModel) & SilkPlayer (PlayerHUDView) | Low | 已修复 (2.3.0 落核心项；2.4.0 补齐 `smb://` 挂载点映射探测与 HUD 连续微调 Popover 销项) | 2.2.0 |
| ISSUE-031 | 媒体库影片详情页 (`SilkMediaDetailView`) 拉伸缩放窗口不自适应 | 媒体库详情页 / SilkCoreKit (SilkMediaDetailView) | Low | 已修复 (2.3.0)：单双列断点调至 980pt、无推荐最大宽放宽至 1280pt 并动态传入列宽 | 2.2.0 |
| ISSUE-032 | 窗口播放时「媒体属性」浮窗 (`SilkMediaInspectorView`) 未自适应内容与窗口尺寸 | 媒体属性浮窗 / SilkPlayer (SilkUnifiedDrawerView) | Low | 已修复 (2.3.0)：重构为三档响应式宽度与 `ViewThatFits` 自适应内容高度 | 2.2.0 |
| ISSUE-033 | HDR 识别与渲染路由下游未统一对齐 `SilkColorArbitration`（5 项缺陷） | 色彩仲裁、渲染路由、UI 元数据与媒体库 / SilkCoreKit & SilkPlayer | High | 已修复并收口 (2.4.0)：完成 HDR-01~05 及二次复核 5 项边界加固，双轨单测全绿并完成 2.4.0 打包校验 | 2.4.0 |
| ISSUE-034 | 顶栏 `topBar` 左侧规格胶囊与居中片名胶囊在长 HDR 标签下发生横向重叠遮挡 | 视频 HUD 顶栏 / SilkPlayer (PlayerHUDView) | Medium | 已修复并收口 (2.4.0)：已落地 `HUDTopBarLayoutEngine` 防碰撞求解，双轨单测全绿并完成 2.4.0 打包校验 | 2.4.0 |
| ISSUE-035 | 系统语言与应用内语言设置不一致时顶部菜单栏双向混杂中英文 | 菜单栏与本地化 / SilkPlayer (SilkPlayerApp, AppSettings, PlayerCommands, L10n) | Medium | 已修复并收口 (2.4.0)：已同步 `AppleLanguages`、接入 `SilkMainMenuLocalizer` 与双向 `Locale` 回退，双轨单测全绿并完成 2.4.0 打包校验 | 2.4.0 |
| ISSUE-036 | 全屏转场与 Metal 并发状态锁定/几何竞态加固（`FS-01` / `FS-02` / `FS-03`） | 播放窗口转场与 Metal 渲染 / SilkPlayer & SilkCoreKit | Medium | 已实施并收口 (2.4.0，不写入发布说明)：已同步重编 `SilkCoreKit.xcframework`、双轨单测全绿并完成 2.4.0 打包校验 | 2.4.0 |
| ISSUE-037 | 媒体库详情页大海报右边缘虚化、亮色主题发灰/雾化、双色 ClearLogo 融底及全屏对齐优化 | 媒体库详情页 UI / SilkCoreKit (SilkMediaDetailView) | Medium | 已实施并收口 (2.4.0，不写入发布说明)：已完成三向遮罩、双阈值 Logo 保护、简介内嵌并移除文件名与全屏对齐，双轨单测全绿并完成 2.4.0 打包校验 | 2.4.0 |

---

## ISSUE-001: 音频模式下倍速播放未生效

### 1. 缺陷现象
- 在纯音频播放模式下（播放 MP3、FLAC、APE、WAV、AAC、ALAC、OGG 等音频格式），用户通过播控栏 UI、快捷键或菜单调整播放倍速（如 0.5x、1.25x、1.5x、2.0x）后：
  1. OSD 正常提示倍速已切换（例如显示“播放倍速 2.00x”）；
  2. 实际音频播放速率完全保持 1.0x 原始速度输出，音高与语速无任何变化；
  3. 播放进度条与时间戳推进速度亦保持 1.0x 物理时间推进，倍速设置完全不生效。

### 2. 根因深度剖析

#### 2.1 上层调用与底层变量脱节
- 前端 [`PlayerCore.swift`](file:///Volumes/2T/SilkPlayer/Sources/SilkPlayer/PlayerCore.swift) 在 `setSpeed(_ targetSpeed: Double)` 中将倍速赋值给 `playerLayer?.player.playbackRate`；
- 内核 [`SilkPlayerLayer.swift`](file:///Volumes/2T/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerLayer.swift) 将属性转发给 `SilkPlayerEngine.setPlaybackRate(_ rate: Double)`；
- [`SilkPlayerEngine.swift`](file:///Volumes/2T/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerEngine.swift) 接收到速率后，仅更新了原子时钟变量 `self.playbackRate`，**未将该速率同步下发给 `audioEngine` (`SilkAudioEngine`)**。

#### 2.2 SilkAudioEngine 缺少速率控制与时间伸缩算法
- 底层音频输出组件 [`SilkAudioEngine.swift`](file:///Volumes/2T/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkAudioEngine.swift) 采用 CoreAudio `AudioQueue` (`AudioQueueRef`) 输出 PCM 音频；
- `SilkAudioEngine` 未暴露任何设置回放速率的接口，且从未对 `AudioQueue` 调用 `AudioQueueSetParameter(aq, kAudioQueueParam_PlayRate, ...)`；
- `AudioQueue` 默认不支持原生保调时间伸缩（Time-Pitch Stretching），若未显式启用 `kAudioQueueProperty_TimePitchAlgorithm`（如 `kAudioQueueTimePitchAlgorithm_TimeDomain` 或 `kAudioQueueTimePitchAlgorithm_Spectral`），即使改变速率亦可能引起变调或无法生效。

#### 2.3 纯音频时钟完全依赖未变速的 AudioQueue
- 纯音频模式下，画面无视频帧，播放时钟由 [`SilkPlayerEngine.swift`](file:///Volumes/2T/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerEngine.swift) 的 `startAudioClockLoop()` 驱动；
- 该循环以 ~25Hz 读取 `audio.currentAudioTime` 作为主时钟推进 `currentTime` 并通知 UI；
- 由于 `AudioQueue` 硬件输出恒定运行在 1.0x 物理采样率，`audio.currentAudioTime` 每物理秒仅推进 1.0 秒，导致画面进度条、黑胶唱片旋转周期及时间戳与声音一同锁死在 1.0x 速率。

### 3. 修复方案设计与技术路径

#### 3.1 闭源内核 SilkCoreKit 改造 (SilkAudioEngine.swift)
1. 为 `SilkAudioEngine` 增加 `public func setPlaybackRate(_ rate: Double)` 接口；
2. 在 `createAudioQueue()` 初始化时配置时间伸缩属性：
   - 启用 `kAudioQueueProperty_TimePitchAlgorithm`，设置为 `kAudioQueueTimePitchAlgorithm_TimeDomain`（兼顾低 CPU 功耗与语音保调质感）；
   - 开启 `kAudioQueueProperty_TimePitchBypass = 0`；
3. 在 `setPlaybackRate` 中调用 `AudioQueueSetParameter(aq, kAudioQueueParam_PlayRate, AudioUnitParameterValue(rate))`；
4. 当音频队列重构或 seek 恢复时，保持当前 `playbackRate` 的延续性。

#### 3.2 引擎联动 (SilkPlayerEngine.swift)
1. 在 `SilkPlayerEngine.setPlaybackRate(_ rate: Double)` 中，增加 `audioEngine.setPlaybackRate(clampedRate)` 的联动调用；
2. 在打开新音频流及 seek 重锚点后，确保向 `audioEngine` 补发当前已设定的倍速。

### 4. 落地销项记录
- **落地版本**: **1.2.0**
- **落地验证**: `SilkAudioEngine.swift` 与 `SilkPlayerEngine.swift` 完成 `setPlaybackRate` 变速保调联动（`kAudioQueueTimePitchAlgorithm_TimeDomain`），纯音频时钟循环同步响应回放速率，0.25x~4.0x 变速保调测试与 52 项自动化回归套件全量通过。

---

## ISSUE-002: 随机播放无记忆抽样与近距离高频重播缺陷 (Shuffle Memoryless Sampling & Repeat Bias)

### 1. 缺陷现象与用户体验痛点
- 在歌单开启随机播放（`.shuffle`）模式后：
  1. 频繁在极短间隔内（如刚听过 1~3 首歌后）再次随机到同一首刚刚播完的曲目，形成 `A -> B -> A` 或 `A -> B -> C -> A` 的高频循环；
  2. 用户主观感知“随机极不均匀”，小歌单（10~30 首）中大量曲目长期未被随机到，而部分曲目反复高频登场；
  3. 用户在随机播放中点击“上一曲”（`moveToPrevious`），无法回退至刚才播放的曲目，而是再次触发不可预期的随机跳转，且 `previousItem` 恒定返回 `nil`。

### 2. 根因深度剖析

#### 2.1 无记忆独立抽样 (Memoryless Sampling) 与生日悖论 (Birthday Paradox)
- 在 [`PlaylistManager.swift`](file:///Volumes/2T/SilkPlayer/Sources/SilkPlayer/Playlist/PlaylistManager.swift#L120-L133) 中，`ensureShuffleCandidate()` 每次生成候选下一曲时，直接调用无状态独立的 `Int.random(in: 0..<items.count)`：
  ```swift
  var nextIdx = Int.random(in: 0..<items.count)
  if nextIdx == currentIndex {
      nextIdx = (nextIdx + 1) % items.count
  }
  nextShuffleIndex = nextIdx
  ```
- 系统完全未维护已播历史（Played History），亦无全量打乱牌堆（Fisher-Yates Shuffled Deck）；
- 刚播完的歌曲在下一次抽取中仅被排除了一次（`currentIndex`），但在随后的每一次切歌中，它立即重新获得与其他未播歌曲完全相同的概率（$\frac{1}{N-1}$）；
- 根据概率论“生日悖论”，在 $N=15$ 的歌单中，仅需随机播放 4~5 首歌，遭遇重复曲目的概率即超过 50%；在 $N=10$ 的歌单中，重复率更是急剧升高，导致用户明显感到“总是那几首歌在打转”。

#### 2.2 相邻下一曲概率翻倍 (Distribution Bias)
- 上述代码中，当随机数不幸命中 `currentIndex` 时，直接通过 `(nextIdx + 1) % items.count` 修正；
- 这一处理直接导致原歌单中排在当前歌曲后一位的曲目（`currentIndex + 1`）获得了自身原生概率加溢出概率的双倍权重（抽中概率高达 $\frac{2}{N}$），打破了均匀随机分布。

#### 2.3 导航逻辑缺失历史回溯栈 (History Stack)
- [`PlaylistManager.swift`](file:///Volumes/2T/SilkPlayer/Sources/SilkPlayer/Playlist/PlaylistManager.swift#L78-L79) 中，`previousItem` 在 `.shuffle` 模式下直接写死为 `return nil`；
- 在 `moveToPrevious()` 中，再次执行了一遍独立的伪随机生成，破坏了用户对“返回上一曲听完”的预期。

### 3. 修复方案设计与技术路径 (Fisher-Yates 洗牌与历史回溯栈)

#### 3.1 引入 Fisher-Yates 洗牌序列队列 (Shuffled Queue Cycle)
1. 切换至随机播放或当前轮次全部耗尽时，基于当前歌单生成一个完整的 Fisher-Yates 打乱索引序列；
2. 确保洗牌序列的第一首不与刚刚正在播放的最后一首相连；
3. 播放器严格沿着该序列推进下一曲，确保整个歌单的 $N$ 首歌曲必须且仅被播放一次；
4. 序列全部消费完毕后，自动触发下一轮全新洗牌（无缝重排且边界防重）。

#### 3.2 建立播放历史栈 (History Backstack)
1. 维护 `private var playHistory: [Int] = []`；
2. `moveToNext()` 与 `handleNaturalEOF()` 将当前索引压入历史栈；
3. `moveToPrevious()` 从历史栈弹出并精准回跳至上一首听过的真实曲目，同时令 `previousItem` 返回历史栈顶元素。

### 4. 落地销项记录
- **落地版本**: **1.2.0**
- **落地验证**: `PlaylistManager.swift` 实装 Fisher-Yates 洗牌队列（`videoShuffleQueue` / `audioShuffleQueue` / `unifiedShuffleQueue`）与独立历史回溯栈（`currentPlayHistory`），彻底消除无记忆独立抽样与相邻重复缺陷；`upcomingItem` 确立纯只读幂等属性，消除死循环重绘卡死；`PlaylistTests.swift` 专项洗牌回归测试全绿通过。

---

## ISSUE-003: 音频模式窗口适配不良与垂直重叠穿模 (Audio Mode Window Adaptation & Vertical Collision)

### 1. 缺陷现象与实机截图复现
- 用户实机截图中，窗口处于较扁的长宽比（横向宽、纵向偏扁）下：
  1. **歌名与进度条穿模重叠**：正在播放歌名文本（如“张宇-月亮惹的祸”）被播控栏的蓝色时间进度条（`PlayerProgressSection`）直接从正中间水平穿切穿过，滑块（Thumb Dot）直接与歌名首字重叠，文字严重受遮挡且破坏可读性；
  2. **“下一首”预告位置狭窄受挤压**：“下一首：S.H.E - Super Star”提示被硬性挤压在进度条与底部主播放/暂停按键的局促夹缝中；
  3. **黑胶唱片与光冕上下安全区不足**：黑胶唱片及共振光冕（Resonance Corona）直径固定且绝对居中，不仅外圈光晕几乎贴紧顶部红黄绿按钮与顶栏快捷键，且下边缘直接压迫到进度条区域；
  4. **唱机唱针缺失**：唱臂/唱针在当前窗口比例或布局中未被渲染或被完全挤出视口。

### 2. 根因深度剖析

#### 2.1 双层独立渲染未建立安全区避让 (Safe Area Inset)
- [`AudioArtworkView.swift`](file:///Volumes/2T/SilkPlayer/Sources/SilkPlayer/Player/AudioArtworkView.swift#L67-L153) 采用全局居中容器（`VStack(spacing: 28) { FloatingVinylDiscView; VStack { mediaTitle; nextTrackPreview } }`），其中心点对齐的是整个窗口的绝对物理中轴；
- 与此同时，[`PlayerHUDView.swift`](file:///Volumes/2T/SilkPlayer/Sources/SilkPlayer/PlayerHUDView.swift#L48-L55) 的底部播控区（含进度条与播放按键）常驻在窗口底部，高度占用约 80~95pt；
- `AudioArtworkView` 在计算下部垂直间距时，完全没有为底部的 HUD 预留避让底边距（Bottom HUD Inset），导致其下方附带的歌名和下一曲文字恰好落在 HUD 进度条的正上方同一 Y 轴坐标区间。

#### 2.2 黑胶盘片尺寸缺乏对窗口高度的动态自适应约束
- 在高度偏扁的窗口下，黑胶盘片直径与共振光冕未根据可用高度动态按比例缩紧，仍然占据大面积纵向空间，强行把下方的歌名推挤至视口底端。

#### 2.3 音频模式缺乏专属的默认窗口几何记忆与最小高度保护
- 音频起播时若继承了前序视频播放的 16:9 扁平宽屏窗口几何，或者用户在调整窗口时未受最小高度与纵横比软约束限制，窗口很容易被拉成扁长条，从而直接暴露垂直空间的层叠穿模缺陷。

### 3. 修复方案设计与技术路径

#### 3.1 底部 HUD 安全区解耦与避让
1. 在 `AudioArtworkView` 容器中引入顶部安全内缩 `58pt` 与底部安全内缩 `108pt`，为常驻 HUD 预留明确避让空间，使黑胶唱片、专辑封面、歌名与下一曲整体处于安全视口内居中呈现；
2. 进度条与歌名彻底解耦，歌名悬浮于进度条上方并保持清晰的安全间距。

#### 3.2 黑胶与封面尺寸多维自适应缩放
1. 封面与黑胶尺寸由单一宽度约束改造为宽高双维自适应（`computeCoverCardSize` 与 `vinylDiameter`）；
2. 在窗口偏矮或偏窄时自动按比例等比缩紧，确保歌名、下一首与播控条层次分明。

#### 3.3 音频模式专属窗口几何与最小尺寸保护
1. 进入纯音频模式时提供专用的 520x520 居中规格，保证优雅方正视感；
2. 施加 `minAudioSize = 380x380` 最小尺寸保护，防止窗口过度扁平切断内容。

### 4. 落地销项记录
- **落地版本**: **1.2.0**
- **落地验证**: `AudioArtworkView.swift` 引入 `topSafeInset: 58.0` 与 `bottomSafeInset: 108.0` 安全区隔离，`computeCoverCardSize` 实现宽高双维自适应，黑胶光冕与歌名文本彻底解除与 HUD 进度条重叠碰撞；`PlayerCore+WindowGeometry.swift` 设立 380x380 最小尺寸门禁，音频视口穿模问题已彻底闭环。

---

## ISSUE-004: 窗口几何与交互管理架构统一（状态机重构与约束收拢）

### 1. 架构复盘：为什么窗口交互需要重构为单一状态机？

回顾项目演进历史，窗口系统经历了多轮分散修补：
1. 为了支持竖屏视频旋转，增加了朝向尺寸记忆逻辑；
2. 为了支持 macOS 15 Sequoia 分屏平铺，在 `windowWillResize` 中增加了容差启发式分支；
3. 为了防止 Dock 栏遮挡与全屏贴边，增加了边界夹紧限制；
4. 为了支持纯音频播放，临时增加了 1:1 等比正方形缩放拦截与尺寸保护；
5. 为了消除切歌时的黑屏闪烁，又打上了状态保留补丁。

**核心问题**：
每一次修改都是“针对单一症状打局部补丁”，没有从根源上建立一套严密的**单一窗口几何状态机（Single Window Geometry State Machine）**。缺乏统一状态机治理，导致多处约束相互覆盖，破坏了窗口缩放与模式切换的稳定性。

### 2. 根因剖析：四大系统性架构缺陷

#### 2.1 多头仲裁与权力分散（Multiple Conflicting Authorities）
窗口几何的决策权被割裂散落在四个完全独立的模块中，缺乏单一权威仲裁源：
- [`PlayerWindowManager.swift`](file:///Volumes/2T/SilkPlayer/Sources/SilkPlayer/App/PlayerWindowManager.swift)：负责初始窗口创建、会话挂载、全屏切换；
- `PlayerWindowDelegate`：在 `windowWillResize`、`windowDidResize` 中拦截系统拉伸，强行注入平铺判断与音频 1:1 判断；
- [`PlayerCore+WindowGeometry.swift`](file:///Volumes/2T/SilkPlayer/Sources/SilkPlayer/Player/PlayerCore+WindowGeometry.swift)：在业务层保存 `lastPortraitContentSize`、`lastLandscapeContentSize`，并在收到媒体元数据后反向去调用 `window.setFrame`；
- SwiftUI View 树（`PlayerContainerView`、`AudioArtworkView`、`PlayerHUDView`）：各自通过 `GeometryReader` 假设自己占据全部可用空间，互不知晓对方占用的安全区高宽。

四个仲裁源各自依据局部信息作出假设，发生时序交织时产生灾难性的相互打架。

#### 2.2 异步生命周期时序脱节（Lifecycle Timing Race）
- 底层媒体流解析（FFmpeg/VideoToolbox）是异步完成的（`openAsync`）；
- 窗口创建与呈现是同步触发的；
- 当 `PlayerCore.updateMediaInfo()` 判定进入音频模式并执行 `applyAudioWindowGeometry()` 时，由于宿主窗口尚在绑定过程中，`hostWindow ?? NSApp.keyWindow` 大概率为 `nil`，导致尺寸适配静默失效，窗口保留了上一次视频或默认的 16:9 扁平尺寸；
- 一旦窗口就绪，`wasAudioMode` 已经被置为 `true`，后续再也没有机会主动纠正窗口几何。

#### 2.3 动态拉伸拦截与初始静态状态脱节
- `PlayerWindowDelegate.windowWillResize` 中编写了大量精细的约束（如音频 1:1 约束、平铺自适应约束）；
- **致命缺陷**：这些约束**只在用户亲手去拖拽窗口边缘时才被动触发**。如果用户不拖拽窗口（例如直接双击打开音频文件），窗口就会保持错误的初始几何，委托里的规则完全形同虚设。

#### 2.4 内容视图缺乏全局安全区契约（Missing Inset Contract）
- 界面组件被动地在同一个全屏容器里重叠；
- `AudioArtworkView` 以为整个窗口都是它的画布，直接绝对居中；
- `PlayerHUDView` 以为底部 90pt 永远只是盖在视频黑边上；
- 双方没有任何内边距（Padding/Inset）协商机制，窗口一旦偏扁，视口内的元素必然发生垂直穿模碰撞。

#### 2.5 SwiftUI 根视图隐式 Auto Layout 强锁（第三方 P0 级重大审计发现）
- 在 [`AppShellView.swift`](file:///Volumes/2T/SilkPlayer/Sources/SilkPlayer/App/AppShellView.swift) 中，视图层最外层硬编码了 `.frame(minWidth: 640, minHeight: 360)`；
- 在 macOS 的 `NSHostingController` 与 `NSWindow` 协同机制下，SwiftUI 根视图的 `minWidth: 640` 会直接转化为底层 `NSWindow` 的物理 Auto Layout 内部约束；
- 这导致尽管 `PlayerGeometry.minimumContentSize` 为竖屏视频计算出了 280pt 最小宽度，或者在 `applyAudioWindowGeometry` 中试图将纯音频窗口缩小至 520×520（甚至 380×380），窗口宽度依然被底层的 640pt 强行卡死，彻底解开了竖屏和音频窗口无法自由缩小的谜团。

#### 2.6 后台解码线程与主线程 AppKit 布局竞态（第三方 P1 级审计发现）
- 在 [`SilkPlayerEngine.swift`](file:///Volumes/2T/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerEngine.swift) 的 `performScrubSeek()` 和 `performExactSeek()` 中，后台队列 `demuxQueue` 直接同步调用了 `self.renderView.render(...)`；
- `SilkMetalRenderView.render` 内部读取了 `layer.bounds` 并修改了 `layer.drawableSize = expectedDrawableSize`；
- 当用户在主线程调整窗口大小时（触发 `NSView.layout()` 并写 `drawableSize`），后台解码线程与主线程并发读写 `CAMetalLayer` 的几何属性，违反了 AppKit / CoreAnimation 的线程安全契约，是偶发画面撕裂或渲染死锁的隐性真凶。

---

### 3. 系统性重构蓝图（彻底终结补丁治理）

坚决停止一切局部打补丁行为，在后续版本中实施系统性重构：

#### 3.1 确立单一窗口几何仲裁器 (`WindowGeometryCoordinator`)
- 废弃 `PlayerCore+WindowGeometry.swift` 中的散落方法；
- 将所有关于窗口 Frame、MinSize、MaxSize、AspectRatio、Screen Clamping 的读写权限**100% 收拢至唯一的 `WindowGeometryCoordinator`**；
- 窗口只有唯一一个出口来执行 `window.setFrame`。

#### 3.2 建立严格显式状态机 (`WindowPresentationState`)
定义完备的场景模式联合枚举：
```swift
public enum WindowPresentationState: Equatable {
    case idle
    case video(aspectRatio: CGFloat, orientation: VideoOrientation)
    case audio(coverType: AudioCoverType)
    case fullscreen(previousState: Box<WindowPresentationState>)
    case systemTiled(quadrant: TileQuadrant)
}
```
每次状态变更（如视频转音频、旋转、退出全屏、进入平铺），统一由状态机执行标准转移函数：
`transition(to newState: WindowPresentationState, animated: Bool)`，同步完成窗口尺寸、比例锁、最小尺寸与安全区的统一切换。

#### 3.3 引入视图安全区总线 (`WindowContentInsets`)
- 窗口管理器统一计算并向下广播安全区环境值（`EnvironmentValues.playerHUDInsets`）；
- `AudioArtworkView` 等内部视图严格基于 `SafeArea` 进行几何布局，从布局引擎层保证歌名、进度条、唱片绝不可能发生物理重叠。

#### 3.4 建立全状态转移矩阵自动化测试（State Transition Matrix Tests）
- 编写专门的窗口状态转移矩阵测试用例：
  - `video(16:9) -> audio` 状态转换验证；
  - `audio -> video(9:16)` 状态转换验证；
  - `systemTiled -> normal` 状态恢复验证；
  - 极端小屏/多屏切换约束验证；
- 只有当状态转移矩阵所有路径 100% 自动化断言通过，才允许交付窗口功能。

---

### 4. 第三方方案协同落地机制 (Collaborative Execution Framework)

依据用户指令，确立“**外部架构方案评审 + 本地代码定点落地与回归测试**”的协同推进机制：

1. **方案输入与对齐**：
   第三方提供具体修改方案后，全量导入进行交叉比对；
2. **可行性审计报告**：
   本地 AI 结合 Swift 6 严格并发契约、AppKit / Metal 线程安全约束、物理架构隔离红线及 52 项回归测试套件进行逐行推演，输出审计与微调建议；
3. **分层定点落地**：
   - 内核层修复：涉及 Seek 线程与 Metal 渲染竞态的逻辑，严格在 `/Volumes/2T/SilkCoreKit` 独立修改并重新构建 `SilkCoreKit.xcframework`；
   - 前端层重构：移除 `AppShellView.swift` 中的 `.frame(minWidth: 640)`，实现 `WindowGeometryCoordinator` 单一仲裁器与 `WindowPresentationState` 状态重放机制；
4. **自动化回归与实机闭环**：
   本地运行 `./scripts/run_tests.sh` 确保 52 项不变量测试 100% 满血绿勾通过，绝不留死角。

### 5. 落地销项记录
- **落地版本**: **1.2.0**
- **落地验证**: `AppShellView.swift` 移除外层 `minWidth: 640` 隐式 Auto Layout 强锁，`PlayerGeometry` 接管 16:9 / 竖屏 280pt / 音频 380pt 最小尺寸仲裁；后台解码线程与 Metal 渲染读写解耦，核心约束冲突与时序竞争全面闭环，自动化回归测试套件全量通过。

---

## ISSUE-005: 视频窗口被物理完全遮挡时 Metal 阻塞导致音频断流 (Occlusion Audio Starvation)

### 1. 缺陷现象
- 在播放 MP4 等带视频轨的媒体时，若播放器处于后台且被其他全屏无边框或大面积不透明窗口（如全屏 Chrome、全屏 IDE）**100% 物理完全遮挡覆盖**（非最小化至 Dock），播放器可能在数秒内丢失声音。
- 将遮挡窗口移开恢复画面可见后，播放进度可能发生跳变或音频重新恢复。
- 该现象具有严苛触发条件：必须是未最小化状态下的 100% 屏幕像素完全遮挡（触发 `window.occlusionState.contains(.visible) == false`）。

### 2. 根因链条分析 (Root Cause Chain)
1. **Metal 驱动层阻塞**：
   在 [`SilkMetalRenderView.swift`](file:///Volumes/2T/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkMetalRenderView.swift) 中，`render(pixelBuffer:...)` 直接调用 `layer.nextDrawable()`。
   当 macOS WindowServer 检测到窗口被其他不透明全屏窗口 100% 物理遮挡时，CAMetalLayer 无法呈现到物理显示器，`nextDrawable()` 会被驱动阻塞（最长约 1 秒）；
2. **渲染线程停顿**：
   [`SilkPlayerEngine.swift`](file:///Volumes/2T/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerEngine.swift) 中的 `videoQueue` 循环在等待 `renderView.render` 完成，导致视频帧消费停滞；
3. **解复用背压触发死锁**：
   未消费的视频包在 `videoPacketQueue` 中迅速堆积至硬编码上限 `maxVideoPackets = 24`。
   `startDemuxLoop()` 检测到 `count >= maxVideoPackets`，进入 `continue` 降频等待循环，**停止从容器中调用 `demuxer.readPacket()` 读包**；
4. **音频缓冲区耗尽断音**：
   解复用暂停后，音频解码器同样无法接收到新的音频包。底层 `SilkAudioEngine` 的 16 个 AudioQueue Buffer（约 0.64 秒音频数据）播放耗尽后，产生物理静音断流。

### 3. 修复方案设计与技术路径
- **内核层修复 (SilkCoreKit)**：
  1. 在 `SilkMetalRenderView.render` 顶部加入窗口遮挡状态守卫：
     ```swift
     if let window = self.window, !window.occlusionState.contains(.visible) {
         return // 窗口完全被遮挡时跳过 Metal 提交，避免 nextDrawable 阻塞
     }
     ```
  2. 在 `SilkPlayerEngine` 的 `videoLoop` 中，若检测到窗口完全不可见，保持时间戳基准推进并以丢弃渲染模式消费 `videoPacketQueue`，确保解复用器持续读取音频数据。

### 4. 落地销项记录
- **落地版本**: **1.2.0**
- **落地验证**: `SilkMetalRenderView.swift` 接入 `window.occlusionState.contains(.visible)` 遮挡守卫，窗口 100% 物理遮挡时跳过 Metal 提交以避免 `nextDrawable` 驱动级挂起；`SilkPlayerEngine` 在遮挡下保持丢弃渲染并维持解复用喂饱音频缓冲区，遮挡静音缺陷已彻底闭环并通过自动化回归测试。

---

## ISSUE-006: 局域网 SMB / 外置存储极窄缓冲导致偶发丢帧 PPT 与音画失步缺陷 (Network Stream Buffer Starvation & A/V Sync Desync)

### 1. 缺陷现象与实机复现
- **复现环境**：Mac mini M4 管理机通过 SMB 协议挂载局域网 NAS（Debian 业务机）共享盘播放 4K 影片（如 `/Volumes/HDD2T/影音娱乐/电影/4k.mkv`，HEVC 3840×1608 24fps，E-AC-3 5.1）；
- **故障特征**：在连续播放至特定进度（如 45分51秒附近）时，画面突然出现类似 PPT 的严重掉帧卡顿，伴随音画脱节；
- **关键特征**：
  1. 片源经 VideoToolbox 硬件硬解实测完全健康（0 decode errors，硬解速率达 3.44x~4.02x），且本地拖拽跳转（Seek）秒开流畅毫无卡顿；
  2. 用户执行暂停 2~3 秒后重新点播放，画面与声音立刻恢复 100% 丝滑同步。

### 2. 根因深度剖析

#### 2.1 极窄视频缓冲池无法吸收 SMB 协议的微观交互延迟
- 在 [`SilkPlayerEngine.swift`](file:///Volumes/2T/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerEngine.swift#L105) 中，视频包缓冲上限被硬编码为：
  `private let maxVideoPackets = 24`
- 24 个视频包在 24fps 电影中**仅相当于 1.0 秒的数据余量**；
- 尽管局域网物理带宽高达 2.5Gbps，但 SMB 属于“一问一答（Request-Request RPC）”网络文件系统，加上 NAS 机械硬盘的物理寻道延迟与系统元数据刷新，偶发会出现 100~300 毫秒的网络等待；
- 1.0 秒的极窄缓冲区瞬间被掏空（`videoPacketQueue.isEmpty`），导致前台视频消费直接断流。

#### 2.2 激进的音画同步追赶逻辑引发恶性连环跳帧（PPT 假象）
- 在 `SilkPlayerEngine.swift` 的渲染循环中（L972~988）：
  - 播放器以硬件 CoreAudio 作为主时钟，一旦视频帧因网络等待比音频时钟慢了 `> 40ms`，代码直接执行 `continue` **丢弃当前渲染帧**（试图追赶时间）；
  - 若落后 `> 250ms`，代码强行调用 `audio.reanchor(to: pts)` 反复重设时钟；
- 这种粗暴的“落后即扔”机制导致了一旦网络抖动，播放器在一秒内连续扔掉十几张画面，主观视觉直接沦为“一秒只跳两三帧的 PPT”，并且导致声音与画面严重脱节。

#### 2.3 暂停动作具有“重新蓄水与时钟归零对齐”的特殊性
- 用户点击暂停时，前台停止以 24fps 消耗数据，后台网络解复用线程在数秒内迅速将缓冲池重新打满；
- 恢复播放时，CoreAudio 声卡时钟执行重置（`AudioDeviceStart -> start time resolved`），将音频硬件时钟与当前视频帧重新强行拉平在同一起跑线，因此暂停后再播能够瞬间自愈。

### 3. 修复方案设计与技术路径
- **内核层优化 (SilkCoreKit)**：
  1. **引入向前预读大缓冲区 (Buffer Ahead)**：
     - 将网络流媒体与外挂磁盘的视频包队列从 24 包放宽至 **300 包（约 10 秒+ 缓冲）**，彻底熨平 SMB 局域网协议抖动与机械硬盘寻道延迟；
  2. **废除暴力丢帧，引入平滑微调变速追赶 (Rate Shifting)**：
     - 当视频落后音频 40~150ms 时不再粗暴丢帧，采用阻尼与动态速率平滑追赶；
  3. **预加载状态指示 (Buffer Health Indicator)**：
     - 在 HUD 进度条底层支持显示灰色缓冲加载条，加载状态直观可感知。

### 4. 落地销项记录
- **落地版本**: **1.2.0**
- **落地验证**: `SilkPlayerEngine.swift` 将 `maxVideoPackets` 扩展至 300 包，实装平滑同步追赶机制；局域网 SMB 挂载 NAS 播放 4K 10-bit HEVC 丢帧 PPT 与音画失步问题彻底闭环，通过自动化回归测试。

---

## ISSUE-007: 暂停态音频拖拽 Seek 时钟偏移与硬件采样单调累加缺陷

### 1. 缺陷现象
- 在纯音频播放时，用户在暂停状态下拖拽时间进度条（Seek）至任意位置，松开鼠标或恢复播放后：
  1. 音频输出位置与进度条指示产生微秒至百毫秒级固定偏移；
  2. 多次连续拖拽后，时钟基准出现单调累加漂移。

### 2. 根因剖析
- `SilkAudioEngine` 采用 CoreAudio `AudioQueue` 驱动时钟。在暂停状态下，声卡物理采样时钟 `AudioQueueGetCurrentTime` 并未因暂停而停止流逝；
- 当执行 `reanchor(to:)`、`decodeAndEnqueue` 或 `notifySeek` 时，代码将目标 PTS 直接绑定为锚点，而未扣除从硬件声卡启动至当前时刻已经流逝的物理硬件采样数（`currentPhysicalSampleTimeElapsed`）；
- 每次在暂停态 Seek 时，锚点时钟都会叠加一层未扣除的硬件流逝采样偏移；
- 另外在 `SilkPlayerEngine.performScrubSeek` 中，以 20Hz 极高频率调用 `audioEngine.notifySeek`，导致频繁重置时钟。

### 3. 修复方案设计与技术路径
- **内核层修复 (`SilkAudioEngine.swift`)**：
  1. 新增 `currentPhysicalSampleTimeElapsedLocked()`，精准读取并返回当前 CoreAudio 硬件队列已流逝的物理采样数；
  2. 在 `reanchor(to:)`、`decodeAndEnqueue` 与 `notifySeek` 中，将基准时间戳对齐调整为 `pts - (Double(elapsedSamples) / sampleRate)`，彻底扣除硬件声卡物理流逝，确保无论暂停多久拖拽，起播时刻的时间戳与音频硬件输出严格绝对对齐；
  3. 在 `SilkPlayerEngine.performScrubSeek` 中移除冗余的 20Hz 频繁时钟重设，仅在最终松手 Seek 时执行单次高精度时间对齐。

### 4. 落地销项记录
- **落地版本**: **1.3.0**
- **落地验证**: `SilkCoreKit`（commit `7baeb84`）实装硬件采样流逝补偿算法，`SilkPlayer` 1.3.0 验证暂停态 Seek 时钟严格对齐，单调累加漂移缺陷彻底闭环。

---

## ISSUE-008: macOS Dock 栏图标边缘暗部与 Dock 底色融合导致视觉偏小缺陷

### 1. 缺陷现象
- 用户反馈在 macOS 浅色与深色 Dock 栏中，SilkPlayer 应用图标相较于系统原生应用（如 Safari、Music、Finder）或其他第三方标准应用，在主观视觉上明显偏小。

### 2. 根因深度剖析
- **几何尺寸完全达标**：实测 `AppIcon.icns` 中包含的各尺寸图标，其实际圆角矩形（Squircle）在 1024×1024 画布下精确占据 824×824 像素，完全符合 Apple macOS Human Interface Guidelines（HIG）标准网格与外包围盒规范；
- **边缘暗色与低对比度引发光学错觉**：
  1. SilkPlayer 采用科技深色调设计，Squircle 背景最外层边界的像素亮度极低（RGBA 约为 `[26, 30, 42, 255]`，亮度仅约 30）；
  2. macOS 深色模式下的 Dock 栏背景亦为磨砂深灰底色（亮度约 20~40）。当二者重叠时，由于图标外圈缺乏足够对比度与轮廓高光，人眼视网膜自动将外层暗区判定为“Dock 背景的一部分”；
  3. 人眼焦点仅能辨识中央面积约 635×668 的亮色图形部分，直接产生了“图标比其他自带明亮底色或边框高光应用小约 25%”的显著光学错觉。

### 3. 优化方案设计与实施
- **视觉设计与材质调校**：
  1. **内轮廓环境光高光 (Inner Rim Highlight)**：基于标准 824×824 Squircle 物理边界，增加符合 macOS 设计语言的 2~3px 渐变微光内描边（顶部环境光白半透明 ~0.50，底部漫反射微光 ~0.20），平滑抗锯齿过渡；
  2. **消除与深色 Dock 粘连**：即便在 100% 纯黑背景或暗色磨砂 Dock 栏下，该内轮廓高光依然能清晰勾勒出完整的 824×824 物理圆角矩形边界，使整体视觉光学体量与其他主流应用达成 1:1 的饱满视觉平衡；
  3. 重建 `Resources/AppIcon_1024.png`，并使用 Apple 原生 `iconutil -c icns` 重新生成覆盖 16x16 至 512x512@2x 全分辨率的 `Resources/AppIcon.icns`。

### 4. 落地销项记录
- **落地版本**: **1.3.0**
- **落地验证**: `AppIcon.icns` 增加内轮廓高光（Inner Rim Highlight），消除深色 Dock 栏磨砂背景粘连与视觉偏小光学错觉，全套 16x16 至 512x512@2x 图标资源已更新并实机验证通过。

---

## ISSUE-009: 外置存储 (ORICO/USB/SMB/NAS) 播放 4K 10-bit HEVC 拖拽后音画不同步与饥饿重锚失效缺陷 (External Storage 4K HEVC A/V Desync & Starvation Re-anchor Bug)

### 1. 缺陷现象与环境表现

- **报障环境**：用户使用外置硬盘（如 ORICO 硬盘盒通过 USB 直连，或局域网 NAS 通过 SMB/NFS 挂载至 macOS `/Volumes/<Share>`）播放 4K 10-bit HEVC 高码率视频片源（如 50~100 Mbps REMUX / Web-DL）；
- **用户行为与复合触发诱因**：
  1. 用户在视频起播初期拖动进度条（Seek）跳转跳过片头；
  2. 随后用户静置观看，因播放器未向 macOS 申请电源断言（参见 ISSUE-010 / 电源管理缺陷），Mac 闲置 2~5 分钟后自动进入屏幕休眠与锁屏；
  3. 系统锁屏引发外置 USB 硬盘进入 APM 低功耗休眠或盘片停转，导致解复用 I/O 瞬间彻底中断；
  4. 用户唤醒电脑并解锁屏幕后，外置磁盘重新起转伴随数秒 I/O 挂起，此时画面与声音发生数十秒甚至数分钟的严重固定时间差（音画完全不同步）。
- **对比排查结论（为何作者本地 SMB 环境无法复现）**：
  - 作者本地测试环境（Mac mini M4 经 2.5Gbps 全双工连通 PVE 宿主机 VM102 NAS）吞吐极高、且测试过程始终处于交互活跃态，屏幕从未进入锁屏休眠；
  - 局域网千兆/2.5G 高速网络下，音频队列缓冲水位始终充裕，从未发生缓冲区打空断水（Starvation，即 `freeBuffers.count == buffers.count`）；
  - 因此，作者环境从未触发过“断流后重新拉起声卡”的异常路径，现有管线在正常连续播放与交互拖拽下表现稳定丝滑；该缺陷高度依赖“系统休眠锁屏 / 外置磁盘停转 -> 音频缓冲打空断流 -> 唤醒后异常恢复”这一特定复合工况。

---

### 2. 根因深度剖析

#### 2.1 饥饿恢复重锚逻辑被拦截 (isAnchorPtsSet 守卫副作用)
- 在内核 `SilkAudioEngine.swift` 中，前期提交（commit `7cf51c8`）为了防止 seek 过程中 pre-roll 解码出的连续音频包反复污染 `startPts`，增加了 `isAnchorPtsSet` 布尔守卫；
- 然而在 `decodeAndEnqueue(packet:)` 中：
  ```swift
  let shouldStart = isPlayingState && !isAudioQueueStarted && (queued >= 4)
  if shouldStart {
      isAudioQueueStarted = true
      if !isAnchorPtsSet {
          if let elapsed = currentPhysicalSampleTimeElapsedLocked() {
              startPts = pts - elapsed
          } else {
              startPts = pts
          }
          isAnchorPtsSet = true
      }
  }
  ```
- **关键缺陷**：当用户 Mac 锁屏休眠或外置盘停转唤醒导致音频缓冲彻底耗尽（Starvation，即 `freeBuffers.count == buffers.count`）后，`isAudioQueueStarted` 被置为 `false`；
- 当解复用器恢复读取并灌入新音频数据时，`shouldStart` 再次为 `true`。但由于 `isAnchorPtsSet` 仍为起播/拖拽时置下的 `true`，**重锚逻辑被直接拦截跳过**；
- `startPts` 依然保持着锁屏或休眠前的陈旧时间戳，而硬件声卡时钟 `currentPhysicalSampleTimeElapsedLocked()` 已单调累加了休眠与停顿期间的物理流逝；
- 导致 `currentAudioTime` 计算值与实际写入硬件队列的音频帧 PTS 彻底脱节，产生等同于 I/O 停顿物理时长的永久时间偏差。

#### 2.2 起播与 Seek 预冲刺双端门禁失衡 (Dual-Readiness Barrier 缺失)
- 4K 10-bit HEVC 视频关键帧数据量庞大（单个 I 帧及伴随 NALU 往往达到 500KB~2MB），在容器内与音频流交织距离较远；
- 在 `SilkPlayerEngine.performExactSeek` 中：
  1. 解复用器向后检索视频关键帧并循环读取最多 120 个 packet；
  2. 在外置盘机械寻道或 SMB RPC 往返延迟下，前 120 个包中解析到的有效音频包极少（不足 4 个 buffer，未达到起播门槛 `queued >= 4`）；
  3. `performExactSeek` 完成关键帧落地后，立即将 `clockState.isSeeking` 置为 `false`，视频渲染循环 `videoRenderLoop` 随即全速运转；
  4. 此时音频硬件队列尚未启动（`audio.hasAudioOutputStarted == false`），视频主时钟降级为本地系统墙上时钟（`wallClockStart`），视频帧开始按照绝对物理时间推进渲染；
  5. 数百毫秒后外置盘完成解复用并填满 4 个音频 buffer，音频硬件队列正式启动，`hasAudioOutputStarted` 突变为 `true`；
  6. 视频渲染循环的主时钟瞬间从已推进数百毫秒的系统墙上时钟强行切换回刚刚起步的 `audio.currentAudioTime`；
  7. 视频时钟差值 `diff = (pts - masterTime)` 瞬间产生 `+0.300s ~ +0.800s` 的正向跳变；
  8. 视频渲染循环进入 `while diff > 0.002` 的微秒等待，因单次最多等待 240ms 超时推出，导致视频连续多帧严重丢帧降速（类似慢动作），直到视频与音频被动拉扯对齐，造成强烈的卡顿与失步感知。

#### 2.3 音轨切换未联动文件指针微距重寻 (selectTrack 物理偏移)
- 在 `SilkPlayerEngine.selectTrack(id:mediaType:)` 中，切换音频轨时：
  ```swift
  demuxer.selectTrack(id: id, mediaType: mediaType)
  if mediaType == .audio, let aPar = demuxer.audioCodecParameters {
      let curTime = self.currentTime
      audioEngine.close()
      _ = audioEngine.open(codecParameters: aPar, timeBase: demuxer.audioTimeBase)
      audioEngine.notifySeek(targetTime: curTime)
      if isPlaying { audioEngine.play() }
  }
  ```
- **核心缺陷**：该逻辑仅重置了音频解码器与 AudioQueue，**完全没有通知底层的 FFmpeg `AVFormatContext` 重新定位物理文件读取位置**；
- 解复用器仍然停留在前一个音轨的流读取位置之后，导致新音轨解码到的首批 packet 并非位于 `curTime`，而是处于流中不可预测的物理偏移点，造成切换多音轨后的物理时延失步。

---

### 3. 多介质挂载环境特征矩阵分析

针对用户可能采用的不同挂载方式，其底层 I/O 特征与对播放引擎的冲击评估如下：

| 挂载类型 | 典型场景 | I/O 特征与延迟分布 | 播放引擎主要受挫点 |
| :--- | :--- | :--- | :--- |
| **直连外置移动硬盘 (USB/Type-C)** | ORICO/绿联等硬盘盒（SATA/NVMe） | 吞吐高（100~1000MB/s），但伴随硬盘休眠（APM Spin-down）唤醒延迟（2~4秒）及 USB 控制芯片队列抖动 | Seek 时触发物理盘起转，`av_read_frame` 瞬间阻塞 1~3 秒；极易触发音频队列 Starvation。 |
| **局域网网络存储 (SMB/CIFS)** | macOS Finder 挂载局域网 NAS 共享目录 | 单次 `fseek`/`fread` 受 SMB2/3 RPC 往返时延（RTT 1~10ms）与 Wi-Fi 抖动影响；无系统级预取缓存 | 4K HEVC 关键帧检索需频繁随机 seek，网络 I/O 抖动导致视频包到达不均，音频队列频繁断水。 |
| **网络文件系统 (NFS)** | 极客级局域网 NFSv4 挂载 | RPC 吞吐稳定，但在高并发或瞬时断连时呈阻塞式挂起 | 需具备严格的中断回调（`interrupt_callback`）与缓冲水位弹性熔断机制。 |
| **片头拖拽 Seek (Early Scrub)** | 播放初始 5~15 秒内拖拽进度条 | 容器元数据刚解析完毕，系统文件缓存尚未建立，解复用与 VideoToolbox 解码器处于冷启动状态 | 视频关键帧落地迅速但音频交织包尚未读足，极易触发视频先跑、音频晚起的时钟撕裂。 |

---

### 4. 修复方案设计与技术路径（极简微创原则）

为了防止“过度重构破坏现有稳定管线”，本修复方案严格奉行**定点微创（Minimal Invasive Surgery）**原则：绝对不重构正常的视频主渲染循环与成熟的快速 Scrub 解码逻辑，仅在断流恢复点与前端生命周期处注入针对性防护。

#### 4.1 前端切断诱发源：接入电源断言阻止闲置锁屏 (`PlayerCore.swift`)
- **根因切除**：彻底解决用户静置观看时 macOS 自动锁屏与外置硬盘 APM 停转休眠问题；
- **实现方案**：
  1. 在 `PlayerCore.play()` 时，申请系统活动断言：
     - 视频模式：`ProcessInfo.processInfo.beginActivity([.idleDisplaySleepDisabled, .userInitiated], reason: "SilkPlayer Video Playback")`；
     - 纯音频模式：`ProcessInfo.processInfo.beginActivity([.idleSystemSleepDisabled, .userInitiated], reason: "SilkPlayer Audio Playback")`；
  2. 在 `PlayerCore.pause()` / `stop()` 时即刻释放断言；
  3. 从根本上切断“播放中无人触碰 -> 自动锁屏黑屏 -> 硬盘休眠停转”的始发链条。

#### 4.2 内核引入饥饿状态机与隔离重锚 (`SilkAudioEngine.swift`)
- **原则**：100% 保留 commit `7cf51c8` 对 Seek pre-roll 重复赋值的保护，仅对“完全断流打空”的异常场景开放重锚；
- **实现方案**：
  1. 增加显式饥饿标识 `private var isStarved: Bool = false`；
  2. 当且仅当缓冲区全部打空（`freeBuffers.count == buffers.count`，即发生物理断流）时，置 `isStarved = true` 与 `isAudioQueueStarted = false`；
  3. 当新音频数据注满触发 `shouldStart` 时，执行条件判定：
     ```swift
     if !isAnchorPtsSet || isStarved {
         if let elapsed = currentPhysicalSampleTimeElapsedLocked() {
             startPts = pts - elapsed
         } else {
             startPts = pts
         }
         seekAnchorPts = pts
         isAnchorPtsSet = true
         isStarved = false
     }
     ```
  4. **零回归保证**：正常连续播放与正常 Seek 时 `isStarved` 恒为 `false`，完全走原有经过验证的高速通路；仅当遭遇休眠唤醒或外置盘严重卡顿时，才触发该自愈重锚逻辑，使声卡时钟与新帧 PTS 瞬间拉平。

#### 4.3 音轨切换强制微距 Seek 重定位 (`SilkPlayerEngine.swift`)
- 在 `selectTrack(id:mediaType:)` 切换音频轨时，强制调用 `self.requestSeek(to: self.currentTime, exact: true)`；
- 刷新底层 `AVFormatContext` 读取指针，确保新音轨物理对齐，仅在用户主动切音轨时触发一次，对正常回放零侵入。

---

### 5. 验收标准与测试矩阵

1. **外置磁盘 Seek 验证**：
   - 使用 USB 外置机械盘/移动 SSD 播放 4K 10-bit HEVC 片源；
   - 在片头 5 秒、片中各处连续执行 5 次拖拽跳转，要求音频与视频在 0.3 秒内同步出声出画，口型完全一致，无慢动作卡顿；
2. **多音轨无缝切换验证**：
   - 播放双音轨/多音轨片源，在播放过程中快速切换音轨，验证声音切换平滑且音画保持绝对同步；
   - 验证切换后播放器时间轴无不可逆漂移；
3. **全量自动化测试基线**：
   - 运行 `./scripts/run_tests.sh` 确保现存 54 项全量测试 100% 保持全绿通过。

---

### 6. 实施与闭环验证 (1.4.0)
- **SilkAudioEngine**: `isStarved` 饥饿状态机自愈重锚逻辑已实装并合并；
- **PlayerCore**: `ProcessInfo.processInfo.beginActivity([.idleDisplaySleepDisabled, .userInitiated])` 播放防休眠断言已接入；
- **SilkPlayerEngine**: 音轨切换强制微距 Seek 重定位已合入；
- **测试结果**: 自动化回归套件全量通过，外置存储播放 4K HEVC 拖拽音画失步与断流饥饿重锚问题已彻底闭环解决。

---

## ISSUE-010: 发布镜像动态链接库绝对路径泄露与 Intel 兼容加载头失配致外部机型闪退

### 1. 缺陷现象
- 用户在非编译机的外部 Mac（包括 Apple Silicon M 系列芯片与 Intel 架构机型）上下载并安装 1.4.0 初始发布镜像后，双击应用图标直接闪退，并弹出系统级错误弹窗：
  > “SilkPlayer”因为出现问题而无法打开。请与开发者联系，以确保 SilkPlayer 可以配合此 macOS 版本使用。你可能需要重新安装该应用程序……【忽略】【报告……】
- M 芯片用户反馈 arm64 安装包闪退，而转译运行 x86_64 安装包却能正常打开，造成“两个架构包搞反”的严重体验困扰；老款 Intel 机型（如 MBP 2018 macOS 15）同样无法打开。

### 2. 根因分析
1. **arm64 动态库硬编码绝对路径**：
   - 早期打包的 `Libavcodec.framework` 等依赖库内，`LC_LOAD_DYLIB` 记录了编译宿主机的物理磁盘路径 `/Volumes/2T/SilkPlayer_LGPL_Build/install/lib/...`，未清洗为 `@rpath` 相对寻址；
   - 外部机器因无此路径，`dyld` 动态加载失败直接触发 `dyld_fatal_error` 终止进程；而编译机物理存在该路径，本地测试时直接命中，造成“测试通过”的严重假象。
2. **双架构最低系统基线（macOS 14.0+）对齐与文档口径失配**：
   - SilkPlayer 强依赖 Swift 6 原生 Observation 响应式框架（macOS 14.0+），双架构编译参数统一对齐 `--triple "${ARCH}-apple-macosx14.0"`；此前移交文档曾误写“minos 12.0”，导致对老旧系统兼容范围产生虚假预期。
3. **打包脚本缺少深度物理断言与双重校验门禁**：
   - 打包脚本此前仅简单通过 grep 拦截特定目录，未强制白名单判定非系统库 100% `@rpath` 化；
   - 挂载 DMG 仅验证了 `.app` 目录存在，未再次复核挂载介质内部二进制依赖；
   - 缺少对 GitHub Releases 线上已发布资产与本地 DMG 的自动 SHA-256 校验链。

### 3. 修复措施与闭环规范
1. **底层动态库彻底清洗与重定位**：
   - 使用 `install_name_tool` 对所有 XCFramework 内部依赖库重构，全面绑定为 `@rpath` 相对寻址；
   - 统一明确双架构物理最低系统基准为 macOS 14.0。
2. **打包脚本合入刚性门禁断言 (`package_app.sh`)**：
   - 引入动态依赖白名单审计函数 `audit_bundle_dependencies`：凡非系统框架（非 `/System/Library/`、`/usr/lib/`）且未以 `@rpath/` 开头，直接 `exit 1` 熔断中止；
   - DMG 制作完成后，自动挂载并对其内部的 `.app` 再次执行全量依赖审计与深度代码签名复核；
   - 打包末尾自动输出本地 DMG 的 SHA-256 校验码。
3. **新增发布资产自动化校验脚本 (`scripts/verify_release_asset.sh`)**：
   - 自动拉取 GitHub Releases 资产元数据（`digest`），与本地构建产物及桌面产物逐项比对 SHA-256，确保 100% 对齐。
4. **发布版本缓存规避**：
   - 修复后的发布镜像追加 `-fix` 标识，避免 GitHub Fastly CDN 与浏览器本地缓存继续分发旧有错误文件。
5. **纪律升格**：
   - 升格为 `AI_HANDOFF_INSTRUCTION.md` 之【铁律 5：发版打包物理隔离断言与动态库自闭环校验纪律】。

### 4. 落地销项记录
- **落地版本**: **1.4.0-fix**
- **落地验证**: 双架构所有嵌入二进制依赖库经 `install_name_tool` 100% `@rpath` 化并完成签名；`package_app.sh` 接入依赖路径白名单审计刚性门禁；`verify_release_asset.sh` 线上与本地 DMG SHA-256 达成 100% MATCH 对齐；外部机型双架构冷启动运行闪退问题彻底闭环。

---

## ISSUE-011: 音频模式下手动调整播放窗口尺寸引起边框弹跳与高频振荡抖动

### 1. 缺陷现象
- 在纯音频播放模式下（播放 MP3、FLAC、APE、WAV 等无视频轨媒体），用户尝试通过鼠标手动拖拽调整播放窗口尺寸时，发生剧烈的边框弹跳与高频抽搐抖动：
  1. **单向边框拖拽**：纯水平拉拽左/右边框，或纯垂直拉拽上/下边框时，窗口在用户提议的目标尺寸与基准尺寸之间以 60Hz/120Hz 极高频率反复横跳（交替振荡）；
  2. **四角边框拖拽**：在对角线方向拖拽时，只要位移在水平与垂直轴产生微小速率不均，窗口尺寸会在宽度驱动与高度驱动之间突变跳跃；
  3. 用户主观感知窗口边缘“卡死、抗拒拉伸、剧烈抽搐”。

### 2. 根因分析
1. **未对 `window.inLiveResize` 实时交互态解耦**：
   - 在 [`PlayerWindowManager.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerWindowManager.swift#L830-L848) 的 `PlayerWindowDelegate.windowWillResize(_:to:)` 中，纯音频分支（第 831 行）置于通用 `if window.inLiveResize` 之前；
   - 视频播放模式在实时拖拽中放行双轴尺寸提议，仅作安全范围钳制；而音频模式在每一帧拖拽回调中均强行介入 `1:1` 等比正方形重算（`NSSize(width: round(targetSide), height: round(targetSide))`）。
2. **单向拖拽时的 Delta 竞争死循环 (交替振荡)**：
   - 当用户单向拉拽（如水平右边框）时，AppKit 传入的 `frameSize` 提议仅宽度递增，高度保持初始值 $H_0$；
   - **奇数帧**：当前窗口尺寸为 $(W_0, H_0)$，鼠标拉到 $W_1$。计算得 `deltaW = |W_1 - W_0|`，`deltaH = 0`。因 `deltaW > deltaH`，判定宽度占优，窗口被拉大至 $(W_1, W_1)$；
   - **偶数帧**：当前窗口变为 $(W_1, W_1)$，鼠标微动至 $W_2$。AppKit 提议仍为 $(W_2, H_0)$。此时 `deltaW = |W_2 - W_1|`（微小），而 `deltaH = |H_0 - W_1|`（显著更大）。条件 `deltaH > deltaW && deltaH > 1.0` 命中，算法误判为高度占优，强制选用 $H_0$ 作为目标边长，窗口瞬时坍塌回 $(H_0, H_0)$；
   - 导致窗口在拉大与坍塌之间死循环交替震荡，形成肉眼可见的高频高振幅抖动。
3. **渲染层具备自适应能力，无强加正方形约束的物理必要性**：
   - [`AudioArtworkView.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/AudioArtworkView.swift#L24-L40) 基于 `GeometryReader` 动态计算安全边距，封面与唱片均采用 `.aspectRatio(contentMode: .fit)` 居中渲染；
   - 无论窗口处于正方形或长方形，画面均能自适应居中，无画面拉伸或溢出风险。

### 3. 落地修复方案 (1.5.0 已实现)
1. **实时交互与静态规整解耦**：
   - 在 `PlayerWindowDelegate.windowWillResize` 中，当 `window.inLiveResize == true` 时，顺应用户鼠标指针轨迹放行双轴尺寸提议，阻断单向拖拽与等比正方形反馈回路计算冲突；
   - 严格保留 `minAudioSize = 380`（最小边长）与屏幕最大可用工作区钳制，彻底消除几何死锁与高频振荡抖动；
2. **平滑对齐与最大化保持**：
   - 非实时交互（程序化重算与初始尺寸）严格维持 1:1 正方形对齐与 520x520 居中规格；
   - 渲染层 `AudioArtworkView` 原生具备 `GeometryReader` 动态适配与 `.aspectRatio(contentMode: .fit)`，黑胶唱片与光晕始终居中自然渲染。

---

## ISSUE-012: 前置图钉浮动层级导致全屏请求被系统静默抛弃与状态机永久死锁

### 1. 缺陷现象
- 用户在特定时序操作下（如开启右上角图钉置顶 `keepWindowOnTop`，或在置顶状态下拉小窗口后），双击播放画面尝试进入全屏无响应；
- 此后全屏子系统陷入完全瘫痪状态：
  1. 双击播放界面：无任何响应；
  2. 点击右下角全屏按钮：无任何响应；
  3. 在界面上取消图钉置顶后再试：仍然无响应；
  4. 键盘快捷键 F / 回车：均无响应；
  5. 左上角绿色红绿灯按钮铺满最大化保持正常；
  6. 若图钉保持开启状态退出并重启播放器，双击画面依然失效无法全屏；只有在取消图钉置顶并退出后重新启动，双击全屏功能方能完全恢复。

### 2. 根因分析
1. **macOS Dock 全屏调度中心与浮动层级的底层架构冲突**：
   - 开启前置图钉后，播放器窗口底层被设为 `window.level = .floating`（`kCGFloatingWindowLevel = 3`）；
   - 在 macOS WindowServer 与 Dock 全屏调度服务（`com.apple.dock.fullscreen`）规范中，只有普通标准层级窗口（`kCGNormalWindowLevel = 0`）才拥有开辟独立 Space 全屏的权限；浮动层级窗口被系统定义为悬浮于 Space 之上的工具浮层（HUD/Palette），Dock 严禁其分配独立 Space；
   - 处于 `.floating` 时调用 `window.toggleFullScreen(nil)`，Dock 直接在系统底层静默丢弃该请求，既不启动动画，也绝不回传任何 Delegate 通知。
2. **抢先置位与缺少看门狗自愈机制 (Watchdog Missing)**：
   - 在 [`PlayerCore.swift:1197-1206`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerCore.swift#L1197-L1206) 的 `toggleFullscreen()` 中，发起系统调用前同步抢先将 `isFullscreenTransitioning` 置为 `true`；
   - 因 Dock 静默抛弃转场，`windowDidEnterFullScreen` 等回调永远无法触发，`isFullscreenTransitioning` 永久死锁在 `true`；
   - 后续所有全屏入口被首行 `guard !isFullscreenTransitioning else { return }` 静默拦截；
   - 若图钉开启，冷启动挂载窗口时直接继承 `.floating`，导致重启后依然被系统拦截；只有取消图钉后重启，窗口以 `.normal` 初始化且内存重置，全屏才得以恢复。

### 3. 落地修复方案 (1.5.0 已实现)
1. **底层渲染视图鼠标穿透 (Metal Render View HitTest Pass-Through)**：
   - 闭源内核 `SilkMetalRenderView.swift` 与前端 `SilkCoreKitMock.swift` 覆写 `hitTest(_:) -> NSView? { return nil }`，彻底避免内部 Metal 视图拦截鼠标事件，确保所有击键稳定直通外层容器 `MetalPlayerContainerView`；
2. **WindowServer 平铺约束即时重刷与能力集恢复 (WindowServer Tiling Constraints & Collection Behavior)**：
   - 在 `PlayerWindowManager.applyAlwaysOnTop(_:)` 中，取消置顶时显式剥离 `.fullScreenAuxiliary` 并重新注入 `[.fullScreenPrimary, .fullScreenAllowsTiling]`；
   - 借助反射调用私有方法 `_doUpdateTilingConstraintsImmediately`，强制 WindowServer 立即刷新因浮动层级拉伸所缓存的脏约束；
3. **状态机看门狗早期自愈机制 (Early Watchdog Self-Healing)**：
   - 在 `PlayerCore.toggleFullscreen()` 中补充 0.18s 快速看门狗，若 WindowServer 因瞬时原因未通知 `windowWillEnterFullScreen`，立即解除 `isFullscreenTransitioning` 状态锁，杜绝 0.8s 伪死锁阻断后续双击；
4. **窗口级双击直通监听器与时间戳去重 (Window-Level Double-Click Monitor & Timestamp Deduplication)**：
   - 在 `VideoView.swift` 中为 `MetalPlayerContainerView` 安装 `NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown])`；
   - 严格排除四周 8pt 原生拉伸手柄、实体 `NSControl` 控件、展开的抽屉以及 HUD 关键按钮/滑块热区；
   - 兼容系统标准 `clickCount >= 2` 与微位移时间差（$\le 0.35s$、$\le 12.0pt$）双击手势，并使用 `0.20s` 时间戳去重保护，彻底消除 NSHostingView 透明空白区对双击事件的拆散与遮蔽；
5. **置顶状态拦截与显式 OSD 提示 (Pinned Interception with OSD Prompt)**：
   - 置顶状态下双击画面直接拦截，弹出居中 OSD 提示：`解除窗口置顶启用全屏`，不向 AppKit / Dock 发起转场，不置位 `isFullscreenTransitioning`。

### 4. 发版说明与时序备注
- **更新说明统一归口**：下个版本（1.5.0）对外更新说明中统一定稿记录为：“修复播放窗口交互bug”；
- **测试验证**：60 项自动化回归测试 100% 通过；实机“开启置顶 -> 手动拉伸窗口 -> 取消置顶 -> 快速双击画面全屏”全链路交互验收通过。

---

## ISSUE-013: 铺满最大化模式下按 Esc 键误触发退出播放而非缩回原窗口尺寸

### 1. 缺陷现象
- 当播放窗口处于**铺满最大化模式**（通过双击顶栏或点击绿色红绿灯按钮铺满屏幕可用工作区）时，按下键盘 `Esc` 键；
- **预期行为**：与双击红绿灯按钮或双击顶栏行为 100% 等价一致，平滑退出最大化，缩回原本的普通窗口尺寸，播放无缝继续；
- **实际行为**：当前按下 `Esc` 键直接触发了退出播放（等同于点击右上角 X 号关闭按钮），当前播放的视频被关闭并回到空白主页，严重破坏了用户的观影流。

### 2. 根因分析
1. **按键分级响应链条缺失中间层判定**：
   - 在 [`PlayerCore.swift:1550-1558`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerCore.swift#L1550-L1558) 的键盘事件处理中：
     ```swift
     case 53: // Escape
         if isPlaylistDrawerVisible || isInspectorVisible {
             isPlaylistDrawerVisible = false
             isInspectorVisible = false
         } else if isFullscreen {
             toggleFullscreen()
         } else {
             onEscapePressed?()
         }
         return nil
     ```
   - 该响应链条中只有两层保护：
     1. 第一层：关闭抽屉与属性面板；
     2. 第二层：退出原生 Space 全屏（`isFullscreen` 为 `true` 时）；
   - **完全缺失了“铺满最大化状态（Maximized）”的拦截分支**；
2. **底层降级直通终止播放回调**：
   - 在铺满最大化模式下，窗口虽占据了整个屏幕可用工作区，但因其属于窗口化平铺而非 macOS 独立 Space 全屏，`isFullscreen` 严格为 `false`；
   - 导致按键直接穿透进入 `else` 分支触发 `onEscapePressed?()`；
   - 而在 [`AppShellView.swift:325-327`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/AppShellView.swift#L325-L327) 中，`player.onEscapePressed` 直接绑定了 `stopPlayback()`，导致整场播放被直接销毁并退回主页。

### 3. 落地修复方案 (1.5.0 已实现)
1. **建立四级按键响应责任链**：
   - **层级 1 (抽屉/面板闭合优先)**: `isPlaylistDrawerVisible || isInspectorVisible` -> 关闭抽屉与面板，保持当前窗口与播放；
   - **层级 2 (原生 Space 全屏退出优先)**: `isFullscreen == true` -> 调用 `toggleFullscreen()` 退出独立全屏 Space；
   - **层级 3 (铺满最大化尺寸还原优先 · 核心补齐)**:
     - 判定窗口处于最大化状态（`windowDelegate.isMaximized(for: window) == true`）；
     - 调用 `windowDelegate.toggleMaximize(window: window)`，平滑缩回最大化前记录的 `savedPreZoomFrame`（原本普通尺寸），播放不中断；
   - **层级 4 (普通窗口退出播放基态)**: 处于常规普通窗口状态时 -> 触发 `onEscapePressed?()` 执行退出播放返回主页。

### 4. 发版说明与时序备注
- **更新说明统一归口**：下个版本（1.5.0）对外更新说明中统一定稿记录为：“修复播放窗口交互bug”；
- **时序纪律**：随 1.5.0 整体版本发布统一验收与发布，不得单点扰乱发布节奏。

---

## 交互与系统行为规范确认: macOS 原生平铺分屏 (Window Tiling) 拖拽解除与尺寸还原机制

### 1. 行为现象
- 在 macOS 15+（Sequoia 及更新版本）环境下，用户将 SilkPlayer 窗口拖放至屏幕左侧或右侧边缘不松手时，系统触发原生分屏平铺（Window Tiling），播放器自适应吸附于半屏；
- 分屏生效后，若用户按住标题栏/视口将播放窗口向屏幕中央（或离开边缘触发区）拖拽时，窗口尺寸会瞬间发生改变（缩小或还原为之前的尺寸）。

### 2. 系统底层机制查实与行业惯例对照

#### 2.1 macOS WindowServer 系统级解除平铺 (Untile) 机制
- **平铺状态属于受约束的临时布局**：在 macOS 现代窗口管理架构中，将窗口拖拽至边缘所形成的分屏并非永久固化尺寸，而是由系统 WindowServer 统一托管的临时布局槽位（Tile Slot）；
- **拖离边缘即触发“解除平铺 (Untile)”**：当用户拖动窗口离开边缘停靠区时，系统判定用户意图为“结束分屏，重回自由浮动窗口”；
- **分屏前尺寸记忆与自动还原 (Pre-tile Frame Restore)**：macOS WindowServer 会在解除平铺的瞬间，自动将窗口 Frame 恢复为该窗口在**进入分屏之前的原始自由尺寸**。这一机制由系统内核级 WindowServer 主导，在 Safari、访达、文本编辑、QuickTime Player 等全部原生与遵循 AppKit 规范的第三方 App 中行为 100% 统一。若系统不执行此还原，窗口在被拖回中央后将保持半屏极端宽高比悬浮在屏幕正中，严重破坏自由视窗布局体验。

#### 2.2 视频播放器维度的行业惯例与画面比例保护
- **普通文档类 App vs 视频播放器**：普通文本/网页类应用（如 Safari）窗口可任意拉伸，页面会自动重新排版；而视频播放器承载着固定物理比例的视频内容（如 16:9、2.35:1、4:3 等）；
- **分屏时的自适应适配**：SilkPlayer 在 `PlayerWindowDelegate.isTilingOrSnapSize` 中实现了播放器专用的视频等比适配，分屏时根据视频比例自动收缩无用黑边高度并垂直居中，避免产生巨幅留白；
- **拖出中央时的等比回退保护**：当从分屏拖回中央时，窗口一方面受 macOS 原生机制驱动恢复分屏前的自由尺寸，另一方面由播放器窗口委托（`windowWillResize`）继续严格锁定视频的有效宽高比与最小安全尺寸（640×360），避免画面拉伸变形与极端视口失真。

### 3. 查实验收结论
- **明确结论**：**此表现并非 Bug，而是 100% 符合 macOS 系统原生设计规范（Apple HIG Window Tiling Specification）与专业视频播放器行业标准的正常交互惯例。**
- **当前状态**：**非缺陷 / 规范确认**（无需变更任何底层播放与窗口代码）。

---

## ISSUE-014: 自动化测试进程强行抢占系统焦点导致前台播放视窗失焦闪烁

### 1. 缺陷现象
- 当用户在本机使用 SilkPlayer 正常观影或播放音视频时，若后台触发自动化测试（如接手状态检查或运行 `./scripts/run_tests.sh`），前台正在播放的视窗会出现瞬间的失焦（按钮变灰、边框阴影减弱、HUD 闪烁）随后重新激活，产生明显的“视窗刷新/闪烁”干扰；本地跑测连续执行两轮测试时会连续闪烁两次。

### 2. 根因剖析
- **Test 15 单窗口文件调度测试无条件抢焦**：`PlayerWindowManager.openExternalFiles` 末尾无条件调用了 `NSApp?.activate(ignoringOtherApps: true)`，强制向 WindowServer 申请抢占全局焦点，剥夺了前台播放进程的 Key Window 状态；
- **用例 5 全屏流转测试强行置前虚拟窗口**：`GeometryAndTransformTests.testPinResizeUnpinFullscreenFlow` 中调用了 `player.toggleFullscreen()`，其内部触发了 `window.makeKeyAndOrderFront(nil)`，将测试生成的虚拟临时窗口推至 WindowServer 窗口栈顶层。

### 3. 修复方案设计
1. **测试态静默判定**：在 `openExternalFiles` 与 `toggleFullscreen` 的窗口激活和置前逻辑前，增加 `isTesting` 检查（检查 `XCTestCase` 或测试环境变量）；
2. **测试环境下跳过抢焦**：当处于测试态时，跳过 `NSApp.activate` 与 `makeKeyAndOrderFront`，仅保留数据状态与管线逻辑验证，杜绝向 WindowServer 发送全局抢焦指令；
3. **验收标准**：后台执行 `run_tests.sh` 时，前台运行中的 SilkPlayer 窗口零失焦、零闪烁、零视觉感知。

### 4. 修复与销项验证 (已在 1.6.0 落地销项)
- **落地文件**：`PlayerWindowManager.swift`、`PlayerCore.swift`、`AppShellView.swift`
- **实施效果**：在 `openExternalFiles`、`requestNewWindow`、`openSettings` 与 `toggleFullscreen` 中增加 `PlayerWindowManager.isRunningTests` 判定。测试环境下跳过 `NSApp.activate` 与 `window.makeKeyAndOrderFront`。经实机自动化跑测验证，后台连续两轮运行测试期间，前台播放器视窗保持持续置顶播放，零焦点剥夺、零闪烁失焦。

---

## ISSUE-015: 音乐模式顶栏右上角按钮精简与提示重叠遮挡问题

### 1. 现象与交互确认
- 原记录将 `xmark` 关闭按钮点击后停止音乐并切回 `640×360` 空闲主窗口 (`EmptyPlaybackView`) 视作异常；经与用户确认，该行为是有意保留的“快速退出音乐播放并切回影视入口”路径，与左上角原生红灯（关闭整个窗口）职责不同，应予保留；
- 真正需调整的问题集中在三按钮本身：
  1. `info.circle`（媒体属性）按钮在音乐模式下信息冗余（核心格式规格已展示在 `heroCard` 右侧）且抽屉在收起态高度不足；
  2. 点击 `pin`（置顶）按钮触发 `player.showOSD(...)` 会在 `padding(.top, 58)` 位置弹出居中胶囊，长歌名时遮挡标题文本；
  3. `MusicCircleIconButton` 挂载的 `.hudTooltip(..., edge: .bottom)` 在悬停 `0.2s` 后固定向下偏移 `34 pt`，与下方 `heroCard` 右侧的音频格式胶囊直接重叠。

### 2. 代码定位与落地修复
- [`MusicModeView.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/MusicModeView.swift#L273-L296):
  - 移除 `info.circle` 媒体属性按钮（菜单 `Cmd+I` 与快捷键 `I` 仍保留作为备用），右上角精简为置顶 (`pin`) 与关闭 (`xmark`) 两枚按钮；
  - 保留 `xmark` 调用 `onClosePlayback()` 返回 `640×360` 空闲主页以便快速切入视频播放；
  - 移除点击置顶按钮时的 `player.showOSD(...)` 调用，直接通过按钮自身的 `pin` / `pin.fill` 高亮状态反馈置顶状态；
- [`MusicModeView.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/MusicModeView.swift#L1377-L1408):
  - 移除 `MusicCircleIconButton` 上的 `.hudTooltip(...)` 与 `.help(...)`，保留 `.accessibilityLabel(accessibilityTitle)`，消除悬停提示对下方音频格式胶囊的任何重叠遮挡。

### 3. 解锁桌面实机验证
- 悬停置顶按钮 `0.6s` 无浮动提示压住 `WAV · 44.1 kHz / 16-bit` 胶囊；点击置顶后窗口层级从 `0` 切换为 `3`（置顶高亮开启）且无居中 OSD 遮挡歌名；点击 `xmark` 按钮平滑停播并切回 `640×360` `EmptyPlaybackView`。

---

## ISSUE-016: 音乐模式收起态退出后保存 `228pt` 高度及锁屏期实机复测缺口

### 1. 根因定位
- 在桌面运行态下，音乐模式收起态窗口高度本身已稳定在 `614×224 pt`（`AppShellView.rootMinHeight = 140.0`）；
- 导致退出落盘变成 `228 pt` 的根因是 [`AppDelegate.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/AppDelegate.swift#L69-L92)（`applicationShouldTerminate` 与 `applicationWillTerminate`）及 [`PlayerWindowManager.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerWindowManager.swift#L1668-L1677)（`windowWillClose`）在退出时调用了无参 `player.stop()`（默认 `resetUI: true, preserveAudioMode: false`）；
- 该调用在窗口尚未销毁并执行 `NSWindow` 位置持久化前，将 `player.isAudioOnly` 置回 `false`，使 [`AppShellView.rootMinHeight`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/AppShellView.swift#L48-L57) 从 `140.0` 跳变回 `200.0`，叠加 `.hiddenTitleBar` 顶部安全区 `28 pt`（`200 + 28 = 228 pt`）把退出中的窗口向下撑高 `4 pt` 后写入 `NSWindow Frame playerWindow-AppWindow-1`。

### 2. 修复与实机验收结果
- [`AppDelegate.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/AppDelegate.swift#L69-L92) 与 [`PlayerWindowManager.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerWindowManager.swift#L1668-L1677) 改为调用 `player.stop(resetUI: false, preserveAudioMode: true)`，在退出/关窗时停播引擎并保存进度，同时保留音频窗口几何状态与约束；
- [`MusicModeTests.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Tests/SilkPlayerTests/MusicModeTests.swift#L762-L784) 补充 `NSWindow(614×224)` 断言，验证 `stop(resetUI: false, preserveAudioMode: true)` 保持 `minSize.height == 224` 与 `frame.height == 224`；
- 解锁桌面 `/Applications/SilkPlayer.app` 实机复测全部通过：
  1. 收起态（`614×224`）与展开态（`614×500`）均无顶部 `4 pt` 透明缝隙，`MusicQueueBorderNotch` 压线居中；
  2. 从左侧空白边距拖拽窗口成功位移（`1069,431 -> 1116,459`），从底部 `6 pt` 边缘向下拉伸触发磁吸展开至 `614×500` 且未弹出尺寸比例 HUD；
  3. 音乐模式进度条悬停不弹出视频缩略图预览；`Cmd+L` 收回 `614×224` 后正常退出，实测 `defaults read com.silkplayer.SilkPlayer "NSWindow Frame playerWindow-AppWindow-1"` 稳定落盘为 `1116 469 614 224 0 0 2752 1122`；
  4. 视频模式回归正常：进度条悬停显示缩略图预览卡片，边缘实时拖拽显示 `1350 × 759 | 16:9` 尺寸比例 HUD。

---

## ISSUE-017: 音乐模式快速拖拽窗口与光标分离（及视频模式/主界面起手快甩偏移优化）

### 1. 缺陷现象
- **音乐模式 (`1.7.0-music-preview`)**：使用鼠标或触控板快速拖动音乐模式窗口时，窗口移动明显滞后于硬件光标，光标会脱离抓手位置，靠近屏幕四边时还会被硬截停导致与光标分离。
- **视频模式与空载主界面**：持续快速拖动过程中窗口与光标同步跟手，但在极快起手甩动时，超越启动防抖阈值前已产生的初始位移不会补回，窗口会带着一段固定抓点偏移跟随移动。

### 2. 根因分析
1. **音乐模式绕过 `WindowServer` 原生拖拽**：
   - [`MusicDragCanvasNSView`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/MusicModeView.swift#L2051-L2079) 为避免触发 macOS 贴边/顶栏平铺最大化手势，将 `mouseDownCanMoveWindow` 设为 `false`，改在 `mouseDragged` 中手动读取 `NSEvent.mouseLocation` 并调用 `window.setFrameOrigin(clamped)`。
   - 手动 `setFrameOrigin` 依赖 App 主线程事件分发与核心动画/毛玻璃背景（`VisualEffectView`、`.glassEffect`）重绘提交，无法达到 `WindowServer` 硬件级光标同步频率；同时 `clampedWindowOrigin` 将单屏窗口四边硬锁死在 `visibleFrame` 内，进一步造成甩向边界时光标脱手。
2. **视频模式与空载主界面向 `performDrag(with:)` 传入滞后事件**：
   - [`MetalPlayerContainerView`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/VideoView.swift#L651-L685)（`> 8.0pt` 防抖）与 [`WindowDragCanvasView`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/EmptyPlaybackView.swift#L257-L276)（`> 3.0pt` 防抖）在跨过阈值后直接把当时的 `.leftMouseDragged` 事件传入 `window.performDrag(with:)`，而非 `NSWindow.h` 规范要求的原始 `.leftMouseDown` 事件，导致起手跨越阈值前的前置位移形成固定抓点偏移。

### 3. 预览版修复方案与根治落地
1. **音乐模式改用高优先级 `.eventTracking` 本地追踪拖拽（彻底脱离 `WindowManager` 并消除旧版滞后）**：
   - 在 [`PlayerCore+WindowGeometry.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/PlayerCore+WindowGeometry.swift#L335-L426) 将 `MusicWindowDragCoordinator` 从 `window.performDrag(with:)` + 临时 `.resizable` 锁重构为 `beginDrag(on:with:)` 同步事件追踪循环：
     - 拖拽全程运行在 `window.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: NSEvent.foreverDuration, mode: .eventTracking)` 中，并在期间关闭 `NSEvent.isMouseCoalescingEnabled`（`defer` 严格还原），在每次更新前清空队列中积压的拖拽/抬起事件并读取实时 `NSEvent.mouseLocation`；
     - 使用 `CATransaction.setDisableActions(true)` + 原生 `window.setFrameOrigin(...)`，移除原先把四边硬锁死在 `visibleFrame` 内的 `clampedWindowOrigin`（由 AppKit 原生多屏边界与菜单栏顶界约束自然接管），同时在 [`PlayerWindowManager.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerWindowManager.swift#L188-L194) 的 `didChangeScreenNotification` 监听中跳过拖拽期重排并延迟到松手后按新屏幕宽度适配；
     - 因不再调用 `window.performDrag(with:)`，音乐模式拖拽过程 100% 不经过 `WindowServer`/`WindowManager` 平铺状态机，彻底消除左右贴边平铺（`tilingPosition: 5/6`）与顶部 Fill（`tilingPosition: 9`）的触发途径。
   - [`MusicDragCanvasNSView`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/MusicModeView.swift#L2051-L2076) 在 `mouseDown` 直接调用 `MusicWindowDragCoordinator.shared.beginDrag(on: window, with: event)`。
2. **视频模式与空载主界面保留原 `mouseDown` 事件驱动的 `performDrag(with:)`**：
   - [`MetalPlayerContainerView`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/VideoView.swift#L527-L690) 与 [`WindowDragCanvasView`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/EmptyPlaybackView.swift#L232-L279) 保留点击/双击防抖阈值并在 `mouseDown` 缓存 `pendingDragMouseDownEvent`，跨过阈值后将原始 `mouseDown` 事件传入 `window.performDrag(with:)`，消除快甩起手抓点偏移并保留视频/空载窗口的原生系统平铺能力；已登记待同步合入 `1.7.0` 正式版（`main` 分支）。
3. **单元测试补充**：
   - [`MusicModeTests.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Tests/SilkPlayerTests/MusicModeTests.swift#L1174-L1242) 新增 `testMusicWindowDragCoordinatorTranslatesOriginAndAppliesMoveWithoutTiling` 与 `testPurgeSavedWindowFrameAutosaveRemovesAllPlayerWindowKeys`。

### 4. `1.7.0` 正式版合入备忘 (Target Carryover for `1.7.0` Mainline)
- **当前状态**：上述音乐模式与视频/主界面拖拽修复均已在独立预览分支 `feature/music-mode-revamp`（`1.7.0-music-preview`）完成编码并通过单测；
- **待 `1.7.0` 正式版（`main` 分支）执行事项**：
  1. 在推进 `1.7.0` 主线版本发布时，将 [`VideoView.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/VideoView.swift)（`MetalPlayerContainerView.pendingDragMouseDownEvent`）与 [`EmptyPlaybackView.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/EmptyPlaybackView.swift)（`WindowDragCanvasView.pendingDragMouseDownEvent`）向 `window.performDrag(with:)` 传递原始 `mouseDown` 事件的优化同步合入 `main` 分支并写入 `1.7.0` 发版说明；
  2. `MusicWindowDragCoordinator` 随独立预览分支 `feature/music-mode-revamp` 冻结归档，待 `2.0.0` 音乐模式正式合并发版时一并交付。

---

## ISSUE-018: 冷启动被 `WindowGroup` 桌面平铺状态 (`tilingPosition: 9`) 恢复为铺满屏尺寸

### 1. 缺陷现象
- 关闭应用后冷启动进入空载主页，窗口未按默认 `960 × 540` 居中展示，而是直接铺满整个可用工作区（`0 95 2752 1027`），视觉上等同于全屏。

### 2. 根因分析
1. **SwiftUI `WindowGroup` 自动持久化与恢复桌面 Fill 状态**：
   - `NSWindow Frame playerWindow-AppWindow-1` 中持久化了 macOS 桌面窗口平铺的“填充（Fill）”状态：`{"tilingState":{"tilingPosition":9,"normalizedSize":1,"untiledFrame":"{{1330, 619}, {614, 224}}"}}`（伴随系统 `EnableTiledWindowMargins = 0` 与无标题栏配置）；
   - [`AppShellView.handleWindowAcquired`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/AppShellView.swift#L489-L556) 在 [`WindowObserverView.viewDidMoveToWindow()`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerWindowManager.swift#L772-L781) 调度的单次 `DispatchQueue.main.async` 中设置 `960 × 540`，但早于 SwiftUI 窗口呈现与持久化状态恢复完成前就被 `NSWindow Frame` 恢复覆盖，且 `window.setFrame` 自身不会剥离描述符中的 `tilingState`。
2. **`performDrag(with:)` 在 `WindowManager` 下无法通过公开属性禁用桌面左右/顶部平铺**：
   - 本机 `macOS` 交叉验证确认，只要音乐模式仍调用 `window.performDrag(with:)`，即便禁用 `.resizable`、锁定 `minSize == maxSize` 并调用 `_doUpdateTilingConstraintsImmediately`，`_windowManagerAware` 仍为 `1` 且 `_zoomLeft:`/`_zoomRight:` 仍保持可触发状态，松手瞬间恢复 `.resizable` 亦会重新放行 `_zoomFill:`。

### 3. 修复方案
- **从源头切断音乐模式对 `WindowManager` 的平铺入口**：[`MusicWindowDragCoordinator`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/PlayerCore+WindowGeometry.swift#L335-L426) 改用 `.eventTracking` 本地追踪拖窗，不再调用 `window.performDrag(with:)`；
- **全窗口冷启动持久化隔离（防止视频/空载模式平铺残留）**：[`SilkPlayerApp.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/SilkPlayerApp.swift#L9-L38)、[`AppShellView.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/AppShellView.swift#L489-L556)、[`PlayerWindowManager.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerWindowManager.swift#L1737-L1751) 与 [`AppDelegate.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/AppDelegate.swift#L69-L97) 在启动、窗口挂载、关窗与退出时统一调用 `SilkPlayerApp.purgeSavedWindowFrameAutosave()` 清除所有 `NSWindow Frame playerWindow-*` 键，置 `window.isRestorable = false` 与 `window.setFrameAutosaveName("")` 断开 SwiftUI 自动恢复，并在首次窗口呈现后复核 `960 × 540` 居中帧。

### 4. `1.7.0` 正式版合入备忘 (Target Carryover for `1.7.0` Mainline)
- **待 `1.7.0` 正式版（`main` 分支）比对合入事项**：
  1. 将全窗口冷启动持久化隔离（`SilkPlayerApp.purgeSavedWindowFrameAutosave()`、`AppShellView.handleWindowAcquired` 的 `isRestorable = false` / `setFrameAutosaveName("")` / 首次呈现 `960 × 540` 居中复核、`PlayerWindowDelegate.windowWillClose` 与 `AppDelegate` 退出清理）同步合入 `main` 分支，防止视频或空载模式手动平铺后冷启动异常铺满屏；
  2. 音乐模式专属的 `MusicWindowDragCoordinator` 保持随 `feature/music-mode-revamp` 冻结至 `2.0.0` 再并入。

---

## ISSUE-019: 竖屏/极窄窗口（`.minimal` 档）底栏音量按钮未隐藏导致与“下一首”按钮重叠冲突

### 1. 缺陷现象
- 打开竖屏视频（或手动将视频窗口收窄至 `< 480 pt`，触发 [`HUDLayoutTier.minimal`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerHUDView.swift#L6-L22)）时，底部控制栏右侧的音量调节按钮（[`HUDVolumeSlider`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/HUD/HUDVolumeSlider.swift#L5-L45)）仍处于显示状态，与居中控制组中的“下一首”（`forward.end.fill`）按钮发生水平空间碰撞与视觉重叠。

### 2. 根因分析
1. **`.minimal` 档位缺失音量控件隐藏条件**：
   - 在 [`PlayerHUDView.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerHUDView.swift#L37-L41) 中，`HUDLayoutTier.showsVolumeSlider(isAudioOnly:)` 未对 `self == .minimal` 返回 `false`（在 `feature/v1.6.0` 为 `!isAudioOnly`，在当前分支为 `true`）。
2. **三栏 `ZStack` 居中叠放导致右翼向左越界**：
   - [`bottomControls`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerHUDView.swift#L409-L428) 使用 `ZStack` 将绝对居中的 `centerControls` 与 `HStack { leftWingControls; Spacer(); rightWingControls }` 叠加排版，叠加多层水平内边距（`16 + 16 + 8 = 40 pt` 单侧）。
   - 在 `< 480 pt` 的竖屏窗口宽度下，右翼同时渲染 `HUDVolumeSlider`（折叠态 `28 pt`、悬停展开 `> 100 pt`）、更多按钮与全屏按钮，总宽超出右侧可用余量，向左侵入并遮挡 `centerControls` 最右侧的“下一首”按钮。

### 3. 修复规划（目标版本：`1.6.0`）
- **核心改动**：在 `feature/v1.6.0` / `main`（发版 `1.6.0` 前）及后续预览分支中修改 [`HUDLayoutTier.showsVolumeSlider(isAudioOnly:)`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerHUDView.swift#L37-L41)，在 `.minimal`（竖屏/极窄窗口）下隐藏底栏内联音量控件（保留滚轮/触控板、方向键及 `M` 键静音调节）；
- **测试补全**：新增断言校验 `HUDLayoutTier.minimal.showsVolumeSlider(isAudioOnly: false) == false`，并实机验证竖屏窗口底栏左右两翼与中心播控组零重叠。

---

## ISSUE-020: 顶栏双“窗口”菜单重名及「贴合画面尺寸 (100%/200%)」交互失效与冗余问题

### 1. 缺陷现象
- 顶部系统菜单栏出现两个并排的「窗口」菜单（`视频  窗口  窗口  帮助`），其中自定义「窗口 -> 贴合画面尺寸」下提供的 `原始尺寸 (1:1 / 100%)` 与 `双倍尺寸 (2:1 / 200%)` 实机点击几乎无实际可用反馈，且桌面观影用户极少前往顶部左侧菜单栏调整窗口比例。

### 2. 代码核查根因
1. **顶部「窗口」菜单与 SwiftUI 系统窗口菜单重名**：[`PlayerCommands.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerCommands.swift#L360-L400) 使用 `CommandMenu(L10n.menuWindow)` 新建了独立「窗口」菜单，而非通过 `CommandGroup` 注入系统「窗口」菜单，导致顶部同时存在两个「窗口」入口。
2. **门控状态刷新与窗口缩放实现缺陷**：
   - `PlayerCommands` 为普通 `struct`（仅在 `body` 顶部读取 `windowManager.commandSyncToken`），SwiftUI `Commands` 下 `.disabled(!isLoaded)` 存在状态刷新滞后/灰显问题；
   - [`PlayerCore.fitWindow(scale:)`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerCore.swift#L1374-L1415) 未在设帧前临时释放 `window.minSize`（缩小或切换方向易被现有 `minSize` 锁死）、缺少全屏拦截与 OSD 提示，且 1080p/4K 片源下 `100%` 与 `200%` 均被 [`maximumSafeContentSize`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerModels.swift#L392-L409) 钳制到同一桌面安全上限，切换时窗口尺寸无任何变化。

### 3. 处理规划（目标版本：`1.6.0`）
- **在 `1.6.0` 直接移除顶栏「贴合画面尺寸」子菜单**：从 [`PlayerCommands.swift`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerCommands.swift#L391-L399) 移除 `Menu(L10n.fitToVideo)` 入口（并按需清理冗余重名菜单或保留常用快捷键命令），停止用顶部菜单栏承载低频窗口尺寸调节；
- 后续若需提供窗口倍率缩放（对应 [GitHub Issue #6](https://github.com/meowvia/SilkPlayer/issues/6)），按 [`提案 027`](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/FEATURE_PROPOSALS.md#L964-L980) 统一做进视频画布右键菜单并先修复 `fitWindow(scale:)` 的 `minSize` 释放与全屏保护。

---

## ISSUE-021: macOS Space 原生全屏转场在特定旧版驱动与高频切换下的 WindowServer GPU 调度死锁排查与治理记录

### 1. 缺陷现象
- **发生背景**：特定用户环境（Mac Studio M2 Max / `Mac14,13`，运行未打后续补丁的 `macOS 14.6 23G80`，常驻 DisplayBuddy、BetterMouse、PopClip 等全局钩子，使用外置磁盘挂载片源）。
- **初始表现（2.0.2 正式版）**：双击全屏可正常进入，但在退出全屏瞬间整个系统画面冻结，随后触发看门狗强杀并强制注销用户会话（WindowServer 重启），生成 `WindowServer-*.ips` 与对应 `.spin` 报告。
- **加固后实测表现（2.0.2-test）**：应用了转场保护补丁后，单次进出全屏死锁现象彻底消失；但若在极短时间内连续疯狂触发全屏与缩小切换，系统仍会在多次 Space 动画积压后发生卡死注销。

### 2. 崩溃日志深度剖析（根因物理事实）
1. **WindowServer 主线程不可中断内核死等**：
   - 提取自 `WindowServer-2026-11-22-203739.ips` 与 4 份堆栈快照，WindowServer 主线程（`Thread 0x9cc`，队列 `com.apple.SkyLight.mtl_submit`）深陷于以下调用链：
     `QuartzCore` -> `Metal` -> `IOGPU` -> `AGXG14X` (Apple Silicon M2 Max GPU 驱动) -> `kernel.release.t6020 + 576768`；
   - 状态为 `TH_WAIT | TH_UNINT`（不可中断内核睡眠），等待内核唤醒超时达到看门狗阈值（180 秒）。
2. **Dock `exit_fullscreen` Space 动画队列阻塞**：
   - Dock 进程中存在名为 `exit_fullscreen` 的私有 GCD 队列，调用 `_CGSUnfullscreenWindowWithOptions` 时同步阻塞在与 WindowServer 的 Mach IPC 通信上；
   - 证明死锁点严格发生于系统 Dock 托管的独立 Space 跨桌面几何反向重构阶段。
3. **SilkPlayer 与系统的反向死等**：
   - SilkPlayer 主线程被内核 `turnstile` 挂起，等待 WindowServer 处理完窗口状态；而 WindowServer 驱动队列正被堵死，导致双向死锁；
   - 2.0.2 原版代码在 `windowWillExitFullScreen` 中同步调用了 `window.setFrame(targetFrame, display: false, animate: false)`，在 AppKit 与 Dock 尚在拉伸 Space 视口时强行改写底层 CoreGraphics 窗口拓扑，导致 GPU 帧提交管线发生管线碰撞。

### 3. 已落地的架构加固治理（2.0.2-test）
1. **彻底移除转场中非法 `setFrame`（P0-1）**：
   - 彻底删除 `windowWillExitFullScreen` 中的 `window.setFrame` 与 `isAdjustingWindowFrame`；
   - 退出全屏的几何反算与动画完全交还给 AppKit 原生接管，禁止在系统动画进行时向 WindowServer 发送改帧请求。
2. **退出全屏完成后的异步对齐（P0-2）**：
   - 在 `windowDidExitFullScreen` 阶段，仅当系统恢复尺寸与预期视频比例存在偏差且目标帧位于屏幕可视区域时，通过 `DispatchQueue.main.async` 延迟至下一 RunLoop 周期进行非阻塞微调。
3. **Metal 硬件提交转场闸门（P0-3）**：
   - 内核 `SilkMetalRenderView` 引入 `isTransitioningLock`（`OSAllocatedUnfairLock`）与 `isFullscreenTransitioning` 状态；
   - 在转场开始到转场彻底落定期间，在渲染循环内安全短路 `layer.nextDrawable()` 提交，防止在新旧 Space 拓扑切换期间向 WindowServer 发送渲染指令。
4. **状态看门狗与防重入加固（P0-4）**：
   - 新增 3 秒安全复位定时器，防止系统极端情况下漏发 `windowDidExitFullScreen` 导致播放器永久卡在转场状态；
   - `toggleFullscreen()` 增加防重入互斥锁，拦截转场过程中的连续触发。
5. **全屏物理落盘诊断器（P1-1）**：
   - 新建 `FullscreenDiag.swift`，记录全屏生命周期、窗口坐标、屏幕拓扑、刷新率及播放状态，强刷落盘至 `~/Library/Logs/SilkPlayer/fullscreen.log`，用于异常排查。

### 4. 治理结论与后续规划
- **加固价值验证**：单次退出全屏死锁被 100% 根治，证明非法 `setFrame` 确实是打破 GPU 提交管线的触发原凶，今晚的加固代码全部保留，不予回滚。
- **环境复合诱因定性**：在连续快速敲击全屏的情况下仍会发生死锁，其根因在于用户所处 `macOS 14.6 (23G80)` 系统内核中的 AGX GPU 驱动与 Dock Space 动画在高频冲击下崩溃，且受到常驻的第三方全局截获插件影响。
- **降维根治方案（规划 2.1.0）**：系统 Space 原生全屏存在跨桌面动画重、驱动偶发死锁的先天架构缺陷。已正式在 `提案 031` 中规划引入“原生无边框桌面全屏（Borderless Fullscreen）”，不走系统 Space 和 Dock 转场，从根本上免疫 macOS 系统级全屏死锁。

---

## ISSUE-026: SMB 影片隔夜长暂停并多次进出 Dock 后恢复播放黑屏有声与卡顿缺陷

### 1. 缺陷现象（2026-11-28 实测复现）
- **复现场景**：从媒体库打开 SMB 挂载的影片，长时间暂停（隔夜放置不关闭），期间偶发拉起窗口播放 3–5 秒后再次暂停并最小化回 Dock；次日拉起继续测试时出现画面黑屏、起初有声音随后无法继续推进（进度条不自动前进）。
- **关键补充特征**：App 主界面与 UI 交互**完全流畅、无卡死或无响应**，进度条本身仍可拖动，也可直接返回媒体库再点击同一影片**秒开正常播放**；本质表现为**长暂停后的单实例续播中断问题**（具体诱因待下版本埋点实测后定性）。
- **排查缺口**：当前版本仅 `FullscreenDiag.swift` 将全屏状态落盘至 `~/Library/Logs/SilkPlayer/fullscreen.log`，`SilkCoreKit` 解复用、解码、音频与 Metal 渲染管线均未埋设持久化事件日志，无法直接提取事发时刻的精确错误码。

### 2. 源码级疑似诱因分析
1. **SMB 文件句柄隔夜失效与断流未自愈**：`SilkDemuxer.readPacket()` 在 `av_read_frame` 返回负值错误（`ret < 0`）时，未区分“正常到达片尾（`AVERROR_EOF`）”与“SMB 句柄过期/网络超时（`EIO` / `ETIMEDOUT` / `EBADF`）”，直接 `return nil` 停止读取；缓冲残余的 1–2 秒音频先播完后即卡死。
2. **VideoToolbox 硬解会话休眠失效**：隔夜系统睡眠/唤醒后，`AV_HWDEVICE_TYPE_VIDEOTOOLBOX` 会话可能被系统回收；`SilkVideoDecoder.decode(packet:)` 遇 `avcodec_send_packet` 失败直接静默 `return []`，无自动重建解码会话兜底。
3. **Dock 最小化遮挡标记（`isWindowOccluded`）状态残留**：`SilkMetalRenderView.render(pixelBuffer:)` 在 `isWindowOccluded == true` 时直接跳过渲染且不更新 `currentPixelBuffer`，若多次进出 Dock 导致遮挡回调漏发或时序错乱，将保持黑屏。

### 3. 下一步行动计划（先埋点取证，后彻底根治）
- **第一步（下个版本优先实装稳定性监控埋点）**：新增轻量级滚动诊断日志（上限 1MB，仅记录关键事件，不刷屏、零性能负担），覆盖：
  - 系统睡眠/唤醒通知（`NSWorkspace.willSleepNotification` / `didWakeNotification`）；
  - 播放/暂停/Seek/Dock 最小化与还原/`isWindowOccluded` 状态切换；
  - `SilkDemuxer.readPacket()` 错误码与发生时的 `currentPTS` / `duration`；
  - `SilkVideoDecoder` 硬解报错码与缓冲区水位快照。
- **第二步（根据埋点实锤根治）**：针对性落地 SMB 句柄失效自动重连与 Seek 续接、VideoToolbox 失效自动重建及 Dock 还原强制复位重绘。

### 4. 落地与定稿核销记录
- **落地版本**：`2.3.0`（已合入 `SilkStabilityDiagnostics` / `stability.log` 诊断埋点、断流自动重连、VideoToolbox 失效降级/重建及渲染遮挡状态复位）。
- **核销状态（2026-12-07 定稿核销）**：`2026-12-01` 隔夜睡眠唤醒实测通过；截至 `2026-12-07` 未再发现复现，已定稿核销（后续若再出现新异常现象再另行建单反馈）。

---

## ISSUE-027: 特定重叠时间轴字幕与未识别顶部标签导致底部字幕两行交替跳动

### 1. 缺陷现象（小概率边缘场景）
- 常规单条换行或合并双语字幕表现稳定（仅在 HUD 进度条唤出/隐藏时正常上下避让）。
- 当片源（如部分 Netflix WEB-DL 封装）将顶部注释与底部对白或双人对话拆分为**两条独立且时间轴微错开的 Cue** 时，`SubtitleOverlayView` 底部 `VStack` 在 1 条与 2 条之间切换会导致先入场的字幕被顶起后又落回，表现为上下两行跳动。
- 此外，`SilkSubtitleModel` 中 `parseSRT` / `parseVTT` 未解析 `{\an8}` 位置标签，`parseASSPosition` 未处理 `\pos(x,y)`，导致本应在顶部的注释被归入底部堆叠。

### 2. 计划优化方向（下版本顺手处理）
- 在 `parseSRT` / `parseVTT` 补齐 `{\an8}` 等顶部定位识别；
- 对并发多条底部 Cue 增加槽位固定策略，避免先后出入场时顶起或回落；
- **产品边界确认**：保持系统默认粗体（SF Pro / PingFang SC），**不上自定义字幕字体选择**；后续仅考虑将已有的字幕字号缩放（`subtitleScale`）从顶部菜单栏透出到播放栏 HUD/设置页。

---

## ISSUE-028: 用户反馈打开视频崩溃 (已回传 Crash Report) 及文本字幕排版过宽/偏高

### 1. 反馈来源与内容（2026-11-28 邮件 · Cristian `criml@icloud.com`）
- **崩溃线索**：已回传 `SilkPlayer 2.1.1 (macOS 27.2.1)` 打开视频崩溃的 Crash Report 附件（待从 Gmail 拉取解析定位）。
- **字幕排版反馈**：
  1. 文本字幕默认底部留白偏高（`SubtitleOverlayView.swift` HUD 隐藏时 `bottomClearance = 42.0`），相比 QuickTime 更靠近画面中心；
  2. 多行文本字幕行间距偏大（`lineSpacing = max(2.0, fontSize * 0.10)` 且 `VStack(spacing: 6)`）。

### 2. 崩溃堆栈核查与计划动作（下版本处理）
- **崩溃堆栈实锤（2026-11-29 核查 `CrashReport.rtf`）**：
  - 崩溃触发线程为主线程，调用链为：`NSHostingView.layout()` -> `PlayerWindowRootView.init()` -> `PlayerWindowManager.dequeuePendingFiles()` -> `ObservationRegistrar.willSet` -> `NSHostingView.setNeedsUpdate()` -> `-[NSWindow(NSDisplayCycle) _postWindowNeedsUpdateConstraints]` 抛出 `NSException`（`SIGABRT`）。
  - **版本影响**：`2.1.1` 与 `2.2.0` 的 `PlayerWindowRootView.init()` 第 33 行均存在该同步修改 `@Observable` 状态的路径，免费版与 Pro 版在 `macOS 27.x` 布局周期均会触发相同闪退。下版本（`2.3.0`）将待播队列出队与窗口状态变更移出视图 `init()`，延后至异步生命周期安全执行。
- **默认静默优化（零风险、无需新增设置）**：收紧 `SubtitleOverlayView.swift` 多行行距（如 `lineSpacing` 降至 `0.03 * fontSize` 左右、`VStack` 间距降至 `2`），并适度下调默认 `bottomClearance`（如 `24~28pt`）；是否开放手动上下微调滑块视后续 HUD 字幕菜单空间决定。

---

## ISSUE-029: 双窗口模式空闲态无法拉起第二窗口与快速关窗竞态隐患

### 1. 缺陷现象与排查结论（2026-11-29）
- **空闲态拉起受阻**：在 `PlayerWindowRootView.swift` 与 `AppShellView.swift` 中存在拦截条件 `(hasExisting && !hasPendingTask && !isPrimaryPlaying)`。当主窗口处于空闲或媒体库界面（未播放视频）时，用户通过菜单栏「新建窗口」（`Cmd+N`）拉起第二个窗口会因无待播放文件且主窗口未在播放而被立即关闭，无法手动开出第二个空窗口。
- **快速关窗竞态风险**：被判定丢弃的窗口在 `WindowAccessor` 挂载回调中执行 `window.orderOut(nil)` 并异步 `window.close()`，在 SwiftUI `WindowGroup` 首帧挂载/布局周期强行关窗存在窗口控制器生命周期竞态隐患（尤其与 `ISSUE-028` 叠加）。

### 2. 修复落地方案（2.3.0 已修复）
- [AppShellView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/AppShellView.swift#L1023-L1052) 已移除主窗口空闲拦截条件，双窗口模式仅按 `maxConcurrentWindows`（2）上限控制，允许空闲态 `Cmd+N` 正常拉起第二个窗口；
- [PlayerWindowManager.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerWindowManager.swift#L916-L951) `openNewWindow()` 已在调用侧前置校验单/双窗口数量上限并直接聚焦已有窗口。

---

## ISSUE-030: 外挂字幕自动发现、匹配规则与编码解析优化空间

### 1. 排查现状（2026-11-29）
1. **远程协议缺失自动发现**：`SilkSubtitleModel.findCompanionSubtitles` 仅处理本地 `isFileURL`，SMB / WebDAV 播放无法自动扫描同目录外挂字幕。
2. **文件名与子目录匹配偏窄**：同目录仅匹配 `hasPrefix(baseName)`，压制组/分辨率后缀不一致时漏匹配；`Subs`/`Subtitles`/`Sub` 子目录未兼容 `Subs/<片名>/2_English.srt` 等按语言命名的结构。
3. **格式与编码覆盖不全**：`openSubtitleDialog()` 的 `allowedContentTypes` 遗漏解析器已支持的 `.ssa`；`SilkSubtitleParser.decodeString` 缺少日文（Shift-JIS / EUC-JP）与韩文（EUC-KR）编码回退，且 `windowsCP1252` 兜底易将非拉丁编码误解为乱码。
4. **语言标签识别偏窄**：`parseLanguageAndName` 仅识别末尾单个点分段，未覆盖 `.zh-cn`、`.chi`、`.zho`、`.gb`、`.big5`、`.chs&eng`、`.chs-eng`、`.forced`、`.sdh` 等常见后缀。
5. **主线程同步解析阻塞风险**：`SilkSubtitleModel.url` 设值后在 `@MainActor` 同步解析目录下全部匹配到的字幕文件，大体积 `.ass` 特效字幕可能阻塞起播。
6. **进度条 HUD 字幕按钮交互与时间轴调整缺失**：`PlayerHUDView.swift` 的 `subtitleTracksMenuContent` 目前仅包含「载入外挂字幕」「关闭字幕」和轨道列表；`PlayerCore` 底层已有的 `subtitleDelay`（字幕时间轴偏移）与 `subtitleScale`（字号缩放）均未接入该按钮下，且缺少便捷的连续微调交互（如 Popover 或快捷步进/重置），对各类常见外挂格式（如 `.ssa`、`.sub`/idx、`.smi`、`.lrc` 等）的覆盖也需完善。

### 2. 修复落地方案（2.3.0 已落核心项，剩余项安排至 2.4.0）
- **2.3.0 已完成**：
  - [SilkSubtitleModel.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkSubtitleModel.swift#L615-L647) 已改为 `Task.detached` 后台异步解析，支持 `Subs/<片名>/` 嵌套目录匹配、WebDAV `PROPFIND` 远程目录字幕探测，并补齐 `shiftJISRaw`、`eucJPRaw`、`iso2022JPRaw`、`eucKRRaw` 日韩编码回退；
  - [PlayerCore.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerCore.swift#L931-L933) `openSubtitleDialog()` 已覆盖 `srt / ass / ssa / vtt / sub / smi / lrc`；
  - [PlayerHUDView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerHUDView.swift#L776-L805) 已将字幕时间轴延迟（`subtitleDelay`）与字号缩放（`subtitleScale`）接入 HUD 字幕菜单。
- **2.4.0 已补齐销项**：
  - [SilkSubtitleModel.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkSubtitleModel.swift) 新增 `resolveMountedVolumeURL(forSMBURL:mountedVolumes:)`，支持将 `smb://host/share/...` 映射回已挂载 `/Volumes/...` 本地卷并自动扫描同目录及 `Subs/<片名>/` 外挂字幕；
  - [HUDControlButtons.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/HUD/HUDControlButtons.swift) 与 [PlayerHUDView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerHUDView.swift) 新增 `HUDSubtitlePopoverButton`，支持不关闭浮窗连续步进调整字幕延迟（`±0.1s` / `±0.5s` / 重置）、字号滑块及音轨/字幕轨道切换，并与 `PlayerCore.isSubtitlePopoverVisible` 联动防 HUD 自动隐藏。

---

## ISSUE-031: 媒体库影片详情页 (`SilkMediaDetailView`) 拉伸缩放窗口不自适应

### 1. 缺陷现象与源码定位（2026-11-29 实查）
- 窗口本身允许自由缩放（`PlayerWindowManager.windowWillResize` 最小宽 `640`），但 [SilkMediaDetailView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift) 内部存在硬编码尺寸导致缩窄或拉宽时均无法平滑自适应：
  1. **拉宽不铺开**：第 157 行在 `isCompact || recommendations.isEmpty` 分支中写了 `.frame(maxWidth: 960, alignment: .leading)`，当无推荐影片时拉大窗口仍被锁死在 960pt 宽度；
  2. **缩窄硬撑挤压**：第 337 行 `mainMetadataHeroSection` 固定为横向 `HStack(spacing: 32)` 且左侧海报及按钮写死 `width: 210`（第 345、386 行），缺少窄窗口自动切换纵向堆叠（或等比缩放海报）逻辑；
  3. **临界宽度两列失衡**：第 136 行 `width < 880` 才切单列，而在 `880pt` 附近右列推荐栏固定占走 `270~330pt`（第 173 行），叠加 padding 与间距后左列信息区被严重挤压。

### 2. 修复落地方案（2.3.0 已修复）
- [SilkMediaDetailView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift#L133-L140) 已将双列切换断点由 `880pt` 上调至 `980pt`，无推荐影片时的 `singleColumnMaxWidth` 放宽至 `1280pt`，并向 `leftDetailsColumn(availableWidth: leftColumnWidth)` 传入动态列宽。













---

## ISSUE-032: 窗口播放时「媒体属性」浮窗 (`SilkMediaInspectorView`) 未自适应内容与窗口尺寸

### 1. 缺陷现象与源码定位（2026-11-30 实测截图）
- **高度贪婪撑满、底部大片留白**：[SilkUnifiedDrawerView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/SilkUnifiedDrawerView.swift#L782-L783) 中 `SilkMediaInspectorView` 直接使用 `ScrollView(.vertical)` 搭配 `.frame(maxHeight: .infinity)`，强行占满父容器整个纵向避让区间（`windowHeight - 64 - 96`），导致大窗口下卡片下方出现大片无效空白区。
- **宽度硬编码不随窄/小窗口收敛**：宽度写死 `.frame(width: 340)`，在 `640×360` 小窗或竖屏窄窗口播放时面板宽度占比过大，遮挡画面甚至超宽。

### 2. 修复落地方案（2.3.0 已修复）
- [SilkUnifiedDrawerView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/SilkUnifiedDrawerView.swift#L520-L661) 已重构为基于 `availableSize` 的三档响应式布局（`full` / `focused` / `minimal`），宽度由 `inspectorWidth` 动态收敛，高度改用 `ViewThatFits(in: .vertical)` 紧凑贴合内容，仅在超出 `maxScrollableContentHeight` 时开启纵向滚动。

---

## ISSUE-033: HDR 识别与渲染路由下游未统一对齐 SilkColorArbitration

### 1. 核实来源与总体结论（2026-12-06）
- 对照第三方审核报告 [SilkPlayer_HDR识别与路由_代码审核与优化报告.md](file:///Users/seoigor/Desktop/画质对比/SilkPlayer_HDR识别与路由_代码审核与优化报告.md) 逐项核查源码后确认：**报告指出的 `HDR-01` 至 `HDR-05` 共 5 项缺陷全部属实**，并补充发现 3 处下游连带细节。
- 核心根因：[SilkColorArbitration.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkColorArbitration.swift#L65-L195) 本身的 `resolve(...)` 仲裁逻辑完整且正确，但下游引擎、UI 元数据检测、解码首帧、远端 SEI 探测与媒体库刮削未统一复用其结果作为单一信源。

### 2. 逐项源码核实清单

1. **[P0] `HDR-01`：`SilkPlayerEngine` 3 处重算 `isHDR10` 覆盖 DV Profile 8.2 的 SDR 仲裁**
   - 核实位置：[SilkPlayerEngine.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerEngine.swift#L628)（`open(url:)`）、[L745](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerEngine.swift#L745)（`openAsync(url:...)`）、[L1511](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerEngine.swift#L1511)（`selectTrack(.video)`）。
   - 缺陷事实：3 处均使用 `(doviProf == 7 || (doviProf == 8 && !hlg) || (demuxer.isHDR10 && !hlg))`，导致 `SilkColorArbitration` 已判为 `.sdr`（`isHDR10 = false`）的 DV Profile 8.2 与未知 Profile 8 子类被强制置为 `renderView.isHDR10 = true`，误走 [SilkMetalRenderView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkMetalRenderView.swift#L1020) 的 `hdr10PipelineState`（PQ 着色器），同时使 `isSDREnhanceActive`（[L1013](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkMetalRenderView.swift#L1013)）失效。
   - 拟修复：3 处统一改为直接读取 `demuxer.isHDR10`。

2. **[P0] `HDR-02`：`SilkMediaTrack` 缺失 `isHDR10` 导致 `PlayerCore.detectMetadata` 将纯 HDR10 误判为 SDR**
   - 核实位置：[SilkPlayerLayer.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerLayer.swift#L73-L127)、[SilkCoreKitMock.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkCoreKitMock/SilkCoreKitMock.swift#L391-L442)、[SilkDemuxer.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkDemuxer.swift#L251-L270)、[PlayerCore.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerCore.swift#L2614-L2663)。
   - 缺陷事实：`SilkMediaTrack` 无 `isHDR10` 属性，且 `SilkDemuxer.open(url:)` 构造视频轨时未传 `isHDR10` 且 `formatDescription` 恒为 `nil`。纯标准 HDR10（非 DV、非 HDR10+）在 `detectMetadata(for:)` 中必然落入 `else` 分支被标为 `"SDR (BT.709)"`（`isHDRContent = false`），连带影响 HUD 徽章（[PlayerHUDView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerHUDView.swift#L417-L421)）、媒体属性抽屉（[SilkUnifiedDrawerView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Player/SilkUnifiedDrawerView.swift#L779-L784)）、九宫格海报元数据（[PlayerCore.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerCore.swift#L1877-L1878)）以及画质增强 OSD 文案（[PlayerCore.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerCore.swift#L1441-L1447) 漏掉“原生 HDR 细节锐化”）。此外 `formatDescription` 兜底分支仅凭 `ColorPrimaries == ITU_R_2020` 判断 HDR10，未核对传递函数。
   - 核实补充：
     - `PlayerCore.detectMetadata(for:)`（[L2622-L2630](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerCore.swift#L2622-L2630)）在 `dovi.dv_profile == 8` 时仅凭 `dv_compatibility_id == 2` 才判 SDR；若遇 `dv_compatibility_id == 0` 但原色为 BT.709 的伪 Profile 8（仲裁器已判为 8.2 SDR），UI 仍会误标为 `Dolby Vision Profile 8.1 (HDR10)`。建议 `SilkMediaTrack` 同步透传 `isHDR10` 与 `dynamicRangeBadge`（直接源自 `SilkColorRoutingResult.osdBadge`）。
     - `SilkDemuxer.open(url:)` 仅对首条视频轨赋值色彩字段，且 `detectMetadata(for:)` 取 `tracks(mediaType: .video).first` 而非 `isEnabled` 激活轨，需一并按轨仲裁并选激活轨。

3. **[P1] `HDR-03`：缺少解码首帧 `AVFrame.color_trc` 兜底二次仲裁**
   - 核实位置：[SilkVideoDecoder.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkVideoDecoder.swift#L429-L485)（全文对 `color_trc` 读取为 0 处）。
   - 缺陷事实：目前仅 `SilkDemuxer.applyVideoStreamMetadata` 在容器层读取 `par.color_trc`。对于容器头为 `AVCOL_TRC_UNSPECIFIED`、仅在码流 VUI/SPS 含 PQ/HLG 信息的片源，会按 SDR 渲染。
   - 核实补充：仅普通 Metal 解码路径经过 `SilkVideoDecoder`（容器未标 HDR 时最初也正处于 Metal 路径）。走 VideoToolbox 硬解（`AV_PIX_FMT_VIDEOTOOLBOX`）时，少数码流在 `AVFrame.color_trc` 上仍可能保持 `UNSPECIFIED`，而真实传递函数/原色/矩阵已由 VideoToolbox 回填至 `CVPixelBuffer` 色彩附件（`kCVImageBufferTransferFunctionKey`、`kCVImageBufferColorPrimariesKey`、`kCVImageBufferYCbCrMatrixKey`）；软解路径则依赖 `AVFrame.color_trc`。因此首帧二次仲裁应**同时检查 `AVFrame` 色彩字段与 `CVPixelBuffer` 色彩附件**（仅在容器 `color_trc == UNSPECIFIED` 时触发），并通过 `SilkPlayerEngineDelegate` 回调通知 `PlayerCore` 刷新 `detectMetadata()` 与 Telemetry，避免渲染升级但 UI 徽章滞后。

4. **[P1] `HDR-04`：远端（SMB / NAS）SEI 级 HDR10+ 运行时提权为死路径**
   - 核实位置：[SilkDemuxer.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkDemuxer.swift#L805-L812)、[SilkPlayerEngine.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerEngine.swift#L3255-L3258)、[SilkDynamicVisionPackager.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkDynamicVisionPackager.swift#L126-L130)。
   - 缺陷事实：远端源在起播探测阶段因 `!self.isRemoteSource` 跳过 SEI 探测；若 HDR10+ 信息位于 HEVC `ITUT_T35` SEI 中，起播时 `demuxer.isHDR10Plus == false`，`resolvePassthroughMode` 返回 `.none`，播放走普通 Metal 解码循环（[SilkPlayerEngine.swift L2705-L2714](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerEngine.swift#L2705-L2714)），永远不会进入 `packageAndEnqueuePassthroughPacket`（[L3255](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkPlayerEngine.swift#L3255)），致使该提权分支成为死路径。
   - 核实补充：`SilkDemuxer.promoteHDR10PlusIfDetected()`（[L679-L683](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkDemuxer.swift#L679-L683)）目前只修改自身属性而未更新 `mediaTracks` 中对应视频轨的 `isHDR10Plus`（当前为 `let`）及触发 UI 刷新；此外应尽量在 `showFirstFramePreview()` 及前 8 个视频包早期完成探测，避免起播后二次 `reconfigureDynamicVisionPipeline()` 触发 `requestSeek` 造成音画跳闪。

5. **[P1] `HDR-05`：媒体库 `probeStreamHeaders` 绕过统一仲裁且缺少细粒度格式区分**
   - 核实位置：[SilkMediaLibraryEngine.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaLibraryEngine.swift#L3832-L3849)、[SilkProModels.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkProModels.swift#L220-L221)、[SilkMediaDetailView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift#L490-L494)、[SilkProLibraryView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkProLibraryView.swift#L2334-L2337)。
   - 缺陷事实：`probeStreamHeaders(path:)` 见 `AV_PKT_DATA_DOVI_CONF` 即直接置 `isDolbyVision = true, isHDR = true`，未解析 `dv_profile` / `dv_bl_signal_compatibility_id` 且未调用 `SilkColorArbitration.resolve`（伪造 BT.709 DV P5 与 DV P8.2 均会误标）；`ProbedMediaSpecs` 与 `media_items` 仅有 `is_hdr` / `is_dolby_vision` 两个布尔位，`SilkMediaDetailView` 只要 `isHDR == true` 就硬编码展示 `"HDR10"`（无法区分 `HLG`、`HDR10`、`HDR10+`）。
   - 拟修复：抽离 `AV_PKT_DATA_DOVI_CONF` 解析 helper 并接入 `SilkColorArbitration.resolve`，按需扩展 `hdr_format_tag` 字段并同步详情页与列表视图展示。

### 3. 修复落地与回归验证状态（2026-12-08 已收口）
- **状态**：已修复并收口归档（`2.4.0`）。2026-12-07 实机播放 `HDR10 (BT.2020)` 片源色彩与徽章显示正常，`2.4.0` 通用镜像打包及依赖/签名校验通过。
- **核心改动**：
  - `HDR-01`：`SilkPlayerEngine` 中 `open(url:)`、`openAsync`、`selectTrack(.video)` 3 处统一直接透传 `demuxer.isHDR10`，移除 `doviProf == 8 && !hlg` 误判。
  - `HDR-02`：`SilkMediaTrack` / `MediaPlayerTrack` 与 `SilkDemuxer` 按轨透传 `isHDR10` 与 `dynamicRangeBadge`；`PlayerCore.resolveColorMetadata(for:)` 优先识别激活轨与传递函数，禁止单凭 `ColorPrimaries == BT.2020` 猜测 HDR10；`selectTrack(.video)` 同步触发 `engineDidUpdateVideoColorMetadata()`。
  - `HDR-03`：`SilkVideoDecoder` 首帧同时提取 `AVFrame` 色彩字段与 `CVPixelBuffer` 色彩附件，`SilkDemuxer.refineUnspecifiedTransferFromFirstFrame(...)` 对容器 `AVCOL_TRC_UNSPECIFIED` 流执行一次重仲裁；`startVideoRenderLoop()` 首帧命中时先同步更新 `SilkMetalRenderView` 管线状态（`CATransaction` 无动画提交）再渲染首帧，消除自动起播第 1 帧闪灰竞态。
  - `HDR-04`：`SilkPlayerEngine` 在 `showFirstFramePreview()`（`demuxQueue` 内先关闭解码器后再异步切换直通层）与 `startVideoRenderLoop()` 前 8 个视频包内完成远端 SEI 级 HDR10+ 探测与提权；`reconfigureDynamicVisionPipeline()` 新增 `newMode != prevMode` 守卫，关闭硬件直通或直通回退时不触发多余 `videoDecoder` 重建与远端 Seek。
  - `HDR-05`：`SilkMediaLibraryEngine.probeStreamHeaders` 接入 `SilkDemuxer.parseDoviConfig` 与 `SilkColorArbitration.resolve`，数据库表 `media_items` 扩展 `hdr_format_tag`；`SilkMediaLibraryEngine.needsSpecEnrichment(for:force:)` 覆盖存量 `isHDR || isDolbyVision` 且 `hdrFormatTag` 为空的旧库记录回填。
- **回归验证**：重建双架构 `SilkCoreKit.xcframework`（`arm64` + `x86_64`）并同步至 `SilkPlayer/Packages`，执行 `Scripts/run_tests.sh`（本地二进制框架与模拟 CI Mock 双轨）全部通过。

---

## ISSUE-034: 顶栏 `topBar` 左侧规格胶囊与居中片名胶囊横向重叠遮挡

### 1. 缺陷现象（2026-12-07 实机截图复现）
- 窗口模式下播放带长动态范围标签的视频（如 `HDR10 (BT.2020)` + `4K UHD` + `AV1` + `METAL`）且片名较长时，左上角规格徽章栏向右延伸越过窗口中线，与居中显示的片名胶囊发生重叠（`4K` 胶囊被片名胶囊左缘压住一半，`AV1` / `METAL` 被完全遮挡）。

### 2. 源码根因定位
- [PlayerHUDView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerHUDView.swift#L262-L355) 中 `topBar(tier:isHUDActive:)` 使用 `ZStack(alignment: .center)` 将居中片名胶囊直接叠在底层 `HStack` 之上，缺少横向碰撞避让约束；
- `ISSUE-033` 修复后，左侧增加了完整的 `HDR10 (BT.2020)`（或 `Dolby Vision Profile ...`）胶囊，叠加窗口模式下 `.padding(.leading, 70)`，标准窗口宽度（`>= 860pt` 命中 `.expanded` 档位）下左侧 `specBadgesRow` 占用宽度进入中线区域，直接与居中 `Text(sanitized.headerTitle)` 胶囊碰撞。

### 3. 修复落地与验证状态（2026-12-08 已收口）
- 已在 [PlayerHUDView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerHUDView.swift) 引入 `HUDTopBarLayoutEngine` 与 `HUDTopBarLayout` 替换原 `ZStack` 叠层布局，按优先级收敛次级胶囊并约束居中片名宽度避免碰撞；
- [Issue034And035Tests.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Tests/SilkPlayerTests/Issue034And035Tests.swift) 与全量 `Scripts/run_tests.sh` 双轨通过，已完成 `2.4.0` 通用镜像打包并归档收口。

---

## ISSUE-035: 系统语言与应用内语言设置不一致时顶部菜单栏双向混杂中英文

### 1. 核实结论与缺陷现象（2026-12-07 源码查实）
- **双向均存在中英文混杂**：
  1. **系统英文 + SilkPlayer 中文**：顶部菜单栏左侧功能区中，AppKit/SwiftUI 托管的菜单标题与标准系统项保持英文（如 `SilkPlayer` 应用菜单下的 `Services` / `Hide SilkPlayer` / `Hide Others` / `Show All` / `Quit SilkPlayer`，`File` 顶层标题，`Edit` / `View` 菜单，`Window` 顶层标题与 `Minimize` / `Zoom` / `Bring All to Front` 等系统项，`Help` 顶层标题与 `Search` 搜索框），而由 `L10n` 注入的自定义菜单与菜单项显示中文（如 `设置...`、`新建窗口`、`打开文件...`、`关闭窗口`、`播放`、`音频`、`字幕`、`视频`、`媒体属性`、`播放列表`、`置顶浮动`、`键盘快捷键速查表...`、`关于 SilkPlayer`）。
  2. **系统中文 + SilkPlayer 英文（反之亦然）**：上述两部分语言位置互换——系统托管的顶层菜单名与标准系统项显示中文（如 `文件`、`编辑`、`窗口`、`帮助`、应用菜单下的 `服务`/`隐藏`/`退出`，窗口菜单下的 `最小化`/`缩放`/`前置全部窗口` 等），而 `L10n` 控制的 `Playback`/`Audio`/`Subtitle`/`Video` 与注入子项显示英文（`Settings...`、`New Window`、`Open File...`、`Media Properties`、`Playlist`、`Float on Top` 等）。
  3. **运行期切换语言不同步**：在设置中切换 `appLanguage` 后，顶部菜单栏不会同步完整切换。

### 2. 源码根因定位
1. **`AppleLanguages` 未与应用内 `appLanguage` 同步**：
   - [AppSettings.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Settings/AppSettings.swift#L184-L190) 与 [L10n.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Shared/L10n.swift#L33-L41) 仅通过 `UserDefaults` 的 `"appLanguage"` 键控制自定义 `L10n.tr(...)` 字符串，[SilkPlayerApp.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/SilkPlayerApp.swift#L9-L40) 与 [AppDelegate.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/AppDelegate.swift#L51-L79) 未在进程早期及切换时同步 `"AppleLanguages"`，导致 AppKit 按操作系统默认语言加载系统菜单、文件选择面板与系统托管菜单项。
2. **`PlayerCommands` 菜单组混合注入系统宿主菜单且缺少运行期刷新联动**：
   - [PlayerCommands.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerCommands.swift#L27-L61) 与 [L396-L440](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerCommands.swift#L396-L440) 通过 `CommandGroup(replacing: .appSettings)`、`CommandGroup(replacing: .newItem)`、`CommandGroup(before: .windowList)`、`CommandGroup(replacing: .help)` 向系统原生菜单注入 `L10n` 子项，但顶层菜单标题（`File`、`Window`、`Help`）及同菜单内其余系统项仍由 AppKit 依据 `AppleLanguages` 渲染。
   - [AppSettings.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Settings/AppSettings.swift#L184-L190) 的 `appLanguage.didSet` 未调用 `PlayerWindowManager.shared.syncCommandState()`，未触发 [PlayerCommands.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerCommands.swift#L25) 的 `commandSyncToken` 刷新；且 AppKit 已挂载的 `NSApp.mainMenu` 顶层标题与系统菜单项也不会因 `L10n` 变更而自动重新翻译。
3. **辅助语种名称回退依赖 `Locale.current`**：
   - [SilkLanguageHelper.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Shared/SilkLanguageHelper.swift#L52)（及 `SilkCoreKit` 同名实现）在静态映射未命中时回退调用 `Locale.current.localizedString(forLanguageCode:)`，随系统语言而非 `appLanguage` 输出。

### 3. 修复落地与验证状态（2026-12-08 已收口）
1. 已在 [SilkPlayerApp.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/SilkPlayerApp.swift)、[AppSettings.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Settings/AppSettings.swift)、[AppDelegate.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/AppDelegate.swift) 接入进程早期 `AppleLanguages` 同步与 `appLanguage.didSet` 刷新联动；
2. 已新增 [SilkMainMenuLocalizer.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/SilkMainMenuLocalizer.swift) 双向对齐顶层宿主菜单与 AppKit 标准菜单项；
3. 已同步对齐 `SilkPlayer` 与 `SilkCoreKit` 两处 `SilkLanguageHelper.localizedLanguageName(for:)` 未知语种 `Locale` 回退并重建 `SilkCoreKit.xcframework`；
4. `Scripts/run_tests.sh`（含 `Issue034And035Tests`）双轨全绿，已完成 `2.4.0` 通用镜像打包并归档收口。

---

## ISSUE-036: 全屏转场与 Metal 并发状态锁定/几何竞态加固（`FS-01` / `FS-02` / `FS-03`）

> 注：本项属 `2.4.0` 周期内针对播放窗口全屏转场稳定性的临时工程加固，按约定**不写入 `RELEASE_NOTES_2.4.0.md`**，在此独立建档留痕。

### 1. 问题点与改动清单（2026-12-07）
1. **`FS-01` 全屏转场锁定时序收敛**：
   - 位置：[PlayerCore.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerCore.swift#L2038-L2050) `toggleFullscreen()`。
   - 改动：移除 `0.8s` 无条件强制复位，保留 `0.18s` 的 `!delegateTransitioning` 防呆释放，转场解锁对齐 `PlayerWindowDelegate` 真实生命周期回调，避免系统全屏动画未完成时提前解锁引发二次重入。
2. **`FS-02` 转场期 Metal Drawable 尺寸冻结与退出补刷**：
   - 位置：[SilkMetalRenderView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Engine/SilkMetalRenderView.swift#L734-L756) `updateMetalGeometry()`、[PlayerWindowManager.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/App/PlayerWindowManager.swift#L1227-L1242) `endFullscreenTransition`。
   - 改动：在 `isFullscreenTransitioning` 期间冻结 `metalLayer.drawableSize` 改写，避免转场抖动期频繁重建交换链纹理；并在 `endFullscreenTransition` 补充播放态 `applyRenderViewLayout()` 刷新，确保最终视口几何一致。
3. **`FS-03` 窗口双击事件异步出栈**：
   - 位置：[VideoView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/VideoView.swift#L150-L169) `setupWindowDoubleClickMonitorIfNeeded()`。
   - 改动：将双击触发的 `toggleFullscreen()`、`toggleMaximize(window:)` 与 `handleDoubleClickAction()` 移至 `DispatchQueue.main.async` 异步出栈执行，避免在 AppKit `NSEvent` 本地监视器回调栈内直接触发布局与窗口样式变更。

### 2. 验证与部署状态（2026-12-08 已收口）
- 已执行 `SilkCoreKit/build_framework.sh` 重编双架构 `SilkCoreKit.xcframework` 并同步至 `SilkPlayer/Packages`，`Scripts/run_tests.sh` 双轨测试全绿，已完成 `2.4.0` 通用镜像打包并归档收口（本项不写入 `RELEASE_NOTES_2.4.0.md`）。

---

## ISSUE-037: 媒体库详情页大海报融合、多主题适配与响应式布局优化

> 注：本项属 `2.4.0` 周期内针对 `SilkMediaDetailView` 的临时 UI 整改方案（原评估方案位于 `/Users/seoigor/Desktop/Gemini专用/02_UI与产品设计方案/SilkPlayer_媒体库详情页大海报与多主题适配_评估与优化方案.md`），按约定**不写入 `RELEASE_NOTES_2.4.0.md`**，在此独立建档留痕。

### 1. 现象与根因
1. **亮色主题顶部发脏、底部泛白雾**：`heroBackdropSection` 顶部遮罩对亮色主题仍叠加黑色渐隐，且底部融合过早起雾（`0.18` 起雾、`0.52` 达 `48%`），削弱了 `暖白`/`青瓷` 主题下大海报通透感。
2. **超宽/全屏右侧海报虚化边与中段空洞**：`SilkDetailHeroArtworkView` 的 `preserveIntegrity` 分支在 `0.92 → 1.0` 对右边缘做了 `.clear` 淡出，且 `heroHeight` 上限锁死在 `680pt`，超宽屏下画面中段易留空。
3. **信息架构与控件一致性缺口**：剧情简介置于演职员下方且未限宽；ClearLogo 仅靠单均值亮度判断导致双色 Logo 在暗色下局部融底；技术参数胶囊在亮色下过艳、进度条底轨硬编码暗色；原生全屏下返回按钮仍保留 `78pt` 交通灯左偏移；电影详情页 ClearLogo 下方保留了冗余原始文件名。

### 2. 改动清单（2026-12-07）
- 定位文件：[SilkMediaDetailView.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift)
1. **分主题三向遮罩与返回按钮材质**：亮色主题弃用顶部黑遮罩，改为 `theme.solidBackgroundBase`（`0.55 → 0`，高 `76pt`）并延后底部起雾（`0.54` 后起雾），收紧左侧遮罩半径；[SilkDetailBackButton](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift#L1318-L1354) 改用 `.ultraThinMaterial` + 轻量底色与 `theme.borderColor` 描边。
2. **ClearLogo 双阈值对比度保护**：[foregroundLuminanceStats](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift#L1664-L1705) 升级为 `32×32` 采样与暗/亮像素占比（`< 0.22` / `> 0.78`，阈值 `22%`）双检测，[SilkDetailClearLogoTitleView](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift#L1801-L1904) 分别施加双层浅色柔光或深炭投影，双色高跨度 Logo 叠加自适应椭圆柔光托底。
3. **信息架构重组与控件主题统一**：合并「导演 · 年份 · 时长/集数 · 评分」摘要行；移除电影详情页标题下方原始文件名（剧集保留季集与单集标题）；将剧情简介内嵌至大海报左侧信息区（窄窗 2 行 / 其余 3 行，[SilkDetailTextHelper](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift#L1481-L1504) 精确测算截断并支持「展开全部 / 收起简介」），移除下方独立超长简介区；接入 [SilkDetailFlowLayout](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift#L1433-L1479) 自动折行，统一亮/暗主题规格胶囊与播放进度底轨（含剧集卡片进度条）。
4. **右边缘全出血与四档响应式/全屏感知**：[SilkDetailHeroArtworkView](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift#L1715-L1799) 取消右侧 `.clear` 淡出并放宽超宽横向占比至 `min(W * 0.72, H * aspect * 1.28)`；新增 [SilkDetailLayoutMetrics](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift#L1358-L1431) 四档断点（最高 `heroHeight = 740pt`）及 [SilkDetailWindowFullscreenObserver](file:///Volumes/2T/Projects/SilkPlayer/SilkCoreKit/Sources/SilkCoreKit/Pro/SilkMediaDetailView.swift#L1506-L1559)，原生全屏下返回按钮自动与内容左边距齐平。

### 3. 验证与部署状态（2026-12-08 已收口）
- 已重编双架构 `SilkCoreKit.xcframework` 并同步至 `SilkPlayer/Packages`，`Scripts/run_tests.sh` 双轨全绿，已完成 `2.4.0` 通用镜像打包并归档收口（本项不写入 `RELEASE_NOTES_2.4.0.md`）。
