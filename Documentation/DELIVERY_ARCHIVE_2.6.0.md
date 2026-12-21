# SilkPlayer 2.6.0 交付归档与核验基准 / Delivery Archive

### 1. 工程基准与定稿状态
- **目标版本**：`2.6.0`（正式功能版本，严格去 `v` 前缀；待正式打包与合回 `main`）
- **仓库与分支**：
  - 开源前端 `/Volumes/2T/Projects/SilkPlayer/SilkPlayer`（分支 `feat/2.6.0`，代码与 CI 修复基线 `eec1a1e`，随后提交本组发布文档；`main @ dd34cdf` 与 `tag 2.5.0 @ 235173f` 保持冻结）
  - 闭源内核 `/Volumes/2T/Projects/SilkPlayer/SilkCoreKit`（分支 `feat/2.6.0`，最新提交 `380728a`；`release/2.0.0 @ d4813a3` 保持冻结）
  - 依赖构建 `/Volumes/2T/Projects/SilkPlayer/SilkPlayer_LGPL_Build`（沿用 FFmpeg `n8.1.4` + `libass 0.17.5` / `freetype 2.15.0` / `harfbuzz 15.2.0` / `fribidi 1.0.18`）
- **提交作者规范**：`meowvia <meowvia@users.noreply.github.com>`
- **CI 修复合入记录**（自 `main` 无冲突 cherry-pick 至 `feat/2.6.0`）：
  - `d8f2689` -> `e80c065`
  - `217f6a9` -> `e110d69`
  - `468e03c` -> `d353a1a`
  - `dd34cdf` -> `eec1a1e`
- **打包与镜像校验状态**：
  - 通用架构正式镜像：`[待正式 Universal DMG 打包后补录]`
  - **DMG SHA-256**：`[待正式 Universal DMG 打包后补录]`
  - 注：`SilkCoreKit.xcframework`（`arm64 + x86_64`）已于 `380728a` 重编、完成双架构 `.swiftinterface` 校验并同步至 `SilkPlayer/Packages/`。
- **自动化验证状态**：
  - `python3 scripts/validate_xcstrings.py --audit-code`（1182 词条，6 语种，0 错误）；
  - `./scripts/run_tests.sh`（cherry-pick 后复验）：`[1/2]` Local 二进制集成轨与 `[2/2]` `.build-ci` Mock 轨全部通过（含新增 `ExternalSUPSubtitleTests`、WebDAV `.nfo` 与旁挂海报测试、播放列表与音乐模式拖动排序测试、右键「媒体属性」菜单测试及既有回归套件）。

### 2. 已完成并归档的核心内容
- **杜比视界 Profile 7 -> 8.1 实时硬解直通**（`提案 063`）：闭源自研 RPU 转换与增强层剥离，零新增第三方开源依赖，支持异常帧 Metal 回退及检查器状态展示。
- **Pro 媒体库多协议扩展与统一凭证托管**（`提案 062`）：新增 WebDAV 直连（含 `.nfo` 元数据与旁挂海报/背景图/ClearLogo 识别，单次并发限流 4 请求）与 Jellyfin / Emby 媒体服务器接入，统一单主密钥 AES-GCM `SilkCredentialVault`。
- **IPTV EPG 电子节目单与稳定性改进**：支持直播中心/底栏/抽屉/快捷栏 EPG 展示，修复取消处理与持锁写盘问题。
- **外挂 `.sup`（蓝光 PGS）支持与二进制拖入崩溃修复**：新增 `SilkExternalSUPTrack` 内存映射与按需 FFmpeg `pgssub` 解码（12 条 LRU 缓存），同步在 `SilkSubtitleParser.parse` 入口拦截 `.sup`、`.idx`、二进制 `.sub`、`PG` 头、NUL 字节及超大载荷；`openSubtitleDialog()` 放行 `"sup"` 并统一显示 `PGS` 标识。
- **播放列表与纯音乐模式拖动排序**：`PlaylistManager` 支持双/单模式拖动重排并重映射当前索引/随机队列/历史并持久化；`SilkPlaylistDrawerView` 与 `SilkMusicModeView` 均接入上下半区 2pt 指示线拖动排序，不冲突外部 `.fileURL` 拖入，同步扩展 `SilkMusicModeHost` 协议与 `SilkCoreKitMock`。
- **播放顶栏减法与「媒体属性」视觉优化**（`提案 064`、`提案 065`）：全屏态隐藏置顶图钉并禁用快捷键/菜单切换；移除顶栏媒体信息按钮并收口至右键一级项「媒体属性」（`⌘I`），优化 `SilkMediaInspectorView` 半透明层次与信息排版。
- **安全、缓存与运行稳定性修复**：跨源重定向剥离敏感认证头、海报缓存键改为完整 URL FNV-1a 哈希、清理废弃 `InsecureTLSDelegate`、远端海报 32 MB 上限、非驻留 Dock 关闭保存播放列表、`UpdateService.hasPendingUpdate` 刷新与防连点、纯音频音量上限 100%、`CredentialVault` 解密快照缓存等。

### 3. 待执行收口步骤
- 正式执行 `package_app.sh 2.6.0 universal` 生成 Universal DMG，补录本文件与 `RELEASE_NOTES_2.6.0.md` 校验信息；
- 按发布指令将 `feat/2.6.0` 合回 `main`、打标签并部署官网（`Website/functions/api/version.js`、博客状态更新与 `sync_release.sh 2.6.0`）；
- `2.6.0` 冻结后审阅超大单文件/大模块切分评估方案。

### 4. 文档事实源锚点
- 发布说明：[RELEASE_NOTES_2.6.0.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/RELEASE_NOTES_2.6.0.md)
- 变更日志：[CHANGELOG.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/CHANGELOG.md)
- 提案规划：[FEATURE_PROPOSALS.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/FEATURE_PROPOSALS.md)
- 第三方许可：[THIRD_PARTY.md](file:///Volumes/2T/Projects/SilkPlayer/SilkPlayer/Documentation/THIRD_PARTY.md)
