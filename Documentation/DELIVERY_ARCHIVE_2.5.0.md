# SilkPlayer 2.5.0 交付归档与核验基准 / Delivery Archive

### 1. 工程基准与定稿状态
- **目标版本**：`2.5.0`（正式功能版本，严格去 `v` 前缀；已本地定稿冻结）
- **仓库与分支**：
  - 开源前端 `/Volumes/2T/Projects/SilkPlayer/SilkPlayer`（分支 `main`，基线 `5f6a85e`）
  - 闭源内核 `/Volumes/2T/Projects/SilkPlayer/SilkCoreKit`（分支 `release/2.0.0`，基线 `bb33c3e`）
  - 依赖构建 `/Volumes/2T/Projects/SilkPlayer/SilkPlayer_LGPL_Build`（非 Git 目录，沿用 `n8.1.4` + `libass 0.17.5` / `freetype 2.15.0` / `harfbuzz 15.2.0` / `fribidi 1.0.18`）
- **提交作者规范**：`meowvia <meowvia@users.noreply.github.com>`
- **打包与镜像校验状态**：
  - 通用架构正式镜像：`build/SilkPlayer-2.5.0-universal.dmg`（`x86_64 + arm64` 轻量通用安装包）
  - **DMG SHA-256**：`b46f92dcee554c72115b2bdb9e1df407d033ed15e263d41dc4c8858f5f9aef28`
  - 已完成 `@rpath` 动态库依赖审计、`codesign --verify --deep --strict` 校验，并覆盖安装至 `/Applications/SilkPlayer.app`（`CFBundleShortVersionString = 2.5.0`）。
- **自动化验证状态**：
  - `python3 scripts/validate_xcstrings.py --audit-code`（1140 词条 0 错误）；
  - CI Mock 轨（`GITHUB_ACTIONS=true swift test`，含 `LiveStreamM1~M4`、`LocalizationMilestone2`、`Issue034And035`）通过；
  - 二进制集成轨（`swift test --build-system native`，含 `BugFixVerificationTests`、`GeometryAndTransformTests`、`LiveStreamM1~M4`、`ProLibraryAndLicenseTests`）通过。

### 2. 已完成并归档的核心内容
- **Pro 专属网络串流与 IPTV「直播 (Live)」中心**（`提案 053`）：落地 Pro 专属网络串流直连（`Cmd+U`）、M3U / M3U8 / TXT 与单条频道管理、SQLite 4 表 + FTS5 检索、多线路聚合与 `3.5s` 自动切源、20 MB LRU 台标缓存与字标兜底、直播态底栏与右侧换台抽屉复用、尾帧保活交叉淡入与防串台保护；全库零预置直播源并严格隔离在闭源 `SilkCoreKit`。
- **6 语种 LTR 全面国际化与实时切语架构**（`提案 055`）：双仓接入 `.xcstrings` 与独立资源 Bundle，覆盖 `en`、`zh-Hans`、`zh-Hant`、`es`、`fr`、`de` 六语种实时切换；完成长语种排版抗膨胀整改、Selector 驱动的系统菜单本地化及翻译门禁脚本。
- **播放窗口净化与左侧统一多协议源边栏底座**（`提案 062`）：移除 Pro 空播放窗口底部 IPTV 胶囊及强跳拦截，在 `SilkLANSourceDrawerView` 统一收口「媒体源」与「直播」原生管理菜单并按源动态对齐激活域（WebDAV / Jellyfin 留待 `2.6.0+` 接入）。
- **更新安全校验与稳定性收口**（`ISSUE-038`、`ISSUE-041` 订阅部分）：完成 `UpdateService` DMG 下载 SHA-256 校验、订阅拉取 20 MB 流式上限、非活跃窗口点击防误暂停及异常音频/软字幕切换稳定性修复。
- **SMB 高规格片源软字幕切轨、起播同步与拖动流畅度修复**：打通 PGS 图形字幕与高码率文本/ASS 字幕的辅助上下文快速窗口预读（消除 4 万包早期截断、取消文本字幕 300 条硬裁剪、修复 `isBitmapSub` 传参与 `appendPackets` 合并），修正冷启动音频抢跑与 `reanchor` 时钟偏移、收紧 `±0.55s/+0.65s` 音画纠偏阈值，并优化 SMB Seek 关键帧探测上限与远程缓冲启动水位（48 包/2.0s 收敛至 20 包/0.8s）。

### 3. 遗留至下版本处理事项
- **已知技术债**：`ISSUE-039`（双窗口缩略图单例 `reset()` 串扰）、`ISSUE-040`（`dav1d` 升级与 `videotoolbox.c` 补丁公开对齐）、`ISSUE-041`（台标单次响应体流式上限）顺延至 `2.5.1` / `2.6.0` 处理。
- **演进规划**：`提案 056`–`061` 及 `提案 062` 的新协议扩展部分均保留在 `2.6.0+` / `2.7.0` 规划队列，不阻塞 `2.5.0` 发布。

### 4. 文档事实源锚点
- 发布说明：[RELEASE_NOTES_2.5.0.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/RELEASE_NOTES_2.5.0.md)（已回填 SHA-256）
- 变更日志：[CHANGELOG.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/CHANGELOG.md)
- 已知问题：[KNOWN_ISSUES.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/KNOWN_ISSUES.md)
- 提案规划：[FEATURE_PROPOSALS.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/FEATURE_PROPOSALS.md)
- 第三方许可：[THIRD_PARTY.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/THIRD_PARTY.md)
