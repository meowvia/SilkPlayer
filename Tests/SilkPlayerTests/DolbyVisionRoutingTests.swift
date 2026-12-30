import XCTest
import Foundation
import CoreMedia
@testable import SilkPlayer
import SilkCoreKit

final class DolbyVisionRoutingTests: XCTestCase {

    // Helper calling the exact production SilkColorArbitration.resolve function
    private func simulateDemux(
        profile: Int,
        compatId: Int,
        trc: UInt32,
        space: UInt32,
        primaries: UInt32,
        range: UInt32
    ) -> SilkColorRoutingResult {
        SilkColorArbitration.resolve(
            profile: profile,
            doviCompatId: compatId,
            trc: trc,
            space: space,
            primaries: primaries,
            range: range
        )
    }

    // 1. BT.2020 广色域 SDR 防误判断言（绝不因 color_space 触发 PQ）
    func testBT2020SDRMustNotTriggerHDR10() {
        let result = simulateDemux(
            profile: 0,
            compatId: 0,
            trc: SilkColorArbitration.AVCOL_TRC_BT709,
            space: SilkColorArbitration.AVCOL_SPC_BT2020_NCL,
            primaries: SilkColorArbitration.AVCOL_PRI_BT2020,
            range: SilkColorArbitration.AVCOL_RANGE_MPEG
        )
        XCTAssertFalse(result.isHDR10, "BT.2020 广色域 SDR 严禁因 color_space 触发 HDR10 PQ 管线")
        XCTAssertFalse(result.isHLG, "SDR 片源不应标记为 HLG")
        XCTAssertEqual(result.pipeline, .sdr, "必须正确归入 SDR 管线")
        XCTAssertEqual(result.osdBadge, "SDR (BT.709)")
    }

    // 2. 纯 HLG 广播流判定断言
    func testPureHLGBroadcastStreamRouting() {
        let result = simulateDemux(
            profile: 0,
            compatId: 0,
            trc: SilkColorArbitration.AVCOL_TRC_ARIB_STD_B67,
            space: SilkColorArbitration.AVCOL_SPC_BT2020_NCL,
            primaries: SilkColorArbitration.AVCOL_PRI_BT2020,
            range: SilkColorArbitration.AVCOL_RANGE_MPEG
        )
        XCTAssertTrue(result.isHLG, "纯 HLG 广播流必须命中 HLG 管线")
        XCTAssertFalse(result.isHDR10, "HLG 不得被当作 HDR10 PQ 处理")
        XCTAssertEqual(result.pipeline, .hlg, "管线必须指向 .hlg")
        XCTAssertEqual(result.osdBadge, "HLG (BT.2020)")
    }

    // 3. Profile 8.2 SDR 显式降级断言（防过曝死白关键防线）
    func testProfile82ExplicitSDRFallback() {
        let result = simulateDemux(
            profile: 8,
            compatId: 2,
            trc: SilkColorArbitration.AVCOL_TRC_BT709,
            space: SilkColorArbitration.AVCOL_SPC_BT709,
            primaries: SilkColorArbitration.AVCOL_PRI_BT709,
            range: SilkColorArbitration.AVCOL_RANGE_MPEG
        )
        XCTAssertFalse(result.isHDR10, "Profile 8.2 (BT.709 基础层) 必须显式拦截 HDR10")
        XCTAssertFalse(result.isHLG, "Profile 8.2 不是 HLG")
        XCTAssertEqual(result.pipeline, .sdr, "必须降级至 SDR 管线以防过曝")
        XCTAssertEqual(result.osdBadge, "Dolby Vision Profile 8.2 (SDR)")
    }

    // 4. Profile 5 非法伪装防御断言
    func testProfile5FalseBT709TamperProtection() {
        let result = simulateDemux(
            profile: 5,
            compatId: 0,
            trc: SilkColorArbitration.AVCOL_TRC_BT709,
            space: SilkColorArbitration.AVCOL_SPC_BT709,
            primaries: SilkColorArbitration.AVCOL_PRI_BT709,
            range: SilkColorArbitration.AVCOL_RANGE_MPEG
        )
        XCTAssertEqual(result.dolbyVisionProfile, 0, "Profile 5 携带 BT.709 标头必须剔除杜比标记")
        XCTAssertFalse(result.isHDR10)
        XCTAssertFalse(result.isHLG)
        XCTAssertEqual(result.pipeline, .sdr, "回退至标准 SDR")
    }

    // 5. Profile 8.4 HLG 路由与 Full Range 量化标定断言 (iPhone 直出测试)
    func testProfile84HLGRoutingAndFullRange() {
        let result = simulateDemux(
            profile: 8,
            compatId: 4,
            trc: SilkColorArbitration.AVCOL_TRC_ARIB_STD_B67,
            space: SilkColorArbitration.AVCOL_SPC_BT2020_NCL,
            primaries: SilkColorArbitration.AVCOL_PRI_BT2020,
            range: SilkColorArbitration.AVCOL_RANGE_JPEG
        )
        XCTAssertTrue(result.isHLG, "Profile 8.4 必须命中 HLG")
        XCTAssertTrue(result.isDoviProfile84)
        XCTAssertTrue(result.isFullRange, "JPEG 范围必须正确标记 Full Range")
        XCTAssertEqual(result.pipeline, .hlg)
        XCTAssertEqual(result.osdBadge, "Dolby Vision Profile 8.4 (HLG)")
    }

    // 6. Profile 8.1 HDR10 路由断言
    func testProfile81HDR10Routing() {
        let result = simulateDemux(
            profile: 8,
            compatId: 1,
            trc: SilkColorArbitration.AVCOL_TRC_SMPTE2084,
            space: SilkColorArbitration.AVCOL_SPC_BT2020_NCL,
            primaries: SilkColorArbitration.AVCOL_PRI_BT2020,
            range: SilkColorArbitration.AVCOL_RANGE_MPEG
        )
        XCTAssertTrue(result.isHDR10, "Profile 8.1 必须命中 HDR10 PQ 管线")
        XCTAssertFalse(result.isHLG)
        XCTAssertEqual(result.pipeline, .hdr10)
        XCTAssertEqual(result.osdBadge, "Dolby Vision Profile 8.1 (HDR10)")
    }

    // 7. 候选 3 + 4 直通决策、候选 5 搁置及 Metal/环境光旁路校验
    func testPassthroughEligibilityAndCandidate5Shelved() {
        let p5 = SilkDynamicVisionPackager.resolvePassthroughMode(
            isPassthroughEnabled: true, isHEVC: true, dolbyVisionProfile: 5,
            doviCompatId: 0, isHDR10: false, isHLG: false, isDoviProfile84: false, isHDR10Plus: false
        )
        XCTAssertEqual(p5, .dolbyVisionP5)
        XCTAssertTrue(SilkDynamicVisionPackager.shouldBypassMetalEffects(for: p5))

        let p81 = SilkDynamicVisionPackager.resolvePassthroughMode(
            isPassthroughEnabled: true, isHEVC: true, dolbyVisionProfile: 8,
            doviCompatId: 1, isHDR10: true, isHLG: false, isDoviProfile84: false, isHDR10Plus: false
        )
        XCTAssertEqual(p81, .dolbyVisionP81)
        XCTAssertTrue(SilkDynamicVisionPackager.shouldBypassMetalEffects(for: p81))

        let p84 = SilkDynamicVisionPackager.resolvePassthroughMode(
            isPassthroughEnabled: true, isHEVC: true, dolbyVisionProfile: 8,
            doviCompatId: 4, isHDR10: false, isHLG: true, isDoviProfile84: true, isHDR10Plus: false
        )
        XCTAssertEqual(p84, .dolbyVisionP84)

        let hdr10Plus = SilkDynamicVisionPackager.resolvePassthroughMode(
            isPassthroughEnabled: true, isHEVC: true, dolbyVisionProfile: 0,
            doviCompatId: 0, isHDR10: true, isHLG: false, isDoviProfile84: false, isHDR10Plus: true
        )
        XCTAssertEqual(hdr10Plus, .hdr10Plus)
        XCTAssertTrue(SilkDynamicVisionPackager.shouldBypassMetalEffects(for: hdr10Plus))

        // 提案 063：Profile 7 -> P8.1 硬件直通放行（须为 HDR10 BL）
        let p7 = SilkDynamicVisionPackager.resolvePassthroughMode(
            isPassthroughEnabled: true, isHEVC: true, dolbyVisionProfile: 7,
            doviCompatId: 6, isHDR10: true, isHLG: false, isDoviProfile84: false, isHDR10Plus: false
        )
        XCTAssertEqual(p7, .dolbyVisionP7ToP81)
        XCTAssertEqual(p7.displayName, "AVSampleBufferDisplayLayer (DV P7 -> P8.1)")
        XCTAssertTrue(SilkDynamicVisionPackager.shouldBypassMetalEffects(for: p7))

        let p7NonHDR10 = SilkDynamicVisionPackager.resolvePassthroughMode(
            isPassthroughEnabled: true, isHEVC: true, dolbyVisionProfile: 7,
            doviCompatId: 6, isHDR10: false, isHLG: false, isDoviProfile84: false, isHDR10Plus: false
        )
        XCTAssertEqual(p7NonHDR10, .none)

        // Profile 8.2 SDR 回退不触发直通；开关关闭不触发直通
        let p82 = SilkDynamicVisionPackager.resolvePassthroughMode(
            isPassthroughEnabled: true, isHEVC: true, dolbyVisionProfile: 8,
            doviCompatId: 2, isHDR10: false, isHLG: false, isDoviProfile84: false, isHDR10Plus: false
        )
        XCTAssertEqual(p82, .none)

        let disabled = SilkDynamicVisionPackager.resolvePassthroughMode(
            isPassthroughEnabled: false, isHEVC: true, dolbyVisionProfile: 5,
            doviCompatId: 0, isHDR10: false, isHLG: false, isDoviProfile84: false, isHDR10Plus: false
        )
        XCTAssertEqual(disabled, .none)
    }

    // 8. ISO BMFF dvcC / dvvC 24 字节结构序列化断言
    func testDoviConfigRecordSerializationAndAtomKey() {
        XCTAssertEqual(SilkDynamicVisionPackager.doviAtomKey(forProfile: 5), "dvcC")
        XCTAssertEqual(SilkDynamicVisionPackager.doviAtomKey(forProfile: 8), "dvvC")

        let recP5 = SilkDynamicVisionPackager.buildDoviConfigRecord(
            SilkDoviConfigInput(profile: 5, level: 6, rpuPresent: true, elPresent: false, blPresent: true, compatibilityId: 0)
        )
        XCTAssertEqual(recP5.count, 24)
        XCTAssertEqual(recP5[0], 1)
        XCTAssertEqual(recP5[1], 0)
        XCTAssertEqual(recP5[2], 5 << 1)
        XCTAssertEqual(recP5[3], (6 << 3) | 0x05)
        XCTAssertEqual(recP5[4], 0)

        let recP81 = SilkDynamicVisionPackager.buildDoviConfigRecord(
            SilkDoviConfigInput(profile: 8, level: 9, rpuPresent: true, elPresent: false, blPresent: true, compatibilityId: 1)
        )
        XCTAssertEqual(recP81.count, 24)
        XCTAssertEqual(recP81[2], 8 << 1)
        XCTAssertEqual(recP81[3], (9 << 3) | 0x05)
        XCTAssertEqual(recP81[4], 1 << 4)

        let recP7Source = SilkDynamicVisionPackager.buildDoviConfigRecord(
            SilkDoviConfigInput(profile: 7, level: 9, rpuPresent: true, elPresent: true, blPresent: true, compatibilityId: 6)
        )
        let recP7Converted = SilkDynamicVisionPackager.buildProfile81ConfigRecord(from: recP7Source)
        XCTAssertEqual(recP7Converted, recP81)
    }

    // 9. Annex B -> HVCC (hvc1/dvh1) 封装、RPU NAL 62 保留及 FormatDescription 构建断言
    func testAnnexBToHVCCPackagingAndFormatDescription() {
        let vps = Data([0x40, 0x01, 0x0C, 0x01])
        let sps = Data([0x42, 0x01, 0x01, 0x02, 0x20, 0x00])
        let pps = Data([0x44, 0x01, 0xC1, 0x73])
        let idrSlice = Data([0x26, 0x01, 0xAF, 0x09, 0x11]) // NAL type 19 (IDR_W_RADL)
        let dvRpu = Data([0x7C, 0x01, 0x19, 0x80, 0x00])    // NAL type 62 (UNSPEC62 DV RPU)

        var annexB = Data()
        for nalu in [vps, sps, pps, idrSlice, dvRpu] {
            annexB.append(contentsOf: [0x00, 0x00, 0x00, 0x01])
            annexB.append(nalu)
        }

        let packaged = SilkDynamicVisionPackager.packageHEVCSamplePayload(
            packetData: annexB,
            sourceNalLengthSize: 0,
            packetIsKeyFlag: false
        )
        XCTAssertNotNil(packaged)
        XCTAssertTrue(packaged?.isSyncSample == true)
        XCTAssertTrue(packaged?.hasVCLSlice == true)
        XCTAssertTrue(packaged?.hasParameterSets == true)

        // 验证输出 HVCC 仅保留 IDR + RPU NAL 62（剥离 VPS/SPS/PPS）
        let outNALUs = SilkDynamicVisionPackager.splitHVCCNALUnits(packaged!.hvccData, lengthSize: 4)
        XCTAssertEqual(outNALUs?.count, 2)
        XCTAssertEqual(SilkDynamicVisionPackager.hevcNALType(outNALUs![0]), 19)
        XCTAssertEqual(SilkDynamicVisionPackager.hevcNALType(outNALUs![1]), 62)

        // 构造合成 23 字节 hvcC 并验证 P5(dvh1+dvcC) 与 P8.1(hvc1+dvvC) CMVideoFormatDescription
        var syntheticHVCC = Data(repeating: 0, count: 23)
        syntheticHVCC[0] = 1
        syntheticHVCC[21] = 0xFC // 1-byte lengthSizeMinusOne=0 -> normalizeHVCCExtradata 修正为 4-byte
        let norm = SilkDynamicVisionPackager.normalizeHVCCExtradata(syntheticHVCC)
        XCTAssertEqual(norm?.nalLengthSize, 1)
        XCTAssertEqual((norm?.hvcC[21] ?? 0) & 0x03, 3)

        let doviP5 = SilkDynamicVisionPackager.buildDoviConfigRecord(SilkDoviConfigInput(profile: 5))
        let descP5 = SilkDynamicVisionPackager.makeFormatDescription(
            mode: .dolbyVisionP5,
            width: 3840,
            height: 2160,
            hvcC: norm!.hvcC,
            doviRecord: doviP5,
            isFullRange: false
        )
        XCTAssertNotNil(descP5)
        if let descP5 {
            XCTAssertEqual(CMFormatDescriptionGetMediaSubType(descP5), kCMVideoCodecType_DolbyVisionHEVC)
            let sb = SilkDynamicVisionPackager.makeSampleBuffer(
                hvccSampleData: packaged!.hvccData,
                formatDescription: descP5,
                ptsSeconds: 1.0,
                dtsSeconds: 0.96,
                durationSeconds: 1.0 / 24.0,
                isSyncSample: true
            )
            XCTAssertNotNil(sb)
        }

        let doviP81 = SilkDynamicVisionPackager.buildDoviConfigRecord(SilkDoviConfigInput(profile: 8, compatibilityId: 1))
        let descP81 = SilkDynamicVisionPackager.makeFormatDescription(
            mode: .dolbyVisionP81,
            width: 3840,
            height: 2160,
            hvcC: norm!.hvcC,
            doviRecord: doviP81,
            isFullRange: false
        )
        XCTAssertNotNil(descP81)
        if let descP81 {
            XCTAssertEqual(CMFormatDescriptionGetMediaSubType(descP81), kCMVideoCodecType_HEVC)
        }

        let doviP7 = SilkDynamicVisionPackager.buildDoviConfigRecord(
            SilkDoviConfigInput(profile: 7, level: 6, rpuPresent: true, elPresent: true, blPresent: true, compatibilityId: 6)
        )
        let descP7ToP81 = SilkDynamicVisionPackager.makeFormatDescription(
            mode: .dolbyVisionP7ToP81,
            width: 3840,
            height: 2160,
            hvcC: norm!.hvcC,
            doviRecord: doviP7,
            isFullRange: false
        )
        XCTAssertNotNil(descP7ToP81)
        if let descP7ToP81 {
            XCTAssertEqual(CMFormatDescriptionGetMediaSubType(descP7ToP81), kCMVideoCodecType_HEVC)
            let atoms = CMFormatDescriptionGetExtension(
                descP7ToP81,
                extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms
            ) as? NSDictionary
            let dvvC = atoms?["dvvC"] as? Data
            XCTAssertEqual(dvvC, SilkDynamicVisionPackager.buildProfile81ConfigRecord(from: doviP7))
        }
    }

    // 10. HDR10+ ITU-T T.35 SEI 提取（含防竞争字节 0x03 还原）与 CMSampleBuffer 附件挂载断言
    func testHDR10PlusT35SEIExtractionAndAttachment() {
        let routing = simulateDemux(
            profile: 0,
            compatId: 0,
            trc: SilkColorArbitration.AVCOL_TRC_SMPTE2084,
            space: SilkColorArbitration.AVCOL_SPC_BT2020_NCL,
            primaries: SilkColorArbitration.AVCOL_PRI_BT2020,
            range: SilkColorArbitration.AVCOL_RANGE_MPEG
        )
        XCTAssertTrue(routing.isHDR10)
        let hdr10PlusRouting = SilkColorArbitration.resolve(
            profile: 0,
            doviCompatId: 0,
            trc: SilkColorArbitration.AVCOL_TRC_SMPTE2084,
            space: SilkColorArbitration.AVCOL_SPC_BT2020_NCL,
            primaries: SilkColorArbitration.AVCOL_PRI_BT2020,
            range: SilkColorArbitration.AVCOL_RANGE_MPEG,
            isHDR10Plus: true
        )
        XCTAssertTrue(hdr10PlusRouting.isHDR10Plus)
        XCTAssertEqual(hdr10PlusRouting.osdBadge, "HDR10+ (BT.2020)")

        // PREFIX_SEI (NAL 39 -> header 0x4E 0x01), payloadType=4, payloadSize=10, 含 emulation prevention 0x00 0x00 0x03 0x01
        let seiNALU = Data([
            0x4E, 0x01,
            0x04, 0x0A,
            0xB5, 0x00, 0x3C, 0x00, 0x01, 0x04, 0x01, 0x00, 0x00, 0x03, 0x01,
            0x80
        ])
        let trailSlice = Data([0x02, 0x01, 0xAA, 0xBB]) // NAL type 1 (TRAIL_R)

        var packet = Data()
        for nalu in [seiNALU, trailSlice] {
            var beLen = UInt32(nalu.count).bigEndian
            withUnsafeBytes(of: &beLen) { packet.append(contentsOf: $0) }
            packet.append(nalu)
        }

        let packaged = SilkDynamicVisionPackager.packageHEVCSamplePayload(
            packetData: packet,
            sourceNalLengthSize: 4,
            packetIsKeyFlag: false
        )
        XCTAssertNotNil(packaged)
        XCTAssertEqual(packaged?.hdr10PlusT35Payload, Data([0xB5, 0x00, 0x3C, 0x00, 0x01, 0x04, 0x01, 0x00, 0x00, 0x01]))

        var syntheticHVCC = Data(repeating: 0, count: 23)
        syntheticHVCC[0] = 1
        syntheticHVCC[21] = 0xFF
        let desc = SilkDynamicVisionPackager.makeFormatDescription(
            mode: .hdr10Plus,
            width: 3840,
            height: 2160,
            hvcC: syntheticHVCC,
            doviRecord: nil,
            isFullRange: false
        )
        XCTAssertNotNil(desc)
        let sb = SilkDynamicVisionPackager.makeSampleBuffer(
            hvccSampleData: packaged!.hvccData,
            formatDescription: desc!,
            ptsSeconds: 2.0,
            dtsSeconds: nil,
            durationSeconds: 1.0 / 24.0,
            isSyncSample: false,
            hdr10PlusT35Payload: packaged?.hdr10PlusT35Payload
        )
        XCTAssertNotNil(sb)
        if let sb,
           let arr = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[CFString: Any]],
           let first = arr.first {
            let attached = first[kCMSampleAttachmentKey_HDR10PlusPerFrameData] as? Data
            XCTAssertEqual(attached, packaged?.hdr10PlusT35Payload)
        } else {
            XCTFail("Expected kCMSampleAttachmentKey_HDR10PlusPerFrameData attachment")
        }
    }

    // 11. 异常/截断码流容错校验（确保安全触发回退而不崩溃）
    func testMalformedStreamRejectionForFallback() {
        XCTAssertNil(SilkDynamicVisionPackager.normalizeHVCCExtradata(Data([0x00, 0x01, 0x02])))
        let truncatedPacket = Data([0x00, 0x00, 0x00, 0x20, 0x26, 0x01])
        XCTAssertNil(SilkDynamicVisionPackager.packageHEVCSamplePayload(packetData: truncatedPacket, sourceNalLengthSize: 4, packetIsKeyFlag: true))
        let garbage = Data([0x12, 0x34, 0x56, 0x78, 0x9A])
        XCTAssertNil(SilkDynamicVisionPackager.packageHEVCSamplePayload(packetData: garbage, sourceNalLengthSize: 0, packetIsKeyFlag: false))
    }

    // 12. 伪 Profile 8（compatId=0 + BT.709 原色/传递）降级为 SDR 及 SilkMediaTrack 字段透传断言
    func testProfile8PseudoBT709AndMediaTrackPropagation() {
        let routing = simulateDemux(
            profile: 8,
            compatId: 0,
            trc: SilkColorArbitration.AVCOL_TRC_BT709,
            space: SilkColorArbitration.AVCOL_SPC_BT709,
            primaries: SilkColorArbitration.AVCOL_PRI_BT709,
            range: SilkColorArbitration.AVCOL_RANGE_MPEG
        )
        XCTAssertFalse(routing.isHDR10)
        XCTAssertFalse(routing.isHLG)
        XCTAssertEqual(routing.pipeline, .sdr)
        XCTAssertEqual(routing.osdBadge, "Dolby Vision Profile 8.2 (SDR)")

        let hdr10Track = SilkMediaTrack(
            trackID: 0,
            mediaType: .video,
            name: "HDR10",
            isEnabled: true,
            isHDR10: true,
            dynamicRangeBadge: "HDR10 (BT.2020)"
        )
        XCTAssertTrue(hdr10Track.isHDR10)
        XCTAssertEqual(hdr10Track.dynamicRangeBadge, "HDR10 (BT.2020)")
    }

    // 13. PlayerCore.resolveColorMetadata 覆盖纯 HDR10、BT.2020 SDR 与 DV 8.2 降级（ISSUE-033 HDR-02）
    func testPlayerCoreColorMetadataResolution() throws {
        let pureHDR10Track = SilkMediaTrack(
            trackID: 0,
            mediaType: .video,
            name: "HEVC",
            isEnabled: true,
            isHDR10: true
        )
        let hdr10Meta = PlayerCore.resolveColorMetadata(for: pureHDR10Track)
        XCTAssertFalse(hdr10Meta.isDolbyVision)
        XCTAssertTrue(hdr10Meta.isHDRContent)
        XCTAssertEqual(hdr10Meta.hdrFormatString, "HDR10 (BT.2020)")

        // 构造 BT.2020 原色 + BT.709 传递函数的 CMVideoFormatDescription，严禁凭色域误判 HDR10
        var bt2020SdrDesc: CMVideoFormatDescription? = nil
        let extensions: [CFString: Any] = [
            kCMFormatDescriptionExtension_ColorPrimaries: kCMFormatDescriptionColorPrimaries_ITU_R_2020,
            kCMFormatDescriptionExtension_TransferFunction: kCMFormatDescriptionTransferFunction_ITU_R_709_2,
            kCMFormatDescriptionExtension_YCbCrMatrix: kCMFormatDescriptionYCbCrMatrix_ITU_R_2020
        ]
        CMVideoFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            codecType: kCMVideoCodecType_HEVC,
            width: 3840,
            height: 2160,
            extensions: extensions as CFDictionary,
            formatDescriptionOut: &bt2020SdrDesc
        )
        let sdrTrackWithDesc = SilkMediaTrack(
            trackID: 1,
            mediaType: .video,
            name: "BT2020 SDR",
            isEnabled: true,
            formatDescription: bt2020SdrDesc
        )
        let sdrMeta = PlayerCore.resolveColorMetadata(for: sdrTrackWithDesc)
        XCTAssertFalse(sdrMeta.isDolbyVision)
        XCTAssertFalse(sdrMeta.isHDRContent)
        XCTAssertEqual(sdrMeta.hdrFormatString, "SDR (BT.709)")

        let dv82Track = SilkMediaTrack(
            trackID: 2,
            mediaType: .video,
            name: "DV 8.2",
            isEnabled: true,
            isHDR10: false,
            dynamicRangeBadge: "Dolby Vision Profile 8.2 (SDR)"
        )
        let dv82Meta = PlayerCore.resolveColorMetadata(for: dv82Track)
        XCTAssertFalse(dv82Meta.isHDRContent)
        XCTAssertEqual(dv82Meta.hdrFormatString, "Dolby Vision Profile 8.2 (SDR)")
    }

    // 14. 远端关闭硬件直通时 HDR10+ 徽标升级仍成立且不触发直通模式（ISSUE-033 HDR-04）
    func testHDR10PlusMetadataPromotionWhenPassthroughDisabled() {
        let mode = SilkDynamicVisionPackager.resolvePassthroughMode(
            isPassthroughEnabled: false,
            isHEVC: true,
            dolbyVisionProfile: 0,
            doviCompatId: 0,
            isHDR10: true,
            isHLG: false,
            isDoviProfile84: false,
            isHDR10Plus: true
        )
        XCTAssertEqual(mode, .none)

        let promoted = SilkColorArbitration.resolve(
            profile: 0,
            doviCompatId: 0,
            trc: SilkColorArbitration.AVCOL_TRC_SMPTE2084,
            space: SilkColorArbitration.AVCOL_SPC_BT2020_NCL,
            primaries: SilkColorArbitration.AVCOL_PRI_BT2020,
            range: SilkColorArbitration.AVCOL_RANGE_MPEG,
            isHDR10Plus: true
        )
        XCTAssertTrue(promoted.isHDR10Plus)
        XCTAssertEqual(promoted.osdBadge, "HDR10+ (BT.2020)")
    }

    // 15. 老媒体库存量 HDR/DV 记录按需补全 hdrFormatTag 条件校验（ISSUE-033 HDR-05）
    func testLegacyLibraryHDRRecordBackfillCondition() {
        let legacyHLGRecord = SilkMediaLibraryRecord(
            sourceId: "local",
            path: "/tmp/legacy_hlg.mkv",
            fileName: "legacy_hlg.mkv",
            title: "Legacy HLG",
            kind: .movie,
            resolutionTag: "4K",
            videoCodecTag: "HEVC",
            audioSpecTag: "AAC 2.0",
            isHDR: true,
            isDolbyVision: false,
            hdrFormatTag: ""
        )
        XCTAssertTrue(SilkMediaLibraryEngine.needsSpecEnrichment(for: legacyHLGRecord))

        let legacyDVRecord = SilkMediaLibraryRecord(
            sourceId: "local",
            path: "/tmp/legacy_dv.mkv",
            fileName: "legacy_dv.mkv",
            title: "Legacy DV",
            kind: .movie,
            resolutionTag: "4K",
            videoCodecTag: "HEVC",
            audioSpecTag: "Atmos",
            isHDR: true,
            isDolbyVision: true,
            hdrFormatTag: ""
        )
        XCTAssertTrue(SilkMediaLibraryEngine.needsSpecEnrichment(for: legacyDVRecord))

        let enrichedHLGRecord = SilkMediaLibraryRecord(
            sourceId: "local",
            path: "/tmp/enriched_hlg.mkv",
            fileName: "enriched_hlg.mkv",
            title: "Enriched HLG",
            kind: .movie,
            resolutionTag: "4K",
            videoCodecTag: "HEVC",
            audioSpecTag: "AAC 2.0",
            isHDR: true,
            isDolbyVision: false,
            hdrFormatTag: "HLG"
        )
        XCTAssertFalse(SilkMediaLibraryEngine.needsSpecEnrichment(for: enrichedHLGRecord))

        let legacySDRRecord = SilkMediaLibraryRecord(
            sourceId: "local",
            path: "/tmp/legacy_sdr.mkv",
            fileName: "legacy_sdr.mkv",
            title: "Legacy SDR",
            kind: .movie,
            resolutionTag: "1080P",
            videoCodecTag: "H.264",
            audioSpecTag: "AAC 2.0",
            isHDR: false,
            isDolbyVision: false,
            hdrFormatTag: ""
        )
        XCTAssertFalse(SilkMediaLibraryEngine.needsSpecEnrichment(for: legacySDRRecord))

        let audioRecord = SilkMediaLibraryRecord(
            sourceId: "local",
            path: "/tmp/song.flac",
            fileName: "song.flac",
            title: "Song",
            kind: .audio,
            isHDR: true,
            hdrFormatTag: ""
        )
        XCTAssertFalse(SilkMediaLibraryEngine.needsSpecEnrichment(for: audioRecord))
    }

    // 16. 检查器 P7 -> P8.1 动态范围标签透出校验
    @MainActor
    func testInspectorDolbyVisionP7ToP81LabelPropagation() {
        let tel = SilkMediaTelemetrySnapshot(
            videoCodecDescription: "HEVC",
            videoDecoderMode: SilkDynamicVisionMode.dolbyVisionP7ToP81.displayName,
            isHardwareDecoding: true
        )
        let formatted = SilkMediaFormatHelper.formattedMediaInfo(
            title: "UHD.Remux.P7.mkv",
            videoWidth: 3840,
            videoHeight: 2160,
            videoCodec: "HEVC",
            isHDRContent: true,
            isDolbyVision: true,
            hdrFormatString: "Dolby Vision Profile 7",
            telemetry: tel
        )
        XCTAssertTrue(formatted.contains("Dolby Vision P7 → P8.1"))
        XCTAssertTrue(formatted.contains("AVSampleBufferDisplayLayer (DV P7 -> P8.1)"))
    }

    // 17. 8K 分辨率直通拦截与空 23 字节 hvcC 参数集校验
    func test8KPassthroughCeilingAndEmptyHVCCParameterSetGuard() {
        let p5At4K = SilkDynamicVisionPackager.resolvePassthroughMode(
            isPassthroughEnabled: true, isHEVC: true, dolbyVisionProfile: 5,
            doviCompatId: 0, isHDR10: false, isHLG: false, isDoviProfile84: false, isHDR10Plus: false,
            videoWidth: 3840, videoHeight: 2160
        )
        XCTAssertEqual(p5At4K, .dolbyVisionP5)

        let p5At8K = SilkDynamicVisionPackager.resolvePassthroughMode(
            isPassthroughEnabled: true, isHEVC: true, dolbyVisionProfile: 5,
            doviCompatId: 0, isHDR10: false, isHLG: false, isDoviProfile84: false, isHDR10Plus: false,
            videoWidth: 7680, videoHeight: 4320
        )
        XCTAssertEqual(p5At8K, .none, "8K 流必须直接走 Metal VideoToolbox 避免 AVSampleBufferDisplayLayer 起播卡顿回退")

        var emptyHVCC = Data(repeating: 0, count: 23)
        emptyHVCC[0] = 1
        XCTAssertFalse(SilkDynamicVisionPackager.hasParameterSetsInHVCC(emptyHVCC))

        var populatedHVCC = Data(repeating: 0, count: 28)
        populatedHVCC[0] = 1
        populatedHVCC[22] = 3
        XCTAssertTrue(SilkDynamicVisionPackager.hasParameterSetsInHVCC(populatedHVCC))
    }

    // 18. 暂停后队头回塞保持解码顺序（含空队列、head > 0、单元素及压缩触发后）
    func testPacketQueuePrependPreservesDecodeOrderAcrossPauseResumeAndCompaction() {
        var queue = SilkPacketQueue<Int>()
        queue.prepend(10)
        XCTAssertEqual(queue.count, 1)
        XCTAssertEqual(queue.first, 10)
        XCTAssertEqual(queue.last, 10)
        XCTAssertEqual(queue.dequeue(), 10)
        XCTAssertTrue(queue.isEmpty)

        // head > 0 时回塞队头
        queue.append(1)
        queue.append(2)
        queue.append(3)
        XCTAssertEqual(queue.dequeue(), 1)
        queue.prepend(1)
        XCTAssertEqual(queue.count, 3)
        XCTAssertEqual(queue.first, 1)
        XCTAssertEqual(queue.last, 3)
        XCTAssertEqual([queue.dequeue(), queue.dequeue(), queue.dequeue()], [1, 2, 3])

        // 单元素出队后再回塞
        queue.append(42)
        XCTAssertEqual(queue.dequeue(), 42)
        queue.prepend(42)
        XCTAssertEqual(queue.count, 1)
        XCTAssertEqual(queue.first, 42)
        XCTAssertEqual(queue.last, 42)
        XCTAssertEqual(queue.dequeue(), 42)

        // 触发内部 head 压缩（> 64 次出队）后继续回塞校验顺序与 drain
        for i in 0..<150 {
            queue.append(i)
        }
        var consumed: [Int] = []
        for _ in 0..<70 {
            if let v = queue.dequeue() {
                consumed.append(v)
            }
        }
        XCTAssertEqual(consumed.last, 69)
        queue.prepend(69)
        XCTAssertEqual(queue.count, 81)
        XCTAssertEqual(queue.first, 69)
        XCTAssertEqual(queue.last, 149)
        var drained: [Int] = []
        queue.drain { drained.append($0) }
        XCTAssertEqual(drained, Array(69..<150))
        XCTAssertTrue(queue.isEmpty)
    }

    // 19. 直通出队后仅在纯暂停时回塞队头，seek/stop/非直通按丢弃处理
    func testPassthroughPostDequeueActionPreservesPacketOnPauseOnly() {
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughPostDequeueActionForTesting(
                isRunning: true, isEnginePlaying: true, isSeeking: false, isPassthroughMode: true
            ),
            "proceed"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughPostDequeueActionForTesting(
                isRunning: true, isEnginePlaying: false, isSeeking: false, isPassthroughMode: true
            ),
            "requeueAtFront"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughPostDequeueActionForTesting(
                isRunning: true, isEnginePlaying: true, isSeeking: true, isPassthroughMode: true
            ),
            "discard"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughPostDequeueActionForTesting(
                isRunning: true, isEnginePlaying: false, isSeeking: true, isPassthroughMode: true
            ),
            "discard"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughPostDequeueActionForTesting(
                isRunning: false, isEnginePlaying: false, isSeeking: false, isPassthroughMode: true
            ),
            "discard"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughPostDequeueActionForTesting(
                isRunning: true, isEnginePlaying: false, isSeeking: false, isPassthroughMode: false
            ),
            "discard"
        )
    }

    // 20. 直通解码失败允许一次就地恢复，重试中忽略突发通知，二次失败回退 Metal
    func testPassthroughDecodeFailureAllowsSingleRecoveryThenFallsBackToMetal() {
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughDecodeFailureDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: true,
                isRunning: true,
                hasDisplayedFrame: true,
                canSeekRecover: true,
                recoveryInProgress: false,
                recoveryCount: 0
            ),
            "attemptRecovery"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughDecodeFailureDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: true,
                isRunning: true,
                hasDisplayedFrame: true,
                canSeekRecover: true,
                recoveryInProgress: true,
                recoveryCount: 1
            ),
            "ignore"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughDecodeFailureDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: true,
                isRunning: true,
                hasDisplayedFrame: true,
                canSeekRecover: true,
                recoveryInProgress: false,
                recoveryCount: 1
            ),
            "fallbackToMetal"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughDecodeFailureDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: true,
                isRunning: true,
                hasDisplayedFrame: false,
                canSeekRecover: true,
                recoveryInProgress: false,
                recoveryCount: 0
            ),
            "fallbackToMetal"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughDecodeFailureDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: true,
                isRunning: true,
                hasDisplayedFrame: true,
                canSeekRecover: false,
                recoveryInProgress: false,
                recoveryCount: 0
            ),
            "fallbackToMetal"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughDecodeFailureDecisionForTesting(
                alreadyFallbackDisabled: true,
                isPassthroughMode: true,
                isRunning: true,
                hasDisplayedFrame: true,
                canSeekRecover: true,
                recoveryInProgress: false,
                recoveryCount: 0
            ),
            "ignore"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughDecodeFailureDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: false,
                isRunning: true,
                hasDisplayedFrame: true,
                canSeekRecover: true,
                recoveryInProgress: false,
                recoveryCount: 0
            ),
            "ignore"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughDecodeFailureDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: true,
                isRunning: false,
                hasDisplayedFrame: true,
                canSeekRecover: true,
                recoveryInProgress: false,
                recoveryCount: 0
            ),
            "ignore"
        )
        // 恢复后未满 30 秒再次失败 -> 回退 Metal
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughDecodeFailureDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: true,
                isRunning: true,
                hasDisplayedFrame: true,
                canSeekRecover: true,
                recoveryInProgress: false,
                recoveryCount: 1,
                secondsSinceLastRecovery: 5.0
            ),
            "fallbackToMetal"
        )
        // 稳定播放满 30 秒后恢复额度刷新 -> 允许再次就地恢复
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughDecodeFailureDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: true,
                isRunning: true,
                hasDisplayedFrame: true,
                canSeekRecover: true,
                recoveryInProgress: false,
                recoveryCount: 1,
                secondsSinceLastRecovery: 35.0
            ),
            "attemptRecovery"
        )
    }

    // 21. requiresFlushToResumeDecoding 单独走无损重刷恢复（窗口内最多 3 次）
    func testPassthroughFlushResumeDecisionAllowsBoundedLosslessResets() {
        for count in 0..<3 {
            XCTAssertEqual(
                SilkPlayerEngine.evaluatePassthroughFlushResumeDecisionForTesting(
                    alreadyFallbackDisabled: false,
                    isPassthroughMode: true,
                    isRunning: true,
                    canSeekRecover: true,
                    recoveryInProgress: false,
                    recentFlushResumeCount: count
                ),
                "flushAndSeek"
            )
        }
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughFlushResumeDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: true,
                isRunning: true,
                canSeekRecover: true,
                recoveryInProgress: false,
                recentFlushResumeCount: 3
            ),
            "fallbackToMetal"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughFlushResumeDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: true,
                isRunning: true,
                canSeekRecover: true,
                recoveryInProgress: true,
                recentFlushResumeCount: 0
            ),
            "ignore"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughFlushResumeDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: true,
                isRunning: true,
                canSeekRecover: false,
                recoveryInProgress: false,
                recentFlushResumeCount: 0
            ),
            "fallbackToMetal"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughFlushResumeDecisionForTesting(
                alreadyFallbackDisabled: true,
                isPassthroughMode: true,
                isRunning: true,
                canSeekRecover: true,
                recoveryInProgress: false,
                recentFlushResumeCount: 0
            ),
            "ignore"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughFlushResumeDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: false,
                isRunning: true,
                canSeekRecover: true,
                recoveryInProgress: false,
                recentFlushResumeCount: 0
            ),
            "ignore"
        )
        XCTAssertEqual(
            SilkPlayerEngine.evaluatePassthroughFlushResumeDecisionForTesting(
                alreadyFallbackDisabled: false,
                isPassthroughMode: true,
                isRunning: false,
                canSeekRecover: true,
                recoveryInProgress: false,
                recentFlushResumeCount: 0
            ),
            "ignore"
        )
    }
}
