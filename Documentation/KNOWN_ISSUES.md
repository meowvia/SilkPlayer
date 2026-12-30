# SilkPlayer 已知缺陷与故障排查台账 (2.5.0+)

> **历史归档锚点**：1.x 至 2.4.0 已收口核销的历史问题（含 ISSUE-001 至 ISSUE-037）已完整归档至 [KNOWN_ISSUES_ARCHIVE_v1_to_v2.4.md](Documentation/.archive/KNOWN_ISSUES_ARCHIVE_v1_to_v2.4.md)。本文档仅记录 `2.5.0-dev` 及后续活跃未闭环缺陷与技术债。

---

### 活跃技术债与触发提醒清单

- 当前无活跃未核销技术债。

---

### 已知策略取舍（现阶段明确暂不处理）

- **Developer ID 签名与公证**：用户明确现阶段不购买 Apple Developer 账号，维持 ad-hoc 签名方案。
- **ATS 明文放行（`NSAllowsArbitraryLoads = true`）**：为兼容用户自添的 `http://` 直播源与局域网 NAS，维持现状。
- **离线防破解水位（`CREEM1.` 凭据 / UI 层 `isProActive` 门控）与 `tmdb.js` 无 Key 代理**：当前阶段投入产出比低，暂不重构。

---

### 已核销记录（2026-12-15 · feat/2.6.0）

- **ISSUE-040｜`Libavcodec` 内嵌 `dav1d` 升级至 `1.5.5` 与 `videotoolbox.c` 补丁公开对齐**：`SilkPlayer_LGPL_Build/build_dual_arch_with_dav1d.sh` 改为拉取并校验官方 `dav1d-1.5.5.tar.xz`（SHA-256: `ca96b1d0ba3f01f55de7231d775892b64994ba061aaeeaaa4f662a390b3abf9e`），通过 Meson + Ninja 原生双架构编译 `libdav1d.a`（API `7.0.0`）并重新构建部署 `SilkPlayer/Packages/Libav*.xcframework`；同时将 `libavcodec/videotoolbox.c`（`kCVPixelBufferMetalCompatibilityKey`）2 行补丁公开至 `Documentation/patches/ffmpeg-8.1.4-videotoolbox-metal.patch`，同步更新 `Documentation/THIRD_PARTY.md`。

- **ISSUE-039｜双窗口缩略图单例 `reset()` 串扰**：`PlayerCore` 引入 `thumbnailSessionID`，`SilkThumbnailEngine` 新增 `activeSessionPaths` 会话所有权追踪与 `shouldResetActivePath` / `reset(forSession:)`，停播仅清理当前独占文件且不再误伤另一活跃窗口。
- **ISSUE-041（台标下载部分）｜IPTV 台标单次响应体大小上限**：`SilkLiveLogoCacheService` 默认远程抓取改用 `URLSession.bytes(for:)` 流式读取并设置 `defaultMaxRemoteResponseBytes = 5 MB` 硬上限（同步拦截 `expectedContentLength` 超限与流式字节超限）。

### 已核销记录（2026-12-13）

- **ISSUE-038｜应用内自动更新 DMG 缺少 SHA-256 完整性校验**：已在 `Website/functions/api/version.js` 增加 `sha256` 字段（顶层及 `assets.universal.sha256`），在 `UpdateService.swift` 中使用 `CryptoKit.SHA256` 对下载文件进行 1 MB 分块流式校验；服务端返回非空哈希时严格忽略大小写比对，不匹配即中止安装、删除临时 DMG 并弹出 6 语种本地化提示。
- **ISSUE-041（订阅拉取部分）｜IPTV 订阅拉取 20 MB 上限**：已在 `SilkLiveLibraryService.swift` 将 `loadPlaylistData` 改为流式读取并强制限制 20 MB。

### 已核销记录（2026-12-11）

- **Website 授权接口明文密钥硬编码与 `validate.js` 410 误判**：已将 `CREEM_API_KEY` 绑定至 Cloudflare Pages 加密环境变量，移除 `activate.js` / `validate.js` / `deactivate.js` 硬编码兜底，并修复 `validate.js` 将 Creem 429/5xx 瞬时故障误判为 HTTP 410 导致删除客户端 Keychain 的缺陷，已完成线上部署与验证。
