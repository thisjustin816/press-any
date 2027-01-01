import EmulatorDomain
import Foundation
import XCTest
@testable import ToolchainDetection

/// Synthetic images that plant gbtoolsid's own signatures, so no game content is needed.
final class GBToolsIDDetectorTests: XCTestCase {
    private typealias D = GBToolsIDData

    func testEmptyAndUnrecognizedImagesReportNothing() {
        XCTAssertEqual(detect([]).components, [])
        XCTAssertEqual(detect([UInt8](repeating: 0, count: 0x8000)).components, [])
    }

    func testGBStudioOnGBDKReportsEachLayer() throws {
        var image = blankImage()
        plantGBDK430(&image)
        plant(&image, 0x2000, D.sig_gbs_math_c_sinetable_3_0_0_alpha1_plus.bytes)
        plant(&image, 0x3000, D.sig_gbs_vminstruct_4_0_0_plus.bytes)
        plant(&image, 0x3800, D.sig_gbs_iotafmt_4_2_0_plus.bytes)
        plant(&image, 0x4000, D.sig_hugetracker_fx_vol_slide_base_v1.bytes)
        plant(&image, 0x5000, D.sig_vgm2gbsfx_aud3waveram_load.bytes)

        let report = detect(image)
        XCTAssertEqual(report.components.map(\.kind), [.toolchain, .engine, .musicDriver, .soundEffectsDriver])
        XCTAssertEqual(report.components.map(\.name), ["GBDK", "GBStudio", "hUGETracker", "VGM2GBSFX"])
        XCTAssertEqual(report.components.map(\.version), ["2020.4.3.0+", "4.1.0+", "SuperDisk", nil])

        // Each component carries the signatures its own check matched.
        let gbdk = try XCTUnwrap(report.components.first)
        XCTAssertTrue(gbdk.evidence.allSatisfy { $0.signature.hasPrefix("sig_gbdk_") })
        let music = report.components(of: .musicDriver)
        XCTAssertEqual(music.first?.evidence, [ToolchainEvidence(signature: "sig_hugetracker_fx_vol_slide_base_v1", offset: 0x4000)])
    }

    func testStrictModeTestsEnginesOnlyAfterGBDK() {
        // GBBasic's marker sits at 0x20000, so the image must be at least 160 KB.
        var image = [UInt8](repeating: 0, count: 0x28000)
        plant(&image, D.sig_gbbasic_magic_key_at, D.sig_gbbasic_magic_key.bytes)
        image[D.sig_gbbasic_magic_version_major_at] = 1
        image[D.sig_gbbasic_magic_version_minor_at] = 11

        XCTAssertEqual(detect(image).components.map(\.name), ["GBBasic"])
        XCTAssertEqual(detect(image).components.map(\.version), ["v1.11"])
        XCTAssertEqual(GBToolsIDDetector(strictMode: true).detect(image: Data(image)).components, [])
    }

    func testQuickThunderIgnoresTheLastByteOfItsPattern() {
        // gbtoolsid searches this byte buffer with its string macro, which drops the final byte.
        var image = blankImage()
        let pattern = D.sig_quickthunder_audio_arts_ch2.bytes
        plant(&image, 0x1000, Array(pattern.dropLast()))
        image[0x1000 + pattern.count - 1] = pattern.last! ^ 0xFF

        XCTAssertEqual(detect(image).components(of: .musicDriver).map(\.name), ["QuickThunder"])
    }

    func testTurboRascalHeaderIncludesItsTerminator() {
        var image = blankImage()
        plant(&image, 0x134, Array("TRSE GB".utf8) + [0])
        XCTAssertEqual(detect(image).components.map(\.name), ["Turbo Rascal Syntax Error"])

        // Without the NUL that C's sizeof() includes, gbtoolsid does not match.
        image[0x13B] = 0x20
        XCTAssertEqual(detect(image).components, [])
    }

    func testRegistryRunsDetectorsForSupportedSystemsAndReportsRoundTrip() throws {
        var image = blankImage()
        plantGBDK430(&image)

        let reports = ToolchainDetectorRegistry.standard.detect(image: Data(image), system: .gameBoyColor)
        let report = try XCTUnwrap(reports.first)
        XCTAssertEqual(reports.count, 1)
        XCTAssertEqual(report.detector, "gbtoolsid")
        XCTAssertEqual(report.corpusRevision, D.upstreamRevision)

        let decoded = try JSONDecoder().decode(ToolchainDetectionReport.self, from: JSONEncoder().encode(report))
        XCTAssertEqual(decoded, report)
    }

    func testSegWaveIsIndependentOfTheMusicDriver() {
        var image = blankImage()
        plant(&image, 0x2000, D.sig_hugetracker_fx_vol_slide_base_v1.bytes)
        let driver = detect(image).components
        XCTAssertEqual(driver.map(\.name), ["hUGETracker"])
        let marker: [UInt8] = [0xD3, 0x53, 0xEB, 0x57, 0xFC, 0xED, 0, 2]
        plant(&image, 0x4001, marker)
        plant(&image, 0x5000, Array(marker.prefix(6)) + [12, 255])
        let expected = DetectedToolchainComponent(
            kind: .library, name: "SegWave", version: "0.2",
            evidence: [ToolchainEvidence(signature: "segwave_marker", offset: 0x4001)]
        )
        for strict in [false, true] {
            let detector = GBToolsIDDetector(strictMode: strict)
            let report = detector.detect(image: Data(image))
            XCTAssertEqual(report.components, driver + [expected])
            XCTAssertEqual(detector.upstreamComponents(image: Data(image)), driver)
            XCTAssertEqual(report.detectorVersion, "2")
            XCTAssertEqual(report.corpusRevision, D.upstreamRevision)
        }
        XCTAssertEqual(expected.confidence, .medium)
    }

    func testSegWaveRequiresACompleteMarkerAndUsesFileRelativeOffsets() {
        let prefix: [UInt8] = [0xD3, 0x53, 0xEB, 0x57, 0xFC, 0xED]
        XCTAssertTrue(detect(prefix + [0]).components.isEmpty)
        XCTAssertTrue(detect(Array("SEGWAVE".utf8)).components.isEmpty)
        let image = Data([0, 0, 0] + prefix + [12, 255]).dropFirst(2)
        for system in [GameSystem.gameBoy, .gameBoyColor] {
            let reports = ToolchainDetectorRegistry.standard.detect(image: image, system: system)
            let components = reports.flatMap(\.components)
            XCTAssertEqual(components.map(\.name), ["SegWave"])
            XCTAssertEqual(components.first?.version, "12.255")
            XCTAssertEqual(components.first?.evidence.first?.offset, 1)
        }
        let gba = ToolchainDetectorRegistry.standard.detect(image: image, system: .gameBoyAdvance)
        XCTAssertFalse(gba.flatMap(\.components).contains { $0.name == "SegWave" })
    }

    /// Cases from SegWave's published marker format, `tests/marker/samples.json` in its repository.
    func testSegWaveFollowsThePublishedMarkerFormat() {
        let marker: [UInt8] = [0xD3, 0x53, 0xEB, 0x57, 0xFC, 0xED, 0, 1]
        let end = blankImage().count
        var cases: [(name: String, plants: [(offset: Int, bytes: [UInt8])], found: (offset: Int, version: String)?)] = [
            ("the last eight bytes", [(end - 8, marker)], (end - 8, "0.1")),
            ("the first byte of a bank", [(0x4000, marker)], (0x4000, "0.1")),
            ("a later version", [(0x1234, Array(marker.prefix(6)) + [1, 0])], (0x1234, "1.0")),
            ("right after a broken start", [(0x1234, [0xD3] + marker)], (0x1235, "0.1")),
            ("after a near miss", [(0x1000, Array(marker.prefix(5)) + [0xEC, 0, 9]), (0x1234, marker)], (0x1234, "0.1")),
            ("no marker", [], nil),
            ("a version cut off by the end", [(end - 7, Array(marker.prefix(7)))], nil),
            ("a byte missing", [(0x1234, Array(marker.prefix(3) + marker.dropFirst(4)))], nil),
            ("a byte too many", [(0x1234, Array(marker.prefix(3) + [0] + marker.dropFirst(3)))], nil),
            ("backward", [(0x1234, marker.reversed())], nil),
        ]
        for index in 0..<6 {
            var broken = marker
            broken[index] ^= 1
            cases.append(("one bit wrong in byte \(index)", [(0x1234, broken)], nil))
        }
        for sample in cases {
            var image = blankImage()
            for (offset, bytes) in sample.plants { plant(&image, offset, bytes) }
            let found = detect(image).components.filter { $0.name == "SegWave" }
            XCTAssertEqual(found.map(\.version), sample.found.map { [$0.version] } ?? [], sample.name)
            XCTAssertEqual(found.flatMap(\.evidence).map(\.offset), sample.found.map { [$0.offset] } ?? [], sample.name)
        }
    }

    // MARK: Helpers

    private func detect(_ image: [UInt8]) -> ToolchainDetectionReport {
        GBToolsIDDetector().detect(image: Data(image))
    }

    private func blankImage() -> [UInt8] {
        [UInt8](repeating: 0, count: 0x8000)
    }

    private func plant(_ image: inout [UInt8], _ offset: Int, _ bytes: [UInt8]) {
        image.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
    }

    /// The fixed-address crt0 signatures sig_gbdk.c walks to reach "2020.4.3.0+".
    private func plantGBDK430(_ image: inout [UInt8]) {
        plant(&image, D.sig_gbdk_0x20_at, D.sig_gbdk_0x20_GBDK_2020_401_plus_0x20.bytes)
        plant(&image, D.sig_gbdk_0x28_at, D.sig_gbdk_0x20_GBDK_2020_401_plus_0x28.bytes)
        plant(&image, D.sig_gbdk_0x30_at, D.sig_gbdk_0x30_GBDK_2020_401_plus.bytes)
        plant(&image, D.sig_gbdk_0x157_GBDK_2020_405_plus_at, D.sig_gbdk_0x157_GBDK_2020_405_plus.bytes)
        plant(&image, D.sig_gbdk_clear_WRAM_tail_GBDK_2020_420_at, D.sig_gbdk_clear_WRAM_tail_GBDK_2020_420.bytes)
        plant(&image, D.sig_gbdk_clear_WRAM_tail_GBDK_2020_430_plus_at, D.sig_gbdk_clear_WRAM_tail_GBDK_2020_430_plus.bytes)
    }
}
