# SilkPlayer 已知缺陷与故障排查台账 (2.5.0+)

> **历史归档锚点**：1.x 至 2.4.0 已收口核销的历史问题（含 ISSUE-001 至 ISSUE-037）已完整归档至 [KNOWN_ISSUES_ARCHIVE_v1_to_v2.4.md](Documentation/.archive/KNOWN_ISSUES_ARCHIVE_v1_to_v2.4.md)。本文档仅记录 `2.5.0-dev` 及后续活跃未闭环缺陷与技术债。

---

### 活跃技术债与触发提醒清单

- **ISSUE-040｜`Libavcodec` 内嵌 `dav1d 1.1.0` 升级与 `videotoolbox.c` 补丁公开对齐**（合规与安全债）
  - **位置**：`SilkPlayer_LGPL_Build`、`SilkPlayer/Packages/Libavcodec.xcframework`、`THIRD_PARTY.md`
  - **现状**：实测内嵌 `dav1d` 为 `1.1.0-0-g9593e62`（文档写 `1.2.1`），且本地修改 `videotoolbox.c`（`kCVPixelBufferMetalCompatibilityKey`）的 2 行补丁未随开源构建说明公开。
  - **触发提醒时机**：**2.6.0 第三梯队启动依赖升级维护回合时**升级 `dav1d` 至 1.4.x+ 并同步公开补丁。

---

### 已知策略取舍（现阶段明确暂不处理）

- **Developer ID 签名与公证**：用户明确现阶段不购买 Apple Developer 账号，维持 ad-hoc 签名方案。
- **ATS 明文放行（`NSAllowsArbitraryLoads = true`）**：为兼容用户自添的 `http://` 直播源与局域网 NAS，维持现状。
- **离线防破解水位（`CREEM1.` 凭据 / UI 层 `isProActive` 门控）与 `tmdb.js` 无 Key 代理**：当前阶段投入产出比低，暂不重构。

---

### 已核销记录（2026-12-15 · feat/2.6.0）

- **ISSUE-039｜双窗口缩略图单例 `reset()` 串扰**：`PlayerCore` 引入 `thumbnailSessionID`，`SilkThumbnailEngine` 新增 `activeSessionPaths` 会话所有权追踪与 `shouldResetActivePath` / `reset(forSession:)`，停播仅清理当前独占文件且不再误伤另一活跃窗口。
- **ISSUE-041（台标下载部分）｜IPTV 台标单次响应体大小上限**：`SilkLiveLogoCacheService` 默认远程抓取改用 `URLSession.bytes(for:)` 流式读取并设置 `defaultMaxRemoteResponseBytes = 5 MB` 硬上限（同步拦截 `expectedContentLength` 超限与流式字节超限）。

### 已核销记录（2026-12-13）

- **ISSUE-038｜应用内自动更新 DMG 缺少 SHA-256 完整性校验**：已在 `Website/functions/api/version.js` 增加 `sha256` 字段（顶层及 `assets.universal.sha256`），在 `UpdateService.swift` 中使用 `CryptoKit.SHA256` 对下载文件进行 1 MB 分块流式校验；服务端返回非空哈希时严格忽略大小写比对，不匹配即中止安装、删除临时 DMG 并弹出 6 语种本地化提示。
- **ISSUE-041（订阅拉取部分）｜IPTV 订阅拉取 20 MB 上限**：已在 `SilkLiveLibraryService.swift` 将 `loadPlaylistData` 改为流式读取并强制限制 20 MB。

### 已核销记录（2026-12-11）

- **Website 授权接口明文密钥硬编码与 `validate.js` 410 误判**：已将 `CREEM_API_KEY` 绑定至 Cloudflare Pages 加密环境变量，移除 `activate.js` / `validate.js` / `deactivate.js` 硬编码兜底，并修复 `validate.js` 将 Creem 429/5xx 瞬时故障误判为 HTTP 410 导致删除客户端 Keychain 的缺陷，已完成线上部署与验证。
