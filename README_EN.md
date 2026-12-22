<div align="center">

<img src="Resources/AppIcon_Pro_1024.png" alt="SilkPlayer Logo" width="112" />

# SilkPlayer

[简体中文](README.md) | **English**

<p>
  A native macOS media player and local library built with Swift, SwiftUI, AppKit, and Metal.<br>
  4K/8K hardware decoding, Dolby Vision (including real-time Profile 7 to 8.1 passthrough), multi-protocol poster wall, standalone music mode, and IPTV.
</p>

<p>
  <a href="https://github.com/meowvia/SilkPlayer/releases/latest"><img src="https://img.shields.io/github/v/release/meowvia/SilkPlayer?style=flat-square&label=Release" alt="Latest Release" /></a>
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-14.0%2B-black?style=flat-square&logo=apple" alt="macOS 14.0+" /></a>
  <a href="https://www.apple.com/mac/"><img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20%7C%20Intel%20Universal-orange?style=flat-square&logo=apple" alt="Universal Binary" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-LGPL--3.0-blue?style=flat-square" alt="LGPL-3.0" /></a>
  <a href="https://silkplayer.com/en/"><img src="https://img.shields.io/badge/Website-silkplayer.com-2b231c?style=flat-square" alt="Official Website" /></a>
</p>

<p>
  <a href="https://silkplayer.com/api/download">Direct Download</a> ·
  <a href="https://github.com/meowvia/SilkPlayer/releases/latest">GitHub Releases</a> ·
  <a href="https://silkplayer.com/en/">Website</a> ·
  <a href="https://silkplayer.com/blog/">Guides</a>
</p>

<img src="Documentation/Screenshots/showcase_library_wall.jpg" alt="SilkPlayer Dark Theme Poster Wall" width="96%" />

</div>

---

## 1. Native macOS Architecture

SilkPlayer is built directly on macOS media and graphics frameworks with no cross-platform web runtime, no ads, no watermarks, and no background daemons.

- **Hardware-Accelerated Decoding**: Universal binary for Apple Silicon and Intel 64-bit Macs. Smooth 4K / 8K playback with AV1 hardware decoding on M3 and newer chips, falling back to multi-threaded decoding on older hardware.
- **Low Footprint**: Fast cold start and restrained memory usage; decoder and buffer resources are released as soon as the playback window closes.
- **Spatial Audio & Bitstream Passthrough (Free)**: Spatial Audio (E-AC-3 JOC) and CoreAudio exclusive bitstream passthrough (AC-3 / DTS) with pop protection, supporting FLAC, APE, ALAC, WAV, DSD, DTS-HD, and TrueHD.

---

## 2. Dolby Vision & Picture Pipeline

Most macOS GUI players hit hardware constraints when playing UHD Blu-ray / REMUX Dolby Vision Profile 7 files. SilkPlayer converts Profile 7 streams to Profile 8.1 on the fly without pre-remuxing or re-encoding, keeping dynamic RPU metadata intact through Apple's native hardware display layer.

### macOS Player Dolby Vision Comparison

<div align="center">
  <img src="Documentation/Screenshots/showcase_playback_dv.jpg" alt="SilkPlayer 4K Dolby Vision Playback" width="96%" />
</div>

<br>

| Player | Profile 5 (Streaming) | Profile 7 (UHD Blu-ray / REMUX) | Profile 8 (8.1 / 8.4) | GUI Library / IPTV | Licensing |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **SilkPlayer** | Native HW passthrough | **Real-time P7 to 8.1 HW passthrough** (no remux, dynamic RPU) | Native HW passthrough | Library + IPTV + Music | Free core + Pro buyout |
| **IINA** | No bundled `libdovi` in default build (color shift) | Not supported | Partial | None | Free / OSS |
| **mpv (CLI)** | Supported via `gpu-next` / `libplacebo` | Experimental / custom FEL builds | Supported | No native macOS library GUI | Free / OSS |
| **VLC 3.x** | Color tint or SDR fallback | HDR10 fallback / washed out | Partial | None | Free / OSS |
| **Infuse Pro** | Supported | Falls back to HDR10 | Supported | Library (no built-in IPTV) | Subscription / Buyout |
| **VidHub Pro** | Supported | Often falls back to HDR10 | Supported | Library + M3U IPTV | Subscription / Buyout |
| **Movist Pro** | Supported | Falls back to HDR10 | Supported | None (player only) | Buyout / Setapp |

> **Hardware Scope Note**: Due to Apple's `VideoToolbox` constraints, SilkPlayer handles Profile 7 by converting it to single-layer Profile 8.1 RPU for `AVSampleBufferDisplayLayer` hardware passthrough rather than dual-layer Blu-ray FEL reconstruction. Malformed streams automatically fall back to Metal base-layer rendering. Competitor details reflect publicly documented behavior as of December 2026.

- **Image Enhancement (Pro)**: SDR-to-HDR inverse tone mapping with skin-tone and white hardsub protection, plus optional subtle letterbox ambient fill.
- **HDR Tone Mapping**: HDR10, HDR10+, HLG, and full-range handling across XDR and standard SDR displays.

<details>
<summary>Expand: Media Properties Inspector (⌘I)</summary>
<br>
<img src="Documentation/Screenshots/showcase_inspector.jpg" alt="SilkPlayer Media Inspector showing DV P8.1 and Spatial Audio" width="96%" />
<sub>Right-click <b>Media Properties</b> or press <code>⌘I</code> to inspect <code>Overview</code>, <code>Streams</code>, and <code>Stats</code> (decoder path, color space, dynamic range, and audio layout) with one-click plain-text copy.</sub>
</details>

---

## 3. Media Library, Multi-Protocol, Music Mode & IPTV

No Docker stack or external server required. Switch between **Movies/TV**, **Audio**, and **Live** from the top bar with local indexing and scraping.

- **Multi-Protocol Sources & Disconnect Guard (Pro)**: Add local folders, external drives, auto-discovered **SMB / NFS** shares, direct **WebDAV**, and **Jellyfin / Emby** servers from a single sidebar. Protects existing library indexes if a drive disconnects or a NAS sleeps. Credentials are stored locally with AES-GCM encryption.
- **TMDB Scraping, Local `.nfo` & Multi-Season Merging (Pro)**: Built-in TMDB metadata lookup alongside local and WebDAV `.nfo` sidecar metadata and artwork (`poster`, backdrop, ClearLogo). Merges nested season folders across directories via TMDB ID, supports `⌘F` title/initial search, and offers optional iCloud playback-progress sync across Macs.
- **Standalone Music Manager & Player (Pro)**: Browse local and SMB music by folder, album, or track with automatic format badges (WAV / APE / FLAC / MP3). Switch between an expanded vinyl queue and a compact companion window, restore from the menu bar icon with a double-click, and persist queue/position state.
- **Built-in IPTV Live Hub (Pro)**: Load M3U subscription URLs, local M3U/TXT playlists, or individual streams with current/next EPG program listings, 4K and multi-source tags, one-click health checks, grid/list views, and `⌘F` channel search.

<table>
  <tr>
    <td width="50%" align="center"><b>Movie Detail &amp; Probed Specs</b></td>
    <td width="50%" align="center"><b>TV Series Multi-Season Merge</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/showcase_detail_movie.jpg" alt="Movie Detail View with Probed Specs" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/showcase_detail_series.jpg" alt="TV Series Multi-Season Merge View" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>Probed 4K / HDR / DV badges, cast, and related picks</sub></td>
    <td align="center"><sub>Cross-folder season merging with episode resume state</sub></td>
  </tr>
  <tr>
    <td width="50%" align="center"><b>Music Album Library</b></td>
    <td width="50%" align="center"><b>IPTV Channel Wall &amp; Check</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/showcase_music_albums.jpg" alt="Music Album Library View" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/showcase_iptv_wall.jpg" alt="IPTV Channel Wall" width="100%" /></td>
  </tr>
  <tr>
    <td align="center"><sub>Folder, album, and track browsing with format tags</sub></td>
    <td align="center"><sub>Channel groups, EPG listings, and multi-line status</sub></td>
  </tr>
</table>

> SilkPlayer provides playback and local management only. It does not bundle, host, provide, or recommend any copyrighted media or IPTV streams.

---

## 4. Usability & Minimal Preferences

Playback defaults work out of the box with no config files required. Core usability tools are free for all users:

- **Smart Title Parsing**: Strips release-group tags, codec/resolution/audio markers, and site banners to display clean titles (e.g. `Dune.2024.2160p.WEB-DL.x265.DDP5.1-Group.mkv` → `Dune (2024)`).
- **Dual-Mode Smart Playlist**: Toggle between separated video/audio queues and a unified list. Natural sorting handles `SxxExx`, `EPxx`, and localized numbering; dropping one episode queues the season; both the playlist drawer and Music Mode queue support manual drag-and-drop reordering with persistence.
- **Subtitle Handling**: ASS/SSA styled subtitle rendering and memory-mapped, on-demand external `.sup` (Blu-ray PGS) decoding via FFmpeg. Auto-discovers adjacent, `Subs/`, and WebDAV subtitles with live delay (`±0.1s / ±0.5s / ±1.0s`) and scaling controls.
- **Clean Controls & Compact Settings**: Fullscreen hides the window pin button automatically; the top bar removes the extra info icon in favor of a single-level right-click **Media Properties** (`⌘I`) entry. Non-scrolling four-tab preferences (General / Playback / Library / About) synchronize four global themes.

<table>
  <tr>
    <td width="50%" align="center"><b>General</b></td>
    <td width="50%" align="center"><b>Playback</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/showcase_settings_general.png" alt="SilkPlayer General Settings" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/showcase_settings_playback.png" alt="SilkPlayer Playback Settings" width="100%" /></td>
  </tr>
  <tr>
    <td width="50%" align="center"><b>Library</b></td>
    <td width="50%" align="center"><b>About &amp; Licensing</b></td>
  </tr>
  <tr>
    <td align="center"><img src="Documentation/Screenshots/showcase_settings_library.png" alt="SilkPlayer Library Settings" width="100%" /></td>
    <td align="center"><img src="Documentation/Screenshots/showcase_settings_about.png" alt="SilkPlayer About Panel" width="100%" /></td>
  </tr>
</table>
<p align="center"><sub>Non-scrolling four-tab preferences with unified <code>PRO</code> badges (screenshots shown in Chinese UI)</sub></p>

---

## 5. Free vs. Pro Buyout Value

Free and Pro share the exact same decoding and color-rendering engine with no ads, watermarks, or trial timers. Upgrade only if you want the media library, IPTV, image enhancement, and standalone music manager.

| App | Pricing (USD, Public Reference) | Platform / Devices | Dolby Vision Profile 7 | Library / IPTV |
| :--- | :--- | :--- | :--- | :--- |
| **SilkPlayer Free** | **$0** | macOS | Real-time P7 to 8.1 HW passthrough | Core playback + parsing + dual playlist |
| **SilkPlayer Pro** | **$9.99** single / **$14.99** 3-Mac (one-time) | 1 or up to 3 personal Macs | Real-time P7 to 8.1 HW passthrough | Poster wall + multi-protocol + music + IPTV |
| **Infuse Pro** | $99.99 lifetime / $16.99 yr / $1.99 mo | Apple ecosystem | HDR10 fallback | Poster wall (no built-in IPTV) |
| **VidHub Pro** | $149.99 lifetime / $69.99 yr / $9.99 mo | Apple ecosystem | Often HDR10 fallback | Poster wall + M3U IPTV |
| **Movist Pro** | $17.99 direct (3 Macs) / $9.99 App Store standard | macOS | HDR10 fallback | None |

<sub>Note: Competitor pricing reflects publicly listed standard pages as of December 2026 and may vary by region or promotion. See <a href="https://silkplayer.com/en/#pricing">silkplayer.com/en/#pricing</a> for SilkPlayer Pro checkout details.</sub>

---

## 6. Requirements & Installation

- **OS**: macOS 14.0 (Sonoma) or later
- **Architecture**: Universal binary (Apple Silicon & Intel 64-bit)
- **Checksums & Release Notes**: Always check [GitHub Releases](https://github.com/meowvia/SilkPlayer/releases/latest) for the current installer size and `SHA-256` hash.

### Download

- **Direct Download**: [silkplayer.com/api/download](https://silkplayer.com/api/download)
- **GitHub Releases**: [releases/latest](https://github.com/meowvia/SilkPlayer/releases/latest)
- **Homebrew Cask**:

```bash
brew install --cask meowvia/tap/silkplayer
```

### Manual Installation & Gatekeeper Notice

1. Open the downloaded `SilkPlayer-*.dmg` image;
2. Drag `SilkPlayer.app` into `Applications` (do not launch directly from the mounted DMG);
3. If macOS Gatekeeper warns on first launch, Control-click `SilkPlayer.app` in `Applications` and choose **Open**, or run:

```bash
xattr -rd com.apple.quarantine /Applications/SilkPlayer.app
```

---

## Licensing & Notices

- **Open-Source Frontend**: Released under [LGPL-3.0](LICENSE). Third-party notices are listed in [Documentation/THIRD_PARTY.md](Documentation/THIRD_PARTY.md).
- **Proprietary Core & Pro Features**: Governed by [SILKCOREKIT_LICENSE.md](SILKCOREKIT_LICENSE.md).
- **Trademarks & Media Assets**: Apple, macOS, Apple Silicon, Retina, and Finder are trademarks of Apple Inc. Dolby and Dolby Vision are trademarks of Dolby Laboratories. SilkPlayer is an independent project with no affiliation or endorsement. SilkPlayer uses the TMDB API but is not endorsed or certified by TMDB. Posters, stills, and channel icons in screenshots are used strictly for UI demonstration and belong to their respective owners. SilkPlayer does not host, bundle, or distribute copyrighted media content.

> **Note**: Some features described above (real-time Dolby Vision Profile 7 to 8.1 hardware passthrough, WebDAV and Jellyfin / Emby sources, IPTV EPG listings, external `.sup` Blu-ray PGS subtitles, and drag-and-drop playlist reordering) are in final testing and scheduled to ship in the upcoming `2.6.0` release.
