import Foundation

/// The marks `GBAToolsDetector` looks for. The code was read from each tool's own source, assembled
/// with GCC, and the texts from the source or from games built with the tool. `docs/product.md` names
/// the sources.
enum GBAToolSignatures {
    typealias Tool = GBAToolsDetector.Tool

    struct Startup {
        let tool: Tool
        let bytes: [UInt8?]
    }

    struct Mark {
        let tool: Tool
        /// How the report names the match.
        let label: String
        let bytes: [UInt8?]
        let version: GBAToolsDetector.VersionPlace
        /// The mark counts only with a version beside it.
        let needsVersion: Bool

        static func text(
            _ tool: Tool, _ text: String, version: GBAToolsDetector.VersionPlace = .none, needsVersion: Bool = false
        ) -> Mark {
            Mark(tool: tool, label: text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)),
                 bytes: Array(text.utf8), version: version, needsVersion: needsVersion)
        }

        static func code(_ tool: Tool, _ function: String, _ hex: String) -> Mark {
            Mark(tool: tool, label: function, bytes: GBAToolSignatures.bytes(hex), version: .none, needsVersion: false)
        }
    }

    /// Startup code, compared only where the console starts running a ROM. Pairs of ?? are the parts
    /// that change with a game's size and layout.
    static let startups = ([
        (.nintendoSDK, "1200a0e3 00f029e1 ????9fe5 1f00a0e3 00f029e1 ????9fe5 ????9fe5 ??00???? 000081e5 ????9fe5 0fe0a0e1 11ff2fe1"),
        (.devkitARM, "0103a0e3 080280e5 1200a0e3 00f029e1 ????9fe5 1f00a0e3 00f029e1 ????9fe5 01008fe2 10ff2fe1 ??484001"),
        (.zigGBA, "0103a0e3 080280e5 1200a0e3 00f029e1 ????9fe5 1f00a0e3 00f029e1 ????9fe5 ????9fe5 10ff2fe1"),
        (.libugba, "0103a0e3 0010a0e3 081280e5 1200a0e3 00f029e1 ????9fe5 1f00a0e3 00f029e1 ????9fe5 01008fe2 10ff2fe1"),
        (.agb, "????9fe5 ????9fe5 000081e5 ????9fe5 ????9fe5 ????9fe5 00000bef ????9fe5 ????9fe5 0020a0e3"),
        (.gbaCrate, "01c3a0e3 810f8ce2 ????9fe5 b010c0e1 ????9fe5 000054e3"),
    ] as [(Tool, String)]).map { Startup(tool: $0.0, bytes: bytes($0.1)) }

    static let marks: [Mark] = [
        .text(.nintendoSDK, "MultiSioSync"),
        .text(.nintendoSDK, "MultiSio4Sio32Load"),
        .text(.nintendoSDK, "Sio32MultiLoad"),
        .text(.nintendoSDK, "Sio32ID_"),
        .text(.nintendoSDK, "RFU-MBOOT"),
        .text(.nintendoLinkCable, "MultiSioSync"),
        .text(.nintendoLinkCable, "MultiSio4Sio32Load"),
        .text(.nintendoLinkCable, "Sio32MultiLoad"),
        .text(.nintendoWireless, "RFU_V", version: .digits, needsVersion: true),
        .text(.nintendoWireless, "RFU-MBOOT"),
        .text(.nintendoEEPROM, "EEPROM_V", version: .digits, needsVersion: true),
        .text(.nintendoFlash, "FLASH_V", version: .digits, needsVersion: true),
        .text(.nintendoFlash, "FLASH512_V", version: .digits, needsVersion: true),
        .text(.nintendoFlash, "FLASH1M_V", version: .digits, needsVersion: true),
        .text(.nintendoSRAM, "SRAM_V", version: .digits, needsVersion: true),
        .text(.nintendoSRAM, "SRAM_F_V", version: .digits, needsVersion: true),
        .text(.nintendoClock, "SIIRTC_V", version: .digits, needsVersion: true),
        // GCC's division routines: the ones in Nintendo's compiler, and the ones GCC has now.
        .code(.gcc, "__udivsi3", "002934d0 01230022 10b48842 2cd30124 2407a142 04d28142"),
        .code(.gcc, "__divsi3", "002941d0 10b4041c 4c40a446 01230022 002900d5 49420028"),
        .code(.gcc, "__udivsi3", "012051e2 1eff2f01 3600003a 010050e1 2200009a 020011e1 2300000a"),
        .code(.gcc, "__divsi3", "000051e3 4300000a 01c020e0 00106142 012051e2 2700000a 0030b0e1"),
        .code(.libtonc, "isr_master", "0103a0e3 00c2b0e5 2c280ce0 b220c0e1 083210e5 023083e1 083200e5"),
        .code(.libtonc, "memcpy32", "07c002e2 a221b0e1 0500000a f0072de9 f807b1e8 f807a0e8 012052e2"),
        .code(.libgba, "IntrMain", "0133a0e3 002293e5 081293e5 083283e5 00004fe1 0b402de9 221802e0 b82053e1"),
        .code(.libseven, "isrDefault", "0113a0e3 0002b1e5 200800e0 002060e2 020000e0 b200c1e1 082231e5"),
        // Butano names its own source files in the checks a finished game keeps.
        .text(.butano, "bn_core.cpp\0"),
        .text(.butano, "bn_sprites_manager.cpp\0"),
        .text(.butano, "bn_display_manager.cpp\0"),
        .text(.butano, "bn_sprite_tiles_manager.cpp\0"),
        .text(.butano, " DKA\0", version: .dottedBefore, needsVersion: true),
        .text(.butano, " WT\0", version: .dottedBefore, needsVersion: true),
        // Rust keeps the paths of the source files its panics name.
        .text(.agb, "/agb-", version: .dotted(then: "/src/"), needsVersion: true),
        .text(.agb, "\\agb-", version: .dotted(then: "\\src\\"), needsVersion: true),
        .text(.rust, "/library/core/src/"),
        .text(.rust, "/library/alloc/src/"),
        .text(.rust, "\\library\\core\\src\\"),
        // Nim's failed checks give the file and line, as in "@world.nim(124, 12)".
        .text(.nim, ".nim("),
        .text(.pocketNES, "PocketNES"),
        .text(.goombaColor, "Goomba Color"),
        .text(.gbfs, "PinEightGBFS\r\n\u{1a}\n"),
    ] + ["LinkCable", "LinkUniversal", "LinkWireless", "LinkRawCable", "LinkRawWireless", "LinkSPI", "LinkCube", "LinkGPIO"].map {
        Mark.text(.linkConnection, "\($0)/v", version: .dotted(then: "\0"), needsVersion: true)
    }

    private static func bytes(_ hex: String) -> [UInt8?] {
        let digits = Array(hex.filter { $0 != " " })
        return stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0..<$0 + 2]), radix: 16) }
    }
}
