# SilkPlayer 2.6.0 更新弹窗文案（Edge JSON 定稿）

> 适用范围：通过服务端 Edge 更新接口下发给客户端的应用内更新弹窗（纯文本，无 Markdown 加粗符号）。
> 说明：今晚（2026-12-27）新增的远程缓冲条与「正在缓冲...」网速提示、EOF 尾帧排空、跳过 Emby/Jellyfin 无效 PROPFIND 及远程流跳过缩略图预热仅留作本地记录，不写入本更新弹窗及公开更新说明。

## 排版与兼容说明

1. 已安装在用户电脑上的 `2.5.0` 客户端弹出更新提示时，排版由旧版客户端决定（`UpdateService` 冷启动弹窗为 `NSAlert` 默认左对齐；设置页与主窗口 SwiftUI `.alert` 会把正文每行一起居中）。服务端文本**不要**用前导空格硬凑居中，避免不同系统字体与语言下错位。
2. 如需在 `2.6.0` 及后续版本中实现「标题居中 + 更新列表左对齐悬挂缩进 + 底部操作提示居中」，需在 `UpdateService.swift`、`SilkSettingsView.swift`、`AppShellView.swift` 三处统一使用自定义弹窗视图。
3. `UpdateService.compactGitHubReleaseNotes` 在 Edge 接口不可达、回退读取 GitHub Release 正文时，仅抓取 `- `、`* ` 或 `• ` 开头的最多 4 行。

## 六语种 JSON 字段（可直接合入 Edge 版本接口）

```json
{
  "notes_zh_hans": "SilkPlayer 2.6.0 更新内容：\n• 媒体库新增 WebDAV、Jellyfin、Emby 协议支持与界面改版\n• 新增 7 天全功能 SilkPlayer Pro 免费体验\n• 全新影片规格图标\n• 杜比视界 Profile 7 硬件直通\n• IPTV 节目单（EPG）\n• 字幕上下位置调整与外挂 SUP 字幕\n• 播放列表与音乐模式拖拽排序",
  "notes_zh_hant": "SilkPlayer 2.6.0 更新內容：\n• 媒體庫新增 WebDAV、Jellyfin、Emby 協定支援與介面改版\n• 新增 7 天全功能 SilkPlayer Pro 免費體驗\n• 全新影片規格圖示\n• 杜比視界 Profile 7 硬體直通\n• IPTV 節目單（EPG）\n• 字幕上下位置調整與外掛 SUP 字幕\n• 播放清單與音樂模式拖曳排序",
  "notes_en": "What's New in 2.6.0:\n• WebDAV, Jellyfin, and Emby support with redesigned Media Library UI\n• 7-day full-featured SilkPlayer Pro free trial\n• Redesigned media spec icons\n• Dolby Vision Profile 7 hardware passthrough\n• IPTV program guide (EPG)\n• Subtitle vertical position adjustment and external SUP subtitles\n• Drag reordering for playlists and Music Mode",
  "notes_es": "Novedades en 2.6.0:\n• Soporte para WebDAV, Jellyfin y Emby con interfaz de biblioteca renovada\n• Prueba gratuita de 7 días de SilkPlayer Pro completo\n• Nuevos iconos de especificaciones de vídeo\n• Paso directo por hardware de Dolby Vision Profile 7\n• Guía de programas IPTV (EPG)\n• Ajuste de posición vertical de subtítulos y subtítulos SUP externos\n• Reordenación arrastrando en listas de reproducción y modo Música",
  "notes_fr": "Nouveautés de la version 2.6.0 :\n• Prise en charge de WebDAV, Jellyfin et Emby avec interface de bibliothèque repensée\n• Essai gratuit de 7 jours de SilkPlayer Pro complet\n• Nouvelles icônes de spécifications vidéo\n• Passthrough matériel Dolby Vision Profile 7\n• Guide des programmes IPTV (EPG)\n• Réglage de la position verticale des sous-titres et sous-titres SUP externes\n• Réorganisation par glisser-déposer pour les listes et le mode Musique",
  "notes_de": "Neu in 2.6.0:\n• WebDAV-, Jellyfin- und Emby-Unterstützung mit überarbeiteter Mediathek-Oberfläche\n• 7 Tage kostenlose Testversion von SilkPlayer Pro\n• Neu gestaltete Medienspezifikations-Symbole\n• Dolby Vision Profile 7 Hardware-Passthrough\n• IPTV-Programmführer (EPG)\n• Vertikale Untertitelposition und externe SUP-Untertitel\n• Neuanordnen per Drag-and-Drop für Wiedergabelisten und Musikmodus"
}
```
