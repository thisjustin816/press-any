import EmulatorDomain
import Foundation
@testable import ToolchainDetection
import XCTest

final class GBAToolsDetectorTests: XCTestCase {
    private typealias Signatures = GBAToolSignatures

    func testStartupCodeIsReadWhereTheConsoleStarts() {
        for startup in Signatures.startups {
            let code = startup.bytes.map { $0 ?? 0x18 }
            // Straight after the header, and past a second jump, as devkitARM's multiboot header needs.
            for image in [rom(startup: code), rom(startup: code, secondJumpTo: 0xe0)] {
                XCTAssertEqual(names(image), [startup.tool.rawValue])
            }
            XCTAssertEqual(names(rom([(0x200, code)])), [], "\(startup.tool) elsewhere is data or another program")
        }
    }

    func testOnlyOneStartupMatches() {
        for startup in Signatures.startups {
            let matching = Signatures.startups.filter { fits($0.bytes, startup.bytes) }
            XCTAssertEqual(matching.map { $0.tool.rawValue }, [startup.tool.rawValue])
        }
    }

    func testEveryMarkNamesItsToolAndOnlyWhole() {
        for mark in Signatures.marks where !mark.needsVersion {
            let bytes = mark.bytes.map { $0 ?? 0 }
            XCTAssertTrue(names(rom([(0x301, bytes)])).contains(mark.tool.rawValue), mark.label)
            for index in [0, bytes.count / 2, bytes.count - 1] {
                var changed = bytes
                changed[index] ^= 0x15
                XCTAssertEqual(names(rom([(0x301, changed)])), [], mark.label)
            }
        }
    }

    func testNintendosLibrariesCountOnlyBesideItsSDK() {
        let save = [(0x200, Array("FLASH1M_V103\0".utf8)), (0x240, Array("SIIRTC_V001\0".utf8))]
        XCTAssertEqual(names(rom(save)), [], "homebrew copies these texts for emulators to read")
        let found = detect(rom(save + [(0x280, Array("RFU_V1026\0".utf8)), (0x300, Array("Sio32ID_030820\0".utf8))]))
        XCTAssertEqual(found.map(\.name), [
            "Nintendo SDK", "Nintendo Flash library", "Nintendo clock library", "Nintendo Wireless Adapter library",
        ])
        XCTAssertEqual(found.map(\.version), [nil, "V103", "V001", "V1026"])
        XCTAssertEqual(found.map(\.kind), [.toolchain, .library, .library, .library])
        XCTAssertEqual(names(rom([(0x200, Array("FLASH1M_Vnnn".utf8)), (0x300, Array("Sio32ID_030820".utf8))])), ["Nintendo SDK"])
    }

    func testVersionsAreReadFromTheTextsBesideAMark() {
        let cases: [(String, String, String?)] = [
            ("\u{0}21.11.0 DKA\u{0}", "Butano", "21.11.0"),
            ("registry/src/index/agb-0.25.0/src/no_game.rs", "agb", "0.25.0"),
            ("C:\\registry\\agb-0.23.1\\src\\lib.rs", "agb", "0.23.1"),
            ("vLinkCable/v8.0.5\u{0}", "gba-link-connection", "8.0.5"),
        ]
        for (text, name, version) in cases {
            let found = detect(rom([(0x200, Array(text.utf8))]))
            XCTAssertEqual(found.map(\.name), [name])
            XCTAssertEqual(found.first?.version, version)
        }
        for text in [" DKA\u{0}", "1. DKA\u{0}", "/agb-fixnum/src/", "/agb-0.25.0/lib", "/agb-1..2/src/", "LinkCable/vNext"] {
            XCTAssertEqual(names(rom([(0x200, Array(text.utf8))])), [], text)
        }
        XCTAssertEqual(names(Data("/agb-0.25.0".utf8)), [], "cut off at the end of the ROM")
        XCTAssertEqual(names(Data("1.2 DKA\u{0}".utf8)), ["Butano"], "at the very start")
    }

    func testBrokenImagesAreSafe() {
        XCTAssertEqual(detect(Data()), [])
        XCTAssertEqual(detect(Data([0xfe, 0xff, 0xff, 0xea])), [], "a jump to itself")
        XCTAssertEqual(detect(Data([0, 0, 0x80, 0xea])), [], "a jump to before the ROM")
        XCTAssertEqual(detect(Data([0xff, 0xff, 0x7f, 0xea])), [], "a jump past the ROM's end")
        let image = rom([(0x200, Array("MultiSioSync".utf8))])
        XCTAssertEqual(detect((Data([1]) + image)[1...]), detect(image), "a slice reads the same")
    }

    /// Whether some code matches both patterns.
    private func fits(_ first: [UInt8?], _ second: [UInt8?]) -> Bool {
        for (one, other) in zip(first, second) {
            if let one, let other, one != other { return false }
        }
        return true
    }

    private func detect(_ image: Data) -> [DetectedToolchainComponent] { GBAToolsDetector().detect(image: image).components }
    private func names(_ image: Data) -> [String] { detect(image).map(\.name) }

    /// A ROM that starts with a jump over its header, with `startup` where that leads.
    private func rom(startup: [UInt8] = [], secondJumpTo second: Int? = nil, _ parts: [(Int, [UInt8])] = []) -> Data {
        var image = Data(count: 0x400)
        func place(_ bytes: some Collection<UInt8>, at offset: Int) {
            image.replaceSubrange(offset..<offset + bytes.count, with: bytes)
        }
        func jump(from: Int, to: Int) { place([UInt8((to - from - 8) / 4), 0, 0, 0xea], at: from) }
        jump(from: 0, to: 0xc0)
        if let second { jump(from: 0xc0, to: second) }
        place(startup, at: second ?? 0xc0)
        for (offset, bytes) in parts { place(bytes, at: offset) }
        return image
    }

    private func rom(_ parts: [(Int, [UInt8])]) -> Data { rom(startup: [], secondJumpTo: nil, parts) }
}
