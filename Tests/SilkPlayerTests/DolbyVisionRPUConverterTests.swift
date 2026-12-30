import XCTest
import Foundation
@testable import SilkPlayer
import SilkCoreKit

#if canImport(Libavcodec) && !GITHUB_ACTIONS
final class DolbyVisionRPUConverterTests: XCTestCase {

    // MARK: - Test BitWriter Helper (Independent Spec Encoder for Synthetic P7 MEL/FEL Vectors)

    private struct SpecBitWriter {
        var bytes: [UInt8] = []
        private var bitCount: Int = 0

        mutating func writeBit(_ bit: UInt8) {
            let byteIdx = bitCount >> 3
            let bitInByte = bitCount & 7
            if bitInByte == 0 { bytes.append(0) }
            if (bit & 1) != 0 {
                bytes[byteIdx] |= UInt8(1 << (7 - bitInByte))
            }
            bitCount += 1
        }

        mutating func writeBits(_ value: UInt64, count: Int) {
            guard count > 0 else { return }
            for i in stride(from: count - 1, through: 0, by: -1) {
                writeBit(UInt8((value >> i) & 1))
            }
        }

        mutating func writeUE(_ value: UInt32) {
            let code = UInt64(value) + 1
            let bitLen = 64 - code.leadingZeroBitCount
            if bitLen > 1 { writeBits(0, count: bitLen - 1) }
            writeBits(code, count: bitLen)
        }

        mutating func writeSE(_ value: Int32) {
            let codeNum: UInt32 = value > 0 ? (UInt32(value) * 2 - 1) : UInt32(-value) * 2
            writeUE(codeNum)
        }

        mutating func alignToByte() {
            let rem = bitCount & 7
            if rem != 0 { writeBits(0, count: 8 - rem) }
        }
    }

    private func buildSyntheticProfile7RPUNALU(
        isFEL: Bool,
        vdrRpuProfile: UInt64 = 1,
        coefLog2Denom: UInt32 = 23,
        elBitDepthMinus8Raw: UInt32 = 2,
        includeDM: Bool = true,
        includeStartCodeLikeDMBytes: Bool = false,
        includeDMv2: Bool = false
    ) -> Data {
        var w = SpecBitWriter()
        let coefLen = Int(coefLog2Denom)
        let elBitDepth = Int(elBitDepthMinus8Raw & 0xFF) + 8
        // rpu_data_header
        w.writeBits(2, count: 6)             // rpu_type = 2
        w.writeBits(18, count: 11)           // rpu_format = 18 ((18 & 0x700) == 0)
        w.writeBits(vdrRpuProfile, count: 4) // vdr_rpu_profile = 1 (standard P7)
        w.writeBits(0, count: 4)             // vdr_rpu_level = 0
        w.writeBit(1)                        // vdr_seq_info_present_flag = 1
        w.writeBit(0)                        // chroma_resampling_explicit_filter_flag
        w.writeBits(0, count: 2)             // coefficient_data_type = 0 (fixed)
        w.writeUE(coefLog2Denom)             // coefficient_log2_denom
        w.writeBits(1, count: 2)             // vdr_rpu_normalized_idc = 1
        w.writeBit(0)                        // BL_video_full_range_flag = 0
        w.writeUE(2)                         // BL_bit_depth_minus8 = 2 (10-bit)
        w.writeUE(elBitDepthMinus8Raw)       // EL_bit_depth_minus8 (+ optional upper 8-bit ext_mapping_idc)
        w.writeUE(4)                         // vdr_bit_depth_minus8 = 4 (12-bit)
        w.writeBit(0)                        // spatial_resampling_filter_flag
        w.writeBits(0, count: 3)             // dm_compression / reserved_zero_3bits
        w.writeBit(isFEL ? 1 : 0)            // el_spatial_resampling_filter_flag
        w.writeBit(0)                        // disable_residual_flag = 0 (P7)
        w.writeBit(includeDM ? 1 : 0)        // vdr_dm_metadata_present_flag
        w.writeBit(0)                        // use_prev_vdr_rpu_flag = 0

        // rpu_data_mapping (ETSI GS CCM 001 / FFmpeg dovi_rpudec.c order)
        w.writeUE(0) // vdr_rpu_id
        w.writeUE(0) // mapping_color_space
        w.writeUE(0) // mapping_chroma_format_idc
        for _ in 0..<3 {
            w.writeUE(0)              // num_pivots_minus_2 = 0 (2 pivots)
            w.writeBits(0, count: 10) // pivot[0]
            w.writeBits(1023, count: 10)
        }

        // NLQ pivots & method precede partition counts and mapping curves
        w.writeBits(0, count: 3)      // nlq_method_idc = 0 (LINEAR_DZ)
        w.writeBits(0, count: 10)     // nlq_pivots[0]
        w.writeBits(1023, count: 10)  // nlq_pivots[1]
        w.writeUE(0)                  // num_x_partitions_minus1 = 0
        w.writeUE(0)                  // num_y_partitions_minus1 = 0

        for cmp in 0..<3 {
            if isFEL && cmp > 0 {
                // MMR mapping (order 2 -> mmr_order_minus1 = 1)
                w.writeUE(1)
                w.writeBits(1, count: 2)
                w.writeSE(0)
                w.writeBits(12345, count: coefLen)
                for _ in 0..<2 {
                    for _ in 0..<7 {
                        w.writeSE(0)
                        w.writeBits(4096, count: coefLen)
                    }
                }
            } else {
                // Polynomial order 1
                w.writeUE(0)
                w.writeUE(0)
                w.writeBit(0)
                w.writeSE(0)
                w.writeBits(0, count: coefLen)
                w.writeSE(1)
                w.writeBits(0, count: coefLen)
            }
        }

        // 3-channel NLQ residual coefficients
        for _ in 0..<3 {
            w.writeBits(isFEL ? 64 : 0, count: elBitDepth) // nlq_offset
            w.writeUE(1)                                    // vdr_in_max_int
            w.writeBits(0, count: coefLen)                  // vdr_in_max
            w.writeUE(isFEL ? 2 : 0)                        // linear_deadzone_slope_int
            w.writeBits(isFEL ? 100 : 0, count: coefLen)
            w.writeUE(0)                                    // linear_deadzone_threshold_int
            w.writeBits(isFEL ? 50 : 0, count: coefLen)
        }

        if includeDM {
            w.writeUE(0) // affected_dm_metadata_id
            w.writeUE(0) // current_dm_metadata_id
            w.writeUE(1) // scene_refresh_flag (ue(v))
            // 509 fixed DM bits
            for i in 0..<9 { w.writeBits(i == 0 ? 0x4000 : 0, count: 16) } // YCCtoRGB
            for _ in 0..<3 { w.writeBits(0, count: 32) }                   // offset
            for i in 0..<9 { w.writeBits(i == 0 ? 0x4000 : 0, count: 16) } // RGBtoLMS
            w.writeBits(65535, count: 16) // signal_eotf
            w.writeBits(0, count: 16)     // param0
            w.writeBits(0, count: 16)     // param1
            w.writeBits(0, count: 32)     // param2
            w.writeBits(12, count: 5)     // signal_bit_depth
            w.writeBits(0, count: 2)      // signal_color_space
            w.writeBits(0, count: 2)      // signal_chroma_format
            w.writeBits(0, count: 2)      // signal_full_range
            w.writeBits(7, count: 12)     // source_min_PQ
            w.writeBits(3079, count: 12)  // source_max_PQ
            w.writeBits(42, count: 10)    // source_diagonal

            // DM v1 extension blocks: L1 (5 bytes) + optional L6 (8 bytes)
            w.writeUE(includeStartCodeLikeDMBytes ? 2 : 1)
            w.alignToByte()
            w.writeUE(5)
            w.writeBits(1, count: 8) // L1
            w.writeBits(10, count: 12)
            w.writeBits(2800, count: 12)
            w.writeBits(600, count: 12)
            w.writeBits(0, count: 4)

            if includeStartCodeLikeDMBytes {
                w.writeUE(8)
                w.writeBits(6, count: 8) // L6 with 0x00 0x00 0x01 sequence to trigger 0x03 escaping
                w.writeBits(0x0000, count: 16)
                w.writeBits(0x0100, count: 16)
                w.writeBits(1000, count: 16)
                w.writeBits(400, count: 16)
            }

            if includeDMv2 {
                // DM v2 extension block (CMv4.0 L254, 2 bytes)
                w.writeUE(1)
                w.alignToByte()
                w.writeUE(2)
                w.writeBits(254, count: 8)
                w.writeBits(0, count: 8)
                w.writeBits(2, count: 8)
            }
        }

        w.alignToByte()
        let crc = SilkDolbyVisionRPUConverter.mpeg2CRC32(w.bytes)
        var rbsp: [UInt8] = [0x19]
        rbsp.append(contentsOf: w.bytes)
        rbsp.append(UInt8((crc >> 24) & 0xFF))
        rbsp.append(UInt8((crc >> 16) & 0xFF))
        rbsp.append(UInt8((crc >> 8) & 0xFF))
        rbsp.append(UInt8(crc & 0xFF))
        rbsp.append(0x80)

        var nalu = Data([0x7C, 0x01]) // HEVC UNSPEC62
        nalu.append(contentsOf: SilkDolbyVisionRPUConverter.escapeRBSP(rbsp))
        return nalu
    }

    private func dataFromHex(_ hex: String) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hex.count / 2)
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            if let b = UInt8(hex[idx..<next], radix: 16) {
                bytes.append(b)
            }
            idx = next
        }
        return Data(bytes)
    }

    // MARK: - Tests

    func testMPEG2CRC32AndEmulationPreventionRoundTrip() {
        let check = SilkDolbyVisionRPUConverter.mpeg2CRC32(Array("123456789".utf8))
        XCTAssertEqual(check, 0x0376_E6E7, "CRC-32/MPEG-2 standard vector must match 0x0376E6E7")

        let raw: [UInt8] = [0x19, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x02, 0x00, 0x00, 0x03, 0x80]
        let escaped = SilkDolbyVisionRPUConverter.escapeRBSP(raw)
        XCTAssertTrue(escaped.count > raw.count)
        let unescaped = SilkDolbyVisionRPUConverter.unescapeRBSP(escaped[...])
        XCTAssertEqual(unescaped, raw)
    }

    func testProfile7MELConversionAndCRCVerification() {
        let melNALU = buildSyntheticProfile7RPUNALU(isFEL: false, includeDM: true)
        let firstPass = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(melNALU)

        guard case .converted(let convertedNALU, let srcInfo) = firstPass else {
            XCTFail("Expected MEL Profile 7 RPU to convert cleanly, got: \(firstPass)")
            return
        }
        XCTAssertTrue(srcInfo.isProfile7Source)
        XCTAssertFalse(srcInfo.disableResidual)
        XCTAssertFalse(srcInfo.elSpatialResamplingFilter)
        XCTAssertLessThan(convertedNALU.count, melNALU.count, "Stripping NLQ should shrink RPU")

        // Verify output RBSP CRC32 independently
        let body = [UInt8](convertedNALU.dropFirst(2))
        guard let rbsp = SilkDolbyVisionRPUConverter.unescapeRBSP(body[...]) else {
            XCTFail("Converted RPU must unescape cleanly")
            return
        }
        XCTAssertEqual(rbsp.first, 0x19)
        XCTAssertEqual(rbsp.last, 0x80)
        let crcIdx = rbsp.count - 5
        let storedCRC =
            (UInt32(rbsp[crcIdx]) << 24) |
            (UInt32(rbsp[crcIdx + 1]) << 16) |
            (UInt32(rbsp[crcIdx + 2]) << 8) |
            UInt32(rbsp[crcIdx + 3])
        let recomputedCRC = SilkDolbyVisionRPUConverter.mpeg2CRC32(rbsp[1..<crcIdx])
        XCTAssertEqual(storedCRC, recomputedCRC)

        // Second pass must recognize it as already Profile 8.1 compatible
        let secondPass = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(convertedNALU)
        guard case .alreadyCompatible(_, let outInfo) = secondPass else {
            XCTFail("Expected converted P8.1 RPU to report alreadyCompatible, got: \(secondPass)")
            return
        }
        XCTAssertEqual(outInfo.vdrRpuProfile, 1)
        XCTAssertTrue(outInfo.disableResidual)
        XCTAssertFalse(outInfo.elSpatialResamplingFilter)
        XCTAssertFalse(outInfo.isProfile7Source)
    }

    func testRealAwakenGirlProfile7UNSPEC62ConversionAndDMRealignment() {
        // Real UNSPEC62 NALU fixtures extracted from awaken-girl.4K.HDR.DV.mkv (Packets 0 & 1)
        let packet0Hex = "7c011908090840613650af003ff801ffc00ffc001fffa000001000000d0000030080000068000004000003000040000020000020000003000400000302000003020000030000400000200000200000392b300001af512b37cfe758e12b3226500000080000030040000003004000000300e1b112180c3052f1847028a000000d31f2d7fff8000003000003000003000301007c070a8a300802d36a94810114007dc402800000030000030000090603e8000103e803d01399269380"
        let packet1Hex = "7c011908090840613650af003ff801ffc00ffc001fffa000001000000d0000030080000068000004000003000040000020000020000003000400000302000003020000030000400000200000200000392b300001af512b37cfe758e12b3226500000080000030040000003004000000300e1b112180c3052f1847028a000000d31f2d7fff8000003000003000003000301007c070a8a300802d36a94810113f87cc402800000030000030000090603e8000103e803d0b72d1a1580"

        for (idx, hex) in [packet0Hex, packet1Hex].enumerated() {
            let p7NALU = dataFromHex(hex)
            XCTAssertEqual(p7NALU.count, 187, "Fixture \(idx) length mismatch")

            let converted = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(p7NALU)
            guard case .converted(let p81NALU, let srcInfo) = converted else {
                XCTFail("Expected real awaken-girl P7 NALU[\(idx)] to convert cleanly, got: \(converted)")
                return
            }
            XCTAssertTrue(srcInfo.isProfile7Source)
            XCTAssertEqual(srcInfo.vdrRpuProfile, 1)
            XCTAssertFalse(srcInfo.disableResidual)
            XCTAssertTrue(srcInfo.elSpatialResamplingFilter)
            XCTAssertEqual(srcInfo.blBitDepth, 10)
            XCTAssertEqual(srcInfo.elBitDepth, 10)
            XCTAssertEqual(srcInfo.vdrBitDepth, 12)
            XCTAssertLessThan(p81NALU.count, p7NALU.count)

            let body = [UInt8](p81NALU.dropFirst(2))
            guard let rbsp = SilkDolbyVisionRPUConverter.unescapeRBSP(body[...]) else {
                XCTFail("Converted awaken-girl P8.1 RBSP unescape failed")
                return
            }
            XCTAssertEqual(rbsp.first, 0x19)
            XCTAssertEqual(rbsp.last, 0x80)
            let crcIdx = rbsp.count - 5
            let storedCRC =
                (UInt32(rbsp[crcIdx]) << 24) |
                (UInt32(rbsp[crcIdx + 1]) << 16) |
                (UInt32(rbsp[crcIdx + 2]) << 8) |
                UInt32(rbsp[crcIdx + 3])
            XCTAssertEqual(storedCRC, SilkDolbyVisionRPUConverter.mpeg2CRC32(rbsp[1..<crcIdx]))

            let secondPass = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(p81NALU)
            guard case .alreadyCompatible(_, let outInfo) = secondPass else {
                XCTFail("Expected converted awaken-girl P8.1 NALU[\(idx)] to re-parse as compatible, got: \(secondPass)")
                return
            }
            XCTAssertEqual(outInfo.vdrRpuProfile, 1)
            XCTAssertTrue(outInfo.disableResidual)
            XCTAssertFalse(outInfo.elSpatialResamplingFilter)
            XCTAssertFalse(outInfo.isProfile7Source)
        }
    }

    func testProfile7ConversionWithDMv2HighDenomAndExtMappingIDC() {
        let p7WithDMv2 = buildSyntheticProfile7RPUNALU(
            isFEL: true,
            vdrRpuProfile: 1,
            coefLog2Denom: 24,
            elBitDepthMinus8Raw: (0x01 << 8) | 2,
            includeDM: true,
            includeStartCodeLikeDMBytes: true,
            includeDMv2: true
        )
        let firstPass = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(p7WithDMv2)
        guard case .converted(let outNALU, let srcInfo) = firstPass else {
            XCTFail("Expected P7 RPU with DMv2 and denom=24 to convert, got: \(firstPass)")
            return
        }
        XCTAssertTrue(srcInfo.isProfile7Source)
        XCTAssertEqual(srcInfo.elBitDepth, 10)

        let secondPass = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(outNALU)
        guard case .alreadyCompatible(_, let outInfo) = secondPass else {
            XCTFail("Expected converted P8.1 with DMv2 to re-parse cleanly, got: \(secondPass)")
            return
        }
        XCTAssertEqual(outInfo.vdrRpuProfile, 1)
        XCTAssertTrue(outInfo.disableResidual)
        XCTAssertFalse(outInfo.isProfile7Source)
    }

    func testProfile7FELWithMMRAndEmulationPrevention() {
        let felNALU = buildSyntheticProfile7RPUNALU(
            isFEL: true,
            includeDM: true,
            includeStartCodeLikeDMBytes: true
        )
        let result = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(felNALU)
        guard case .converted(let outNALU, let srcInfo) = result else {
            XCTFail("Expected FEL Profile 7 RPU to convert cleanly, got: \(result)")
            return
        }
        XCTAssertTrue(srcInfo.isProfile7Source)
        XCTAssertTrue(srcInfo.elSpatialResamplingFilter)
        XCTAssertFalse(srcInfo.disableResidual)

        // Ensure no unescaped 0x00 0x00 0x00 or 0x00 0x00 0x01 start codes exist in NALU body
        let outBody = [UInt8](outNALU.dropFirst(2))
        for i in 0..<max(0, outBody.count - 2) {
            if outBody[i] == 0x00 && outBody[i + 1] == 0x00 {
                XCTAssertGreaterThan(outBody[i + 2], 0x02, "NALU body must escape 00 00 00/01/02 sequences")
            }
        }

        let verifyResult = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(outNALU)
        guard case .alreadyCompatible(_, let outInfo) = verifyResult else {
            XCTFail("Expected converted FEL RPU to parse as P8.1, got: \(verifyResult)")
            return
        }
        XCTAssertTrue(outInfo.disableResidual)
        XCTAssertFalse(outInfo.elSpatialResamplingFilter)
    }

    func testPackageHEVCSamplePayloadStripsELAndConvertsP7RPU() {
        let vps = Data([0x40, 0x01, 0x0C, 0x01])
        let sps = Data([0x42, 0x01, 0x01, 0x02, 0x20, 0x00])
        let pps = Data([0x44, 0x01, 0xC1, 0x73])
        let idrSlice = Data([0x26, 0x01, 0xAF, 0x09, 0x11])
        let dvRPU = buildSyntheticProfile7RPUNALU(isFEL: true, includeDM: true)
        let dvEL = Data([0x7E, 0x01, 0x19, 0x22, 0x33, 0x44]) // NAL type 63 (UNSPEC63 EL)

        var annexB = Data()
        for nalu in [vps, sps, pps, idrSlice, dvRPU, dvEL] {
            annexB.append(contentsOf: [0x00, 0x00, 0x00, 0x01])
            annexB.append(nalu)
        }

        let packaged = SilkDynamicVisionPackager.packageHEVCSamplePayload(
            packetData: annexB,
            sourceNalLengthSize: 0,
            packetIsKeyFlag: false,
            convertDoviP7ToP81: true
        )
        XCTAssertNotNil(packaged)
        XCTAssertTrue(packaged?.isSyncSample == true)
        XCTAssertTrue(packaged?.hasVCLSlice == true)

        let outNALUs = SilkDynamicVisionPackager.splitHVCCNALUnits(packaged!.hvccData, lengthSize: 4)
        XCTAssertEqual(outNALUs?.count, 2, "EL (NAL 63) and parameter sets must be stripped, leaving IDR + RPU")
        XCTAssertEqual(SilkDynamicVisionPackager.hevcNALType(outNALUs![0]), 19)
        XCTAssertEqual(SilkDynamicVisionPackager.hevcNALType(outNALUs![1]), 62)

        if case .alreadyCompatible(_, let info) = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(outNALUs![1]) {
            XCTAssertTrue(info.disableResidual)
            XCTAssertFalse(info.elSpatialResamplingFilter)
        } else {
            XCTFail("Packaged NAL 62 must already be converted to P8.1")
        }
    }

    func testCorruptedAndMalformedRPURejection() {
        // 1. Truncated
        if case .rejected = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(Data([0x7C, 0x01, 0x19])) {} else {
            XCTFail("Truncated NALU must be rejected")
        }

        // 2. Wrong NAL type
        if case .rejected = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(Data([0x4E, 0x01, 0x19, 0x00, 0x00, 0x00, 0x00, 0x80])) {} else {
            XCTFail("Non-UNSPEC62 NALU must be rejected")
        }

        // 3. Corrupted CRC bit
        var badCRC = buildSyntheticProfile7RPUNALU(isFEL: false)
        badCRC[badCRC.count - 2] ^= 0x01
        if case .rejected = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(badCRC) {} else {
            XCTFail("Corrupted CRC must be rejected")
        }

        // 4. Illegal emulation prevention (00 00 03 05)
        let badEscape = Data([0x7C, 0x01, 0x19, 0x00, 0x00, 0x03, 0x05, 0x80])
        if case .rejected = SilkDolbyVisionRPUConverter.convertProfile7NALUToProfile81(badEscape) {} else {
            XCTFail("Illegal emulation prevention sequence must be rejected")
        }

        // 5. packageHEVCSamplePayload safely rejects corrupted RPU when conversion is active
        let idrSlice = Data([0x26, 0x01, 0xAF, 0x09, 0x11])
        var badPacket = Data()
        for nalu in [idrSlice, badCRC] {
            var beLen = UInt32(nalu.count).bigEndian
            withUnsafeBytes(of: &beLen) { badPacket.append(contentsOf: $0) }
            badPacket.append(nalu)
        }
        XCTAssertNil(
            SilkDynamicVisionPackager.packageHEVCSamplePayload(
                packetData: badPacket,
                sourceNalLengthSize: 4,
                packetIsKeyFlag: true,
                convertDoviP7ToP81: true
            )
        )
    }
}
#endif
