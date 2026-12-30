import Foundation
import AppKit
import SwiftUI
import Combine
import QuartzCore
import CoreMedia
import CoreImage
import AVFoundation
import VideoToolbox
import Darwin
import os
import SilkCoreKit

// MARK: - Tracks, Picture Controls, Transforms & Screenshots
@MainActor
extension PlayerCore {
    // MARK: - Track Management
    public func setAudioTrack(id: Int, notifyOSD: Bool = false) {
        guard let player = playerLayer?.player else { return }
        let tracks = player.tracks(mediaType: .audio)
        if let target = tracks.first(where: { $0.trackID == Int32(id) }) {
            player.select(track: target)
            selectedAudioTrackId = id
            refreshTracks()
            if notifyOSD {
                showOSD(.track(type: "audio", title: target.name))
            }
        }
    }

    public func cycleAudioTrack() {
        guard !audioTracks.isEmpty else { return }
        let currentIndex = audioTracks.firstIndex(where: { $0.id == selectedAudioTrackId }) ?? 0
        let nextIndex = (currentIndex + 1) % audioTracks.count
        setAudioTrack(id: audioTracks[nextIndex].id, notifyOSD: true)
    }

    public func setSubtitleTrack(id: Int, notifyOSD: Bool = false) {
        let player = playerLayer?.player
        let tracks = player?.tracks(mediaType: .subtitle) ?? []
        if id == 0 {
            SilkStabilityDiagnostics.shared.log(
                "SUB",
                "setSubtitleTrack id=0 (off) time=\(String(format: "%.2f", currentTime))"
            )
            // Disable subtitles and remember per-file preference
            isSubtitleDisabledByUser = true
            hasUserManuallySelectedSubtitle = true
            if let path = currentFilePath {
                AppSettings.shared.setSubtitleDisabled(true, forPath: path)
            }
            subtitleModel.selectedSubtitleInfo = nil
            subtitleModel.parts.removeAll()
            player?.deselectTrack(mediaType: .subtitle)
            for track in tracks {
                track.isEnabled = false
            }
            selectedSubtitleTrackId = 0
            refreshTracks()
            if notifyOSD {
                showOSD(.track(type: "sub", title: L10n.subtitleStateOff))
            }
            return
        }

        isSubtitleDisabledByUser = false
        hasUserManuallySelectedSubtitle = true
        lastSelectedSubtitleTrackId = id
        if let path = currentFilePath {
            AppSettings.shared.setSubtitleDisabled(false, forPath: path)
        }
        if !subtitleModel.subtitleInfos.isEmpty {
            let targetIdx = id - 1
            guard targetIdx >= 0 && targetIdx < subtitleModel.subtitleInfos.count else { return }
            let targetInfo = subtitleModel.subtitleInfos[targetIdx]
            SilkStabilityDiagnostics.shared.log(
                "SUB",
                "setSubtitleTrack id=\(id) subID=\(targetInfo.subtitleID) name=\(targetInfo.name) isTrack=\(targetInfo is any MediaPlayerTrack) infos=\(subtitleModel.subtitleInfos.count) time=\(String(format: "%.2f", currentTime))"
            )
            subtitleModel.parts.removeAll()
            subtitleModel.selectedSubtitleInfo = targetInfo
            _ = subtitleModel.subtitle(currentTime: currentTime)
            if let mediaTrack = targetInfo as? (any MediaPlayerTrack) {
                player?.select(track: mediaTrack) { [weak self] in
                    guard let self else { return }
                    self.subtitleModel.objectWillChange.send()
                    _ = self.subtitleModel.subtitle(currentTime: self.currentTime)
                }
            } else if let matched = tracks.first(where: { String($0.trackID) == targetInfo.subtitleID }) {
                player?.select(track: matched)
            }
            selectedSubtitleTrackId = id
            refreshTracks(syncSubtitleSelection: false)
            if notifyOSD {
                let name = targetInfo.name.isEmpty ? "\(L10n.subtitles) #\(id)" : targetInfo.name
                showOSD(.track(type: "sub", title: name))
            }
        } else {
            if let target = tracks.first(where: { $0.trackID == Int32(id) }) {
                SilkStabilityDiagnostics.shared.log(
                    "SUB",
                    "setSubtitleTrack fallback id=\(id) trackID=\(target.trackID) name=\(target.name) time=\(String(format: "%.2f", currentTime))"
                )
                player?.select(track: target)
                selectedSubtitleTrackId = id
                refreshTracks(syncSubtitleSelection: false)
                if notifyOSD {
                    showOSD(.track(type: "sub", title: target.name))
                }
            }
        }
    }

    public func enableSubtitles(notifyOSD: Bool = false) {
        guard !subtitleTracks.isEmpty else {
            if notifyOSD {
                showOSD(.track(type: "sub", title: L10n.subtitleStateNone))
            }
            return
        }
        if let prevId = lastSelectedSubtitleTrackId,
           subtitleTracks.contains(where: { $0.id == prevId }) {
            setSubtitleTrack(id: prevId, notifyOSD: notifyOSD)
            return
        }
        if !subtitleModel.subtitleInfos.isEmpty,
           let preferred = Self.selectPreferredSubtitleTrack(from: subtitleModel.subtitleInfos),
           let idx = subtitleModel.subtitleInfos.firstIndex(where: { $0 === preferred }) {
            setSubtitleTrack(id: idx + 1, notifyOSD: notifyOSD)
            return
        }
        if let first = subtitleTracks.first {
            setSubtitleTrack(id: first.id, notifyOSD: notifyOSD)
        }
    }

    public func cycleSubtitleTrack() {
        guard !subtitleTracks.isEmpty else {
            showOSD(.track(type: "sub", title: L10n.subtitleStateNone))
            return
        }
        let allOptions = [0] + subtitleTracks.map { $0.id }
        guard let currentIndex = allOptions.firstIndex(of: selectedSubtitleTrackId) else { return }
        let nextIndex = (currentIndex + 1) % allOptions.count
        setSubtitleTrack(id: allOptions[nextIndex], notifyOSD: true)
    }

    public func addSubtitle(path: String) {
        isSubtitleDisabledByUser = false
        hasUserManuallySelectedSubtitle = true
        if let mediaPath = currentFilePath {
            AppSettings.shared.setSubtitleDisabled(false, forPath: mediaPath)
        }
        let subURL = URL(fileURLWithPath: path)
        let info = URLSubtitleInfo(url: subURL)
        subtitleModel.addSubtitle(info: info)
        subtitleModel.selectedSubtitleInfo = info
        refreshTracks()
        if selectedSubtitleTrackId > 0 {
            lastSelectedSubtitleTrackId = selectedSubtitleTrackId
        }
        showOSD(.track(type: "sub_added", title: subURL.lastPathComponent))
    }

    public func openSubtitleDialog() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [
            "srt", "ass", "ssa", "vtt", "sub", "sup", "smi", "lrc"
        ].compactMap { .init(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url {
            addSubtitle(path: url.path)
        }
    }

    // MARK: - Smart Subtitle Track Selection

    private struct ClassifiedSubtitleCandidate {
        let index: Int
        let info: SubtitleInfo
        let langRaw: String
        let nameRaw: String
        let langTokens: Set<String>
        let nameTokens: Set<String>
        let isCommentary: Bool
        let isForced: Bool
    }

    private static func subtitleTokens(from text: String) -> Set<String> {
        let separators = CharacterSet(charactersIn: " \t\n\r.,_-[](){}|/:;&·+~")
        return Set(text.lowercased().components(separatedBy: separators).filter { !$0.isEmpty })
    }

    private static func classifySubtitleCandidate(index: Int, info: SubtitleInfo) -> ClassifiedSubtitleCandidate {
        let rawLang = ((info as? MediaPlayerTrack)?.languageCode ?? (info as? FFmpegAssetTrack)?.languageCode ?? info.languageCode ?? "").lowercased()
        let rawName = info.name.lowercased()
        let langTokens = subtitleTokens(from: rawLang)
        let nameTokens = subtitleTokens(from: rawName)

        let commentaryTokens: Set<String> = ["commentary", "comments", "director", "directors"]
        let isCommentary = !nameTokens.isDisjoint(with: commentaryTokens)
            || rawName.contains("导评")
            || rawName.contains("评论")
            || rawName.contains("讲评")
            || rawName.contains("导演解说")
            || rawName.contains("幕后")

        let forcedTokens: Set<String> = ["forced", "force"]
        let isForced = info.isForced
            || !nameTokens.isDisjoint(with: forcedTokens)
            || !langTokens.isDisjoint(with: forcedTokens)
            || rawName.contains("强制")
            || rawName.contains("强迫")

        return ClassifiedSubtitleCandidate(
            index: index,
            info: info,
            langRaw: rawLang,
            nameRaw: rawName,
            langTokens: langTokens,
            nameTokens: nameTokens,
            isCommentary: isCommentary,
            isForced: isForced
        )
    }

    private static func isExplicitSimplifiedChinese(_ c: ClassifiedSubtitleCandidate) -> Bool {
        if c.langRaw.hasPrefix("zh-hans") || c.langRaw.hasPrefix("zh-cn") || c.langRaw.hasPrefix("zh-sg") || c.langRaw == "chs" {
            return true
        }
        if !c.langTokens.isDisjoint(with: ["chs", "sc", "gb", "hans", "cn", "sg"]) {
            return true
        }
        if !c.nameTokens.isDisjoint(with: ["chs", "sc", "gb", "simplified", "简"]) {
            return true
        }
        return c.nameRaw.contains("简体") || c.nameRaw.contains("简中") || c.nameRaw.contains("简英") || c.nameRaw.contains("简日")
    }

    private static func isExplicitTraditionalChinese(_ c: ClassifiedSubtitleCandidate) -> Bool {
        if c.langRaw.hasPrefix("zh-hant") || c.langRaw.hasPrefix("zh-tw") || c.langRaw.hasPrefix("zh-hk") || c.langRaw.hasPrefix("zh-mo") || c.langRaw == "cht" {
            return true
        }
        if !c.langTokens.isDisjoint(with: ["cht", "tc", "big5", "hant", "tw", "hk", "mo"]) {
            return true
        }
        if !c.nameTokens.isDisjoint(with: ["cht", "tc", "big5", "traditional", "繁"]) {
            return true
        }
        return c.nameRaw.contains("繁體") || c.nameRaw.contains("繁体") || c.nameRaw.contains("繁中") || c.nameRaw.contains("繁英") || c.nameRaw.contains("繁日")
    }

    private static func isGenericChinese(_ c: ClassifiedSubtitleCandidate) -> Bool {
        if isExplicitSimplifiedChinese(c) || isExplicitTraditionalChinese(c) {
            return false
        }
        if !c.langTokens.isDisjoint(with: ["zh", "chi", "zho", "cmn", "yue"]) {
            return true
        }
        if !c.nameTokens.isDisjoint(with: ["zh", "chi", "zho", "chinese"]) {
            return true
        }
        return c.nameRaw.contains("中文") || c.nameRaw.contains("国语") || c.nameRaw.contains("普通话") || c.nameRaw.contains("中英") || c.nameRaw.contains("双语")
    }

    private static func matchesLanguageToken(_ token: String, candidate c: ClassifiedSubtitleCandidate) -> Bool {
        let code = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !code.isEmpty else { return false }

        if code == "zh-hans" || code == "zh-cn" || code == "zh-sg" || code == "chs" || code == "sc" || code == "gb" {
            return isExplicitSimplifiedChinese(c)
        }
        if code == "zh-hant" || code == "zh-tw" || code == "zh-hk" || code == "zh-mo" || code == "cht" || code == "tc" || code == "big5" {
            return isExplicitTraditionalChinese(c)
        }
        if code == "zh" || code == "chi" || code == "zho" {
            return isExplicitSimplifiedChinese(c) || isExplicitTraditionalChinese(c) || isGenericChinese(c)
        }

        switch code {
        case "en", "eng":
            return !c.langTokens.isDisjoint(with: ["en", "eng"])
                || !c.nameTokens.isDisjoint(with: ["en", "eng", "english"])
                || c.nameRaw.contains("英文") || c.nameRaw.contains("英语")
        case "ja", "jp", "jpn", "jap":
            return !c.langTokens.isDisjoint(with: ["ja", "jp", "jpn", "jap"])
                || !c.nameTokens.isDisjoint(with: ["ja", "jp", "jpn", "jap", "japanese"])
                || c.nameRaw.contains("日本語") || c.nameRaw.contains("日语") || c.nameRaw.contains("日文")
        case "ko", "kr", "kor":
            return !c.langTokens.isDisjoint(with: ["ko", "kr", "kor"])
                || !c.nameTokens.isDisjoint(with: ["ko", "kr", "kor", "korean"])
                || c.nameRaw.contains("한국어") || c.nameRaw.contains("韩语") || c.nameRaw.contains("韩文")
        case "fr", "fre", "fra":
            return !c.langTokens.isDisjoint(with: ["fr", "fre", "fra"])
                || !c.nameTokens.isDisjoint(with: ["fr", "fre", "fra", "french", "français"])
                || c.nameRaw.contains("法语") || c.nameRaw.contains("法文")
        case "de", "ger", "deu":
            return !c.langTokens.isDisjoint(with: ["de", "ger", "deu"])
                || !c.nameTokens.isDisjoint(with: ["de", "ger", "deu", "german", "deutsch"])
                || c.nameRaw.contains("德语") || c.nameRaw.contains("德文")
        case "es", "spa":
            return !c.langTokens.isDisjoint(with: ["es", "spa"])
                || !c.nameTokens.isDisjoint(with: ["es", "spa", "spanish", "español"])
                || c.nameRaw.contains("西班牙")
        case "it", "ita":
            return !c.langTokens.isDisjoint(with: ["it", "ita"])
                || !c.nameTokens.isDisjoint(with: ["it", "ita", "italian", "italiano"])
                || c.nameRaw.contains("意大利")
        case "pt", "por":
            return !c.langTokens.isDisjoint(with: ["pt", "por"])
                || !c.nameTokens.isDisjoint(with: ["pt", "por", "portuguese", "português"])
                || c.nameRaw.contains("葡萄牙")
        case "ru", "rus":
            return !c.langTokens.isDisjoint(with: ["ru", "rus"])
                || !c.nameTokens.isDisjoint(with: ["ru", "rus", "russian", "русский"])
                || c.nameRaw.contains("俄语") || c.nameRaw.contains("俄文")
        case "ar", "ara":
            return !c.langTokens.isDisjoint(with: ["ar", "ara"])
                || !c.nameTokens.isDisjoint(with: ["ar", "ara", "arabic", "العربية"])
                || c.nameRaw.contains("阿拉伯")
        default:
            return c.langRaw == code
                || c.langTokens.contains(code)
                || c.nameTokens.contains(code)
                || (code.count >= 4 && c.nameRaw.contains(code))
        }
    }

    private static func isBitmapSubtitle(_ info: SubtitleInfo) -> Bool {
        if let ffmpegTrack = info as? FFmpegAssetTrack, ffmpegTrack.isImageSubtitle {
            return true
        }
        let nameLower = info.name.lowercased()
        let idLower = info.subtitleID.lowercased()
        return nameLower.contains("pgs") || nameLower.contains("hdmv") || nameLower.contains("dvd") || nameLower.contains("vobsub") || idLower.hasSuffix(".sup")
    }

    private static func bestRankedCandidate(from matches: [ClassifiedSubtitleCandidate]) -> ClassifiedSubtitleCandidate? {
        matches.min { lhs, rhs in
            if lhs.info.isExternal != rhs.info.isExternal {
                return lhs.info.isExternal && !rhs.info.isExternal
            }
            if lhs.info.isEnabled != rhs.info.isEnabled {
                return lhs.info.isEnabled && !rhs.info.isEnabled
            }
            let lhsBitmap = isBitmapSubtitle(lhs.info)
            let rhsBitmap = isBitmapSubtitle(rhs.info)
            if lhsBitmap != rhsBitmap {
                return !lhsBitmap && rhsBitmap
            }
            return lhs.index < rhs.index
        }
    }

    public static func selectPreferredSubtitleTrack(
        from infos: [SubtitleInfo],
        preferredSetting: String = AppSettings.shared.preferredSubtitleLang,
        systemLanguages: [String] = Locale.preferredLanguages
    ) -> SubtitleInfo? {
        guard !infos.isEmpty else { return nil }

        let pref = preferredSetting.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if pref == "off" || pref == "none" || pref == "disabled" {
            return nil
        }

        let candidates = infos.enumerated().map { classifySubtitleCandidate(index: $0.offset, info: $0.element) }
        let normalCandidates = candidates.filter { !$0.isCommentary && !$0.isForced }

        // 1. Respect explicit user language preference list when not in "auto" mode
        if !pref.isEmpty && pref != "auto" {
            let prefTokens = pref.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            for pool in [normalCandidates, candidates.filter({ !$0.isCommentary }), candidates] {
                for token in prefTokens {
                    let matched = pool.filter { matchesLanguageToken(token, candidate: $0) }
                    if let best = bestRankedCandidate(from: matched) {
                        return best.info
                    }
                }
            }
        }

        // 2. Auto mode / fallback chain:
        //    System Language (distinguishing Simplified vs Traditional Chinese) -> English (en/eng) -> First non-commentary / non-forced feature track
        if let primarySys = systemLanguages.first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !primarySys.isEmpty {
            if primarySys.hasPrefix("zh") {
                let prefersTraditional = primarySys.contains("hant")
                    || primarySys.contains("-tw")
                    || primarySys.contains("-hk")
                    || primarySys.contains("-mo")
                    || primarySys.contains("cht")
                if prefersTraditional {
                    if let best = bestRankedCandidate(from: normalCandidates.filter { isExplicitTraditionalChinese($0) }) {
                        return best.info
                    }
                    if let best = bestRankedCandidate(from: normalCandidates.filter { isGenericChinese($0) }) {
                        return best.info
                    }
                    if let best = bestRankedCandidate(from: normalCandidates.filter { isExplicitSimplifiedChinese($0) }) {
                        return best.info
                    }
                } else {
                    if let best = bestRankedCandidate(from: normalCandidates.filter { isExplicitSimplifiedChinese($0) }) {
                        return best.info
                    }
                    if let best = bestRankedCandidate(from: normalCandidates.filter { isGenericChinese($0) }) {
                        return best.info
                    }
                    if let best = bestRankedCandidate(from: normalCandidates.filter { isExplicitTraditionalChinese($0) }) {
                        return best.info
                    }
                }
            } else {
                let baseCode = primarySys.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? primarySys
                if let best = bestRankedCandidate(from: normalCandidates.filter { matchesLanguageToken(baseCode, candidate: $0) }) {
                    return best.info
                }
            }
        }

        // Fallback tier 2: English (en / eng)
        if let bestEnglish = bestRankedCandidate(from: normalCandidates.filter { matchesLanguageToken("en", candidate: $0) }) {
            return bestEnglish.info
        }

        // Fallback tier 3: First non-commentary, non-forced feature track
        if let firstFeature = normalCandidates.first(where: { $0.info.isExternal }) ?? normalCandidates.first {
            return firstFeature.info
        }

        // Last resort: non-commentary (forced) or first available track
        return candidates.first(where: { !$0.isCommentary })?.info ?? candidates.first?.info
    }

    public func refreshTracks(syncSubtitleSelection: Bool = true) {
        let player = playerLayer?.player
        if let player = player {
            let aTracks = player.tracks(mediaType: .audio)
            self.audioTracks = aTracks.map { track in
                let codec = track.codecName
                return TrackItem(
                    id: Int(track.trackID),
                    type: "audio",
                    title: track.name,
                    lang: track.languageCode ?? "",
                    codec: codec,
                    isExternal: false,
                    isSelected: track.isEnabled
                )
            }
            if let selectedA = aTracks.first(where: { $0.isEnabled }) ?? aTracks.first {
                self.selectedAudioTrackId = Int(selectedA.trackID)
                if self.isAudioOnly, let path = self.currentFilePath {
                    var detectedSampleRate: Double? = nil
                    var detectedBitDepth: Int? = nil
                    if let desc = selectedA.formatDescription,
                       let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee {
                        if asbd.mSampleRate > 0 {
                            detectedSampleRate = asbd.mSampleRate
                        }
                        if (detectedBitDepth ?? 0) <= 0 && asbd.mBitsPerChannel > 0 {
                            detectedBitDepth = Int(asbd.mBitsPerChannel)
                        }
                    }
                    AudioTrackMetadataService.shared.mergeLiveStreamInfo(
                        path: path,
                        rawTitle: self.mediaTitle,
                        codec: selectedA.codecName,
                        sampleRateHz: detectedSampleRate,
                        bitDepth: detectedBitDepth,
                        duration: self.duration > 0 ? self.duration : nil,
                        tags: player.dynamicInfo?.metadata
                    )
                }
            }
        }

        if !subtitleModel.subtitleInfos.isEmpty {
            // Auto-select (or upgrade when external companion subtitles arrive later) unless the user has manually chosen or disabled subtitles
            if !isSubtitleDisabledByUser && !hasUserManuallySelectedSubtitle && options.autoSelectEmbedSubtitle {
                if let found = Self.selectPreferredSubtitleTrack(from: subtitleModel.subtitleInfos),
                   found !== subtitleModel.selectedSubtitleInfo {
                    subtitleModel.selectedSubtitleInfo = found
                }
            }

            // Guarantee the underlying engine selects and decodes the chosen subtitle track
            if syncSubtitleSelection, !isSubtitleDisabledByUser, let active = subtitleModel.selectedSubtitleInfo, let mediaTrack = active as? (any MediaPlayerTrack) {
                player?.select(track: mediaTrack) { [weak self] in
                    self?.subtitleModel.objectWillChange.send()
                    self?.subtitleModel.updateActiveSubtitles()
                }
            }
            self.subtitleTracks = subtitleModel.subtitleInfos.enumerated().map { idx, subInfo in
                let lang = (subInfo as? MediaPlayerTrack)?.languageCode ?? (subInfo as? FFmpegAssetTrack)?.languageCode ?? ""
                let codec: String
                if let ffmpegTrack = subInfo as? FFmpegAssetTrack {
                    codec = ffmpegTrack.isImageSubtitle ? "PGS" : ffmpegTrack.codecName.uppercased()
                } else if let urlSub = subInfo as? URLSubtitleInfo {
                    let ext = urlSub.downloadURL.pathExtension.lowercased()
                    codec = ext == "sup" ? "PGS" : ext.uppercased()
                } else {
                    codec = ""
                }
                let rawName = subInfo.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallbackName = (subInfo as? URLSubtitleInfo)?.downloadURL.lastPathComponent ?? "\(L10n.subtitles) #\(idx + 1)"
                let title = rawName.isEmpty ? fallbackName : rawName
                return TrackItem(
                    id: idx + 1,
                    type: "sub",
                    title: title,
                    lang: lang,
                    codec: codec,
                    isExternal: subInfo is URLSubtitleInfo,
                    isSelected: !isSubtitleDisabledByUser && subInfo === subtitleModel.selectedSubtitleInfo
                )
            }
            if !isSubtitleDisabledByUser, let selected = subtitleModel.selectedSubtitleInfo,
               let selIdx = subtitleModel.subtitleInfos.firstIndex(where: { $0 === selected }) {
                self.selectedSubtitleTrackId = selIdx + 1
            } else {
                self.selectedSubtitleTrackId = 0
            }
        } else if let player = player {
            let sTracks = player.tracks(mediaType: .subtitle)
            self.subtitleTracks = sTracks.map { track in
                let codec = track.codecName
                return TrackItem(
                    id: Int(track.trackID),
                    type: "sub",
                    title: track.name,
                    lang: track.languageCode ?? "",
                    codec: codec,
                    isExternal: false,
                    isSelected: !isSubtitleDisabledByUser && track.isEnabled
                )
            }
            if !isSubtitleDisabledByUser, let selectedS = sTracks.first(where: { $0.isEnabled }) {
                self.selectedSubtitleTrackId = Int(selectedS.trackID)
            } else {
                self.selectedSubtitleTrackId = 0
            }
        } else {
            self.subtitleTracks = []
            self.selectedSubtitleTrackId = 0
        }
        refreshMediaTelemetry()
    }

    public func refreshChapters() {
        guard let player = playerLayer?.player else { return }
        self.chapters = player.chapters.enumerated().map { idx, ch in
            ChapterItem(id: idx, title: ch.title, time: ch.start)
        }
    }

    // MARK: - HDR, Color & Adjustments
    public func applyQualityEnhancement(animated: Bool = true) {
        playerLayer?.setQualityEnhancementEnabled(isHDREnabled, animated: animated)
        if let layer = playerLayer, isHDREnabled && !layer.isQualityEnhancementEnabled && !layer.isHardwareDynamicVisionActive {
            isHDREnabled = false
        }
    }

    public func toggleHDR() {
        let featureName = L10n.localized("silk.app.ui.picture_enhance_pro", defaultValue: "Picture Enhance Pro")
        if playerLayer?.isHardwareDynamicVisionActive == true {
            showOSD(.pictureAdjustment(
                name: featureName,
                value: L10n.localized("silk.app.ui.bypassed_dynamic_vision", defaultValue: "Bypassed (Dynamic Vision)")
            ))
            return
        }

        let targetEnable = !isHDREnabled
        if targetEnable && !SilkProLicenseEngine.shared.isProActive,
           let layer = playerLayer, layer.isQualityEnhanceTrialExhausted {
            isHDREnabled = false
            triggerEnhanceTrialUpsellBanner()
            return
        }

        isHDREnabled = targetEnable
        applyQualityEnhancement(animated: true)

        if targetEnable && !isHDREnabled {
            triggerEnhanceTrialUpsellBanner()
            return
        }

        let valStr: String
        if isHDREnabled {
            if isHDRContent || isDolbyVision {
                valStr = L10n.localized("silk.app.ui.native_hdr_detail_sharpening", defaultValue: "Native HDR Detail Sharpening")
            } else if !SilkProLicenseEngine.shared.isProActive {
                valStr = L10n.localized("silk.app.ui.preview_enabled", defaultValue: "Preview Enabled")
            } else {
                valStr = L10n.localized("silk.app.ui.enabled", defaultValue: "Enabled")
            }
        } else {
            valStr = L10n.localized("silk.app.ui.disabled", defaultValue: "Disabled")
        }
        showOSD(.pictureAdjustment(name: featureName, value: valStr))
    }

    public func setHDREnabled(_ enabled: Bool) {
        isHDREnabled = enabled
        applyQualityEnhancement(animated: false)
    }

    public func dismissEnhanceTrialUpsellAndRestoreBadgesAfterDelay() {
        enhanceUpsellDismissTask?.cancel()
        enhanceUpsellDismissTask = nil
        isEnhanceTrialUpsellVisible = false
        scheduleFormatBadgeRestoreAfterUpsell()
    }

    func resetEnhanceTrialHUDState() {
        enhanceUpsellDismissTask?.cancel()
        enhanceUpsellDismissTask = nil
        enhanceBadgeRestoreTask?.cancel()
        enhanceBadgeRestoreTask = nil
        enhanceTrialRemainingSeconds = nil
        isEnhanceTrialCountdownVisible = false
        isEnhanceTrialUpsellVisible = false
        shouldHideFormatBadgesForEnhanceTrial = false
    }

    func triggerEnhanceTrialUpsellBanner() {
        enhanceUpsellDismissTask?.cancel()
        enhanceBadgeRestoreTask?.cancel()
        isEnhanceTrialCountdownVisible = false
        enhanceTrialRemainingSeconds = nil
        shouldHideFormatBadgesForEnhanceTrial = true
        isEnhanceTrialUpsellVisible = true

        enhanceUpsellDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.isEnhanceTrialUpsellVisible = false
            self.scheduleFormatBadgeRestoreAfterUpsell()
        }
    }

    private func scheduleFormatBadgeRestoreAfterUpsell() {
        enhanceBadgeRestoreTask?.cancel()
        enhanceBadgeRestoreTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            guard !self.isEnhanceTrialCountdownVisible, !self.isEnhanceTrialUpsellVisible else { return }
            self.shouldHideFormatBadgesForEnhanceTrial = false
        }
    }

    public func setSpatialAudioEnabled(_ enabled: Bool) {
        playerLayer?.isSpatialAudioEnabled = enabled
    }

    public func setBitstreamPassthroughEnabled(_ enabled: Bool) {
        playerLayer?.isBitstreamPassthroughEnabled = enabled
    }

    public func setAmbientLetterboxEnabled(_ enabled: Bool) {
        let effective = enabled && SilkProLicenseEngine.shared.isProActive
        playerLayer?.isAmbientLetterboxEnabled = effective
        renderContainer?.applyRenderViewLayout()
        if let renderView = (renderContainer?.metalRenderView ?? (playerLayer?.player.view as? SilkMetalRenderView)) {
            renderView.isAmbientLetterboxEnabled = effective
            renderView.updateMetalGeometryAndRedraw()
        }
    }

    public func setHardwareDynamicVisionEnabled(_ enabled: Bool) {
        let effective = enabled && SilkProLicenseEngine.shared.isProActive
        playerLayer?.isHardwareDynamicVisionEnabled = effective
        let isActiveNow = playerLayer?.isHardwareDynamicVisionActive == true
        if isHardwareDynamicVisionActive != isActiveNow {
            isHardwareDynamicVisionActive = isActiveNow
        }
        renderContainer?.applyRenderViewLayout()
    }

    /// Immediately revokes all active Pro playback capabilities when a trial or license ends during playback.
    /// Media library records and user folders remain untouched.
    public func revokeProPlaybackFeaturesOnExpiry() {
        let renderView = renderContainer?.metalRenderView ?? (playerLayer?.player.view as? SilkMetalRenderView)
        let wasEnhanceActive = isHDREnabled
            || (renderView?.isQualityEnhancementEnabled == true)
            || (playerLayer?.isQualityEnhancementEnabled == true)

        isHDREnabled = false
        resetEnhanceTrialHUDState()

        if wasEnhanceActive {
            playerLayer?.setQualityEnhancementEnabled(false, animated: true)
            renderView?.setQualityEnhancementEnabled(false, animated: true)
            if isLoaded {
                let featureName = L10n.localized("silk.app.ui.picture_enhance_pro", defaultValue: "Picture Enhance Pro")
                showOSD(.pictureAdjustment(
                    name: featureName,
                    value: L10n.localized("silk.app.ui.disabled", defaultValue: "Disabled")
                ))
            }
        } else {
            renderView?.updateColorPipeline()
            renderView?.renderCurrentFrameImmediately()
        }

        setAmbientLetterboxEnabled(false)
        setHardwareDynamicVisionEnabled(false)
        objectWillChange.send()

        if isAudioOnly {
            applyAudioWindowGeometry(animated: true)
        } else if !isLoaded && playbackState != .loading && !isPlaying,
                  let window = hostWindow {
            restoreStandardWindowChrome(on: window)
            window.contentAspectRatio = .zero
            window.aspectRatio = .zero
            let emptyMin = NSSize(width: 640, height: 360)
            window.minSize = emptyMin
            window.contentMinSize = emptyMin
            let screenSize = (window.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1920, height: 1080)
            window.maxSize = screenSize
            window.contentMaxSize = screenSize
        }
    }

    // MARK: - Video Transform & Orientation Rotation
    public func rotateVideo(clockwise: Bool = true) {
        let oldIsPerp = transform.isPerpendicular
        if clockwise {
            transform.rotateClockwise()
        } else {
            transform.rotateCounterclockwise()
        }
        let newIsPerp = transform.isPerpendicular
        let isOrientationChange = (oldIsPerp != newIsPerp)

        applyTransformChange(isOrientationChange: isOrientationChange)
        showOSD(.pictureAdjustment(name: L10n.localized("silk.app.ui.rotation", defaultValue: "Rotation"), value: "\(transform.effectiveRotation)°"))
    }

    public func setExactRotation(_ targetEffectiveAngle: Int) {
        let oldIsPerp = transform.isPerpendicular
        let step = ((targetEffectiveAngle - transform.intrinsicRotation) % 360 + 360) % 360
        transform.userRotation = step
        let newIsPerp = transform.isPerpendicular
        let isOrientationChange = (oldIsPerp != newIsPerp)

        applyTransformChange(isOrientationChange: isOrientationChange)
        showOSD(.pictureAdjustment(name: L10n.localized("silk.app.ui.rotation", defaultValue: "Rotation"), value: "\(transform.effectiveRotation)°"))
    }

    public func resetVideoRotation() {
        let oldIsPerp = transform.isPerpendicular
        transform.resetToNatural()
        let newIsPerp = transform.isPerpendicular
        let isOrientationChange = (oldIsPerp != newIsPerp)

        applyTransformChange(isOrientationChange: isOrientationChange)
        showOSD(.pictureAdjustment(name: L10n.localized("silk.app.ui.rotation", defaultValue: "Rotation"), value: L10n.localized("silk.app.ui.natural_orientation", defaultValue: "Natural Orientation")))
    }

    public func toggleFlipHorizontal() {
        transform.toggleFlipH()
        applyTransformChange(isOrientationChange: false)
        showOSD(.pictureAdjustment(name: L10n.localized("silk.app.ui.flip_horizontal", defaultValue: "Flip Horizontal"), value: transform.flipH ? L10n.localized("silk.app.ui.on", defaultValue: "On") : L10n.localized("silk.app.ui.off_2", defaultValue: "Off")))
    }

    public func toggleFlipVertical() {
        transform.toggleFlipV()
        applyTransformChange(isOrientationChange: false)
        showOSD(.pictureAdjustment(name: L10n.localized("silk.app.ui.flip_vertical", defaultValue: "Flip Vertical"), value: transform.flipV ? L10n.localized("silk.app.ui.on", defaultValue: "On") : L10n.localized("silk.app.ui.off_2", defaultValue: "Off")))
    }

    private func applyTransformChange(isOrientationChange: Bool) {
        self.videoRotation = transform.effectiveRotation

        // 1. 同步给 Metal 渲染器并触发暂停态即时重绘
        if let renderView = renderContainer?.metalRenderView ?? (playerLayer?.player.view as? SilkMetalRenderView) {
            renderView.transformUniforms = MetalTransformUniforms(
                rotation: Int32(transform.effectiveRotation),
                flipH: transform.flipH ? 1 : 0,
                flipV: transform.flipV ? 1 : 0
            )
            renderView.targetAspect = transform.displayAspectRatio(
                rawWidth: displayVideoWidth > 0 ? displayVideoWidth : videoWidth,
                rawHeight: displayVideoHeight > 0 ? displayVideoHeight : videoHeight,
                ratioSetting: videoAspectRatio
            )
            renderView.renderCurrentFrameImmediately()
        }
        renderContainer?.applyRenderViewLayout()

        // 2. 窗口模式交互
        applyRotationWindowAdaptation(isOrientationChange: isOrientationChange)
    }

    public func adjustAudioDelay(by delta: Double) {
        audioDelay += delta
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.audio_delay", defaultValue: "Audio Delay"), value: String(format: "%+.2fs", audioDelay)))
    }

    public func resetAudioDelay() {
        audioDelay = 0.0
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.audio_delay", defaultValue: "Audio Delay"), value: "0.00s"))
    }

    public func adjustSubtitleDelay(by delta: Double) {
        let next = subtitleDelay + delta
        subtitleDelay = abs(next) < 0.001 ? 0.0 : next
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.subtitle_delay", defaultValue: "Subtitle Delay"), value: String(format: "%+.2fs", subtitleDelay)))
    }

    public func resetSubtitleDelay() {
        subtitleDelay = 0.0
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.subtitle_delay", defaultValue: "Subtitle Delay"), value: "0.00s"))
    }

    public func adjustSubtitleScale(by delta: Double) {
        subtitleScale = max(0.5, min(2.5, subtitleScale + delta))
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.subtitle_scale", defaultValue: "Subtitle Scale"), value: String(format: "%.1fx", subtitleScale)))
    }

    public func setSubtitleScale(_ scale: Double) {
        subtitleScale = max(0.5, min(2.5, scale))
        subtitleModel.objectWillChange.send()
        objectWillChange.send()
    }

    public func resetSubtitleScale() {
        subtitleScale = 1.0
        subtitleModel.objectWillChange.send()
        objectWillChange.send()
        showOSD(.pictureAdjustment(name: L10n.localized("silk.osd.subtitle_scale", defaultValue: "Subtitle Scale"), value: "1.0x"))
    }

    public func adjustSubtitleVerticalOffset(by delta: Double) {
        setSubtitleVerticalOffset(subtitleVerticalOffset + delta)
        showOSD(.pictureAdjustment(
            name: L10n.localized("silk.osd.subtitle_position", defaultValue: "Subtitle Position"),
            value: formattedSubtitlePositionValue(subtitleVerticalOffset)
        ))
    }

    public func setSubtitleVerticalOffset(_ offset: Double) {
        let clamped = max(-1.0, min(1.0, offset))
        let rounded = (clamped * 20.0).rounded() / 20.0
        subtitleVerticalOffset = abs(rounded) < 0.005 ? 0.0 : rounded
        subtitleModel.objectWillChange.send()
        objectWillChange.send()
    }

    public func resetSubtitleVerticalOffset() {
        subtitleVerticalOffset = 0.0
        subtitleModel.objectWillChange.send()
        objectWillChange.send()
        showOSD(.pictureAdjustment(
            name: L10n.localized("silk.osd.subtitle_position", defaultValue: "Subtitle Position"),
            value: "0%"
        ))
    }

    private func formattedSubtitlePositionValue(_ offset: Double) -> String {
        abs(offset) < 0.01 ? "0%" : String(format: "%+.0f%%", offset * 100.0)
    }

    // MARK: - Screenshot Capture

    private func captureExactCurrentFrameCGImage(rejectBlackOrFlat: Bool = false) async -> CGImage? {
        var finalCGImage: CGImage? = nil
        let targetTime = max(0, self.currentTime)

        // 1. Dolby Vision / Hardware Dynamic Vision Passthrough: Priority to SilkThumbnailEngine for true-color tone-mapped rendering (COLOR-002)
        if (self.isDolbyVision || (self.isHDRContent && self.playerLayer?.isHardwareDynamicVisionActive == true)),
           let path = self.currentFilePath, !path.isEmpty {
            finalCGImage = await SilkThumbnailEngine.shared.captureScreenshotCGImage(
                for: path,
                at: targetTime,
                streamOptions: self.currentStreamOptions
            )
        }

        // 2. Standard SDR / Metal rendered pixel buffer capture (locked to screen display)
        if finalCGImage == nil, let current = await self.playerLayer?.player.thumbnailImageAtCurrentTime() {
            if !rejectBlackOrFlat || !SilkPosterScreenshotBuilder.evaluateFrameMetrics(current).isBlackOrFlat {
                finalCGImage = current
            }
        }

        // 3. Fallback to SilkThumbnailEngine if hardware capture fails or for other formats
        if finalCGImage == nil, let path = self.currentFilePath, !path.isEmpty {
            finalCGImage = await SilkThumbnailEngine.shared.captureScreenshotCGImage(
                for: path,
                at: targetTime,
                streamOptions: self.currentStreamOptions
            )
        }

        // 4. Fallback: Extract exact frame from AVAsset with zero tolerance
        if finalCGImage == nil, !rejectBlackOrFlat, let path = self.currentFilePath, !path.isEmpty {
            let url = path.contains("://") ? (URL(string: path) ?? URL(fileURLWithPath: path)) : URL(fileURLWithPath: path)
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            let cmTime = CMTime(seconds: targetTime, preferredTimescale: 600)
            if let (img, _) = try? await generator.image(at: cmTime) {
                finalCGImage = img
            }
        }

        // 5. Fallback: Window / view display caching capture
        if finalCGImage == nil {
            if let view = self.renderContainer ?? self.playerLayer?.player.view,
               view.bounds.width > 0, view.bounds.height > 0,
               let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                finalCGImage = rep.cgImage
            }
        }

        return finalCGImage
    }

    public func takeScreenshot() {
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            guard let rawImage = await self.captureExactCurrentFrameCGImage(rejectBlackOrFlat: false) else { return }
            let transformed = SilkPosterScreenshotBuilder.applyingTransform(
                to: rawImage,
                rotationDegrees: self.transform.userRotation,
                flipH: self.transform.flipH,
                flipV: self.transform.flipV
            )
            self.saveAndPresentScreenshot(transformed, filenamePrefix: "SilkPlayer")
        }
    }

    public func takePosterScreenshot() {
        guard !isLiveStream else {
            showOSD(.pictureAdjustment(
                name: L10n.localized("silk.app.ui.poster_screenshot", defaultValue: "Poster Screenshot"),
                value: L10n.localized("silk.app.ui.not_supported_for_live_streams", defaultValue: "Not supported for live streams")
            ))
            return
        }
        let isPro = SilkProLicenseEngine.shared.isProActive
        guard AppSettings.shared.hasPosterAccess(isProActive: isPro) else {
            showOSD(.pictureAdjustment(
                name: L10n.localized("silk.app.ui.poster_screenshot", defaultValue: "Poster Screenshot"),
                value: L10n.localized("silk.app.ui.pro_exclusive", defaultValue: "Pro Exclusive")
            ))
            return
        }
        guard !isCapturingPoster, !isAudioOnly else { return }
        isCapturingPoster = true

        Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer { self.isCapturingPoster = false }

            let centerTime = max(0, self.currentTime)
            let totalDuration = max(0, self.duration)
            let path = self.currentFilePath

            // 1. Capture high-resolution current frame as Hero (unified exact frame pipeline)
            var heroImage: CGImage? = await self.captureExactCurrentFrameCGImage(rejectBlackOrFlat: true)

            // 2. Sample 10 sparse keyframes across the same scene (±40s) for triptych candidates
            var candidates: [SilkPosterCandidateFrame] = []
            if let path, !path.isEmpty {
                let timestamps = SilkPosterScreenshotBuilder.sparseSampleTimestamps(
                    centerTime: centerTime,
                    duration: totalDuration
                )
                let sparse = await SilkThumbnailEngine.shared.captureSparseFramesCGImage(
                    for: path,
                    timestamps: timestamps,
                    targetWidth: 800,
                    streamOptions: self.currentStreamOptions
                )
                candidates = sparse.map { SilkPosterCandidateFrame(time: $0.time, image: $0.image) }

                if candidates.count < 3 {
                    let burst = await SilkThumbnailEngine.shared.captureBurstFramesCGImage(
                        for: path,
                        around: centerTime,
                        windowRadius: 15.0,
                        targetCount: 15,
                        targetWidth: 800,
                        maxDuration: totalDuration,
                        streamOptions: self.currentStreamOptions
                    )
                    if burst.count > candidates.count {
                        candidates = burst.map { SilkPosterCandidateFrame(time: $0.time, image: $0.image) }
                    }
                }

                if candidates.count < 3 {
                    let avCandidates = await self.extractAVAssetSparseCandidates(
                        path: path,
                        timestamps: timestamps
                    )
                    if avCandidates.count > candidates.count {
                        candidates = avCandidates
                    } else if !avCandidates.isEmpty {
                        candidates.append(contentsOf: avCandidates)
                    }
                }
            }

            if heroImage == nil {
                heroImage = candidates.min(by: { abs($0.time - centerTime) < abs($1.time - centerTime) })?.image
            }
            guard let resolvedHero = heroImage else { return }

            let heroCandidate = SilkPosterCandidateFrame(time: centerTime, image: resolvedHero)
            let selection = SilkPosterScreenshotBuilder.selectStoryFrames(
                hero: heroCandidate,
                candidates: candidates
            )

            let transformedHero = SilkPosterScreenshotBuilder.applyingTransform(
                to: selection.hero.image,
                rotationDegrees: self.transform.userRotation,
                flipH: self.transform.flipH,
                flipV: self.transform.flipV
            )
            let transformedTriptych = selection.triptych.map {
                SilkPosterScreenshotBuilder.applyingTransform(
                    to: $0.image,
                    rotationDegrees: self.transform.userRotation,
                    flipH: self.transform.flipH,
                    flipV: self.transform.flipV
                )
            }

            let metadata = self.buildPosterMetadata(
                captureTime: centerTime,
                subtitleLines: [],
                matStyle: AppSettings.shared.posterMatStyle,
                layoutMode: AppSettings.shared.posterLayoutMode
            )
            let targetAspect = self.displayVideoWidth > 0 && self.displayVideoHeight > 0
                ? Double(self.displayVideoWidth) / Double(self.displayVideoHeight)
                : nil

            guard let posterImage = SilkPosterScreenshotBuilder.renderGalleryPoster(
                hero: transformedHero,
                triptych: transformedTriptych,
                metadata: metadata,
                displayAspectRatio: targetAspect
            ) else {
                return
            }

            if !isPro {
                AppSettings.shared.posterFreeTrialUsedCount = min(
                    AppSettings.posterFreeTrialLimit,
                    AppSettings.shared.posterFreeTrialUsedCount + 1
                )
            }
            self.saveAndPresentScreenshot(posterImage, filenamePrefix: "SilkPlayer_Poster")
        }
    }

    private func extractAVAssetSparseCandidates(
        path: String,
        timestamps: [Double]
    ) async -> [SilkPosterCandidateFrame] {
        let url = path.contains("://") ? (URL(string: path) ?? URL(fileURLWithPath: path)) : URL(fileURLWithPath: path)
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 800, height: 800)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        var results: [SilkPosterCandidateFrame] = []
        results.reserveCapacity(timestamps.count)

        for t in timestamps {
            let cmTime = CMTime(seconds: max(0.0, t), preferredTimescale: 600)
            if let (img, actual) = try? await generator.image(at: cmTime) {
                results.append(SilkPosterCandidateFrame(time: CMTimeGetSeconds(actual), image: img))
            }
        }
        return results
    }

    private func buildPosterMetadata(
        captureTime: Double,
        subtitleLines: [String] = [],
        matStyle: SilkPosterMatStyle = .adaptiveMist,
        layoutMode: SilkPosterLayoutMode = .storyboard
    ) -> SilkPosterMetadata {
        let rawTitle: String
        if !mediaTitle.isEmpty {
            rawTitle = mediaTitle
        } else if let path = currentFilePath, !path.isEmpty {
            let url = path.contains("://") ? (URL(string: path) ?? URL(fileURLWithPath: path)) : URL(fileURLWithPath: path)
            rawTitle = url.deletingPathExtension().lastPathComponent
        } else {
            rawTitle = "SilkPlayer"
        }
        let sanitized = MediaFilenameSanitizer.sanitize(rawTitle).cleanTitle
        let finalTitle = sanitized.isEmpty ? rawTitle : sanitized

        let w = videoWidth > 0 ? videoWidth : displayVideoWidth
        let h = videoHeight > 0 ? videoHeight : displayVideoHeight
        let badge = SilkMediaFormatHelper.resolutionBadge(width: w, height: h)
        let resolutionText: String
        if let badge {
            resolutionText = badge
        } else if w > 0, h > 0 {
            resolutionText = "\(w)×\(h)"
        } else {
            resolutionText = ""
        }

        var formatParts: [String] = []
        let upperCodec = videoCodec.uppercased()
        if !upperCodec.isEmpty && upperCodec != "UNKNOWN" {
            if upperCodec.contains("HEVC") || upperCodec.contains("H265") || upperCodec.contains("H.265") {
                formatParts.append("HEVC")
            } else if upperCodec.contains("H264") || upperCodec.contains("AVC") || upperCodec.contains("H.264") {
                formatParts.append("H.264")
            } else if upperCodec.contains("AV1") {
                formatParts.append("AV1")
            } else if upperCodec.contains("PRORES") {
                formatParts.append("ProRes")
            } else if upperCodec.contains("VP9") {
                formatParts.append("VP9")
            } else {
                formatParts.append(upperCodec.components(separatedBy: " ").first ?? upperCodec)
            }
        }

        if isDolbyVision {
            formatParts.append("DOLBY VISION")
        } else if isHDRContent {
            formatParts.append(hdrFormatString.isEmpty ? "HDR10" : hdrFormatString.uppercased())
        } else {
            formatParts.append("SDR")
        }

        let totalSec = max(0, Int(captureTime.rounded()))
        let hrs = totalSec / 3600
        let mins = (totalSec % 3600) / 60
        let secs = totalSec % 60
        let timeStr = String(format: "%02d:%02d:%02d", hrs, mins, secs)

        let isPro = SilkProLicenseEngine.shared.isProActive
        return SilkPosterMetadata(
            title: finalTitle,
            resolutionText: resolutionText,
            formatSummary: formatParts.joined(separator: " · "),
            captureTimestampText: timeStr,
            isProActive: isPro,
            logoImage: SilkProIconManager.currentDisplayIcon(isProActive: true),
            subtitleLines: subtitleLines,
            matStyle: matStyle,
            layoutMode: layoutMode
        )
    }

    private func saveAndPresentScreenshot(_ image: CGImage, filenamePrefix: String) {
        let dir = AppSettings.shared.screenshotDirectory
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let timestamp = formatter.string(from: Date())
        let isJPEG = AppSettings.shared.screenshotFormat.lowercased() == "jpeg"
        let ext = isJPEG ? "jpg" : "png"
        let filename = "\(filenamePrefix)_\(timestamp).\(ext)"
        let fileURL = URL(fileURLWithPath: dir).appendingPathComponent(filename)

        let rep = NSBitmapImageRep(cgImage: image)
        let fileType: NSBitmapImageRep.FileType = isJPEG ? .jpeg : .png
        let props: [NSBitmapImageRep.PropertyKey: Any] = isJPEG ? [.compressionFactor: 0.92] : [:]
        if let data = rep.representation(using: fileType, properties: props) {
            do {
                try data.write(to: fileURL)

                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                let nsImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                pasteboard.writeObjects([nsImage])

                self.showOSD(.screenshot(filename: filename))
            } catch {
                // silently ignore write errors
            }
        }
    }

}
