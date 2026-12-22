import EmulatorApplication
import Foundation
import Patching
import XCTest

final class UPSPatchApplierTests: XCTestCase {
    /// "ABC" to "AXC", encoded by hand: skip 1, change "B" by 0x1A, and end the block.
    private let patch = Data("UPS1".utf8) + Data([
        0x83, 0x83, 0x81, 0x1A, 0x00,
        0x48, 0x03, 0x83, 0xA3, 0x93, 0xF9, 0xAE, 0x13, 0xBB, 0x9B, 0xC1, 0x5F,
    ])

    func testAHandEncodedPatchApplies() throws {
        XCTAssertEqual(try UPSPatchApplier().apply(patch: patch, to: Data("ABC".utf8)), Data("AXC".utf8))
        let framed = Data([1, 2]) + patch + [3]
        XCTAssertEqual(
            try UPSPatchApplier().apply(patch: framed[2..<(2 + patch.count)], to: Data("--ABC".utf8)[2...]),
            Data("AXC".utf8), "slices"
        )
        XCTAssertEqual(
            try PatchStackApplier().apply(patch: patch, fileExtension: ".UPS", to: Data("ABC".utf8)), Data("AXC".utf8)
        )
    }

    func testAPatchMayGrowOrShortenTheROM() throws {
        let short = Data((0..<300).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        var long = short + Data((0..<700).map { UInt8(truncatingIfNeeded: $0 &* 13) })
        long[0] ^= 1
        long[299] ^= 0x80
        XCTAssertEqual(try UPSPatchApplier().apply(patch: ups(from: short, to: long), to: short), long)
        XCTAssertEqual(try UPSPatchApplier().apply(patch: ups(from: long, to: short), to: long), short)
        XCTAssertEqual(try UPSPatchApplier().apply(patch: ups(from: short, to: short), to: short), short)
    }

    func testAnotherROMIsRefusedUnlessAppliedAnyway() throws {
        let other = Data("ZBC".utf8)
        XCTAssertThrowsError(try UPSPatchApplier().apply(patch: patch, to: other)) {
            XCTAssertEqual($0 as? PatchError, .sourceMismatch(
                expectedSize: 3, actualSize: 3,
                expectedCRC32: CRC32.checksum(Data("ABC".utf8)), actualCRC32: CRC32.checksum(other)
            ))
        }
        XCTAssertEqual(try UPSPatchApplier().apply(patch: patch, to: other, ignoringBaseMismatch: true), Data("ZXC".utf8))
        XCTAssertEqual(try UPSPatchApplier().apply(patch: patch, to: Data("Z".utf8), ignoringBaseMismatch: true),
                       Data([0x5A, 0x1A, 0]))
    }

    func testDamagedAndCraftedPatchesAreRefused() {
        let source = Data("ABC".utf8)
        var damaged = patch
        damaged[7] ^= 0xFF
        XCTAssertThrowsError(try UPSPatchApplier().apply(patch: damaged, to: source, ignoringBaseMismatch: true)) {
            guard case .patchCRC32Mismatch = $0 as? PatchError else { return XCTFail("\($0)") }
        }
        func expect(_ body: [UInt8], targetSize: UInt64 = 3, _ expected: PatchError, line: UInt = #line) {
            let crafted = framed(source: source, target: source, targetSize: targetSize, body: body)
            XCTAssertThrowsError(try UPSPatchApplier().apply(patch: crafted, to: source), line: line) {
                XCTAssertEqual($0 as? PatchError, expected, line: line)
            }
        }
        expect([], targetSize: 1 << 40, .targetTooLarge(1 << 40))
        expect([0x81, 0x1A], .malformedPatch)
        expect([0x01], .malformedPatch)
        expect(number(UInt64(Int.max)) + [1, 1, 0], .malformedPatch)
        expect(number(1 << 40) + [1, 0] + number(UInt64(Int.max)) + [0], .malformedPatch)
        expect([0x81, 0x1A, 0x00], .targetCRC32Mismatch(
            expected: CRC32.checksum(source), actual: CRC32.checksum(Data("AXC".utf8))
        ))
        for data in [Data(), Data("UPS1".utf8), Data("BPS1".utf8) + patch.dropFirst(4)] {
            XCTAssertThrowsError(try UPSPatchApplier().apply(patch: data, to: source)) {
                XCTAssertEqual($0 as? PatchError, .malformedPatch)
            }
        }
    }

    func testThePatchNamesTheROMItWasMadeFor() {
        let expected = PatchBaseMatcher.expectedSource(of: patch)
        XCTAssertEqual(expected?.size, 3)
        XCTAssertEqual(expected?.crc32, CRC32.checksum(Data("ABC".utf8)))
    }

    /// The patch between two ROMs, written as the format's author describes it.
    private func ups(from source: Data, to target: Data) -> Data {
        let length = max(source.count, target.count)
        func difference(_ offset: Int) -> UInt8 {
            (offset < source.count ? source[offset] : 0) ^ (offset < target.count ? target[offset] : 0)
        }
        var body: [UInt8] = []
        var offset = 0, last = 0
        while offset < length {
            guard difference(offset) != 0 else { offset += 1; continue }
            body += number(UInt64(offset - last))
            while offset < length, difference(offset) != 0 {
                body.append(difference(offset))
                offset += 1
            }
            body.append(0)
            offset += 1
            last = offset
        }
        return framed(source: source, target: target, targetSize: UInt64(target.count), body: body)
    }

    private func framed(source: Data, target: Data, targetSize: UInt64, body: [UInt8]) -> Data {
        func littleEndian(_ value: UInt32) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
        var patch = Data("UPS1".utf8)
        patch.append(contentsOf: number(UInt64(source.count)))
        patch.append(contentsOf: number(targetSize))
        patch.append(contentsOf: body)
        patch.append(contentsOf: littleEndian(CRC32.checksum(source)))
        patch.append(contentsOf: littleEndian(CRC32.checksum(target)))
        patch.append(contentsOf: littleEndian(CRC32.checksum(patch)))
        return patch
    }

    private func number(_ value: UInt64) -> [UInt8] {
        var value = value
        var bytes: [UInt8] = []
        while value >> 7 != 0 {
            bytes.append(UInt8(value & 0x7F))
            value = (value >> 7) - 1
        }
        return bytes + [0x80 | UInt8(value)]
    }
}
