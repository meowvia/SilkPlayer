# SilkPlayer 2.4.0 更新说明 / Release Notes

## 版本概览 / Overview
本次版本升级对 SilkPlayer 而言是一次十分重要的版本升级。我们在画质表现、核心播放体验与界面细节上投入了大量时间进行反复打磨与调校，只为带来更纯粹、更出色的观影体验。本次重点全面升级了画质增强 Pro，并大幅提升 Pro 媒体库详情页的视觉呈现，新增影片大海报与演职员详情展示；同时新增 ASS/SSA 特效字幕与内嵌字体支持、M 系列 Mac 原生 AV1 硬件加速与动态视界播放增强，上线 Pro 专属海报截图与单集导入自动关联全集。此外，为进一步让播放回归纯粹及减少视觉打扰，我们对播控布局进行了全面整改和优化，将使用频率低的功能评估后进行了整合或移除；并修复 HDR 规格误判风险、顶栏标签重叠及菜单栏中英文混杂等问题。

This release marks a major milestone for SilkPlayer. We dedicated significant effort to refining picture quality, core playback capabilities, and interface details to deliver a purer, more compelling viewing experience. Highlights include a comprehensive upgrade to Pro Picture Enhancement and a major visual overhaul of the Pro Media Library detail page with large movie posters and cast details. We also added full ASS/SSA styled subtitle and embedded font support, native AV1 hardware acceleration on M-series Macs, enhanced Dynamic Vision playback, Pro-exclusive poster screenshots, and automatic series episode linking on single-file import. Additionally, to keep playback pure and minimize visual distraction, we overhauled and streamlined the player control layout by consolidating or removing rarely used buttons, and resolved potential HDR misdetection risks, top-bar badge overlaps, and mixed-language menu bar issues.

---

## 更新 / What's New
- **画质增强 Pro 全面升级 / Comprehensive Pro Picture Enhancement Upgrade**：
  - **中文**：对画质增强功能进行了由内而外的全面升级，大幅提升画面清晰度、细节表现与整体通透感，同时兼顾自然的肤色还原与纯净的字幕显示，开启后即可直观感受到画质的显著提升。
  - **English**：Delivers an end-to-end upgrade to Picture Enhancement, significantly improving clarity, fine detail, and overall transparency while preserving natural skin tones and clean subtitle rendering for an immediately noticeable visual improvement.
- **Pro 影片大海报与演职员详情展示 / Pro Large Movie Posters & Cast Details**：
  - **中文**：Pro 媒体库详情页迎来大幅视觉与浏览体验升级，新增影片大海报、艺术标题标志与演职员肖像列表展示，排版更具质感，查阅影片与阵容信息也更直观高效。
  - **English**：Brings a major visual and browsing upgrade to the Pro Media Library detail page with large movie posters, ClearLogo artwork, and a cast portrait list, offering a more refined layout and faster access to title and cast details.
- **特效字幕与内嵌字体支持 / Styled ASS/SSA Subtitles & Embedded Fonts**：
  - **中文**：完整支持 ASS/SSA 特效字幕的排版、样式与动态效果显示，并自动加载视频内嵌字体，还原压制字幕原本观感。
  - **English**：Adds full support for ASS/SSA subtitle layouts, styling, and animations, automatically loading embedded fonts to faithfully reproduce the intended visual presentation.
- **M 系列 Mac 原生 AV1 硬件加速与动态视界增强 / Native M-Series AV1 Hardware Acceleration & Enhanced Dynamic Vision**：
  - **中文**：支持 M 系列 Mac 原生 AV1 硬件加速播放，同时增强动态视界（杜比视界）播放表现，高规格片源功耗更低、播放更流畅。
  - **English**：Enables native AV1 hardware-accelerated playback on M-series Macs and enhances Dynamic Vision (Dolby Vision) playback for smoother performance and lower power consumption on high-spec media.
- **Pro 专属海报截图 / Pro-Exclusive Poster Screenshots**：
  - **中文**：新增一键生成海报截图功能，智能自动挑选清晰画面并附带影片规格信息，方便保存与分享。
  - **English**：Adds one-click poster screenshot generation that automatically selects sharp frames and includes media specification details for easy saving and sharing.
- **单集导入自动关联全集 / Automatic Series Episode Linking on Import**：
  - **中文**：打开单个剧集或系列影片时，智能自动识别并导入同一文件夹下的同系列全部剧集，连播追剧更省心。
  - **English**：Automatically detects and imports all matching episodes from the same folder when opening a single episode or series video for seamless binge-watching.

---

## 优化 / Improvements
- **播控布局整改与精简 / Control Bar Layout Overhaul & Streamlining**：
  - **中文**：为进一步让播放回归纯粹、减少观影时的视觉打扰，我们对底部播控栏进行了全面梳理与整改，对使用频率较低的功能逐一评估后予以整合或移除，并重新划分功能分区、微调贴底边距，让播放界面更干净利落。
  - **English**：To keep playback focused and reduce visual distraction, we thoroughly reviewed and overhauled the bottom control bar, consolidating or removing rarely used controls, reorganizing functional groups, and fine-tuning bottom spacing for a cleaner viewing canvas.
- **HDR 识别与标签展示 / HDR Detection & Badge Consistency**：
  - **中文**：提升 HDR10、HDR10+、HLG 与杜比视界的识别准确度，使播放界面与 Pro 媒体库中的规格标签展示更一致。
  - **English**：Improves recognition accuracy across HDR10, HDR10+, HLG, and Dolby Vision so specification badges remain consistent between playback and the Pro Media Library.

---

## 修复 / Bug Fixes
- **HDR 画面与标签误判风险 / Potential HDR Rendering & Badge Misdetection Risk**：
  - **中文**：修复部分 HDR 及杜比视界片源可能出现色彩显示异常或被误判为 SDR 的潜在问题。
  - **English**：Fixes potential issues where certain HDR or Dolby Vision titles could render with incorrect colors or be misidentified as SDR.
- **顶栏标签重叠 / Top-Bar Badge Overlap**：
  - **中文**：修复窗口模式下影片规格标签较长时，与居中片名发生重叠遮挡的问题。
  - **English**：Fixes an issue in windowed mode where long media specification badges could overlap and obscure the centered title pill.
- **顶部菜单栏语言混杂 / Mixed-Language Top Menu Bar**：
  - **中文**：修复系统语言与应用内语言设置不一致时，顶部菜单栏中英文混杂及切换不同步的问题。
  - **English**：Fixes mixed-language menu bar items and delayed menu updates when the macOS system language differs from the in-app language setting.

---

## 系统要求 / Requirements
- **macOS**：macOS 14.0 (Sonoma) 或更高版本 / macOS 14.0 (Sonoma) or later
- **架构 / Architecture**：Universal 通用二进制（支持 Apple Silicon 与 Intel 64 位） / Universal binary (Apple Silicon & Intel 64-bit)

---

## 安装方式 / Installation

### 中文安装说明
1. 下载 `SilkPlayer-2.4.0-universal.dmg` 安装镜像。
2. 双击打开后将 `SilkPlayer.app` 拖入 `Applications` 文件夹，勿直接在镜像内运行。
3. 如首次启动遇到系统安全提示，可在终端执行 `sudo xattr -rd com.apple.quarantine /Applications/SilkPlayer.app`，或在「访达 → 应用程序」按住 `Control` 键右键「打开」。

### English Installation
1. Download `SilkPlayer-2.4.0-universal.dmg`.
2. Open the disk image and drag `SilkPlayer.app` into `Applications`. Do not run directly from the mounted DMG.
3. If macOS Gatekeeper warns on first launch, Control-click `SilkPlayer` in `Applications` and choose "Open", or run `sudo xattr -rd com.apple.quarantine /Applications/SilkPlayer.app`.

### 校验和 / Checksum
- **SHA-256**：`95dbd33d10640d07d1220eb5d3424c1dd4d8eb08185f3b2a6c7977ee5fd67772`
