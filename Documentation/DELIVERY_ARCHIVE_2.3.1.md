# SilkPlayer 2.3.1 交付归档与核验基准 / Delivery Archive

### 1. 工程基准与当前状态
- **目标版本**：`2.3.1`（维护修复版本，严格去 `v` 前缀）
- **仓库与分支**：
  - 开源前端 `/Volumes/2T/Projects/SilkPlayer/SilkPlayer`（分支 `main`，基线 `b6d6bb1`）
  - 闭源内核 `/Volumes/2T/Projects/SilkPlayer/SilkCoreKit`（分支 `release/2.0.0`，基线 `c4f071d`）
  - 官网仓库 `/Volumes/2T/Projects/SilkPlayer/Website`
  - Homebrew Tap `/opt/homebrew/Library/Taps/meowvia/homebrew-tap`（分支 `main`，基线 `e039269`）
- **提交作者规范**：`meowvia <meowvia@users.noreply.github.com>`
- **自动化测试状态（`./Scripts/run_tests.sh` 双路径实测记录）**：
  - 实库 `swift test`：`89` 个 XCTest 用例全部通过（0 failures），`1` 个 Swift Testing 基线用例通过。
  - CI Mock `GITHUB_ACTIONS=true swift test --scratch-path .build-ci`：`89` 个 XCTest 用例执行通过（4 skipped, 0 failures），`1` 个 Swift Testing 基线用例通过。
- **分发打包产物**：
  - 通用架构正式镜像：`build/SilkPlayer-2.3.1-universal.dmg`（`x86_64 + arm64`）
  - **DMG SHA-256**：`6ec722f4e9d8b59c77089bd3ae335a927aef10487900e294a97d1ed16dfb2289`

### 2. 已完成并验证的核心内容
- **自动起播防熄屏与状态释放**（[PlayerCore.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/PlayerCore.swift)）：修复 `openAsync` 自动起播路径未启用防熄屏断言导致播放黑屏问题；`detectMetadata(for:)` 后按 `isAudioOnly` 刷新断言；在 `.paused`、`.playedToTheEnd`、`.error` 状态下释放断言。
- **MP4/MOV 内嵌 `MOV_TEXT` (`tx3g`) 字幕解析修复**（`SilkDemuxer.swift`、`SilkSubtitleModel.swift`）：剥离 2 字节大端长度头及末尾修饰 box 消除乱码，修复空包清屏时间截断与离线/实时字幕重复显示问题；已重建 `SilkCoreKit.xcframework` 并同步至 `SilkPlayer/Packages/`，同时对齐 `SilkCoreKitMock.swift` 字幕去重存根以确保 CI Mock 测试全绿。
- **端内版本更新限时提示同步**（[UpdateService.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Sources/SilkPlayer/Shared/UpdateService.swift)）：`2.3.1` 同步接入 2026-12-07 00:00 UTC 前的限时 85 折提示（`SILK15X1` / `SILK15X3`）与过期回退逻辑。
- **回归单测补充**（[PlaybackActivityAndSubtitleTests.swift](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Tests/SilkPlayerTests/PlaybackActivityAndSubtitleTests.swift)）：覆盖防熄屏断言释放、实时字幕去重及 `2.3.1` 更新弹窗提示。

### 3. 文档事实源锚点
- 发布说明：`Documentation/RELEASE_NOTES_2.3.1.md`
- 变更日志：`CHANGELOG.md`
- 提案规划：`Documentation/FEATURE_PROPOSALS.md`
- 官网手册：`../Website/README.md`
