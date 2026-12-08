# SilkPlayer (macOS) 音视频高阶能力推进计划

本文档记录 **SilkPlayer (macOS)** 在现有引擎能力之外、Apple 平台允许但尚未实现的音视频高阶特性，作为后续按版本分步迭代的候选池。各项特性彼此解耦，可根据版本节奏独立选取一项落地，无需一次性全量开发。

> 同步参考：tvOS 端规划见 `SilkPlayerTV/Documentation/AUDIO_VIDEO_ROADMAP.md`。

---

## 一、当前已具备的能力基线

- **多声道音频解码（7.1 LPCM 无损上限）**：支持 AC-3、E-AC-3 (DD+)、Dolby TrueHD、DTS、DTS-HD HR/MA 软解为 2.0 / 5.1 / 7.1 Float32 LPCM 输出。
- **HDR 与杜比视界兼容渲染**：
  - Dolby Vision Profile 5：通过本地 Metal Shader 与 `DolbyVisionReshape` 完成 IPT 色域重塑，色彩正常；
  - Dolby Vision Profile 7 / 8.1 / 8.4 / 8.2：自动仲裁回退至 HDR10 / HLG / SDR 基础层渲染；
  - 支持 macOS 屏幕 EDR / HDR10 / HLG 渲染输出。

---

## 二、平台与驱动限制（不列入排期）

以下能力在现代 macOS CoreAudio / Apple Silicon 硬件及系统机制下受限严重或无开放通道：

- **TrueHD Atmos / DTS:X 空间对象渲染**：杜比/DTS 空间对象层属于闭源专利，开源解码器仅能提取底层 7.1 声道，无法点亮功放 Atmos / DTS:X 徽标。
- **TrueHD / DTS-HD MA 高码率 HBR 源码直通**：现代 macOS CoreAudio 对 HDMI HBR 透传支持极不稳定且驱动受限，直接软解为 7.1 LPCM 是更可靠的无损方案。
- **Dolby Vision Profile 7 双层 FEL 原生叠加**：Apple 硬件解码器仅原生支持单层 Profile 5 / 8。

---

## 三、分步可实施特性池（macOS 优先，按需挑选发版）

以下每项均可作为独立小版本（如 `2.3.x`、`2.4.x` 等）的核心卖点单独实施：

### 候选 1：DD+ Atmos (`E-AC-3 JOC`) 与 Apple 空间音频（推荐最先落地）
- **用户感知**：
  - 佩戴 AirPods / 使用 Mac 内置扬声器时可开启 Apple 空间音频与头部追踪；
  - 外接支持 Atmos 的回音壁/功放时，可触发系统 Dolby MAT (Atmos) 输出。
- **技术路径**：
  1. 在 `SilkAudioEngine` 新增 `AVSampleBufferAudioRenderer` + `AVSampleBufferRenderSynchronizer` 输出分支；
  2. 检测到 `E-AC-3 JOC` 音轨且启用空间音频时，绕过 FFmpeg 软解与 `AudioQueue`，直接将压缩帧封装为 `CMSampleBuffer` 喂给系统；
  3. 处理 `AudioQueue` 与 `AVSampleBufferRenderSynchronizer` 双时钟基准切换，确保 Seek、倍速与音轨切换平滑。
- **跨端复用**：代码位于 `SilkCoreKit`，完成后可直接同步反哺 `SilkCoreKit_tvos`。

### 候选 2：CoreAudio 独占模式（Hog Mode）AC-3 / DTS 5.1 源码直通（macOS 独有）
- **用户感知**：为使用光纤、USB 声卡或 HDMI 连接老款功放的桌面用户提供“源码直通”开关，可真实点亮功放 `Dolby Digital` / `DTS` 徽标。
- **技术路径**：
  1. 在 macOS 端 `SilkAudioEngine` 中通过 `kAudioDevicePropertyHogMode` 申请音频设备独占权；
  2. 将 AC-3 / DTS 5.1 核心帧按 IEC 61937 标准打包直通输出，并保留设备不支持时的自动回退 LPCM 保护。

### 候选 3：原生 Dolby Vision P5 / P8.1 / P8.4 硬件直通输出（外接 DV 显示器/电视）
- **用户感知**：Mac 外接支持杜比视界的电视或专业显示器时，可触发系统原生 Dolby Vision 信号输出与逐帧动态色调映射。
- **技术路径**：
  1. 新增基于 `AVSampleBufferDisplayLayer` 的硬件直通渲染通道，与现有自研 Metal 渲染管线并存（作为设置项或外接 DV 屏幕时的可选引擎）；
  2. 在 `SilkDemuxer` 实现 MKV/TS 到 `hvc1` + `dvcC`/`dvvC` `CMSampleBuffer` 的实时封装与异常流容错。
- **跨端复用**：可在 `SilkCoreKit` 与 `SilkCoreKit_tvos` 共用封装器。

### 候选 4：HDR10+ 动态元数据输出（Apple Silicon Mac）
- **用户感知**：外接支持 HDR10+ 的显示器或电视时，保留片源逐帧动态亮度元数据输出，替代静态 HDR10 PQ 渲染。
- **技术路径**：依赖候选 3 的 `AVSampleBufferDisplayLayer` 通道，在封装 `CMSampleBuffer` 时保留 `ITUT_T35` SEI 动态元数据。

### 候选 5：Dolby Vision Profile 7（蓝光原盘）转 Profile 8.1 原生输出 [暂时搁置 · 无时间表 · 不销项]
- **搁置原因（2026-12-06 确认）**：主动解析并改写 RPU 比特流结构在商业闭源发行场景下存在专利合规敏感度；对标 Infuse / Movist Pro 行业基线，遇到 Profile 7 维持安全回退 HDR10 基础层策略，暂不排入时间表但保留在候选池。
- **用户感知**：外接杜比视界显示设备播放 UHD 原盘 REMUX 时，同样可触发原生 Dolby Vision 信号（剥离双层 FEL 后保留 RPU 动态元数据）。
- **技术路径**：依赖候选 3 通道，在送帧前于解复用/包过滤阶段实时剥离 P7 增强层并重写 RPU NAL 为 P8.1。

---

## 四、隐形体验增强池（Zero-Config 底层静默实装，不增 UI 设置）

> **实施前置铁律**：动工任何一项前，必须先全局检索 `SilkCoreKit` 与 `SilkPlayer` 确认当前代码库尚未实装（避免与现有“逐帧步进 / 夜间对白增强 / EDR 采样 / Metal 锐化 / HDR 截图 / 宽银幕 PGS 偏移”等已有机制冲突或重复造轮子）。

1. **音频输出设备热插拔无感重锚（macOS / tvOS）**
   - 监听 `kAudioHardwarePropertyDefaultOutputDevice`（macOS）与 `AVAudioSession.routeChangeNotification`（tvOS），在拔插耳机/切换蓝牙/HDMI 变更时自动重算声道（如 7.1 ↔ 2.0 衰减混音）、重建 `AudioQueue` 并锚回当前 PTS，零爆音、零设置项。
2. **窗口跨屏拖拽自动刷新 EDR / 色彩上限（macOS）**
   - 在 `SilkMetalRenderView` 监听 `NSWindow.didChangeScreenNotification`，窗口跨 SDR 屏与 XDR HDR 屏拖拽时静默重采样 `maximumPotentialExtendedDynamicRangeColorComponentValue` 并刷新 `CAMetalLayer` EDR 状态。
3. **NAS / WebDAV 弱网断流静默自愈（macOS / tvOS）**
   - 在 `SilkDemuxer` 读取层针对非文件末尾（`currentPTS < duration - 2s`）的超时或断流错误，利用缓冲区保底并在后台指数退避重连，自动 Seek 回 `lastPTS` 无缝续播。
4. **字幕缺失字体无感知优雅回退（macOS / tvOS）**
   - 在字幕解析与渲染层建立系统 CJK 字体回退链（如 PingFang SC / Hiragino Sans GB），消灭特殊字幕字体缺失时的 `□□□` 方框乱码，不增加额外字体设置菜单。

---

## 五、已锁定版本排期目标（2026-11-28 拍板）

### `SilkPlayer 2.3.0`（下一版本目标 · 2026-11-28 锁定）
- **核心音频与画质大特性**：
  - 候选 1：DD+ Atmos (`E-AC-3 JOC`) 与 Apple 空间音频（`AVSampleBufferAudioRenderer`，完成后同步反哺 tvOS）；
  - 候选 2：macOS CoreAudio 独占模式 AC-3 / DTS 5.1 源码直通；
  - **画质增强 Pro（SDR 转 HDR 动态范围扩展 / Inverse Tone Mapping）**：
    - **UI 呈现**：免费版保留原有**「画质增强」**开关与全部现有能力（去色带/细节增强）；Pro 版原地替换为**「画质增强 Pro」**，不额外增加并列按钮；
    - **能力叠加与自动旁路**：开启「画质增强 Pro」在保留全部基础画质增强能力之上，叠加 SDR → HDR 动态范围拉伸（基于 Metal 管线与 `EDR Headroom` 采样，保护暗部/肤色并抑制硬字幕过曝）；当片源为原生 HDR/DV 或当前显示器不支持 EDR 时自动旁路扩展，仅运行基础增强。
- **已定稿功能与工程基建（源自 `FEATURE_PROPOSALS.md`）**：
  - `提案 043`：独立音乐播放器模式队列、曲目与播放进度记忆持久化；
  - `提案 040`：精准装机、匿名环境基线与脱敏崩溃诊断统计体系（对接 `analytics.silkplayer.com` 与 8087 看板）；
  - `提案 041`：品牌图标升级定稿装包（电影定焦镜头：免费版冰川蓝宝石 / Pro 徕卡红圈，同步官网与 App）；
  - `提案 044`：macOS Liquid Glass 原创定制矢量图标体系首轮装包测试（依据 `Documentation/assets/silkplayer_icons_liquid_glass.svg` 临时稿，补齐并替换播放器 HUD、设置模块及媒体库核心图标）。
- **Bug 修复与稳定性**：
  - `ISSUE-028`：修复 `PlayerWindowRootView.init()` 布局周期同步修改状态导致的 macOS 27.x 启动崩溃（免费版与 Pro 版同源）；
  - `ISSUE-029`：修复双窗口模式空闲态 `Cmd+N` 无法拉起第二窗口及 `WindowAccessor` 强行关窗竞态（升级为会话 ID 驱动 `WindowGroup(for: UUID.self)` 开窗，先建 Session 再开窗，彻底消灭先建后毁与布局期改状态）；
  - `ISSUE-026`：实装 1MB 轻量滚动稳定性监控埋点（睡眠/唤醒、Dock 遮挡、SMB `av_read_frame` 错误码、VideoToolbox 会话与缓冲水位）；
  - `ISSUE-027`：补齐 SRT/VTT `{\an8}` 顶部识别与并发多条底部 Cue 槽位固定防跳；
  - `ISSUE-030`：全面加固外挂字幕支持与 HUD 交互（补全各类外挂字幕格式与弹窗过滤、扩展语言标签与日韩编码、兼容 `Subs/<片名>/` 子目录、异步解析防主线程阻塞，评估 SMB/WebDAV 同目录探测；并将**字幕时间轴偏移调整**与字号缩放接入进度条 HUD 字幕按钮，优化微调交互）；
  - `ISSUE-031`：修复媒体库首页与详情页（`SilkProLibraryView` / `SilkMediaDetailView`）窗口拉伸缩放适配，并升级窗口几何管理为**单窗口双轨几何记忆**（独立记忆 `libraryWindowFrame` 自由缩放尺寸与 `playerWindowFrame` 贴片比例尺寸，进出播放平滑切换且互不残留比例锁；详情页放宽 `maxWidth: 960` 并增加窄屏纵向堆叠断点，媒体库窄屏 `< 1080pt` 工具栏改为折叠菜单而非直接隐藏）；
  - `ISSUE-032`：修复窗口播放时「媒体属性」浮窗（`SilkMediaInspectorView`）不自适应问题（移除贪婪 `maxHeight: .infinity` 消除底部大片留白，改为按内容紧凑包裹 + 小窗封顶滚动，并增加窄/小窗口宽度自适应收敛）。
- **体验与视觉打磨**：
  - `ISSUE-028`：收紧多行文本字幕行距，适度下调默认底部留白（不增设多余设置项）；
  - 将已有的 `subtitleScale` 字幕字号缩放与 `subtitleDelay` 时间轴偏移从顶部菜单栏透出到播放栏 HUD 字幕按钮 / 设置页，并优化 HUD 字幕按钮下的交互体验；
  - 底部 HUD 亮画面自适应对比度（**设计底线：绝不套实心框或高对比度盒子**，仅在亮色底图时柔和加深局部渐变晕影或微弱外投影）；
  - **免费版播放列表影片进度记忆可视化**：复用现成 `playbackProgressHistory` 持久化数据，在 `PlaylistManager` 加载时回填进度，并在播放列表行内展示极简进度/已看标记与上次播到集数高亮。
- **Zero-Config 隐形增强（全套落地，不增 UI 设置）**：
  - 音频输出设备热插拔无感重锚；
  - 窗口跨屏拖拽自动刷新 EDR / 色彩上限；
  - NAS / WebDAV / SMB 弱网断流静默自愈；
  - 字幕缺失字体无感知优雅回退。

### `SilkPlayer 2.4.0`（macOS 独立推进，不改动 tvOS）
- **原生硬件动态视界渲染引擎（推进 候选 3 + 候选 4；候选 5 暂时搁置不销项）**：
  - 候选 3：原生 Dolby Vision P5 / P8.1 / P8.4 硬件直通渲染（`AVSampleBufferDisplayLayer` 双引擎，不触碰自研解码与 RPU 改写；启用直通时自动旁路 Metal 画质增强与环境光）——**已落地**；
  - 候选 4：HDR10+ 动态元数据输出（Apple Silicon Mac）——**已落地**；
  - 候选 5（Dolby Vision Profile 7 剥离增强层转 Profile 8.1）：**暂时搁置，无时间表，不销项**，遇到 P7 继续回退 HDR10 基础层；
  - 验收基准：M4 + INNOCN 40C1R（DisplayHDR 400 / HDR10 兼容，无硬件 DV/HDR10+ 认证）下保证编码封装单元测试全绿、直通 HDR 输出色彩与稳定性无异常。
- **`2.3.0` 遗留音视频底层技术债补齐（任务 7 落地）**：
  - **`SwsContext` 4:2:2 / 4:4:4 软解兜底**：`SilkVideoDecoder` 为非 4:2:0/非 LE 软解帧补齐缓存 `SwsContext` 转换至 `P010` / `NV12` `CVPixelBuffer`；
  - **DV P5 MMR（多元回归）Metal 与缩略图兜底**：`DolbyVisionReshape`、`kernel.metal` 与 `SilkThumbnailEngine` 补齐 1–3 阶 MMR 系数解析与求值。
- **`提案 054`（`libass` 特效字幕引擎集成与系统字体栈构建）[2026-12-07 提升至 2.4.0 · 待实施]**：
  - 在 `SilkPlayer_LGPL_Build` 交叉编译 `libass` + `freetype` + `harfbuzz` + `fribidi` 双架构依赖，对接字幕渲染层并同步更新 `THIRD_PARTY.md` 许可证披露，待后续推进实施。

### 后续备忘池（不进 2.4.0，保留于 `FEATURE_PROPOSALS.md`）
- **macOS 端多语言扩展**（将 `L10n` / `SilkCoreL10n` 中英双语迁移对齐至 `Localizable.xcstrings`，扩展繁中/日/韩/德/法/意/西等语种；短期中英已够用，非紧迫）；
- ~~**`SilkVideoDecoder` 软解回退拷贝 SIMD 向量化优化**~~：**已于 2.3.x / 2.4.0 核实落地**（`convertSoftwareFrameToPixelBuffer` 已实装 `SIMD16<UInt8>` 8-bit 交错与 `SIMD8<UInt16>` `&<< 6` 10-bit P010 向量化，并新增 `SwsContext` 非 4:2:0 兜底）；
- 搁置/封存项：`提案 012`（剧集片头跳过）、`提案 028`（全局强调色）、`提案 036`（剧集缺集雷达）、`提案 039`（原生 WebDAV 点播）、`提案 010`（私人增强分支）。


