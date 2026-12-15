import EmulatorDomain
import Foundation
import XCTest

final class GBStudioSaveMigrationTests: XCTestCase {
    private let oldSignature: UInt32 = 0x1CB3_5DF7
    private let newSignature: UInt32 = 0xFBAF_DB18
    private let staleSignature: UInt32 = 0x2A31_ED59

    // MARK: Fixtures

    /// A 32 KiB save with one slot per listed bank: the signature, `values` as words from index
    /// 0, then `runtime` filling the rest of the bank. Other banks hold stale constant data.
    private func save(
        signature: UInt32,
        banks: [Int] = [0],
        values: [Int: UInt16],
        runtime: UInt8,
        stale: UInt32? = nil,
        blobLength: Int? = nil
    ) -> Data {
        var data = Data(repeating: 0xFF, count: GBStudioSaveMigration.saveSize)
        for bank in 0..<4 {
            let start = bank * GBStudioSaveMigration.bankSize
            let isSlot = banks.contains(bank)
            let sig = isSlot ? signature : (stale ?? 0xFFFF_FFFF)
            for offset in 0..<4 { data[start + offset] = UInt8((sig >> UInt32(8 * offset)) & 0xFF) }
            guard isSlot else { continue }
            for offset in 4..<GBStudioSaveMigration.bankSize { data[start + offset] = runtime }
            if let blobLength {
                data[start + 4] = UInt8(blobLength & 0xFF)
                data[start + 5] = UInt8(blobLength >> 8)
                // The three bytes the 4.3 engine writes before the variables.
                data[start + 6] = 0x00; data[start + 7] = 0x0E; data[start + 8] = 0x00
                for offset in 9..<(9 + GBStudioSaveMigration.bankSize / 8) { data[start + offset] = 0 }
            }
            let base = blobLength == nil ? 4 : 9
            for (index, value) in values {
                data[start + base + index * 2] = UInt8(value & 0xFF)
                data[start + base + 1 + index * 2] = UInt8(value >> 8)
            }
        }
        return data
    }

    private func word(_ data: Data, bank: Int = 0, index: Int, base: Int = 4) -> UInt16 {
        let offset = bank * GBStudioSaveMigration.bankSize + base + index * 2
        return UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
    }

    private func rom(containing signatures: [UInt32]) -> Data {
        var data = Data(repeating: 0xA5, count: 1024)
        for (position, signature) in signatures.enumerated() {
            for offset in 0..<4 { data[0x100 + position * 8 + offset] = UInt8((signature >> UInt32(8 * offset)) & 0xFF) }
        }
        return data
    }

    private func migrate(
        _ old: Data, _ donor: Data,
        oldVars: [String: Int], newVars: [String: Int]
    ) throws -> GBStudioSaveMigrationResult {
        try GBStudioSaveMigration.migrate(
            source: old, sourceSignature: oldSignature,
            destination: donor, destinationSignature: newSignature,
            sourceGlobals: GBStudioGlobals(indexByName: oldVars),
            destinationGlobals: GBStudioGlobals(indexByName: newVars)
        )
    }

    // MARK: Readability

    func testABuildReadsASaveOnlyWhenItsROMHoldsTheSavesSignature() {
        let old = save(signature: oldSignature, values: [:], runtime: 0x11)
        XCTAssertTrue(GBStudioSaveMigration.isReadable(save: old, by: rom(containing: [oldSignature])))
        XCTAssertFalse(GBStudioSaveMigration.isReadable(save: old, by: rom(containing: [newSignature])))
        XCTAssertFalse(GBStudioSaveMigration.isReadable(save: Data(repeating: 0xFF, count: GBStudioSaveMigration.saveSize),
                                                        by: rom(containing: [oldSignature])), "an empty save isn't one the build wrote")
    }

    // MARK: Variables

    func testTheReportNotesWhenBothBuildsNameACheckpointVariable() throws {
        let old = save(signature: oldSignature, values: [0: 10, 1: 5], runtime: 0x11)
        let donor = save(signature: newSignature, values: [0: 1, 1: 2], runtime: 0x22)
        let withCheckpoint = try migrate(old, donor, oldVars: ["VAR_COINS": 0, "VAR_CHECKPOINT": 1], newVars: ["VAR_COINS": 0, "VAR_CHECKPOINT": 1])
        XCTAssertTrue(withCheckpoint.report.carriedCheckpoint)
        XCTAssertEqual(word(withCheckpoint.save, index: 1), 5)
        let oldBuildHasNone = try migrate(old, donor, oldVars: ["VAR_COINS": 0], newVars: ["VAR_COINS": 0, "VAR_CHECKPOINT": 1])
        XCTAssertFalse(oldBuildHasNone.report.carriedCheckpoint)
        XCTAssertEqual(word(oldBuildHasNone.save, index: 1), 2, "a checkpoint only the new build has keeps the donor's value")
    }

    func testVariablesMoveByNameAndTheRuntimeStaysTheDonors() throws {
        let old = save(signature: oldSignature, values: [0: 10, 1: 20, 2: 30], runtime: 0x11)
        let donor = save(signature: newSignature, values: [0: 1, 1: 2, 2: 3, 3: 4], runtime: 0x22)
        let result = try migrate(
            old, donor,
            oldVars: ["VAR_COINS": 0, "VAR_HAS_KEY": 1, "VAR_GONE": 2],
            newVars: ["VAR_NEW": 0, "VAR_COINS": 1, "VAR_HAS_KEY": 2, "VAR_ADDED": 3]
        )

        XCTAssertEqual(word(result.save, index: 1), 10, "coins carried to their new index")
        XCTAssertEqual(word(result.save, index: 2), 20)
        XCTAssertEqual(word(result.save, index: 0), 1, "a variable only the new build has keeps the donor's value")
        XCTAssertEqual(word(result.save, index: 3), 4)
        XCTAssertEqual(Array(result.save.prefix(4)), Array(donor.prefix(4)), "the donor's signature survives")
        XCTAssertEqual(result.save[0x1000], 0x22, "runtime state after the variables is the donor's")
        XCTAssertEqual(result.report.droppedNames, ["VAR_GONE"])
        XCTAssertEqual(result.report.addedNames, ["VAR_ADDED", "VAR_NEW"])
        XCTAssertEqual(result.report.slots, [.init(bank: 0, migratedVariables: 2, skippedOutOfRange: 0, conflicting: 0)])
    }

    func testTheGBStudio43LayoutPutsVariablesAfterItsHeader() throws {
        let old = save(signature: oldSignature, values: [0: 0, 1: 3, 2: 1], runtime: 0x11, blobLength: 5325)
        let donor = save(signature: newSignature, values: [0: 0, 1: 0, 2: 0, 3: 7], runtime: 0x22, blobLength: 5325)
        let result = try migrate(
            old, donor,
            oldVars: ["VAR_EDITION": 0, "VAR_FIT_PARTS": 1, "VAR_GOT_PART_A": 2],
            newVars: ["VAR_EDITION": 0, "VAR_NEW": 1, "VAR_FIT_PARTS": 2, "VAR_GOT_PART_A": 3]
        )
        XCTAssertEqual(word(result.save, index: 2, base: 9), 3)
        XCTAssertEqual(word(result.save, index: 3, base: 9), 1)
        XCTAssertEqual(word(result.save, index: 1, base: 9), 0, "a new variable keeps the donor's value")
        XCTAssertEqual(Array(result.save[4..<9]), Array(donor[4..<9]), "the donor's header, length included, is kept")
        XCTAssertEqual(result.save[0x1000], 0x22)
    }

    func testAnOlderSaveWhoseFirstVariableLooksLikeA43LengthStaysTheOlderLayout() throws {
        // 5,325 in the first variable puts a plausible 4.3 blob length at bytes 4 and 5.
        let old = save(signature: oldSignature, values: [0: 5325, 1: 20], runtime: 0x11)
        let donor = save(signature: newSignature, values: [0: 1, 1: 2], runtime: 0x22)
        let result = try migrate(old, donor, oldVars: ["VAR_SCORE": 0, "VAR_COINS": 1], newVars: ["VAR_SCORE": 0, "VAR_COINS": 1])
        XCTAssertEqual(word(result.save, index: 0), 5325)
        XCTAssertEqual(word(result.save, index: 1), 20)
    }

    func testEverythingButTheNamedVariablesIsTheNewBuildsFirstBootSave() throws {
        let oldVars = ["VAR_EDITION": 0, "VAR_FIT_PARTS": 1, "VAR_GOT_PART_A": 2, "VAR_INTRO_SHOP": 5, "VAR_GONE": 6]
        let newVars = ["VAR_EDITION": 0, "VAR_NEW": 1, "VAR_FIT_PARTS": 2, "VAR_GOT_PART_A": 3, "VAR_INTRO_SHOP": 6]
        var old = save(signature: oldSignature, values: [1: 3, 2: 1, 5: 1, 6: 9], runtime: 0x11, blobLength: 5325)
        var donor = save(signature: newSignature, values: [:], runtime: 0x22, blobLength: 5325)
        // Runtime records that differ byte to byte between builds, as scenes, contexts and actors do.
        for offset in 9 + 768 * 2..<5325 {
            old[offset] = UInt8(truncatingIfNeeded: offset &* 3)
            donor[offset] = UInt8(truncatingIfNeeded: offset &* 5 &+ 1)
        }

        let result = try migrate(old, donor, oldVars: oldVars, newVars: newVars)

        // The only bytes that differ from the first-boot save are the carried variables' words.
        var expected = donor
        for (name, value) in ["VAR_FIT_PARTS": 3, "VAR_GOT_PART_A": 1, "VAR_INTRO_SHOP": 1] as [String: UInt16] {
            let offset = 9 + newVars[name]! * 2
            expected[offset] = UInt8(value & 0xFF)
            expected[offset + 1] = UInt8(value >> 8)
        }
        XCTAssertEqual(result.save, expected)
        let changed = (0..<result.save.count).filter { result.save[$0] != donor[$0] }
        XCTAssertEqual(Set(changed.map { ($0 - 9) / 2 }), [2, 3, 6], "only FIT_PARTS, GOT_PART_A and INTRO_SHOP changed")

        // The save is the new build's: its signature, size field and header, readable by its ROM and not the old one.
        XCTAssertEqual(Array(result.save[0..<9]), Array(donor[0..<9]))
        XCTAssertEqual(try GBStudioSaveMigration.signature(save: result.save, romImage: rom(containing: [newSignature])), newSignature)
        XCTAssertTrue(GBStudioSaveMigration.isReadable(save: result.save, by: rom(containing: [newSignature])))
        XCTAssertFalse(GBStudioSaveMigration.isReadable(save: result.save, by: rom(containing: [oldSignature])))
        XCTAssertEqual(result.report.droppedNames, ["VAR_GONE"])
        XCTAssertEqual(result.report.addedNames, ["VAR_NEW"])
    }

    func testSavesFromEnginesThatLayASlotOutDifferentlyAreRefused() throws {
        let sized = save(signature: oldSignature, values: [0: 1], runtime: 0, blobLength: 5325)
        let legacy = save(signature: newSignature, values: [0: 1], runtime: 0)
        let otherLength = save(signature: newSignature, values: [0: 1], runtime: 0, blobLength: 4000)
        let vars = GBStudioGlobals(indexByName: ["VAR_A": 0])
        for donor in [legacy, otherLength] {
            XCTAssertThrowsError(try GBStudioSaveMigration.migrate(
                source: sized, sourceSignature: oldSignature, destination: donor, destinationSignature: newSignature,
                sourceGlobals: vars, destinationGlobals: vars
            )) { XCTAssertEqual($0 as? GBStudioSaveMigrationError, .layoutMismatch) }
        }
    }

    func testNamesThatSwapIndicesDoNotOverwriteEachOther() throws {
        let old = save(signature: oldSignature, values: [0: 111, 1: 222], runtime: 0)
        let donor = save(signature: newSignature, values: [0: 0, 1: 0], runtime: 0)
        let result = try migrate(old, donor, oldVars: ["VAR_A": 0, "VAR_B": 1], newVars: ["VAR_A": 1, "VAR_B": 0])
        XCTAssertEqual(word(result.save, index: 1), 111)
        XCTAssertEqual(word(result.save, index: 0), 222)
    }

    func testNegativeAndHighWordsKeepTheirBytes() throws {
        let old = save(signature: oldSignature, values: [5: 0xFFFF, 6: 0x8001, 7: 0x0100], runtime: 0)
        let donor = save(signature: newSignature, values: [:], runtime: 0)
        let result = try migrate(old, donor, oldVars: ["VAR_X": 5, "VAR_Y": 6, "VAR_Z": 7], newVars: ["VAR_X": 9, "VAR_Y": 8, "VAR_Z": 7])
        XCTAssertEqual([word(result.save, index: 9), word(result.save, index: 8), word(result.save, index: 7)], [0xFFFF, 0x8001, 0x0100])
    }

    func testTwoNamesMeetingAtOneIndexWithDifferentValuesAreSkipped() throws {
        let old = save(signature: oldSignature, values: [0: 1, 1: 2], runtime: 0)
        let donor = save(signature: newSignature, values: [4: 99], runtime: 0)
        let result = try migrate(old, donor, oldVars: ["VAR_A": 0, "VAR_B": 1], newVars: ["VAR_A": 4, "VAR_B": 4])
        XCTAssertEqual(word(result.save, index: 4), 99, "neither value wins")
        XCTAssertEqual(result.report.slots.first?.conflicting, 1)
    }

    func testIndicesOutsideScriptMemoryAreSkippedNotWrittenPastTheBank() throws {
        let old = save(signature: oldSignature, values: [0: 7], runtime: 0)
        let donor = save(signature: newSignature, values: [:], runtime: 0)
        let result = try migrate(old, donor, oldVars: ["VAR_A": 0, "VAR_B": 5000], newVars: ["VAR_A": 1, "VAR_B": 2])
        XCTAssertEqual(word(result.save, index: 1), 7)
        XCTAssertEqual(result.report.slots.first?.skippedOutOfRange, 1)
        XCTAssertEqual(result.save.count, GBStudioSaveMigration.saveSize)
    }

    // MARK: Slots

    func testOnlySlotsTheOldBuildWroteAreCarriedAndStaleBanksAreLeftAlone() throws {
        let old = save(signature: oldSignature, banks: [0, 2], values: [0: 5], runtime: 0, stale: staleSignature)
        let donor = save(signature: newSignature, banks: [0, 2], values: [0: 1], runtime: 0x33, stale: staleSignature)
        let result = try migrate(old, donor, oldVars: ["VAR_A": 0], newVars: ["VAR_A": 0])
        XCTAssertEqual(result.report.slots.map(\.bank), [0, 2])
        XCTAssertEqual(word(result.save, bank: 0, index: 0), 5)
        XCTAssertEqual(word(result.save, bank: 2, index: 0), 5)
        let staleBank = GBStudioSaveMigration.bankSize
        XCTAssertEqual(result.save[staleBank..<staleBank + GBStudioSaveMigration.bankSize], donor[staleBank..<staleBank + GBStudioSaveMigration.bankSize])
    }

    func testASlotTheDonorLacksIsReportedAndLeftBehind() throws {
        let old = save(signature: oldSignature, banks: [0, 1], values: [0: 5], runtime: 0)
        let donor = save(signature: newSignature, banks: [0], values: [0: 1], runtime: 0)
        let result = try migrate(old, donor, oldVars: ["VAR_A": 0], newVars: ["VAR_A": 0])
        XCTAssertEqual(result.report.orphanedSourceBanks, [1])
        XCTAssertEqual(result.report.slots.map(\.bank), [0])
    }

    func testNoSlotInCommonMovesNothingAndSaysSo() {
        let old = save(signature: oldSignature, banks: [1, 2], values: [0: 5], runtime: 0)
        let donor = save(signature: newSignature, banks: [0], values: [0: 1], runtime: 0)
        XCTAssertThrowsError(try migrate(old, donor, oldVars: ["VAR_A": 0], newVars: ["VAR_A": 0])) {
            XCTAssertEqual($0 as? GBStudioSaveMigrationError, .noCommonSlots)
        }
    }

    func testADonorSlotWithNoOldCounterpartIsUntouched() throws {
        let old = save(signature: oldSignature, banks: [0], values: [0: 5], runtime: 0)
        let donor = save(signature: newSignature, banks: [0, 1], values: [0: 1], runtime: 0x44)
        let result = try migrate(old, donor, oldVars: ["VAR_A": 0], newVars: ["VAR_A": 0])
        let bank1 = GBStudioSaveMigration.bankSize
        XCTAssertEqual(result.save[bank1..<bank1 + GBStudioSaveMigration.bankSize], donor[bank1..<bank1 + GBStudioSaveMigration.bankSize])
    }

    // MARK: Refusals

    func testRefusesWhatItCannotCarrySafely() throws {
        let old = save(signature: oldSignature, values: [0: 1], runtime: 0)
        let donor = save(signature: newSignature, values: [0: 1], runtime: 0)
        let vars = GBStudioGlobals(indexByName: ["VAR_A": 0])
        func attempt(_ source: Data, _ destination: Data, _ sourceSignature: UInt32, _ destinationSignature: UInt32) throws {
            _ = try GBStudioSaveMigration.migrate(
                source: source, sourceSignature: sourceSignature, destination: destination,
                destinationSignature: destinationSignature, sourceGlobals: vars, destinationGlobals: vars
            )
        }
        XCTAssertThrowsError(try attempt(old.dropLast(), donor, oldSignature, newSignature)) {
            XCTAssertEqual($0 as? GBStudioSaveMigrationError, .unexpectedSaveSize)
        }
        XCTAssertThrowsError(try attempt(old, donor, oldSignature, oldSignature)) {
            XCTAssertEqual($0 as? GBStudioSaveMigrationError, .signaturesMatch)
        }
        XCTAssertThrowsError(try attempt(old, donor, 0x1234_5678, newSignature)) {
            XCTAssertEqual($0 as? GBStudioSaveMigrationError, .noSourceSlots)
        }
        XCTAssertThrowsError(try attempt(old, old, oldSignature, newSignature)) {
            XCTAssertEqual($0 as? GBStudioSaveMigrationError, .noDestinationSlots)
        }
        var packed = donor
        let second = 0x1800
        for offset in 0..<4 { packed[second + offset] = donor[offset] }
        XCTAssertThrowsError(try attempt(old, packed, oldSignature, newSignature)) {
            XCTAssertEqual($0 as? GBStudioSaveMigrationError, .unsupportedSlotLayout)
        }
    }

    func testTheInputsAreNeverChanged() throws {
        let old = save(signature: oldSignature, values: [0: 5], runtime: 0x11)
        let donor = save(signature: newSignature, values: [0: 1], runtime: 0x22)
        let oldCopy = old, donorCopy = donor
        _ = try migrate(old, donor, oldVars: ["VAR_A": 0], newVars: ["VAR_A": 0])
        XCTAssertEqual(old, oldCopy)
        XCTAssertEqual(donor, donorCopy)
    }

    // MARK: Signatures

    func testTheBuildsSignatureIsTheCandidateItsROMContains() throws {
        let data = save(signature: oldSignature, values: [:], runtime: 0, stale: staleSignature)
        XCTAssertEqual(GBStudioSaveMigration.candidateSignatures(in: data), [oldSignature, staleSignature])
        XCTAssertEqual(try GBStudioSaveMigration.signature(save: data, romImage: rom(containing: [oldSignature])), oldSignature)
        XCTAssertThrowsError(try GBStudioSaveMigration.signature(save: data, romImage: rom(containing: []))) {
            XCTAssertEqual($0 as? GBStudioSaveMigrationError, .noSourceSlots)
        }
        XCTAssertThrowsError(try GBStudioSaveMigration.signature(save: data, romImage: rom(containing: [oldSignature, staleSignature]))) {
            XCTAssertEqual($0 as? GBStudioSaveMigrationError, .ambiguousSourceSignature([oldSignature, staleSignature]))
        }
    }

    func testErasedAndEmptyBanksAreNotCandidates() {
        let empty = Data(repeating: 0, count: GBStudioSaveMigration.saveSize)
        let erased = Data(repeating: 0xFF, count: GBStudioSaveMigration.saveSize)
        XCTAssertEqual(GBStudioSaveMigration.candidateSignatures(in: empty), [])
        XCTAssertEqual(GBStudioSaveMigration.candidateSignatures(in: erased), [])
    }

    // MARK: Globals

    func testParsesVariablesAndIgnoresEverythingElse() throws {
        let globals = try GBStudioGlobals(parsing: """
        VAR_HAS_KEY = 0
        VAR_LIVES = 1
        MAX_GLOBAL_VARS = 2
        STATE_LIT = 29
        CONST_SOLO = 0
        """)
        XCTAssertEqual(globals.indexByName, ["VAR_HAS_KEY": 0, "VAR_LIVES": 1])
        XCTAssertThrowsError(try GBStudioGlobals(parsing: "MAX_GLOBAL_VARS = 0\n")) {
            XCTAssertEqual($0 as? GBStudioGlobals.ParseError, .noVariables)
        }
        XCTAssertThrowsError(try GBStudioGlobals(parsing: "VAR_A = 0\nVAR_A = 1\n")) {
            XCTAssertEqual($0 as? GBStudioGlobals.ParseError, .conflictingDefinition(name: "VAR_A"))
        }
        XCTAssertEqual(try GBStudioGlobals(parsing: "VAR_A = 0\nVAR_A = 0\n").indexByName, ["VAR_A": 0], "a repeated identical line is harmless")
    }
}
