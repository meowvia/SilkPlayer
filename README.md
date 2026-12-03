<div align="center">

<img src="Resources/AppIcon_Pro_1024.png" alt="SilkPlayer Pro Logo" width="128" />

# SilkPlayer

<p>
  <b>基于 Swift、Metal 与 AppKit 构建的 macOS 原生影视媒体库与本地播放器。</b><br>
  <b>A native macOS cinema media library and player built with Swift, Metal, and AppKit.</b><br>
  支持 4K/8K 硬件解码与杜比视界色彩还原、智能片名清洗与自然排序、自动聚合海报墙及独立无损音乐模式。<br>
  Hardware-accelerated 4K/8K HDR &amp; Dolby Vision playback, smart title parsing &amp; natural sorting, automated poster wall, and standalone lossless music mode.
</p>

<p>
  <a href="https://github.com/meowvia/SilkPlayer/releases/tag/2.3.0"><img src="https://img.shields.io/badge/版本-2.3.0-blue?style=flat-square" alt="最新版本 2.3.0" /></a>
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-14.0%2B-black?style=flat-square&logo=apple" alt="macOS" /></a>
  <a href="https://www.apple.com/mac/"><img src="https://img.shields.io/badge/架构-Apple%20Silicon%20%7C%20Intel%20Universal-orange?style=flat-square&logo=apple" alt="架构" /></a>
  <a href="https://swift.org"><img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift" alt="Swift 6" /></a>
  <a href="scripts/run_tests.sh"><img src="https://img.shields.io/badge/测试-87%20项全部通过-brightgreen?style=flat-square" alt="自动化测试" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/许可证-LGPL--3.0-blue?style=flat-square" alt="许可证" /></a>
  <a href="https://silkplayer.com"><img src="https://img.shields.io/badge/官网-silkplayer.com-2b231c?style=flat-square" alt="官方网站" /></a>
</p>

<br>

<img src="Documentation/Screenshots/zh_01.png" alt="SilkPlayer 影视媒体库海报墙" width="94%" />

<br>
<sub><em>SilkPlayer 2.3.0 · macOS 原生架构 · 本地、外置硬盘与 NAS 海报墙 · 4K/8K 杜比视界与 HDR 播放</em></sub><br>
<sub><em>Native macOS Architecture · Local, External Drive &amp; NAS Poster Wall · 4K/8K Dolby Vision &amp; HDR Playback</em></sub>

</div>

<br>

---

### 产品概述 / Product Overview

> **开箱即用、零广告、无后台常驻 / Out-of-the-Box, Zero Ads, No Background Daemons**  
> 常用画质与播控参数默认调优，无需繁琐配置；免费版完整提供核心播放能力，Pro 版进一步解锁媒体库海报墙与独立音乐模式。  
> Essential playback defaults are tuned out of the box with no bloated settings. The Free edition keeps the core playback engine complete, while Pro unlocks the automated media library and standalone music mode.

SilkPlayer 基于 Swift、SwiftUI、AppKit 与 Metal 原生开发，兼顾轻量启动与高码率视频播放稳定性。无论是通过访达直接拖入播放本地散片，还是将本机目录、外置硬盘与局域网 SMB/NFS/WebDAV 共享聚合为私人海报墙，都能保持统一、直观的原生交互体验。

Built natively on Swift, SwiftUI, AppKit, and Metal, SilkPlayer pairs fast startup with stable high-bitrate playback. Whether playing individual local files via drag-and-drop or organizing Mac folders, external drives, and LAN SMB/NFS/WebDAV shares into a poster wall, every view follows native macOS conventions.

---

### 核心功能与实机全景 / Feature Highlights &amp; Visual Tour

> 采用**左中右英分栏要点 + 对应实机界面直览**，按 4 大核心场景编排；全部功能要点均配有实机截图对照。  
> Organized into 4 core scenarios with **side-by-side bilingual highlights** paired directly with live application screenshots.

---

#### 1. 智能整理、媒体库海报墙与多季剧集聚合 / Smart Parsing, Poster Wall &amp; Multi-Season Merging

<table>
  <tr>
    <th width="50%" align="left">中文特性说明</th>
    <th width="50%" align="left">English Highlights</th>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <ul>
        <li><b>智能片名清洗（免费版可用）</b>：自动剥离压制组后缀、编码/分辨率/音轨技术标签及网站广告前后缀，将杂乱文件名还原为干净标题（如 <code>Dune.2024.2160p.WEB-DL.x265.DDP5.1-Group.mkv</code> → <code>Dune (2024)</code>）。</li>
        <li><b>播放列表自然排序（免费版可用）</b>：导入多文件夹或整季剧集时，按 <code>SxxExx</code>、<code>EPxx</code>、<code>第X集</code> 及中英文数字混合自然排序，避免字典序把第 10 集排到第 2 集之前。</li>
        <li><b>全源一体接入（Pro 独享）</b>：无需 NAS 即可添加 Mac 本机目录与外置硬盘；同时支持局域网自动发现群晖、威联通、TrueNAS、Windows SMB/NFS 共享，免去访达手动挂载。</li>
        <li><b>多季嵌套与跨目录自动合并（Pro 独享）</b>：穿透识别多季并列及季下嵌套压制组子目录（同时隔离公共季目录下的不同剧集），并结合 TMDB ID 两遍聚类，将分散在不同命名或中英文文件夹中的同一剧集自动合并为单张海报卡片与连续分集列表。</li>
        <li><b>容器级规格实测与掉线防误删</b>：通过 FFmpeg 探针实测 4K/8K、HDR、杜比视界与声道参数（不靠文件名猜测）；网络共享中途掉线时自动拦截记录骤降，保护已有片库不被误清。</li>
        <li><b>双栏详情与批量管理（Pro 独享）</b>：展示海报、背景环境光、剧情简介与实测音画规格标签，右侧关联推荐同片库相似影片，支持批量切换分类与重置观看进度。</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <ul>
        <li><b>Smart Title Cleaning (Free)</b>: Automatically strips release group tags, codec/resolution/audio markers, and site banners to restore clean titles (e.g. <code>Dune.2024.2160p.WEB-DL.x265.DDP5.1-Group.mkv</code> → <code>Dune (2024)</code>).</li>
        <li><b>Natural Playlist Sorting (Free)</b>: Sorts imported series and multi-folder queues naturally across <code>SxxExx</code>, <code>EPxx</code>, and localized episode numbering so Episode 10 never precedes Episode 2.</li>
        <li><b>Local, External &amp; LAN Sources (Pro)</b>: Add local Mac folders or external drives without a NAS, or auto-discover LAN SMB/NFS shares (Synology, QNAP, TrueNAS, Windows) without manual Finder mounting.</li>
        <li><b>Nested Seasons &amp; Cross-Folder Merging (Pro)</b>: Resolves multi-season layouts and nested release subdirectories while isolating shared season folders, clustering split bilingual or differently named folders via TMDB ID into one unified series entry.</li>
        <li><b>FFmpeg Stream Probing &amp; Disconnect Guard</b>: Probes actual 4K/8K, HDR, Dolby Vision, and audio specs via FFmpeg rather than filename guessing, and blocks sudden record drops if a network share disconnects mid-scan.</li>
        <li><b>Detail View &amp; Batch Actions (Pro)</b>: Displays 3D poster shadows, ambient backdrop lighting, probed technical badges, related library picks, and batch category or progress controls.</li>
      </ul>
    </td>
  </tr>
</table>

<table>
  <tr>
    <td width="50%" align="center"><b>01. 影视海报墙全景（本地 / 外置硬盘 / NAS）<br>Media Library Poster Wall (Local, External &amp; NAS)</b></td>
    <td width="50%" align="center"><b>02. 多源全量聚合与影视分类管理<br>Multi-Source Aggregation &amp; Categories</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/zh_01.png" alt="影视海报墙全景" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/zh_02.png" alt="多源分类管理" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>自适应海报网格，悬停单点快捷播放，支持快速移出继续观看<br>Adaptive poster grid with hover-to-play and quick watchlist pruning</sub></td>
    <td align="center"><sub>全部媒体源下拉切换、电影与剧集分流、顶部栏快速筛选<br>Dropdown source switcher, movie/series split, and top-bar filtering</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center"><b>03. 电影沉浸详情页与 4K 杜比视界规格标签<br>Movie Detail View &amp; Technical Badges</b></td>
    <td width="50%" align="center"><b>04. 连续剧分季选集大网格与相似好片推荐<br>TV Series Multi-Season Grid &amp; Recommendations</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/zh_03.png" alt="电影双栏详情" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/zh_04.png" alt="剧集多季选集" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>背景环境光、立体海报投影、剧情简介与实测音画规格标签<br>Ambient glow, 3D poster shadow, synopsis, and probed media badges</sub></td>
    <td align="center"><sub>分季选集抽屉与逐集断点记忆，右侧联动推荐相似影片<br>Multi-season episode drawer with resume state and related picks</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center"><b>10. 媒体库欢迎页与核心能力概览<br>Library Welcome &amp; Feature Walkthrough</b></td>
    <td width="50%" align="center"><b>11. 本地目录与局域网共享接入引导<br>Local Folder &amp; LAN Storage Onboarding</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/zh_10.png" alt="媒体库欢迎页与核心能力概览" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/zh_11.png" alt="本地目录与局域网共享接入引导" width="100%" /></td>
  </tr>
  <tr>
    <td width="50%" align="center"><b>12. 局域网设备全自动扫描发现列表<br>Automatic LAN Storage Device Discovery List</b></td>
    <td width="50%" align="center"><b>13. 远程共享服务连接与多目录勾选<br>Remote Share Authentication &amp; Folder Selection</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/zh_12.png" alt="局域网设备自动发现" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/zh_13.png" alt="远程共享目录勾选" width="100%" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>支持直接勾选本机与外置硬盘目录，或自动扫描局域网共享服务，免访达挂载一键建库<br>Select Mac local/external folders directly or auto-discover LAN shares without Finder mounting</sub></td>
  </tr>
</table>

<br>

#### 2. 4K/8K 硬解、杜比视界播放与三栏媒体检查器 / 4K/8K HDR Playback &amp; Media Inspector

<table>
  <tr>
    <th width="50%" align="left">中文特性说明</th>
    <th width="50%" align="left">English Highlights</th>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <ul>
        <li><b>4K / 8K 硬件加速与高码率缓冲</b>：硬件加速直通解码，局域网 4K/8K 缓冲上限达 128 MB，快速拖动后迅速恢复同步；老旧 Open-GOP H.264 硬解异常时自动切换软解续播。</li>
        <li><b>杜比视界与 HDR 色彩还原</b>：完整保留 Mac 屏幕高动态范围，准确还原暗部与高光层次；支持全色阶判定与 Profile 8.4 / HLG 色彩校正。</li>
        <li><b>Pro 画质增强与黑边环境光（Pro 可选）</b>：Pro SDR→HDR 逆色调映射加强对人物肤色与纯白硬字幕的防偏色保护；可选开启宽银幕黑边柔和环境光延展。</li>
        <li><b>三栏媒体检查器（<code>Cmd + I</code>）</b>：分为「概览」「流信息」「状态」三栏，展示解码方式、色彩空间、动态范围、音频布局及实时音画同步指标，支持一键复制纯文本规格。</li>
        <li><b>字幕控制与多目录兼容</b>：播控栏与菜单内置字幕延迟微调（<code>±0.1s / ±0.5s / ±1.0s</code>）与字号缩放，支持同级、<code>Subs/&lt;片名&gt;/</code> 及 WebDAV 外挂字幕自动探测，完善 PGS 图形字幕与 ASS 位置防重叠排版及中日韩字符兼容。</li>
        <li><b>纯透明悬浮播控与时间轴缩略图</b>：播放时自动隐退不遮挡画面，光标悬停进度条即时预览高清关键帧缩略图。</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <ul>
        <li><b>4K &amp; 8K Hardware Acceleration</b>: Hardware-accelerated pipeline with a 128 MB LAN buffer ceiling for smooth seeking, plus automatic software decoding fallback when legacy Open-GOP H.264 hardware decoding errors occur.</li>
        <li><b>Dolby Vision &amp; HDR Fidelity</b>: Preserves Mac display dynamic range for shadow depth and highlights with accurate full-range and Profile 8.4 / HLG color handling.</li>
        <li><b>Pro Picture Enhancement &amp; Ambient Fill (Pro)</b>: Pro SDR-to-HDR tone mapping protects skin tones and pure-white hardsubs against color shift, alongside optional ambient letterbox fill.</li>
        <li><b>Three-Tab Media Inspector (<code>Cmd + I</code>)</b>: Splits technical details into <code>Overview</code>, <code>Streams</code>, and <code>Stats</code> with live sync/seek metrics and one-click plain-text export.</li>
        <li><b>Subtitle Timing &amp; Multi-Source Discovery</b>: Adjust subtitle offset (<code>±0.1s / ±0.5s / ±1.0s</code>) and font size directly in the HUD or menu; auto-discovers adjacent, <code>Subs/&lt;title&gt;/</code>, and WebDAV subtitles with anti-overlap ASS/PGS layout and CJK encoding fallback.</li>
        <li><b>Floating Controls &amp; Hover Thumbnails</b>: Translucent floating controls fade out during playback; hovering along the scrubber previews keyframes.</li>
      </ul>
    </td>
  </tr>
</table>

<table>
  <tr>
    <td width="50%" align="center"><b>05. 4K UHD 杜比视界高动态画质直出<br>4K UHD Dolby Vision High-Fidelity Playback</b></td>
    <td width="50%" align="center"><b>06. 纯透明悬浮播控栏与毫秒级进度微调<br>Transparent Floating Scrubber &amp; Controls</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/zh_05.png" alt="杜比视界高清播放" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/zh_06.png" alt="纯透明悬浮时间轴" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>完整保留暗部细节与高光层次，真实还原 HDR / 杜比视界色彩<br>Preserves shadow depth and specular highlights with accurate HDR / Dolby Vision tone</sub></td>
    <td align="center"><sub>纯透明悬浮播控胶囊，播放时自动隐退，无实心底框遮挡画面<br>Floating pill controls fade away cleanly with zero opaque bottom boxes</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><b>07. 三栏媒体信息检查器与实时流状态面板<br>Three-Tab Media Inspector &amp; Live Stream Properties</b></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="Documentation/Screenshots/zh_07.png" alt="视频详细属性面板" width="80%" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>按 <code>Cmd + I</code> 查看概览、流信息与实时状态参数，支持一键复制完整技术规格<br>Press <code>Cmd + I</code> to inspect Overview, Streams, and Stats with one-click plain-text copy</sub></td>
  </tr>
</table>

<br>

#### 3. 独立桌面黑胶音乐播放器与无损曲库（Pro 独享） / Standalone Vinyl Music Mode &amp; Lossless Library (Pro Exclusive)

<table>
  <tr>
    <th width="50%" align="left">中文特性说明</th>
    <th width="50%" align="left">English Highlights</th>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <ul>
        <li><b>双轨独立音频模式（Pro 独享）</b>：支持展开队列模式与极简桌面伴侣小卡片切换，与视频播放窗口独立运作，互不干扰。</li>
        <li><b>状态栏官方图标与双击唤出（Pro 独享）</b>：收起至顶部菜单栏后显示 SilkPlayer 官方图标，左键单击展开播控菜单，双击图标快速切回播放器窗口。</li>
        <li><b>播放列表会话记忆持久化（Pro 独享）</b>：自动记录当前音频队列、曲目与播放进度；同列表重新打开从断点续播，新列表按当前循环或随机模式起播。</li>
        <li><b>无损高解析音频直出</b>：支持 FLAC、APE、WAV、DSD、DTS 等无损音频解码，搭配空间音频与多声道平衡输出（空间音频与源码直通面向所有用户免费开放）。</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <ul>
        <li><b>Standalone Audio Mode (Pro)</b>: Switch between an expanded playlist window and a compact desktop companion card independently of video playback.</li>
        <li><b>Menu Bar Icon &amp; Double-Click Restore (Pro)</b>: Displays the official SilkPlayer icon in the menu bar when minimized, supporting left-click controls and double-click to bring the window back.</li>
        <li><b>Playlist Memory Persistence (Pro)</b>: Automatically saves your active audio queue, track, and position—resuming the same list from its checkpoint or starting new lists with your active repeat/shuffle mode.</li>
        <li><b>Lossless Audio Decoding</b>: Decodes FLAC, APE, WAV, DSD, and DTS with balanced multichannel downmixing; Spatial Audio and Bitstream Passthrough remain free for all users.</li>
      </ul>
    </td>
  </tr>
</table>

<table>
  <tr>
    <td width="50%" align="center"><b>08. 独立音乐播放器：展开模式与黑胶旋转视窗<br>Music Mode: Expanded Queue &amp; Vinyl Visualizer</b></td>
    <td width="50%" align="center"><b>09. 独立音乐播放器：极简桌面伴侣小卡片<br>Music Mode: Minimal Desktop Companion Card</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/zh_08.png" alt="独立音乐播放器展开模式" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/zh_09.png" alt="独立音乐播放器极简卡片" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>黑胶旋转视窗与动态光晕，支持状态栏双击快速唤出与列表记忆<br>Rotating vinyl visualizer with ambient glow, double-click menu bar restore, and queue memory</sub></td>
    <td align="center"><sub>紧凑桌面伴侣卡片，清晰呈现专辑封面与快捷播控按钮<br>Compact desk companion card with album artwork and quick controls</sub></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><b>14. 本地无损音频曲库一体化管理<br>Local Lossless Audio Track Library Management</b></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="Documentation/Screenshots/zh_14.png" alt="本地音乐曲库管理" width="80%" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>集中管理本地无损曲目，支持按歌手、专辑与曲目快速检索定位<br>Centralized lossless track management with instant artist, album, and song search</sub></td>
  </tr>
</table>

<br>

#### 4. 免费版 vs. Pro 版功能边界与原生设置 / Free vs. Pro Boundaries &amp; Native Preferences

<table>
  <tr>
    <th width="50%" align="left">免费版（永久免费） / Free Edition</th>
    <th width="50%" align="left">专业版 / SilkPlayer Pro</th>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <ul>
        <li>完整 4K/8K 硬件加速解码、HDR 与杜比视界播放，支持 MP4/MKV/MOV/FLV/TS/WebM/AVI 等封装。</li>
        <li><b>空间音频与源码直通</b>面向所有用户免费开放。</li>
        <li><b>智能片名清洗、播放列表自然排序、拼音快搜</b>、三栏媒体检查器（<code>Cmd + I</code>）、字幕微调与悬浮缩略图预览完整可用。</li>
        <li>静态低占与零后台常驻，退出播放立即回收解码与缓冲区内存。</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <ul>
        <li><b>Pro 媒体库海报墙与智能刮削</b>：本地目录、外置硬盘与 LAN SMB/NFS 自动扫描、多季嵌套识别与跨文件夹剧集自动合并。</li>
        <li><b>Pro 独立音乐模式</b>：独立黑胶视窗、极简桌面小卡片、状态栏双击唤出与播放列表进度持久化。</li>
        <li><b>Pro 画质增强与黑边环境光</b>：SDR→HDR 逆色调映射（含肤色与纯白硬字幕保护）及黑边柔和延展微光。</li>
        <li>设置页统一以常显 <code>PRO</code> 徽章区分高阶项与激活状态，支持跨 Mac 设备观影进度同步。</li>
      </ul>
    </td>
  </tr>
</table>

<table>
  <tr>
    <td width="50%" align="center"><b>15. 通用设置：外观、Liquid Glass 图标与 4 款主题<br>General Settings: Appearance, Icons &amp; 4 Themes</b></td>
    <td width="50%" align="center"><b>16. 播放设置：空间音频免费开放与 Pro 画质增强徽章<br>Playback Settings: Free Spatial Audio &amp; Pro Badges</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/zh_15.png" alt="通用设置与主题切换" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/zh_16.png" alt="播放与画质增强设置" width="100%" /></td>
  </tr>
  <tr>
    <td width="50%" align="center"><b>17. 媒体库设置：本地、外置硬盘、局域网与同步控制<br>Library Settings: Local, External, LAN &amp; Sync Control</b></td>
    <td width="50%" align="center"><b>18. 关于面板：新版 Pro 图标、版本信息与许可状态<br>About Panel: Refreshed Pro Icon, Specs &amp; Licensing</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/zh_17.png" alt="局域网与同步设置" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/zh_18.png" alt="关于与规格面板" width="100%" /></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><sub>紧凑无滚动偏好设置布局，统一 <code>PRO</code> 徽章清晰区分权益状态，4 款主题全局同步所有视窗<br>Compact non-scrolling preference panes with unified <code>PRO</code> badges and four globally synced themes</sub></td>
  </tr>
</table>

---

### 系统运行要求 / System Requirements

* **操作系统 / OS**: macOS 14.0 (Sonoma) 或更高版本 / macOS 14.0 (Sonoma) or later
* **硬件平台 / Architecture**: Universal 通用二进制架构（原生支持 Apple Silicon M 系列与 Intel 64 位处理器）/ Universal Binary natively supporting Apple Silicon and Intel 64-bit Macs
* **显示支持 / Display**: 支持标准显示器、Retina 视网膜屏幕与 Pro Display XDR 等高动态范围显示设备 / Standard, Retina, and HDR/EDR displays supported

---

### 获取与安装 / Download &amp; Installation

#### 方式一：官网与 GitHub Releases 下载 / Option 1: Direct Download

* **官网直连下载 / Official Download (Apple Silicon &amp; Intel Universal)**: [SilkPlayer-2.3.0-universal.dmg](https://silkplayer.com/api/download)（约 `23.5 MiB` / approx. `23.5 MiB`）
* **GitHub Releases**: [SilkPlayer 2.3.0 Release](https://github.com/meowvia/SilkPlayer/releases/tag/2.3.0)
* **DMG SHA-256**: `25889b86782dd5715659ad3af1972eda6495ea2751bc56c6addf7a023108808e`

#### 方式二：Homebrew Cask 安装 / Option 2: Homebrew Cask

```bash
brew install --cask meowvia/tap/silkplayer
```

#### 方式三：手动拖拽安装 / Option 3: Drag-and-Drop Installation

1. 双击打开 `SilkPlayer-2.3.0-universal.dmg`；  
   Open `SilkPlayer-2.3.0-universal.dmg`;
2. 将 `SilkPlayer.app` 拖入右侧的 `Applications`（应用程序）文件夹中；  
   Drag `SilkPlayer.app` into your Applications folder;
3. 从启动台（Launchpad）或应用程序目录打开使用。  
   Launch from Applications or Launchpad.

> [!TIP]
> **macOS 首次打开提示 / macOS Gatekeeper Notice**  
> 若系统提示“未验证开发者”或隔离警告（属于未公证分发应用的标准提示），在「应用程序」中按住键盘 `Control` 键并点击应用，选择「打开」即可永久授权信任。  
> If macOS displays an "unidentified developer" or quarantine notice, open your Applications folder in Finder, hold down the `Control` key, click `SilkPlayer.app`, and select `Open` to permanently authorize the application.  
> 亦可在系统「终端」中执行以下单行命令快速放行 / Or run this single command in Terminal:
> ```bash
> sudo xattr -rd com.apple.quarantine /Applications/SilkPlayer.app
> ```

---

### 软件许可与版权声明 / Licensing &amp; Disclaimers

* **开源前端组件 / Open-Source Components**: 前端宿主代码遵循 [GNU Lesser General Public License v3.0 (LGPL-3.0)](LICENSE) 开源协议；  
  Frontend host application components are released under the GNU Lesser General Public License v3.0 (LGPL-3.0).
* **商业核心与高级功能 / Proprietary Core &amp; Pro Features**: 受专有许可协议 [SILKCOREKIT_LICENSE.md](SILKCOREKIT_LICENSE.md) 保护，个人非商业用途可自由体验基础能力。  
  Protected under the dedicated license agreement [SILKCOREKIT_LICENSE.md](SILKCOREKIT_LICENSE.md) for personal, non-commercial use.

#### 商标与影视资产免责声明 / Trademark &amp; Media Disclaimers
* **商标归属 / Trademarks**: Apple、macOS、Apple Silicon、MacBook、Retina 与 Finder 均为 Apple Inc. 的注册商标；Dolby 与 Dolby Vision 均为杜比实验室（Dolby Laboratories）的注册商标；SilkPlayer 与 SilkPlayer Pro 为独立软件项目，与上述实体无附属或代言关系。  
  Apple, macOS, Apple Silicon, MacBook, Retina, and Finder are trademarks of Apple Inc. Dolby and Dolby Vision are trademarks of Dolby Laboratories. SilkPlayer and SilkPlayer Pro are independent software projects with no affiliation or endorsement.
* **影视素材说明 / Media Assets Notice**: 截图中出现的影视海报、元数据、剧照与商标仅用于软件界面效果的功能性演示，其版权归各自制片方或权利人所有。SilkPlayer 本身不内置、不提供、亦不分发任何受版权保护的多媒体内容。  
  All posters, metadata, movie stills, and trademarks depicted in screenshots are the property of their respective copyright owners and are utilized strictly for functional software demonstration. SilkPlayer does not host, bundle, or distribute any copyrighted media.
