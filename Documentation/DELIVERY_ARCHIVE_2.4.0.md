# SilkPlayer 2.4.0 交付归档与核验基准 / Delivery Archive

### 1. 工程基准与当前状态
- **目标版本**：`2.4.0`（正式功能版本，严格去 `v` 前缀）
- **仓库与分支**：
  - 开源前端 `/Volumes/2T/Projects/SilkPlayer/SilkPlayer`（分支 `main`，基线 `d9f5e0b`）
  - 闭源内核 `/Volumes/2T/Projects/SilkPlayer/SilkCoreKit`（分支 `release/2.0.0`，基线 `63adfe3`）
  - 依赖构建 `/Volumes/2T/Projects/SilkPlayer/SilkPlayer_LGPL_Build`（非 Git 目录，`n8.1.4` + `libass 0.17.5` / `freetype 2.15.0` / `harfbuzz 15.2.0` / `fribidi 1.0.18`）
  - Homebrew Tap `/opt/homebrew/Library/Taps/meowvia/homebrew-tap`（分支 `main`，基线 `f1e3bba`）
- **提交作者规范**：`meowvia <meowvia@users.noreply.github.com>`
- **打包与镜像校验状态**：
  - 通用架构正式镜像：`build/SilkPlayer-2.4.0-universal.dmg`（`x86_64 + arm64`）
  - **DMG SHA-256**：`95dbd33d10640d07d1220eb5d3424c1dd4d8eb08185f3b2a6c7977ee5fd67772`
  - 挂载镜像 `@rpath` 动态库依赖审计与 `codesign --verify --deep --strict` 均已通过。

### 2. 已完成并归档的核心内容
- **画质增强 Pro 全面升级与媒体库详情页视觉升级**（`提案 052`、`ISSUE-037`）：重构 Pro 画质增强管线并强化肤色与字幕保护；详情页新增影片大海报、ClearLogo 双阈值保护、演职员肖像与多主题遮罩适配。
- **`libass` 特效字幕引擎与内嵌字体栈**（`提案 054`）：集成 FFmpeg `n8.1.4`（LGPL）与 `libass 0.17.5` / `freetype 2.15.0` / `harfbuzz 15.2.0` / `fribidi 1.0.18`（`@rpath` 隔离），支持 ASS/SSA 特效与视频内嵌字体自动加载，并补齐 `smb://` 挂载卷映射外挂字幕探测与 HUD 连续微调 Popover。
- **M 系列 Mac 原生 AV1 硬件加速与动态视界增强**（`提案 045`）：启用 M3/M4+ 原生 AV1 VideoToolbox 硬解，优化杜比视界与高规格 HDR 播放管线。
- **Pro 专属海报截图与单集导入全集关联**（`提案 051`、`提案 047`）：支持智能九宫格剧照海报截图及打开单集自动导入同文件夹系列全集。
- **底部播控栏整改精简**（`提案 050`）：精简冗余按钮、重排三段式分区并优化贴底边距。
- **HDR 仲裁、顶栏防碰撞、菜单栏多语一致与全屏转场加固**（`ISSUE-033`、`ISSUE-034`、`ISSUE-035`、`ISSUE-036`）：统一 `SilkColorArbitration` 下游路由与媒体库 `hdr_format_tag`，落地 `HUDTopBarLayoutEngine` 防碰撞、`SilkMainMenuLocalizer` 与 `AppleLanguages` 同步，以及全屏转场与 Metal 并发状态加固。

### 3. 文档事实源锚点
- 发布说明：[RELEASE_NOTES_2.4.0.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/RELEASE_NOTES_2.4.0.md)（已回填 SHA-256；`ISSUE-036/037` 按约定不写入）
- 变更日志：[CHANGELOG.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/CHANGELOG.md)
- 已知问题：[KNOWN_ISSUES.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/KNOWN_ISSUES.md)（`ISSUE-033`~`037` 已收口）
- 提案规划：[FEATURE_PROPOSALS.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/FEATURE_PROPOSALS.md)（`提案 054` 已落地销项；`2.5.0`–`2.7.0` 路线图已定稿）
- 第三方许可：[THIRD_PARTY.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/THIRD_PARTY.md)
