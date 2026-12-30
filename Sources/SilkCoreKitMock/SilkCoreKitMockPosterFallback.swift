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

// MARK: - Video Poster Fallback Service Mock (CI Only)

public struct SilkVideoPosterFallbackSource: Hashable, Sendable {
    public let sourceId: String
    public let path: String
    public let modifiedTimestamp: Double
    public let fileSizeBytes: Int64
    public let durationSeconds: Double

    public init(
        sourceId: String,
        path: String,
        modifiedTimestamp: Double = 0,
        fileSizeBytes: Int64 = 0,
        durationSeconds: Double = 0
    ) {
        self.sourceId = sourceId
        self.path = path
        self.modifiedTimestamp = modifiedTimestamp
        self.fileSizeBytes = fileSizeBytes
        self.durationSeconds = durationSeconds
    }

    public init?(record: SilkMediaLibraryRecord) {
        guard record.kind != .audio, !record.path.isEmpty else { return nil }
        self.sourceId = record.sourceId
        self.path = record.path
        self.modifiedTimestamp = record.modifiedTimestamp
        self.fileSizeBytes = record.fileSizeBytes
        self.durationSeconds = record.durationSeconds
    }
}

public struct SilkVideoPosterFallbackMetrics: Sendable, Equatable {
    public let meanLuminance: Double
    public let stdDevLuminance: Double
    public let laplacianVariance: Double
    public let isBlackOrFlat: Bool
    public let qualityScore: Double

    public init(
        meanLuminance: Double,
        luminanceStdDev: Double,
        laplacianVariance: Double,
        isBlackOrFlat: Bool,
        qualityScore: Double
    ) {
        self.meanLuminance = meanLuminance
        self.stdDevLuminance = luminanceStdDev
        self.laplacianVariance = laplacianVariance
        self.isBlackOrFlat = isBlackOrFlat
        self.qualityScore = qualityScore
    }
}

public struct SilkVideoPosterFallbackCacheManifest: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let path: String
    public let fileSizeBytes: Int64
    public let modifiedTimestamp: Double
    public let diskFileSizeBytes: Int64?
    public let diskModifiedTimestamp: Double?
    public let frameTimestamp: Double
    public let createdAt: Double

    public init(
        schemaVersion: Int = SilkVideoPosterFallbackCacheManifest.currentSchemaVersion,
        path: String,
        fileSizeBytes: Int64,
        modifiedTimestamp: Double,
        diskFileSizeBytes: Int64? = nil,
        diskModifiedTimestamp: Double? = nil,
        frameTimestamp: Double,
        createdAt: Double = Date().timeIntervalSince1970
    ) {
        self.schemaVersion = schemaVersion
        self.path = path
        self.fileSizeBytes = fileSizeBytes
        self.modifiedTimestamp = modifiedTimestamp
        self.diskFileSizeBytes = diskFileSizeBytes
        self.diskModifiedTimestamp = diskModifiedTimestamp
        self.frameTimestamp = frameTimestamp
        self.createdAt = createdAt
    }
}

public enum SilkVideoFrameQualityEvaluator: Sendable {
    public static func evaluate(_ cgImage: CGImage) -> SilkVideoPosterFallbackMetrics {
        let srcW = max(1, cgImage.width)
        let srcH = max(1, cgImage.height)
        let maxSampleDim = 96
        let sampleW = srcW >= srcH ? min(maxSampleDim, max(16, srcW)) : max(12, Int((Double(min(maxSampleDim, max(16, srcH))) * Double(srcW) / Double(srcH)).rounded()))
        let sampleH = srcW >= srcH ? max(12, Int((Double(sampleW) * Double(srcH) / Double(srcW)).rounded())) : min(maxSampleDim, max(16, srcH))
        let pixelCount = sampleW * sampleH
        var grayPixels = [UInt8](repeating: 0, count: pixelCount)
        let graySpace = CGColorSpaceCreateDeviceGray()
        let ok = grayPixels.withUnsafeMutableBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: sampleW,
                      height: sampleH,
                      bitsPerComponent: 8,
                      bytesPerRow: sampleW,
                      space: graySpace,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))
            return true
        }
        guard ok else {
            return SilkVideoPosterFallbackMetrics(meanLuminance: 0, luminanceStdDev: 0, laplacianVariance: 0, isBlackOrFlat: true, qualityScore: 0)
        }
        var sum = 0.0
        var sqSum = 0.0
        for p in grayPixels {
            let v = Double(p) / 255.0
            sum += v
            sqSum += v * v
        }
        let n = Double(pixelCount)
        let mean = sum / n
        let stdDev = sqrt(max(0.0, (sqSum / n) - (mean * mean)))
        var lapSum = 0.0
        var lapSqSum = 0.0
        var lapCount = 0
        if sampleW >= 3 && sampleH >= 3 {
            for y in 1..<(sampleH - 1) {
                let row = y * sampleW
                for x in 1..<(sampleW - 1) {
                    let idx = row + x
                    let c = Double(grayPixels[idx]) / 255.0
                    let l = Double(grayPixels[idx - 1]) / 255.0
                    let r = Double(grayPixels[idx + 1]) / 255.0
                    let u = Double(grayPixels[idx - sampleW]) / 255.0
                    let d = Double(grayPixels[idx + sampleW]) / 255.0
                    let lap = 4.0 * c - l - r - u - d
                    lapSum += lap
                    lapSqSum += lap * lap
                    lapCount += 1
                }
            }
        }
        let lapMean = lapCount > 0 ? (lapSum / Double(lapCount)) : 0.0
        let lapVar = lapCount > 0 ? max(0.0, (lapSqSum / Double(lapCount)) - (lapMean * lapMean)) : 0.0
        let isBlackOrFlat = (mean < 0.045) || (mean > 0.965) || (stdDev < 0.025)
        let contrastWeight = 0.65 + 0.35 * min(stdDev / 0.20, 1.0)
        let rawScore = lapVar * contrastWeight + stdDev * 0.01
        let qualityScore = isBlackOrFlat ? (rawScore * 0.005) : max(1e-7, rawScore)
        return SilkVideoPosterFallbackMetrics(
            meanLuminance: mean,
            luminanceStdDev: stdDev,
            laplacianVariance: lapVar,
            isBlackOrFlat: isBlackOrFlat,
            qualityScore: qualityScore
        )
    }

    public static func detectSymmetricLetterboxCrop(for image: CGImage) -> (topRatio: CGFloat, bottomRatio: CGFloat) { (0, 0) }
    public static func cropSymmetricLetterboxIfNeeded(_ image: CGImage) -> CGImage { image }
}

public enum SilkVideoPosterFallbackPlanner: Sendable {
    public static func candidateTimestamps(duration: Double) -> [Double] {
        guard duration.isFinite, duration > 0 else { return [8.0, 20.0, 2.0, 0.0] }
        if duration <= 1.0 { return [0.0] }
        let maxSeek = max(0.0, duration - 0.15)
        let raw: [Double]
        if duration < 10.0 {
            raw = [duration * 0.35, duration * 0.65, duration * 0.15, 0.0]
        } else if duration < 60.0 {
            raw = [max(5.0, duration * 0.18), duration * 0.42, duration * 0.68, 1.0]
        } else {
            raw = [min(35.0, max(12.0, duration * 0.04)), min(120.0, max(30.0, duration * 0.10)), duration * 0.22, 3.0]
        }
        var result: [Double] = []
        for t in raw {
            let clamped = min(maxSeek, max(0.0, t))
            if result.allSatisfy({ abs($0 - clamped) >= 0.6 }) {
                result.append(clamped)
            }
        }
        return result.isEmpty ? [0.0] : result
    }

    public static func accurateFallbackTimestamp(duration: Double) -> Double {
        guard duration.isFinite, duration > 0 else { return 5.0 }
        if duration <= 1.0 { return max(0.0, duration * 0.5) }
        return min(max(3.0, duration * 0.45), max(0.0, duration - 0.25))
    }

    public static func cacheKey(forPath path: String) -> String {
        let digest = SHA256.hash(data: Data(path.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func isManifestValid(
        _ manifest: SilkVideoPosterFallbackCacheManifest,
        for source: SilkVideoPosterFallbackSource,
        liveDiskSize: Int64?,
        liveDiskModifiedTimestamp: Double?,
        expectedSchemaVersion: Int = SilkVideoPosterFallbackCacheManifest.currentSchemaVersion
    ) -> Bool {
        guard manifest.schemaVersion == expectedSchemaVersion else { return false }
        guard manifest.path == source.path else { return false }
        guard manifest.fileSizeBytes == source.fileSizeBytes else { return false }
        guard abs(manifest.modifiedTimestamp - source.modifiedTimestamp) < 0.001 else { return false }
        if let expectedDiskSize = manifest.diskFileSizeBytes, let liveDiskSize, expectedDiskSize != liveDiskSize {
            return false
        }
        if let expectedDiskMtime = manifest.diskModifiedTimestamp, let liveDiskModifiedTimestamp, abs(expectedDiskMtime - liveDiskModifiedTimestamp) >= 0.001 {
            return false
        }
        return true
    }

    public static func aspectFillNormalizedCropRect(imageSize: CGSize, targetAspectRatio: CGFloat) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, targetAspectRatio > 0 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let imageAspect = imageSize.width / imageSize.height
        if abs(imageAspect - targetAspectRatio) < 0.0001 {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        if imageAspect > targetAspectRatio {
            let normW = targetAspectRatio / imageAspect
            return CGRect(x: (1.0 - normW) * 0.5, y: 0, width: normW, height: 1.0)
        } else {
            let normH = imageAspect / targetAspectRatio
            return CGRect(x: 0, y: (1.0 - normH) * 0.5, width: 1.0, height: normH)
        }
    }

    public static func effectiveThumbnailMaxPixelSize(
        imagePixelSize: CGSize,
        targetMaxDimension: Int,
        containerAspectRatio: CGFloat?
    ) -> Int {
        let clampedBase = max(64, targetMaxDimension)
        guard let containerAspectRatio,
              containerAspectRatio > 0,
              imagePixelSize.width > 0,
              imagePixelSize.height > 0 else {
            return clampedBase
        }
        let imageAspect = imagePixelSize.width / imagePixelSize.height
        if containerAspectRatio < 1.0 && imageAspect > 1.0 {
            return min(1280, max(clampedBase, Int(ceil(Double(clampedBase) * Double(imageAspect)))))
        }
        if containerAspectRatio > 1.0 && imageAspect < 1.0 {
            return min(1280, max(clampedBase, Int(ceil(Double(clampedBase) / Double(imageAspect)))))
        }
        return clampedBase
    }
}

public final class SilkVideoPosterFallbackService: @unchecked Sendable {
    public typealias URLAndOptionsResolver = @Sendable (SilkVideoPosterFallbackSource) async -> (url: URL?, streamOptions: SilkStreamOpenOptions)
    public typealias FrameExtractor = @Sendable (
        _ playablePath: String,
        _ streamOptions: SilkStreamOpenOptions,
        _ targetWidth: Int32,
        _ timeoutSeconds: Double,
        _ shouldAbort: @escaping @Sendable () -> Bool
    ) async -> (image: CGImage, timestamp: Double)?

    public static let shared = SilkVideoPosterFallbackService()
    public static let defaultMaxConcurrentExtractions = 2
    public static let defaultMaxDiskBytes: Int64 = 256 * 1024 * 1024
    public static let defaultMaxFileCount = 2000

    private let cacheDirectory: URL
    private let frameExtractor: FrameExtractor?
    private let urlAndOptionsResolver: URLAndOptionsResolver?
    private let negativeCooldownSeconds: TimeInterval
    private let extractionTimeoutOverride: Double?
    private let cooldownLock = NSLock()
    private var itemNegativeCooldowns: [String: Date] = [:]
    private var itemSourceIds: [String: String] = [:]
    private var sourceNegativeCooldowns: [String: Date] = [:]

    public init(
        cacheDirectory: URL? = nil,
        maxConcurrentExtractions: Int = SilkVideoPosterFallbackService.defaultMaxConcurrentExtractions,
        negativeCooldownSeconds: TimeInterval = 60.0,
        targetFrameWidth: Int32 = 960,
        extractionTimeoutSeconds: Double? = nil,
        maxDiskBytes: Int64 = SilkVideoPosterFallbackService.defaultMaxDiskBytes,
        maxFileCount: Int = SilkVideoPosterFallbackService.defaultMaxFileCount,
        urlAndOptionsResolver: URLAndOptionsResolver? = nil,
        frameExtractor: FrameExtractor? = nil
    ) {
        self.cacheDirectory = cacheDirectory ?? FileManager.default.temporaryDirectory
        self.negativeCooldownSeconds = max(0, negativeCooldownSeconds)
        self.extractionTimeoutOverride = extractionTimeoutSeconds
        self.urlAndOptionsResolver = urlAndOptionsResolver
        self.frameExtractor = frameExtractor
    }

    public func cachedFileURL(for source: SilkVideoPosterFallbackSource) -> URL {
        cacheDirectory.appendingPathComponent("\(SilkVideoPosterFallbackPlanner.cacheKey(forPath: source.path)).jpg")
    }

    public func manifestFileURL(for source: SilkVideoPosterFallbackSource) -> URL {
        cacheDirectory.appendingPathComponent("\(SilkVideoPosterFallbackPlanner.cacheKey(forPath: source.path)).meta.json")
    }

    private func isInCooldown(cacheKey: String, sourceId: String) -> Bool {
        cooldownLock.withLock {
            let now = Date()
            if let until = itemNegativeCooldowns[cacheKey] {
                if until > now { return true }
                itemNegativeCooldowns.removeValue(forKey: cacheKey)
                itemSourceIds.removeValue(forKey: cacheKey)
            }
            if !sourceId.isEmpty, let until = sourceNegativeCooldowns[sourceId] {
                if until > now { return true }
                sourceNegativeCooldowns.removeValue(forKey: sourceId)
            }
            return false
        }
    }

    private func recordCooldown(cacheKey: String, sourceId: String) {
        guard negativeCooldownSeconds > 0 else { return }
        cooldownLock.withLock {
            itemNegativeCooldowns[cacheKey] = Date().addingTimeInterval(negativeCooldownSeconds)
            if !sourceId.isEmpty {
                itemSourceIds[cacheKey] = sourceId
            }
        }
    }

    public func cancelPendingExtractions(excludingSourceId: String? = nil) {}

    public func cancelPendingExtractionsAndWait(excludingSourceId: String? = nil) async {}

    public func noteScrollActivity() {}

    public func resetCooldowns(forSourceId sourceId: String? = nil) {
        cooldownLock.withLock {
            guard let sourceId, !sourceId.isEmpty else {
                itemNegativeCooldowns.removeAll()
                itemSourceIds.removeAll()
                sourceNegativeCooldowns.removeAll()
                return
            }
            sourceNegativeCooldowns.removeValue(forKey: sourceId)
            let keys = itemSourceIds.compactMap { $0.value == sourceId ? $0.key : nil }
            for key in keys {
                itemNegativeCooldowns.removeValue(forKey: key)
                itemSourceIds.removeValue(forKey: key)
            }
        }
    }

    public func resolveFallbackPosterFileURL(for source: SilkVideoPosterFallbackSource) async -> URL? {
        guard !source.path.isEmpty else { return nil }
        let key = SilkVideoPosterFallbackPlanner.cacheKey(forPath: source.path)
        let imgURL = cachedFileURL(for: source)
        let metaURL = manifestFileURL(for: source)
        let fm = FileManager.default
        if fm.fileExists(atPath: imgURL.path),
           fm.fileExists(atPath: metaURL.path),
           let attrs = try? fm.attributesOfItem(atPath: imgURL.path),
           let sz = attrs[.size] as? Int64, sz > 0,
           let metaData = try? Data(contentsOf: metaURL),
           let manifest = try? JSONDecoder().decode(SilkVideoPosterFallbackCacheManifest.self, from: metaData),
           SilkVideoPosterFallbackPlanner.isManifestValid(manifest, for: source, liveDiskSize: nil, liveDiskModifiedTimestamp: nil),
           let cgSource = CGImageSourceCreateWithURL(imgURL as CFURL, nil),
           CGImageSourceGetCount(cgSource) > 0,
           let props = CGImageSourceCopyPropertiesAtIndex(cgSource, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? Int, w > 0,
           let h = props[kCGImagePropertyPixelHeight] as? Int, h > 0 {
            return imgURL
        }
        if isInCooldown(cacheKey: key, sourceId: source.sourceId) {
            return nil
        }
        guard let frameExtractor else {
            recordCooldown(cacheKey: key, sourceId: source.sourceId)
            return nil
        }
        let resolved = await urlAndOptionsResolver?(source) ?? (URL(fileURLWithPath: source.path), SilkStreamOpenOptions())
        guard let url = resolved.url else {
            recordCooldown(cacheKey: key, sourceId: source.sourceId)
            return nil
        }
        let path = url.isFileURL ? url.path : url.absoluteString
        let timeout = extractionTimeoutOverride ?? (url.isFileURL ? 6.0 : 15.0)
        guard let extracted = await frameExtractor(path, resolved.streamOptions, 960, timeout, { Task.isCancelled }) else {
            recordCooldown(cacheKey: key, sourceId: source.sourceId)
            return nil
        }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, extracted.image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        try? fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try? (data as Data).write(to: imgURL, options: .atomic)
        let manifest = SilkVideoPosterFallbackCacheManifest(
            path: source.path,
            fileSizeBytes: source.fileSizeBytes,
            modifiedTimestamp: source.modifiedTimestamp,
            frameTimestamp: extracted.timestamp
        )
        if let metaData = try? JSONEncoder().encode(manifest) {
            try? metaData.write(to: metaURL, options: .atomic)
        }
        return imgURL
    }

    public static func fetchValidatedRemoteCGImage(
        from url: URL,
        cacheFileURL: URL? = nil,
        maxPixelSize: Int = 540,
        containerAspectRatio: CGFloat? = nil,
        options: SilkStreamOpenOptions = SilkStreamOpenOptions(),
        session: URLSession? = nil
    ) async -> CGImage? {
        if Task.isCancelled { return nil }
        let fm = FileManager.default
        if let cacheFileURL,
           fm.fileExists(atPath: cacheFileURL.path),
           let attrs = try? fm.attributesOfItem(atPath: cacheFileURL.path),
           let sz = attrs[.size] as? Int64, sz > 0,
           let cached = decodeDownsampledCGImage(at: cacheFileURL, maxPixelSize: maxPixelSize, containerAspectRatio: containerAspectRatio) {
            return cached
        }
        let activeSession = session ?? URLSession.shared
        var req = URLRequest(url: url, timeoutInterval: 10.0)
        for (k, v) in options.customHeaders {
            req.setValue(v, forHTTPHeaderField: k)
        }
        guard let (data, response) = try? await activeSession.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              !data.isEmpty,
              let src = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            return nil
        }
        if let cacheFileURL {
            try? fm.createDirectory(at: cacheFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: cacheFileURL, options: .atomic)
        }
        return cgThumb
    }

    public func loadPosterCGImageWithFallback(
        posterSource: String?,
        fallbackVideo: SilkVideoPosterFallbackSource?,
        maxPixelSize: Int = 540,
        containerAspectRatio: CGFloat? = 2.0 / 3.0,
        posterCacheFileURL: URL? = nil,
        httpOptionsResolver: (@Sendable (String) async -> SilkStreamOpenOptions)? = nil,
        httpSession: URLSession? = nil
    ) async -> (image: CGImage, usedFallback: Bool)? {
        if let posterSource, !posterSource.isEmpty {
            if posterSource.hasPrefix("http://") || posterSource.hasPrefix("https://") {
                if let url = URL(string: posterSource) {
                    let opts = await httpOptionsResolver?(posterSource) ?? SilkStreamOpenOptions()
                    if let cg = await Self.fetchValidatedRemoteCGImage(
                        from: url,
                        cacheFileURL: posterCacheFileURL,
                        maxPixelSize: maxPixelSize,
                        containerAspectRatio: containerAspectRatio,
                        options: opts,
                        session: httpSession
                    ) {
                        return (cg, false)
                    }
                }
            } else if let cg = Self.decodeDownsampledCGImage(
                at: URL(fileURLWithPath: posterSource),
                maxPixelSize: maxPixelSize,
                containerAspectRatio: containerAspectRatio
            ) {
                return (cg, false)
            }
        }
        guard let fallbackVideo,
              let fb = await loadFallbackPosterCGImage(
                for: fallbackVideo,
                maxPixelSize: maxPixelSize,
                containerAspectRatio: containerAspectRatio
              ) else {
            return nil
        }
        return (fb, true)
    }

    public func loadFallbackPosterCGImage(
        for source: SilkVideoPosterFallbackSource,
        maxPixelSize: Int = 540,
        containerAspectRatio: CGFloat? = 2.0 / 3.0
    ) async -> CGImage? {
        guard let url = await resolveFallbackPosterFileURL(for: source) else { return nil }
        return Self.decodeDownsampledCGImage(at: url, maxPixelSize: maxPixelSize, containerAspectRatio: containerAspectRatio)
    }

    public func loadFallbackPosterImage(
        for source: SilkVideoPosterFallbackSource,
        maxPixelSize: Int = 540,
        containerAspectRatio: CGFloat? = 2.0 / 3.0
    ) async -> NSImage? {
        guard let cg = await loadFallbackPosterCGImage(
            for: source,
            maxPixelSize: maxPixelSize,
            containerAspectRatio: containerAspectRatio
        ) else {
            return nil
        }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    public func clearCache() {
        resetCooldowns(forSourceId: nil)
    }

    public static func decodeDownsampledCGImage(
        at fileURL: URL,
        maxPixelSize: Int,
        containerAspectRatio: CGFloat?
    ) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize),
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }
}

public enum SilkSharedURLSessions {
    private static let insecureDelegate = SilkMockInsecureTLSDelegate()

    public static let standard: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        return URLSession(configuration: config)
    }()

    public static let insecureTLS: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        return URLSession(configuration: config, delegate: insecureDelegate, delegateQueue: nil)
    }()

    public static func session(allowInsecureTLS: Bool) -> URLSession {
        allowInsecureTLS ? insecureTLS : standard
    }
}

private final class SilkMockInsecureTLSDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }
}
