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

// MARK: - SilkColorArbitration (Color Space & TRC Routing Engine Mock)

public enum SilkRenderPipelineTarget: Sendable, Equatable {
    case sdr
    case hlg
    case hdr10
    case doviProfile5
}

public struct SilkColorRoutingResult: Sendable, Equatable {
    public let dolbyVisionProfile: Int
    public let isHDR10: Bool
    public let isHDR10Plus: Bool
    public let isHLG: Bool
    public let isDoviProfile84: Bool
    public let isFullRange: Bool
    public let pipeline: SilkRenderPipelineTarget
    public let osdBadge: String

    public init(
        dolbyVisionProfile: Int,
        isHDR10: Bool,
        isHDR10Plus: Bool = false,
        isHLG: Bool,
        isDoviProfile84: Bool,
        isFullRange: Bool,
        pipeline: SilkRenderPipelineTarget,
        osdBadge: String
    ) {
        self.dolbyVisionProfile = dolbyVisionProfile
        self.isHDR10 = isHDR10
        self.isHDR10Plus = isHDR10Plus
        self.isHLG = isHLG
        self.isDoviProfile84 = isDoviProfile84
        self.isFullRange = isFullRange
        self.pipeline = pipeline
        self.osdBadge = osdBadge
    }
}

public enum SilkColorArbitration: Sendable {
    public static let AVCOL_PRI_BT709: UInt32 = 1
    public static let AVCOL_PRI_BT2020: UInt32 = 9

    public static let AVCOL_TRC_BT709: UInt32 = 1
    public static let AVCOL_TRC_SMPTE2084: UInt32 = 16
    public static let AVCOL_TRC_ARIB_STD_B67: UInt32 = 18

    public static let AVCOL_SPC_BT709: UInt32 = 1
    public static let AVCOL_SPC_BT2020_NCL: UInt32 = 9

    public static let AVCOL_RANGE_MPEG: UInt32 = 1
    public static let AVCOL_RANGE_JPEG: UInt32 = 2

    public static func resolve(
        profile: Int,
        doviCompatId: Int,
        trc: UInt32,
        space: UInt32,
        primaries: UInt32,
        range: UInt32,
        isHDR10Plus: Bool = false
    ) -> SilkColorRoutingResult {
        let isBT709Primaries = (primaries == AVCOL_PRI_BT709)
        let isBT709Space = (space == AVCOL_SPC_BT709)
        let isHLGTransfer = (trc == AVCOL_TRC_ARIB_STD_B67)
        let isPQTransfer = (trc == AVCOL_TRC_SMPTE2084)
        let fullRange = (range == AVCOL_RANGE_JPEG)

        var effectiveProfile = profile

        if effectiveProfile == 5 && (isBT709Primaries || isBT709Space) {
            effectiveProfile = 0
        }

        if effectiveProfile == 5 {
            return SilkColorRoutingResult(
                dolbyVisionProfile: 5,
                isHDR10: false,
                isHLG: false,
                isDoviProfile84: false,
                isFullRange: fullRange,
                pipeline: .doviProfile5,
                osdBadge: "Dolby Vision Profile 5"
            )
        }

        if effectiveProfile == 8 {
            if doviCompatId == 4 || isHLGTransfer {
                return SilkColorRoutingResult(
                    dolbyVisionProfile: 8,
                    isHDR10: false,
                    isHLG: true,
                    isDoviProfile84: true,
                    isFullRange: fullRange,
                    pipeline: .hlg,
                    osdBadge: "Dolby Vision Profile 8.4 (HLG)"
                )
            } else if doviCompatId == 2 || (isBT709Primaries && !isPQTransfer) {
                return SilkColorRoutingResult(
                    dolbyVisionProfile: 8,
                    isHDR10: false,
                    isHLG: false,
                    isDoviProfile84: false,
                    isFullRange: fullRange,
                    pipeline: .sdr,
                    osdBadge: "Dolby Vision Profile 8.2 (SDR)"
                )
            } else if doviCompatId == 1 || isPQTransfer {
                return SilkColorRoutingResult(
                    dolbyVisionProfile: 8,
                    isHDR10: true,
                    isHLG: false,
                    isDoviProfile84: false,
                    isFullRange: fullRange,
                    pipeline: .hdr10,
                    osdBadge: "Dolby Vision Profile 8.1 (HDR10)"
                )
            } else {
                return SilkColorRoutingResult(
                    dolbyVisionProfile: 8,
                    isHDR10: false,
                    isHLG: false,
                    isDoviProfile84: false,
                    isFullRange: fullRange,
                    pipeline: .sdr,
                    osdBadge: "Dolby Vision Profile 8.2 (SDR)"
                )
            }
        }

        // 4. Profile 7 (UHD Blu-ray HDR10 Base Layer; reject BT.709 counterfeit streams)
        if effectiveProfile == 7 && isBT709Primaries && !isPQTransfer {
            effectiveProfile = 0
        }
        if effectiveProfile == 7 {
            return SilkColorRoutingResult(
                dolbyVisionProfile: 7,
                isHDR10: true,
                isHLG: false,
                isDoviProfile84: false,
                isFullRange: fullRange,
                pipeline: .hdr10,
                osdBadge: "Dolby Vision Profile 7"
            )
        }

        if isHLGTransfer {
            return SilkColorRoutingResult(
                dolbyVisionProfile: 0,
                isHDR10: false,
                isHLG: true,
                isDoviProfile84: false,
                isFullRange: fullRange,
                pipeline: .hlg,
                osdBadge: "HLG (BT.2020)"
            )
        } else if isPQTransfer {
            return SilkColorRoutingResult(
                dolbyVisionProfile: 0,
                isHDR10: true,
                isHDR10Plus: isHDR10Plus,
                isHLG: false,
                isDoviProfile84: false,
                isFullRange: fullRange,
                pipeline: .hdr10,
                osdBadge: isHDR10Plus ? "HDR10+ (BT.2020)" : "HDR10 (BT.2020)"
            )
        } else {
            return SilkColorRoutingResult(
                dolbyVisionProfile: 0,
                isHDR10: false,
                isHLG: false,
                isDoviProfile84: false,
                isFullRange: fullRange,
                pipeline: .sdr,
                osdBadge: "SDR (BT.709)"
            )
        }
    }

    public static func resolve(
        profile: Int,
        doviCompatId: Int,
        trc: Int,
        space: Int,
        primaries: Int,
        range: Int,
        isHDR10Plus: Bool = false
    ) -> SilkColorRoutingResult {
        resolve(
            profile: profile,
            doviCompatId: doviCompatId,
            trc: UInt32(max(0, trc)),
            space: UInt32(max(0, space)),
            primaries: UInt32(max(0, primaries)),
            range: UInt32(max(0, range)),
            isHDR10Plus: isHDR10Plus
        )
    }
}

public enum SilkDynamicVisionMode: String, Sendable, Equatable {
    case none
    case dolbyVisionP5
    case dolbyVisionP81
    case dolbyVisionP84
    case dolbyVisionP7ToP81
    case hdr10Plus

    public var displayName: String {
        switch self {
        case .none: return "Metal"
        case .dolbyVisionP5: return "AVSampleBufferDisplayLayer (DV P5)"
        case .dolbyVisionP81: return "AVSampleBufferDisplayLayer (DV P8.1)"
        case .dolbyVisionP84: return "AVSampleBufferDisplayLayer (DV P8.4)"
        case .dolbyVisionP7ToP81: return "AVSampleBufferDisplayLayer (DV P7 -> P8.1)"
        case .hdr10Plus: return "AVSampleBufferDisplayLayer (HDR10+)"
        }
    }

    public var isPassthrough: Bool {
        self != .none
    }
}

public struct SilkDoviConfigInput: Sendable, Equatable {
    public let versionMajor: UInt8
    public let versionMinor: UInt8
    public let profile: UInt8
    public let level: UInt8
    public let rpuPresent: Bool
    public let elPresent: Bool
    public let blPresent: Bool
    public let compatibilityId: UInt8
    public let compression: UInt8

    public init(
        versionMajor: UInt8 = 1,
        versionMinor: UInt8 = 0,
        profile: UInt8,
        level: UInt8 = 6,
        rpuPresent: Bool = true,
        elPresent: Bool = false,
        blPresent: Bool = true,
        compatibilityId: UInt8 = 0,
        compression: UInt8 = 0
    ) {
        self.versionMajor = versionMajor
        self.versionMinor = versionMinor
        self.profile = profile
        self.level = level
        self.rpuPresent = rpuPresent
        self.elPresent = elPresent
        self.blPresent = blPresent
        self.compatibilityId = compatibilityId
        self.compression = compression
    }
}

public struct SilkHEVCPackagedSample: Sendable, Equatable {
    public let hvccData: Data
    public let isSyncSample: Bool
    public let hasVCLSlice: Bool
    public let isCRAPicture: Bool
    public let isRASLPicture: Bool
    public let hdr10PlusT35Payload: Data?
    public let vps: [Data]
    public let sps: [Data]
    public let pps: [Data]

    public var hasParameterSets: Bool {
        !vps.isEmpty && !sps.isEmpty && !pps.isEmpty
    }

    public init(
        hvccData: Data,
        isSyncSample: Bool,
        hasVCLSlice: Bool,
        isCRAPicture: Bool = false,
        isRASLPicture: Bool = false,
        hdr10PlusT35Payload: Data?,
        vps: [Data],
        sps: [Data],
        pps: [Data]
    ) {
        self.hvccData = hvccData
        self.isSyncSample = isSyncSample
        self.hasVCLSlice = hasVCLSlice
        self.isCRAPicture = isCRAPicture
        self.isRASLPicture = isRASLPicture
        self.hdr10PlusT35Payload = hdr10PlusT35Payload
        self.vps = vps
        self.sps = sps
        self.pps = pps
    }
}

public enum SilkDynamicVisionPackager: Sendable {
    public static let doviConfigRecordByteCount = 24

    public static func resolvePassthroughMode(
        isPassthroughEnabled: Bool,
        isHEVC: Bool,
        dolbyVisionProfile: Int,
        doviCompatId: Int,
        isHDR10: Bool,
        isHLG: Bool,
        isDoviProfile84: Bool,
        isHDR10Plus: Bool,
        videoWidth: Int = 0,
        videoHeight: Int = 0
    ) -> SilkDynamicVisionMode {
        guard isPassthroughEnabled, isHEVC else { return .none }
        if videoWidth > 4096 || videoHeight > 2304 { return .none }
        if dolbyVisionProfile == 5 { return .dolbyVisionP5 }
        if dolbyVisionProfile == 8 {
            if isDoviProfile84 || doviCompatId == 4 || isHLG { return .dolbyVisionP84 }
            if doviCompatId == 2 { return .none }
            if doviCompatId == 1 || isHDR10 { return .dolbyVisionP81 }
            return .none
        }
        if dolbyVisionProfile == 7 { return isHDR10 ? .dolbyVisionP7ToP81 : .none }
        if dolbyVisionProfile > 0 { return .none }
        if isHDR10Plus && isHDR10 { return .hdr10Plus }
        return .none
    }

    public static func shouldBypassMetalEffects(for mode: SilkDynamicVisionMode) -> Bool {
        mode.isPassthrough
    }

    public static func doviAtomKey(forProfile profile: Int) -> String {
        profile > 7 ? "dvvC" : "dvcC"
    }

    public static func buildDoviConfigRecord(_ input: SilkDoviConfigInput) -> Data {
        var bytes = [UInt8](repeating: 0, count: doviConfigRecordByteCount)
        bytes[0] = input.versionMajor
        bytes[1] = input.versionMinor
        let prof7 = input.profile & 0x7F
        let lvl6 = input.level & 0x3F
        bytes[2] = (prof7 << 1) | ((lvl6 >> 5) & 0x01)
        let rpuBit: UInt8 = input.rpuPresent ? 0x04 : 0x00
        let elBit: UInt8 = input.elPresent ? 0x02 : 0x00
        let blBit: UInt8 = input.blPresent ? 0x01 : 0x00
        bytes[3] = ((lvl6 & 0x1F) << 3) | rpuBit | elBit | blBit
        let compat4 = input.compatibilityId & 0x0F
        let comp2 = input.compression & 0x03
        bytes[4] = (compat4 << 4) | (comp2 << 2)
        return Data(bytes)
    }

    public static func buildProfile81ConfigRecord(from sourceRecord: Data? = nil) -> Data {
        guard let sourceRecord, sourceRecord.count == doviConfigRecordByteCount else {
            return buildDoviConfigRecord(SilkDoviConfigInput(profile: 8, level: 6, rpuPresent: true, elPresent: false, blPresent: true, compatibilityId: 1))
        }
        let b2 = sourceRecord[sourceRecord.startIndex + 2]
        let b3 = sourceRecord[sourceRecord.startIndex + 3]
        let b4 = sourceRecord[sourceRecord.startIndex + 4]
        let level = ((b2 & 0x01) << 5) | ((b3 >> 3) & 0x1F)
        let compression = (b4 >> 2) & 0x03
        return buildDoviConfigRecord(
            SilkDoviConfigInput(
                versionMajor: sourceRecord[sourceRecord.startIndex],
                versionMinor: sourceRecord[sourceRecord.startIndex + 1],
                profile: 8,
                level: level,
                rpuPresent: true,
                elPresent: false,
                blPresent: true,
                compatibilityId: 1,
                compression: compression
            )
        )
    }

    public static func normalizeHVCCExtradata(_ extradata: Data) -> (hvcC: Data, nalLengthSize: Int)? {
        guard extradata.count >= 23, extradata[extradata.startIndex] == 1 else { return nil }
        let lengthMinusOne = Int(extradata[extradata.startIndex + 21] & 0x03)
        let nalLengthSize = lengthMinusOne + 1
        var normalized = extradata
        normalized[normalized.startIndex + 21] = (normalized[normalized.startIndex + 21] & 0xFC) | 0x03
        return (normalized, nalLengthSize)
    }

    public static func hasParameterSetsInHVCC(_ hvcC: Data) -> Bool {
        guard hvcC.count > 23, hvcC[hvcC.startIndex] == 1 else { return false }
        return hvcC[hvcC.startIndex + 22] > 0
    }

    public static func splitAnnexBNALUnits(_ data: Data) -> [Data]? {
        let count = data.count
        guard count >= 4 else { return nil }
        return data.withUnsafeBytes { raw -> [Data]? in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            var startOffsets: [(start: Int, prefixLen: Int)] = []
            var i = 0
            while i + 2 < count {
                if ptr[i] == 0 && ptr[i + 1] == 0 {
                    if ptr[i + 2] == 1 {
                        startOffsets.append((i, 3))
                        i += 3
                        continue
                    } else if i + 3 < count && ptr[i + 2] == 0 && ptr[i + 3] == 1 {
                        startOffsets.append((i, 4))
                        i += 4
                        continue
                    }
                }
                i += 1
            }
            guard !startOffsets.isEmpty else { return nil }
            for k in 0..<startOffsets[0].start {
                if ptr[k] != 0 { return nil }
            }
            var nalus: [Data] = []
            for idx in 0..<startOffsets.count {
                let naluStart = startOffsets[idx].start + startOffsets[idx].prefixLen
                let naluEnd = (idx + 1 < startOffsets.count) ? startOffsets[idx + 1].start : count
                if naluEnd > naluStart {
                    let slice = Data(bytes: ptr.advanced(by: naluStart), count: naluEnd - naluStart)
                    if slice.count >= 2 { nalus.append(slice) }
                }
            }
            return nalus.isEmpty ? nil : nalus
        }
    }

    public static func splitHVCCNALUnits(_ data: Data, lengthSize: Int) -> [Data]? {
        guard lengthSize == 1 || lengthSize == 2 || lengthSize == 4 else { return nil }
        let count = data.count
        guard count > lengthSize else { return nil }
        return data.withUnsafeBytes { raw -> [Data]? in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            var offset = 0
            var nalus: [Data] = []
            while offset < count {
                guard offset + lengthSize <= count else { return nil }
                var naluLen = 0
                for j in 0..<lengthSize { naluLen = (naluLen << 8) | Int(ptr[offset + j]) }
                offset += lengthSize
                guard naluLen >= 2, offset + naluLen <= count else { return nil }
                nalus.append(Data(bytes: ptr.advanced(by: offset), count: naluLen))
                offset += naluLen
            }
            return (offset == count && !nalus.isEmpty) ? nalus : nil
        }
    }

    public static func hevcNALType(_ nalu: Data) -> UInt8? {
        guard nalu.count >= 2 else { return nil }
        return (nalu[nalu.startIndex] >> 1) & 0x3F
    }

    public static func extractHDR10PlusT35Payload(fromSEINALU nalu: Data) -> Data? {
        guard nalu.count > 6, let naluType = hevcNALType(nalu), naluType == 39 || naluType == 40 else { return nil }
        let bytes = [UInt8](nalu)
        var rbsp: [UInt8] = []
        var idx = 2
        while idx < bytes.count {
            if idx + 2 < bytes.count && bytes[idx] == 0x00 && bytes[idx + 1] == 0x00 && bytes[idx + 2] == 0x03 {
                rbsp.append(0x00); rbsp.append(0x00); idx += 3
            } else {
                rbsp.append(bytes[idx]); idx += 1
            }
        }
        var cursor = 0
        while cursor < rbsp.count {
            if cursor == rbsp.count - 1 && rbsp[cursor] == 0x80 { break }
            var payloadType = 0
            while cursor < rbsp.count && rbsp[cursor] == 0xFF { payloadType += 255; cursor += 1 }
            guard cursor < rbsp.count else { break }
            payloadType += Int(rbsp[cursor]); cursor += 1
            var payloadSize = 0
            while cursor < rbsp.count && rbsp[cursor] == 0xFF { payloadSize += 255; cursor += 1 }
            guard cursor < rbsp.count else { break }
            payloadSize += Int(rbsp[cursor]); cursor += 1
            guard payloadSize > 0, cursor + payloadSize <= rbsp.count else { break }
            if payloadType == 4 && payloadSize >= 7,
               rbsp[cursor] == 0xB5 && rbsp[cursor + 1] == 0x00 && rbsp[cursor + 2] == 0x3C &&
               rbsp[cursor + 3] == 0x00 && rbsp[cursor + 4] == 0x01 && rbsp[cursor + 5] == 0x04 {
                return Data(rbsp[cursor..<(cursor + payloadSize)])
            }
            cursor += payloadSize
        }
        return nil
    }

    public static func detectHDR10PlusT35SEI(in packetData: Data, sourceNalLengthSize: Int) -> Data? {
        let nalus: [Data]? = (sourceNalLengthSize > 0 ? splitHVCCNALUnits(packetData, lengthSize: sourceNalLengthSize) : nil) ?? splitAnnexBNALUnits(packetData)
        guard let list = nalus else { return nil }
        for nalu in list {
            if let t35 = extractHDR10PlusT35Payload(fromSEINALU: nalu) { return t35 }
        }
        return nil
    }

    public static func packageHEVCSamplePayload(
        packetData: Data,
        sourceNalLengthSize: Int,
        packetIsKeyFlag: Bool,
        convertDoviP7ToP81: Bool = false
    ) -> SilkHEVCPackagedSample? {
        let nalus: [Data]?
        if sourceNalLengthSize > 0, let hvcc = splitHVCCNALUnits(packetData, lengthSize: sourceNalLengthSize) {
            nalus = hvcc
        } else if let annexB = splitAnnexBNALUnits(packetData) {
            nalus = annexB
        } else if sourceNalLengthSize == 0, let hvcc4 = splitHVCCNALUnits(packetData, lengthSize: 4) {
            nalus = hvcc4
        } else {
            nalus = nil
        }
        guard let parsedNALUs = nalus, !parsedNALUs.isEmpty else { return nil }
        var vps: [Data] = [], sps: [Data] = [], pps: [Data] = [], keptNALUs: [Data] = []
        var isSync = packetIsKeyFlag
        var hasVCL = false
        var isCRA = false
        var hasRASL = false
        var hdr10PlusPayload: Data? = nil
        for nalu in parsedNALUs {
            guard let t = hevcNALType(nalu) else { continue }
            switch t {
            case 32: vps.append(nalu)
            case 33: sps.append(nalu)
            case 34: pps.append(nalu)
            case 63: continue
            default:
                if t <= 31 {
                    hasVCL = true
                    if t >= 16 && t <= 21 { isSync = true }
                    if t == 21 { isCRA = true }
                    else if t == 8 || t == 9 { hasRASL = true }
                } else if (t == 39 || t == 40), hdr10PlusPayload == nil {
                    hdr10PlusPayload = extractHDR10PlusT35Payload(fromSEINALU: nalu)
                }
                _ = convertDoviP7ToP81
                keptNALUs.append(nalu)
            }
        }
        var out = Data()
        for nalu in keptNALUs {
            var bigLen = UInt32(nalu.count).bigEndian
            withUnsafeBytes(of: &bigLen) { out.append(contentsOf: $0) }
            out.append(nalu)
        }
        return SilkHEVCPackagedSample(
            hvccData: out,
            isSyncSample: isSync,
            hasVCLSlice: hasVCL,
            isCRAPicture: isCRA,
            isRASLPicture: !isCRA && hasRASL,
            hdr10PlusT35Payload: hdr10PlusPayload,
            vps: vps,
            sps: sps,
            pps: pps
        )
    }

    public static func makeFormatDescription(
        mode: SilkDynamicVisionMode,
        width: Int,
        height: Int,
        hvcC: Data,
        doviRecord: Data?,
        isFullRange: Bool,
        masteringDisplay: Data? = nil,
        contentLightLevel: Data? = nil
    ) -> CMVideoFormatDescription? {
        guard mode.isPassthrough, width > 0, height > 0, !hvcC.isEmpty else { return nil }
        let atoms = NSMutableDictionary()
        atoms["hvcC"] = hvcC as CFData
        let codecType: CMVideoCodecType
        switch mode {
        case .dolbyVisionP5:
            guard let dovi = doviRecord, dovi.count == doviConfigRecordByteCount else { return nil }
            atoms["dvcC"] = dovi as CFData
            codecType = kCMVideoCodecType_DolbyVisionHEVC
        case .dolbyVisionP81, .dolbyVisionP84:
            guard let dovi = doviRecord, dovi.count == doviConfigRecordByteCount else { return nil }
            atoms["dvvC"] = dovi as CFData
            codecType = kCMVideoCodecType_HEVC
        case .dolbyVisionP7ToP81:
            let p81Dovi = buildProfile81ConfigRecord(from: doviRecord)
            atoms["dvvC"] = p81Dovi as CFData
            codecType = kCMVideoCodecType_HEVC
        case .hdr10Plus:
            codecType = kCMVideoCodecType_HEVC
        case .none:
            return nil
        }
        let extensions = NSMutableDictionary()
        extensions[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] = atoms
        extensions[kCMFormatDescriptionExtension_ColorPrimaries] = kCMFormatDescriptionColorPrimaries_ITU_R_2020
        extensions[kCMFormatDescriptionExtension_YCbCrMatrix] = kCMFormatDescriptionYCbCrMatrix_ITU_R_2020
        extensions[kCMFormatDescriptionExtension_FieldCount] = NSNumber(value: 1)
        extensions[kCMFormatDescriptionExtension_FullRangeVideo] = isFullRange ? kCFBooleanTrue : kCFBooleanFalse
        switch mode {
        case .dolbyVisionP5, .dolbyVisionP81, .dolbyVisionP7ToP81, .hdr10Plus:
            extensions[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ
        case .dolbyVisionP84:
            extensions[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG
        case .none:
            break
        }
        if let mdcv = masteringDisplay, mdcv.count == 24 {
            extensions[kCMFormatDescriptionExtension_MasteringDisplayColorVolume] = mdcv as CFData
        }
        if let clli = contentLightLevel, clli.count == 4 {
            extensions[kCMFormatDescriptionExtension_ContentLightLevelInfo] = clli as CFData
        }
        var fmtDesc: CMVideoFormatDescription?
        let status = CMVideoFormatDescriptionCreate(allocator: kCFAllocatorDefault, codecType: codecType, width: Int32(width), height: Int32(height), extensions: extensions, formatDescriptionOut: &fmtDesc)
        return (status == noErr) ? fmtDesc : nil
    }

    public static func makeSampleBuffer(
        hvccSampleData: Data,
        formatDescription: CMVideoFormatDescription,
        ptsSeconds: Double,
        dtsSeconds: Double?,
        durationSeconds: Double,
        isSyncSample: Bool,
        doNotDisplay: Bool = false,
        hdr10PlusT35Payload: Data? = nil
    ) -> CMSampleBuffer? {
        guard !hvccSampleData.isEmpty else { return nil }
        let size = hvccSampleData.count
        var blockBuf: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: size, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: size, flags: 0, blockBufferOut: &blockBuf) == kCMBlockBufferNoErr,
              let block = blockBuf else { return nil }
        let copyStatus = hvccSampleData.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: block, offsetIntoDestination: 0, dataLength: size)
        }
        guard copyStatus == kCMBlockBufferNoErr else { return nil }
        let safePts = ptsSeconds.isFinite ? ptsSeconds : 0.0
        let ptsTime = CMTime(seconds: safePts, preferredTimescale: 90_000)
        let dtsTime: CMTime = (dtsSeconds != nil && dtsSeconds!.isFinite && dtsSeconds! <= safePts + 0.001)
            ? CMTime(seconds: min(dtsSeconds!, safePts), preferredTimescale: 90_000)
            : .invalid
        let durTime = (durationSeconds.isFinite && durationSeconds > 0) ? CMTime(seconds: durationSeconds, preferredTimescale: 90_000) : .invalid
        var timing = CMSampleTimingInfo(duration: durTime, presentationTimeStamp: ptsTime, decodeTimeStamp: dtsTime)
        var sampleSize = size
        var sampleBuffer: CMSampleBuffer?
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: formatDescription, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &sampleSize, sampleBufferOut: &sampleBuffer) == noErr,
              let sb = sampleBuffer else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true), CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            if !isSyncSample {
                CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            }
            if doNotDisplay {
                CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DoNotDisplay).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            }
            if let t35 = hdr10PlusT35Payload, !t35.isEmpty {
                let cfT35 = t35 as CFData
                CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_HDR10PlusPerFrameData).toOpaque(), Unmanaged.passUnretained(cfT35).toOpaque())
            }
        }
        return sb
    }
}

