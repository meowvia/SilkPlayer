# SilkPlayer 2.3.0 交付归档与核验基准 / Delivery Archive

### 1. 工程基准与当前状态
- **目标版本**：`2.3.0`（严格去 `v` 前缀，已完成本地定稿与通用架构 DMG 打包，暂未提交推送及发布 GitHub Release）
- **仓库与分支**：
  - 开源前端 `/Volumes/2T/Projects/SilkPlayer/SilkPlayer`（分支 `main`，含 2.3.0 待提交定稿改动，基线 `62a273a`）
  - 闭源内核 `/Volumes/2T/Projects/SilkPlayer/SilkCoreKit`（分支 `release/2.0.0`，含 2.3.0 待提交定稿改动，基线 `46bda7a`）
  - FFmpeg 构建环境 `/Volumes/2T/Projects/SilkPlayer/SilkPlayer_LGPL_Build`（当前 `src/RELEASE` 为 `6.1.2`）
- **提交作者规范**：`meowvia <meowvia@users.noreply.github.com>`
- **自动化测试状态（交接实测记录）**：
  - 实库 `swift test`（同步最新 `SilkCoreKit.xcframework` 后）：`86` 个 XCTest 用例全部通过（0 failures），`1` 个 Swift Testing 基线用例通过。
  - CI Mock `GITHUB_ACTIONS=true swift test`：`86` 个 XCTest 用例执行通过（4 skipped, 0 failures），`1` 个 Swift Testing 基线用例通过。
- **分发打包产物**：
  - 通用架构正式镜像：`build/SilkPlayer-2.3.0-universal.dmg`（`x86_64 + arm64`，`otool -L` 全量 `@rpath` 合规，inside-out `codesign` 与挂载复核均通过）。
  - **DMG SHA-256**：`25889b86782dd5715659ad3af1972eda6495ea2751bc56c6addf7a023108808e`

### 2. 已完成并由用户/自动化验证的核心内容
- **媒体检查器升级**：`概览 | 流信息 | 状态` 三段式、响应 `Cmd + I` 直达流信息、完整解码/色彩/音频流字段及纯文本导出（`SilkMediaFormatHelper.formattedMediaInfo`、`SilkPlayerLayer`、`SilkDemuxer`、`SilkVideoDecoder`、`SilkAudioEngine`）。
- **4K / AV1 Seek 慢动作修复与稳定性诊断**：`FF_THREAD_FRAME | FF_THREAD_SLICE`、预热跳过软转像素、SIMD 转换、`audioPreRoll` 防关键帧追赶阻塞改造、`SilkThumbnailEngine` 4K/AV1 关键帧快刷与 `SilkStabilityDiagnostics`（`stability.log`）。实测《坠落2》拖动压在 80ms 内，音画同步（保留 `120ms` 原标准未放宽）。
- **音乐模式会话持久化与状态栏增强**：提案 043 队列/曲目/进度持久化及防加载抢占（已实测通过）；返回按钮改用 `arrow.uturn.backward`；状态栏替换为官方 Logo 且使用独立左键时间戳修复 `.accessory` 模式下双击切回前台（已实测通过）。
- **品牌视觉与权益核对**：Pro 黑曜石红圈与标准冰川蓝宝石图标、Liquid Glass 矢量图标全量替换、设置 4 项 Pro 徽章常显（含锁定态）、空间音频与源码直通保持免费、Pro 画质增强护肤/护白字无偏色复核通过。
- **稳定性与界面交互修复（ISSUE-027–032）**：`ISSUE-028`（`PlayerWindowRootView` 启动/双窗口闪退已测通过）、`ISSUE-027` 重叠字幕锚定、`ISSUE-029`（双窗口空闲态 `Cmd+N` 拉起与上限前置校验）、`ISSUE-030`（`Subs/<片名>/`、WebDAV 字幕探测、日韩编码与 HUD 延迟/字号菜单）、`ISSUE-031`（详情页 980pt 断点与 1280pt 宽屏放宽）、`ISSUE-032`（三档响应式媒体属性浮窗）、详情页返回按钮悬停隔离与 50pt 模糊缓存、退播严格串行 `drain -> close -> CVPixelBufferPoolFlush -> teardown -> trimAllMallocZones` 与海报缓存/图层瘦身。
- **音频热切换音画同步修复**：`SilkAudioEngine.shouldReconfigureOutputPipeline` 区分常规同声道 LPCM / Spatial `nativeRoute` 与跨声道 / Hog `reconfigure` + `onOutputPipelineRequiresResync` 原地对齐（`SilkPlayerEngine`、`SilkAudioOutputHelpers`、`test69`），已解决蓝牙切换音箱后丢缓冲导致永久音画不同步问题，并已重编部署 `/Applications/SilkPlayer.app`（1 分钟短切实测通过，待长测反馈）。

### 3. 定稿完成项与待发版收尾
1. **已实测及补齐定稿项**：
   - **隔夜长暂停 SMB 复播（`ISSUE-026`）**：2026-12-01 实测唤醒与断流重连通过；
   - **SMB 扫描中途掉线防误删库保护**（`SilkMediaLibraryEngine.swift`）：已实装 `fm.enumerator` `errorHandler`、枚举后 `rootURL` 可达性复核、`syncScannedRecords` 骤降保护与 `testSMBDisconnectProtectionAndSuddenDropGuard` 单测；
   - **CI Mock 存根同步**（`Sources/SilkCoreKitMock/SilkCoreKitMock.swift`）：已补齐 2.3.0 公开接口存根并验证 `GITHUB_ACTIONS=true swift test` 全绿；
   - **起播响应、SMB 播放让路、远程 4K/8K 缓冲垫片与退播内存即时回收优化（2026-12-03）**：完成 `@MainActor` 解耦与 Metal 着色器预编译缓存、播放期 SMB 扫盘/刮削/伴随字幕让路、远程起播/重缓冲垫片与 `128 MB` 上限放宽及退播 SQLite/`URLCache`/`malloc` 即时回收与 `32 MB` 海报缓存收口；
   - **Universal DMG 重打包替换**：已删除旧镜像并重打包 `SilkPlayer-2.3.0-universal.dmg`，`@rpath` 审计与内外签名校验通过，已补充更新 `RELEASE_NOTES_2.3.0.md` 与 `CHANGELOG.md`（均归类至优化项）；正式发布前需先拉取中文版更新内容供用户过目定稿。
   - **Open-GOP H.264 硬解失败自动降级软解与 2.3.0 限时活动提示（2026-12-04）**：`SilkVideoDecoder` 修复连续 VideoToolbox 报错死循环（一次重建仍失败后立即降级软解）；`Website/functions/api/version.js` 与 `UpdateService.swift` 接入 2026-12-07 00:00 UTC 前的限时 85 折极简提示（`SILK15X1` / `SILK15X3`），双路径 `swift test`（真内核 `86+1` / Mock `86(4 skipped)+1`）及通用 DMG 重打包安装验证通过。
2. **已确认后续版本路线（`2.4.0`）**：FFmpeg `7.1.x` + `av1_videotoolbox`（提案 045）、详情页演职员与 ClearLogo（提案 042 二期）、同文件夹全集关联导入（提案 047）、底部播控栏降对比度/收窄/细竖条滑块/移除 ±5s 按钮与整体下移贴底微调（提案 050）、智能九宫格海报截图候选（提案 051）、`libass` / `SwsContext` 4:2:2-4:4:4 兜底 / DV P5 MMR / 原生 `AVSampleBufferDisplayLayer`（P7 转 P8.1）/ 音频直通扩展，以及 `ISSUE-030` 剩余项（`smb://` 直连外挂字幕探测、HUD 字幕连续微调交互），待后续窗口跟进。
   - **2.4.0 任务 1–7 核销结论（2026-12-06）**：
     - **已落地核销**：FFmpeg `8.1.4` + `av1_videotoolbox`（提案 045）、原生 `AVSampleBufferDisplayLayer`（DV P5/P8.1/P8.4 与 HDR10+）、详情页演职员与 ClearLogo（提案 042 二期）、同文件夹全集关联导入（提案 047）、底部播控栏精简与微调（提案 050）、九宫格剧照海报截图（提案 051）、`SwsContext` 4:2:2/4:4:4 软解转换兜底（`SilkVideoDecoder`）、DV P5 MMR Metal/缩略图重塑（`DolbyVisionReshape` / `kernel.metal`）、`ISSUE-030` 剩余两项（`smb://` 挂载点路径映射字幕探测 + HUD 连续微调 Popover）。
     - **维持搁置 / 平台限制**：DV P7 转 P8.1（候选 5）因 RPU 比特流改写合规敏感度继续搁置不销项；TrueHD/DTS-HD HBR 源码直通属 macOS CoreAudio 驱动限制不排期。
     - **提升至 `2.4.0` 执行（2026-12-07 调整）**：`libass` 特效字幕引擎（`FEATURE_PROPOSALS.md` 提案 `054`）已由 `2.5.0+` 独立评估提升至 `2.4.0` 规划执行（待跨架构字体渲染 C 依赖栈集成推进）。
3. **择期正式发布时执行收尾**：
   - 更新官网 `Website` 版本号与下载镜像（参考 `Website/README.md`）；
   - 双库按规范提交代码、打无 `v` 标签 `2.3.0`、推送并发布 GitHub Release（`verify_release_asset.sh 2.3.0`）。

### 4. 文档事实源锚点
- 发布说明：`Documentation/RELEASE_NOTES_2.3.0.md`
- 变更日志：`CHANGELOG.md`
- 提案规划：`Documentation/FEATURE_PROPOSALS.md`（提案 040–045）
- 已知问题：`Documentation/KNOWN_ISSUES.md`（`ISSUE-026`–`032` 已修复/归档）
- 官网手册：`../Website/README.md`
