import AppKit
import AVFoundation
import AudioToolbox
import Combine
import CoreAudio
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import CryptoKit
import Foundation
import ImageIO
import Metal
import MetalKit
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers
import VideoToolbox

// MARK: - 2.3.0 Telemetry Snapshot & Liquid Glass Iconography Mocks (CI Only)

public struct SilkMediaTelemetrySnapshot: Sendable, Equatable {
    public let videoCodecDescription: String
    public let videoDecoderMode: String
    public let isHardwareDecoding: Bool
    public let videoPixelFormat: String
    public let colorPrimaries: String
    public let colorTransfer: String
    public let colorSpaceName: String
    public let colorDynamicRange: String
    public let videoBitrateBps: Int64
    public let videoExactFps: Double
    public let audioCodecDescription: String
    public let audioOutputDriver: String
    public let audioChannelLayout: String
    public let audioSampleFormat: String
    public let audioSampleRateHz: Int
    public let audioBitrateBps: Int64
    public let renderedFps: Double
    public let droppedFrames: Int
    public let bufferedVideoPackets: Int
    public let bufferedVideoBytes: Int
    public let avSyncDiffMs: Double
    public let lastSeekDurationMs: Double?

    public init(
        videoCodecDescription: String = "",
        videoDecoderMode: String = "",
        isHardwareDecoding: Bool = false,
        videoPixelFormat: String = "",
        colorPrimaries: String = "",
        colorTransfer: String = "",
        colorSpaceName: String = "",
        colorDynamicRange: String = "",
        videoBitrateBps: Int64 = 0,
        videoExactFps: Double = 0.0,
        audioCodecDescription: String = "",
        audioOutputDriver: String = "",
        audioChannelLayout: String = "",
        audioSampleFormat: String = "",
        audioSampleRateHz: Int = 0,
        audioBitrateBps: Int64 = 0,
        renderedFps: Double = 0.0,
        droppedFrames: Int = 0,
        bufferedVideoPackets: Int = 0,
        bufferedVideoBytes: Int = 0,
        avSyncDiffMs: Double = 0.0,
        lastSeekDurationMs: Double? = nil
    ) {
        self.videoCodecDescription = videoCodecDescription
        self.videoDecoderMode = videoDecoderMode
        self.isHardwareDecoding = isHardwareDecoding
        self.videoPixelFormat = videoPixelFormat
        self.colorPrimaries = colorPrimaries
        self.colorTransfer = colorTransfer
        self.colorSpaceName = colorSpaceName
        self.colorDynamicRange = colorDynamicRange
        self.videoBitrateBps = videoBitrateBps
        self.videoExactFps = videoExactFps
        self.audioCodecDescription = audioCodecDescription
        self.audioOutputDriver = audioOutputDriver
        self.audioChannelLayout = audioChannelLayout
        self.audioSampleFormat = audioSampleFormat
        self.audioSampleRateHz = audioSampleRateHz
        self.audioBitrateBps = audioBitrateBps
        self.renderedFps = renderedFps
        self.droppedFrames = droppedFrames
        self.bufferedVideoPackets = bufferedVideoPackets
        self.bufferedVideoBytes = bufferedVideoBytes
        self.avSyncDiffMs = avSyncDiffMs
        self.lastSeekDurationMs = lastSeekDurationMs
    }
}

public enum SilkGlassSymbol: String, CaseIterable, Sendable {
    case play, pause, seekForward10, seekBackward10, seekIndicatorForward, seekIndicatorBackward
    case previousTrack, nextTrack, frameStepPrev, frameStepNext
    case volumeMuted, volumeLow, volumeMedium, volumeHigh
    case audioTracks, subtitlesAndSync, hdrEnhance, hdrEnhanceActive, sunHDR
    case aspectRatio, screenshot, screenshotViewfinder, pinWindow, nightDialogue
    case playlistDrawer, fullscreenEnter, fullscreenExit, moreActions, rotateVideo, infoInspector
    case playbackRepeatAll, playbackRepeatOne, playbackShuffle, playbackSequential
    case settingsGeneral, settingsPlayback, settingsAudioSubtitle, settingsVideoHDR
    case settingsLibrary, settingsShortcuts, settingsPro, settingsMenuBar, settingsAbout
    case lockShield, licenseKey, warningAlert, verifiedSeal, browserGlobe, documentPage, keyboardCommand, slidersControl
    case cinema, filmSingle, tvSeries, vinylAudio, posterGrid, listLayout, smartScrape
    case nasSmb, networkServer, externalDrive, localFolder, folderAdd, folderSettings
    case batchSelect, resumePlay, themes, searchGlass, watchedCheck, starFavorite, tagLabel
    case editPencil, locateScope, sortOrder, clearQueue, trayEmpty, clockHistory, statusBarTemplate, dropDownload
    case chevronLeft, chevronRight, chevronDown, chevronUpDown, closeMark, closeCircle
    case plusAdd, minusRemove, checkConfirm, checkboxEmpty, checkboxChecked, checkboxPartial
    case trashDelete, refreshSync, copyDoc, openExternal

    public static func fromSystemSymbol(_ name: String) -> SilkGlassSymbol? {
        switch name {
        case "play", "play.fill": return .play
        case "pause", "pause.fill": return .pause
        case "goforward", "goforward.5", "goforward.10", "goforward.15", "goforward.30": return .seekForward10
        case "gobackward", "gobackward.5", "gobackward.10", "gobackward.15", "gobackward.30": return .seekBackward10
        case "forward.fill": return .seekIndicatorForward
        case "backward.fill": return .seekIndicatorBackward
        case "backward.end", "backward.end.fill": return .previousTrack
        case "forward.end", "forward.end.fill": return .nextTrack
        case "backward.frame", "backward.frame.fill": return .frameStepPrev
        case "forward.frame", "forward.frame.fill": return .frameStepNext
        case "speaker.slash", "speaker.slash.fill": return .volumeMuted
        case "speaker.wave.1", "speaker.wave.1.fill": return .volumeLow
        case "speaker.wave.2", "speaker.wave.2.fill": return .volumeMedium
        case "speaker.wave.3", "speaker.wave.3.fill": return .volumeHigh
        case "waveform": return .audioTracks
        case "captions.bubble", "captions.bubble.fill", "sub": return .subtitlesAndSync
        case "sparkles.tv": return .hdrEnhance
        case "sparkles.tv.fill": return .hdrEnhanceActive
        case "sun.max.fill": return .sunHDR
        case "aspectratio": return .aspectRatio
        case "camera", "camera.fill": return .screenshot
        case "camera.viewfinder": return .screenshotViewfinder
        case "pin", "pin.fill": return .pinWindow
        case "moon.stars", "moon.stars.fill": return .nightDialogue
        case "sidebar.right", "list.bullet.rectangle": return .playlistDrawer
        case "arrow.up.left.and.arrow.down.right": return .fullscreenEnter
        case "arrow.down.right.and.arrow.up.left": return .fullscreenExit
        case "ellipsis": return .moreActions
        case "rotate.right": return .rotateVideo
        case "info.circle", "info.circle.fill": return .infoInspector
        case "repeat": return .playbackRepeatAll
        case "repeat.1": return .playbackRepeatOne
        case "shuffle": return .playbackShuffle
        case "arrow.forward.to.line": return .playbackSequential
        case "gearshape", "gearshape.fill": return .settingsGeneral
        case "play.circle", "play.circle.fill": return .settingsPlayback
        case "lock.fill": return .lockShield
        case "key.horizontal": return .licenseKey
        case "exclamationmark.triangle.fill": return .warningAlert
        case "checkmark.seal.fill": return .verifiedSeal
        case "safari": return .browserGlobe
        case "doc.text": return .documentPage
        case "command": return .keyboardCommand
        case "slider.horizontal.3": return .slidersControl
        case "film.stack", "film.stack.fill": return .cinema
        case "film": return .filmSingle
        case "tv", "play.square.stack": return .tvSeries
        case "music.note.list", "music.note": return .vinylAudio
        case "square.grid.2x2", "square.grid.2x2.fill": return .posterGrid
        case "list.bullet": return .listLayout
        case "sparkles": return .smartScrape
        case "externaldrive.connected.to.line.below", "externaldrive.connected.to.line.below.fill", "server.rack": return .nasSmb
        case "network": return .networkServer
        case "externaldrive.fill": return .externalDrive
        case "folder", "folder.fill": return .localFolder
        case "folder.badge.plus": return .folderAdd
        case "folder.badge.gearshape": return .folderSettings
        case "checklist": return .batchSelect
        case "magnifyingglass": return .searchGlass
        case "paintpalette", "paintpalette.fill": return .themes
        case "star.fill", "star": return .starFavorite
        case "tag": return .tagLabel
        case "pencil.and.outline": return .editPencil
        case "scope": return .locateScope
        case "arrow.up.arrow.down": return .sortOrder
        case "rectangle.stack.badge.minus": return .clearQueue
        case "tray": return .trayEmpty
        case "clock.arrow.circlepath": return .clockHistory
        case "arrow.down.circle.fill", "arrow.down.doc.fill": return .dropDownload
        case "chevron.left": return .chevronLeft
        case "chevron.right", "chevron.right.circle.fill": return .chevronRight
        case "chevron.down": return .chevronDown
        case "chevron.up.chevron.down": return .chevronUpDown
        case "xmark": return .closeMark
        case "xmark.circle.fill": return .closeCircle
        case "plus": return .plusAdd
        case "minus.circle.fill": return .minusRemove
        case "checkmark": return .checkConfirm
        case "checkmark.circle.fill": return .watchedCheck
        case "square", "circle": return .checkboxEmpty
        case "checkmark.square.fill": return .checkboxChecked
        case "minus.square.fill": return .checkboxPartial
        case "trash": return .trashDelete
        case "arrow.clockwise", "arrow.triangle.2.circlepath": return .refreshSync
        case "doc.on.doc": return .copyDoc
        case "arrow.up.right", "arrow.up.forward.square": return .openExternal
        default: return nil
        }
    }
}

@MainActor
public struct SilkGlassSystemIcon: View {
    public let systemName: String
    public var size: CGFloat
    public var tint: Color?
    public var isActive: Bool
    public var monochromeTemplate: Bool

    public init(
        _ systemName: String,
        size: CGFloat = 16,
        tint: Color? = nil,
        isActive: Bool = false,
        monochromeTemplate: Bool = false
    ) {
        self.systemName = systemName
        self.size = size
        self.tint = tint
        self.isActive = isActive
        self.monochromeTemplate = monochromeTemplate
    }

    public var body: some View {
        Color.clear.frame(width: size, height: size)
    }
}

@MainActor
public struct SilkGlassIcon: View {
    public let symbol: SilkGlassSymbol
    public var size: CGFloat
    public var tint: Color?
    public var isActive: Bool
    public var monochromeTemplate: Bool

    public init(
        _ symbol: SilkGlassSymbol,
        size: CGFloat = 16,
        tint: Color? = nil,
        isActive: Bool = false,
        monochromeTemplate: Bool = false
    ) {
        self.symbol = symbol
        self.size = size
        self.tint = tint
        self.isActive = isActive
        self.monochromeTemplate = monochromeTemplate
    }

    public var body: some View {
        Color.clear.frame(width: size, height: size)
    }
}

@MainActor
public enum SilkGlassIconRenderer {
    public static func templateNSImage(for symbol: SilkGlassSymbol, pointSize: CGFloat = 15) -> NSImage {
        let img = NSImage(size: NSSize(width: pointSize, height: pointSize))
        img.isTemplate = true
        return img
    }

    public static func renderedNSImage(
        for symbol: SilkGlassSymbol,
        pointSize: CGFloat = 18,
        tint: Color? = nil,
        isActive: Bool = false
    ) -> NSImage {
        NSImage(size: NSSize(width: pointSize, height: pointSize))
    }

    public static func renderedSystemNSImage(
        _ systemName: String,
        pointSize: CGFloat = 18,
        tint: Color? = nil,
        isActive: Bool = false
    ) -> NSImage {
        NSImage(size: NSSize(width: pointSize, height: pointSize))
    }
}

public enum SilkSeriesGroupingHelper {
    public struct Bucket: Sendable {
        public let key: String
        public let tmdbId: Int?
        public let displayName: String
        public let episodes: [SilkMediaLibraryRecord]
        public init(key: String, tmdbId: Int?, displayName: String, episodes: [SilkMediaLibraryRecord]) {
            self.key = key
            self.tmdbId = tmdbId
            self.displayName = displayName
            self.episodes = episodes
        }
    }

    public static func groupEpisodes(_ episodes: [SilkMediaLibraryRecord]) -> [Bucket] { [] }
    public static func canonicalDisplayName(from episodes: [SilkMediaLibraryRecord]) -> String? { nil }
}

public enum SilkSoftwareFrameConverter: Sendable {
    public static func isDirectFastPath(avPixelFormatRaw: Int32) -> Bool { true }
    public static func targetPixelFormatIs10Bit(avPixelFormatRaw: Int32) -> Bool { false }
    public static func testConvertSyntheticFrame(
        width: Int,
        height: Int,
        pixelFormatKind: String
    ) -> (pixelFormat: UInt32, width: Int, height: Int, ySample: UInt16, uvSample: UInt16)? { nil }
}

public enum SilkDolbyVisionMMRBridge: Sendable {
    public static var uniformsByteStride: Int { 2944 }
    public static func evaluateSinglePiece(
        s: Float,
        rgb: SIMD3<Float>,
        lo: Float = 0.0,
        hi: Float = 1.0,
        order: Int,
        constant: Float,
        coefsOrder1: [Float],
        coefsOrder2: [Float] = [],
        coefsOrder3: [Float] = []
    ) -> Float {
        max(lo, min(hi, s))
    }
}

public final class SilkStabilityDiagnostics: @unchecked Sendable {
    public static let shared = SilkStabilityDiagnostics()
    private init() {}
    public func log(_ category: String, _ message: String) {}
}

