import Foundation
import os

extension Notification.Name {
    public static let silkLanguageDidChange = Notification.Name("silkLanguageDidChange")
}

private final class SilkPlayerBundleToken {}

/// Centralized Localization Manager (6 LTR languages via .xcstrings + live runtime bundle lookup)
public enum L10n {
    private static let bundleName = "SilkPlayer_SilkPlayer"
    private static let cachedLanguageLock = OSAllocatedUnfairLock<AppLanguage?>(initialState: nil)
    private static let cachedBundleLock = OSAllocatedUnfairLock<Bundle?>(initialState: nil)
    private static let languageObserverSetup: Void = {
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: nil
        ) { _ in
            invalidateLanguageCache()
        }
        NotificationCenter.default.addObserver(
            forName: .silkLanguageDidChange,
            object: nil,
            queue: nil
        ) { _ in
            invalidateLanguageCache()
        }
    }()

    /// Invalidates cached language preference so next lookup reads current UserDefaults.
    public static func invalidateLanguageCache() {
        cachedLanguageLock.withLock { $0 = nil }
    }

    /// Resolves the effective in-app language (distinguishing zh-Hans vs zh-Hant and 4 Western LTR languages).
    public static var currentLanguage: AppLanguage {
        _ = languageObserverSetup
        if let cached = cachedLanguageLock.withLock({ $0 }) {
            return cached
        }
        let resolved = AppSettings.resolveEffectiveLanguage(
            userDefaults: .standard,
            preferredLanguages: Locale.preferredLanguages
        )
        cachedLanguageLock.withLock { $0 = resolved }
        return resolved
    }

    /// Detects whether current preferred language is Chinese (Simplified or Traditional).
    public static var isChinese: Bool {
        let lang = currentLanguage
        return lang == .zhHans || lang == .zhHant
    }

    /// Locates SilkPlayer's SwiftPM resource bundle safely across .app and swift test contexts.
    public static var resourceBundle: Bundle? {
        if let cached = cachedBundleLock.withLock({ $0 }) {
            return cached
        }
        let candidateURLs: [URL?] = [
            Bundle.main.url(forResource: bundleName, withExtension: "bundle"),
            Bundle.main.bundleURL.appendingPathComponent("\(bundleName).bundle"),
            Bundle(for: SilkPlayerBundleToken.self).url(forResource: bundleName, withExtension: "bundle"),
            Bundle(for: SilkPlayerBundleToken.self).bundleURL.deletingLastPathComponent().appendingPathComponent("\(bundleName).bundle"),
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("\(bundleName).bundle")
        ]
        for case let url? in candidateURLs {
            if let bundle = Bundle(url: url) {
                cachedBundleLock.withLock { $0 = bundle }
                return bundle
            }
        }
        for existing in Bundle.allBundles + Bundle.allFrameworks {
            if existing.bundleURL.lastPathComponent == "\(bundleName).bundle" {
                cachedBundleLock.withLock { $0 = existing }
                return existing
            }
            if let nestedURL = existing.url(forResource: bundleName, withExtension: "bundle"),
               let nested = Bundle(url: nestedURL) {
                cachedBundleLock.withLock { $0 = nested }
                return nested
            }
        }
        return nil
    }

    public static func activeLocalizedBundle(for language: AppLanguage = currentLanguage) -> Bundle? {
        guard let root = resourceBundle else { return nil }
        for lproj in language.lprojLookupOrder {
            if let lprojURL = root.url(forResource: lproj, withExtension: "lproj"),
               let bundle = Bundle(url: lprojURL) {
                return bundle
            }
        }
        return root
    }

    public static var currentLocale: Locale {
        Locale(identifier: currentLanguage.rawValue)
    }

    public static func localized(_ key: String, defaultValue: String? = nil, language: AppLanguage? = nil) -> String {
        let targetLang = language ?? currentLanguage
        let fallback = defaultValue ?? key
        guard let bundle = activeLocalizedBundle(for: targetLang) else {
            return fallback
        }
        return bundle.localizedString(forKey: key, value: fallback, table: nil)
    }

    public static func localizedFormat(_ key: String, defaultFormat: String, language: AppLanguage? = nil, _ args: CVarArg...) -> String {
        let targetLang = language ?? currentLanguage
        let format = localized(key, defaultValue: defaultFormat, language: targetLang)
        return String(format: format, locale: Locale(identifier: targetLang.rawValue), arguments: args)
    }

    public static func localizedFormat(_ key: String, defaultFormat: String, language: AppLanguage? = nil, arguments: [CVarArg]) -> String {
        let targetLang = language ?? currentLanguage
        let format = localized(key, defaultValue: defaultFormat, language: targetLang)
        return String(format: format, locale: Locale(identifier: targetLang.rawValue), arguments: arguments)
    }

    public static func formatDecimal(_ value: Double, fractionDigits: Int = 1, language: AppLanguage? = nil) -> String {
        let targetLang = language ?? currentLanguage
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: targetLang.rawValue)
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.\(fractionDigits)f", value)
    }

    public static func formatByteCount(_ bytes: Int64, language: AppLanguage? = nil) -> String {
        let targetLang = language ?? currentLanguage
        let formatter = MeasurementFormatter()
        formatter.locale = Locale(identifier: targetLang.rawValue)
        formatter.unitStyle = .medium
        formatter.unitOptions = .naturalScale
        formatter.numberFormatter.maximumFractionDigits = bytes >= 1_000_000_000 ? 1 : 0
        let measurement = Measurement(value: Double(max(0, bytes)), unit: UnitInformationStorage.bytes)
        return formatter.string(from: measurement)
    }

    public static func formatDuration(
        _ seconds: Double,
        style: DateComponentsFormatter.UnitsStyle = .short,
        allowedUnits: NSCalendar.Unit = [.hour, .minute],
        language: AppLanguage? = nil
    ) -> String {
        let targetLang = language ?? currentLanguage
        let safeSeconds = max(0, seconds)
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: targetLang.rawValue)
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.unitsStyle = style
        if safeSeconds < 60 && allowedUnits.contains(.minute) && !allowedUnits.contains(.second) {
            formatter.allowedUnits = [.minute]
            formatter.zeroFormattingBehavior = .default
            return formatter.string(from: 0) ?? "0m"
        }
        formatter.allowedUnits = allowedUnits
        formatter.zeroFormattingBehavior = .dropLeading
        return formatter.string(from: safeSeconds) ?? ""
    }

    // MARK: - Common Actions & States
    public static var open: String { localized("silk.l10n.open", defaultValue: "Open") }
    public static var openFile: String { localized("silk.l10n.open_file", defaultValue: "Open File") }
    public static var play: String { localized("silk.app.ui.play", defaultValue: "Play") }
    public static var pause: String { localized("silk.app.ui.pause", defaultValue: "Pause") }
    public static var playing: String { localized("silk.l10n.playing", defaultValue: "Playing") }
    public static var loading: String { localized("silk.l10n.loading", defaultValue: "Loading") }
    public static var mediaSourceDisconnected: String { localized("silk.l10n.media_source_disconnected", defaultValue: "Storage volume disconnected") }

    // MARK: - Playback Controls & Navigation
    public static var playback: String { localized("silk.menu.top.playback", defaultValue: "Playback") }
    public static var playbackSpeed: String { localized("silk.app.ui.playback_speed", defaultValue: "Playback Speed") }
    public static var speedNormal: String { localized("silk.l10n.speed_normal", defaultValue: "Normal (1.0x)") }
    public static var speedIncrease: String { localized("silk.l10n.speed_increase", defaultValue: "Increase Speed (+0.25x)") }
    public static var speedDecrease: String { localized("silk.l10n.speed_decrease", defaultValue: "Decrease Speed (-0.25x)") }
    public static var speedReset: String { localized("silk.l10n.speed_reset", defaultValue: "Reset Speed (1.0x)") }

    public static var previousTrack: String { localized("silk.l10n.previous_track", defaultValue: "Previous Track") }
    public static var nextTrack: String { localized("silk.l10n.next_track", defaultValue: "Next Track") }
    public static var noPreviousTrack: String { localized("silk.l10n.no_previous_track", defaultValue: "No previous track") }
    public static var noNextTrack: String { localized("silk.l10n.no_next_track", defaultValue: "No next track") }

    public static var stepBackward5s: String { localized("silk.l10n.step_backward_5s", defaultValue: "Step backward 5 seconds") }
    public static var stepForward5s: String { localized("silk.l10n.step_forward_5s", defaultValue: "Step forward 5 seconds") }
    public static var jumpBackward30s: String { localized("silk.l10n.jump_backward_30s", defaultValue: "Jump Backward 30 Seconds") }
    public static var jumpForward30s: String { localized("silk.l10n.jump_forward_30s", defaultValue: "Jump Forward 30 Seconds") }

    public static var frameStep: String { localized("silk.l10n.frame_step", defaultValue: "Frame Step") }
    public static var frameStepForward: String { localized("silk.l10n.frame_step_forward", defaultValue: "Frame Step Forward (])") }
    public static var frameStepBackward: String { localized("silk.l10n.frame_step_backward", defaultValue: "Frame Step Backward ([)") }

    // MARK: - Audio & Volume
    public static var audioTrack: String { localized("silk.l10n.audio_track", defaultValue: "Audio") }
    public static var audioTrackSelection: String { localized("silk.l10n.audio_track_selection", defaultValue: "Audio Track Selection") }
    public static var noAudioTracks: String { localized("silk.l10n.no_audio_tracks", defaultValue: "No Audio Tracks Available") }
    public static var cycleAudioTrack: String { localized("silk.l10n.cycle_audio_track", defaultValue: "Cycle Audio Track (A)") }
    public static var muteAudio: String { localized("silk.l10n.mute_audio", defaultValue: "Mute audio") }
    public static var unmuteAudio: String { localized("silk.l10n.unmute_audio", defaultValue: "Unmute audio") }
    public static var muteUnmute: String { localized("silk.l10n.mute_unmute", defaultValue: "Mute / Unmute") }
    public static var volumeSlider: String { localized("silk.l10n.volume_slider", defaultValue: "Volume slider") }

    public static var audioDelay: String { localized("silk.osd.audio_delay", defaultValue: "Audio Delay") }
    public static var resetAudioDelay: String { localized("silk.l10n.reset_audio_delay", defaultValue: "Reset Audio Delay (0.0s)") }

    // MARK: - Subtitles
    public static var subtitles: String { localized("silk.app.ui.subtitles", defaultValue: "Subtitles") }
    public static var subtitleTrack: String { localized("silk.app.ui.subtitles", defaultValue: "Subtitles") }
    public static var subtitleTrackSelection: String { localized("silk.l10n.subtitle_track_selection", defaultValue: "Subtitle Track Selection") }
    public static var subtitleStateOff: String { localized("silk.app.ui.off_2", defaultValue: "Off") }
    public static var subtitleStateNone: String { localized("silk.l10n.subtitle_state_none", defaultValue: "No Subtitles") }
    public static var cycleSubtitleTrack: String { localized("silk.l10n.cycle_subtitle_track", defaultValue: "Cycle Subtitle Track (S)") }
    public static var loadExternalSubtitle: String { localized("silk.l10n.load_external_subtitle", defaultValue: "Load External Subtitle...") }
    public static var turnOffSubtitles: String { localized("silk.l10n.turn_off_subtitles", defaultValue: "Turn Off Subtitles") }
    public static var turnOnSubtitles: String { localized("silk.l10n.turn_on_subtitles", defaultValue: "Turn On Subtitles") }

    public static var subtitleDelay: String { localized("silk.l10n.subtitle_delay", defaultValue: "Subtitle Sync") }
    public static var increaseSubtitleDelay: String { localized("silk.l10n.increase_subtitle_delay", defaultValue: "Increase Subtitle Delay (+0.1s)") }
    public static var decreaseSubtitleDelay: String { localized("silk.l10n.decrease_subtitle_delay", defaultValue: "Decrease Subtitle Delay (-0.1s)") }
    public static var resetSubtitleDelay: String { localized("silk.l10n.reset_subtitle_delay", defaultValue: "Reset Subtitle Delay (0.0s)") }

    public static var subtitleScale: String { localized("silk.l10n.subtitle_scale", defaultValue: "Subtitle Size") }
    public static var increaseSubtitleScale: String { localized("silk.l10n.increase_subtitle_scale", defaultValue: "Increase Subtitle Size (+10%)") }
    public static var decreaseSubtitleScale: String { localized("silk.l10n.decrease_subtitle_scale", defaultValue: "Decrease Subtitle Size (-10%)") }
    public static var resetSubtitleScale: String { localized("silk.l10n.reset_subtitle_scale", defaultValue: "Reset Subtitle Size (1.0x)") }
    public static var subtitlePosition: String { localized("silk.l10n.subtitle_position", defaultValue: "Subtitle Position") }
    public static var increaseSubtitlePosition: String { localized("silk.l10n.increase_subtitle_position", defaultValue: "Move Subtitle Up (+5%)") }
    public static var decreaseSubtitlePosition: String { localized("silk.l10n.decrease_subtitle_position", defaultValue: "Move Subtitle Down (-5%)") }
    public static var resetSubtitlePosition: String { localized("silk.l10n.reset_subtitle_position", defaultValue: "Reset Subtitle Position (0%)") }

    // MARK: - Video & Picture Adjustments
    public static var menuVideo: String { localized("silk.menu.top.video", defaultValue: "Video") }
    public static var menuAudio: String { localized("silk.l10n.audio_track", defaultValue: "Audio") }
    public static var menuPlayback: String { localized("silk.menu.top.playback", defaultValue: "Playback") }
    public static var menuSubtitle: String { localized("silk.menu.top.subtitle", defaultValue: "Subtitle") }
    public static var menuWindow: String { localized("silk.menu.top.window", defaultValue: "Window") }

    public static var enterFullscreen: String { localized("silk.l10n.enter_fullscreen", defaultValue: "Enter Fullscreen") }
    public static var exitFullscreen: String { localized("silk.l10n.exit_fullscreen", defaultValue: "Exit Fullscreen") }
    public static var disablePinToEnableFullscreen: String { localized("silk.l10n.disable_pin_for_fullscreen", defaultValue: "Disable pin to enable fullscreen") }

    public static var aspectRatio: String { localized("silk.app.ui.aspect_ratio", defaultValue: "Aspect Ratio") }
    public static var aspectRatioDefault: String { localized("silk.l10n.aspect_ratio_default", defaultValue: "Default") }
    public static var aspectRatio16_9: String { localized("silk.l10n.aspect_ratio_16_9", defaultValue: "16:9") }
    public static var aspectRatio4_3: String { localized("silk.l10n.aspect_ratio_4_3", defaultValue: "4:3") }
    public static var aspectRatio235_1: String { localized("silk.l10n.aspect_ratio_235_1", defaultValue: "2.35:1") }

    public static var floatOnTop: String { localized("silk.menu.item.float_on_top", defaultValue: "Float on Top") }
    public static var windowSizeMenu: String { localized("silk.l10n.window_size_menu", defaultValue: "Window Size") }
    public static var windowSizeReset: String { localized("silk.l10n.window_size_reset", defaultValue: "Reset to Default") }
    public static var windowSizeDefaultShort: String { localized("silk.l10n.aspect_ratio_default", defaultValue: "Default") }

    // MARK: - Canvas & Dialogs
    public static var dragVideoHerePrompt: String { localized("silk.l10n.drag_video_prompt", defaultValue: "Drag media files here to play, or open from disk") }
    public static var dropToPlay: String { localized("silk.l10n.drop_to_play", defaultValue: "Drop to Play Video / Attach Subtitles") }
    public static var chooseVideoDialog: String { localized("silk.l10n.choose_video_dialog", defaultValue: "Choose media file to play") }
    public static var showInFinder: String { localized("silk.l10n.show_in_finder", defaultValue: "Show in Finder") }

    // MARK: - Playlist & Inspector
    public static var playlist: String { localized("silk.menu.item.playlist", defaultValue: "Playlist") }
    public static var clearPlaylist: String { localized("silk.l10n.clear_playlist", defaultValue: "Clear Playlist") }
    public static var clearAll: String { localized("silk.l10n.clear_all", defaultValue: "Clear All") }
    public static func playlistItemsCount(_ count: Int) -> String {
        localizedFormat("silk.app.plural.playlist_items", defaultFormat: "%lld items", count)
    }

    public static var mediaInspectorTitle: String { localized("silk.menu.item.media_properties", defaultValue: "Media Properties") }
    public static var videoInformation: String { localized("silk.l10n.video_information", defaultValue: "Video Info") }
    public static var resolution: String { localized("silk.l10n.resolution", defaultValue: "Resolution") }
    public static var videoCodec: String { localized("silk.app.ui.video_codec", defaultValue: "Video Codec") }
    public static var copyInfo: String { localized("silk.l10n.copy_info", defaultValue: "Copy Info") }
    public static var copied: String { localized("silk.l10n.copied", defaultValue: "Copied") }

    // MARK: - Settings & App Info
    public static var settings: String { localized("silk.l10n.settings", defaultValue: "Settings") }
    public static var keyboardShortcuts: String { localized("silk.l10n.keyboard_shortcuts", defaultValue: "Keyboard Shortcuts Cheatsheet") }
    public static var keyboardShortcutsTitle: String { localized("silk.l10n.keyboard_shortcuts_title", defaultValue: "SilkPlayer Keyboard Shortcuts") }
    public static var aboutSilkPlayer: String { localized("silk.menu.item.about", defaultValue: "About SilkPlayer") }
}
