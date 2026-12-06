# SilkPlayer 2.3.1 更新说明 / Release Notes

## 版本概览 / Overview
SilkPlayer 2.3.1 为维护修复版本，修复自动起播期间屏幕休眠黑屏及 MP4/MOV 内嵌 `MOV_TEXT` 字幕解析异常问题。

SilkPlayer 2.3.1 is a maintenance release that fixes display sleep during auto-playback and embedded `MOV_TEXT` subtitle parsing issues in MP4/MOV files.

---

## 修复 / Bug Fixes
- **自动起播防熄屏与状态释放 / Auto-Playback Sleep Prevention & Assertion Release**：
  - **中文**：修复双击、拖入、媒体库点播及自动连播起播时未启用防熄屏断言导致播放黑屏的问题，并在元数据识别后按音视频类型刷新断言，以及在暂停、播完和出错时释放断言。
  - **English**：Fixes display sleep during auto-playback (double-click, drag-and-drop, library playback, and auto-next) by acquiring the sleep-prevention assertion on auto-play, refreshing it after `isAudioOnly` detection, and releasing it on pause, playback completion, and error.
- **MP4/MOV 内嵌 MOV_TEXT 字幕解析 / Embedded MOV_TEXT Subtitle Parsing**：
  - **中文**：修复 `MOV_TEXT`（`tx3g`）内嵌字幕未剥离 2 字节长度头与末尾修饰数据导致的乱码问题，并修复空包清屏时间截断与离线/实时字幕重复显示问题。
  - **English**：Fixes garbled text in embedded `MOV_TEXT` (`tx3g`) subtitles by stripping the 2-byte big-endian length header and trailing style boxes, and fixes empty clear-packet end-time clamping and duplicate rendering between pre-extracted and live-decoded subtitles.

---

## 系统要求 / Requirements
- **macOS**：macOS 14.0 (Sonoma) 或更高版本 / macOS 14.0 (Sonoma) or later
- **架构 / Architecture**：Universal 通用二进制（支持 Apple Silicon 与 Intel 64 位） / Universal binary (Apple Silicon & Intel 64-bit)

---

## 安装方式 / Installation

### 中文安装说明
1. 下载 `SilkPlayer-2.3.1-universal.dmg` 安装镜像。
2. 双击打开后将 `SilkPlayer.app` 拖入 `Applications` 文件夹，勿直接在镜像内运行。
3. 如首次启动遇到系统安全提示，可在终端执行 `sudo xattr -rd com.apple.quarantine /Applications/SilkPlayer.app`，或在「访达 → 应用程序」按住 `Control` 键右键「打开」。

### English Installation
1. Download `SilkPlayer-2.3.1-universal.dmg`.
2. Open the disk image and drag `SilkPlayer.app` into `Applications`. Do not run directly from the mounted DMG.
3. If macOS Gatekeeper warns on first launch, Control-click `SilkPlayer` in `Applications` and choose "Open", or run `sudo xattr -rd com.apple.quarantine /Applications/SilkPlayer.app`.

### 校验和 / Checksum
- **SHA-256**：`6ec722f4e9d8b59c77089bd3ae335a927aef10487900e294a97d1ed16dfb2289`
