import Foundation

/// The named global variables of one GB Studio build, read from its `game_globals.i` (or
/// `globals.i` in older projects): `VAR_NAME = index` lines.
public struct GBStudioGlobals: Equatable, Sendable {
    public enum ParseError: Error, Equatable {
        /// The file has no `VAR_` entries, so it can't map anything.
        case noVariables
        /// One name is defined twice with different indices.
        case conflictingDefinition(name: String)
    }

    /// Word count of the engine's `script_memory`, which holds the global variables first. A
    /// variable index at or past it can't be in a save.
    public static let scriptMemoryWordCount = 768

    /// Variable name to its index in `script_memory`.
    public let indexByName: [String: Int]

    public init(indexByName: [String: Int]) {
        self.indexByName = indexByName
    }

    public init(parsing text: String) throws {
        var map: [String: Int] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[0].hasPrefix("VAR_"),
                  parts[0].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }),
                  let index = Int(parts[1])
            else { continue }
            if let existing = map[parts[0]], existing != index {
                throw ParseError.conflictingDefinition(name: parts[0])
            }
            map[parts[0]] = index
        }
        guard !map.isEmpty else { throw ParseError.noVariables }
        self.indexByName = map
    }
}

/// What a GB Studio save migration did, for the report shown to the player.
public struct GBStudioSaveMigrationReport: Equatable, Sendable {
    public struct Slot: Equatable, Sendable {
        /// The SRAM bank the slot sits in.
        public let bank: Int
        public let migratedVariables: Int
        /// Matched by name, but an index lies outside `script_memory` so nothing was copied.
        public let skippedOutOfRange: Int
        /// Two names the old build kept apart that the new build points at one index with
        /// different values; neither was copied.
        public let conflicting: Int

        public init(bank: Int, migratedVariables: Int, skippedOutOfRange: Int, conflicting: Int) {
            self.bank = bank
            self.migratedVariables = migratedVariables
            self.skippedOutOfRange = skippedOutOfRange
            self.conflicting = conflicting
        }
    }

    public let sourceSignature: UInt32
    public let destinationSignature: UInt32
    public let slots: [Slot]
    /// Source slots with no matching slot in the destination save, so their progress stayed
    /// behind.
    public let orphanedSourceBanks: [Int]
    /// Names only the old build has; their values are dropped.
    public let droppedNames: [String]
    /// Names only the new build has; they keep the destination save's values.
    public let addedNames: [String]
    /// True when both builds name a `VAR_CHECKPOINT` variable, so the game can put the player back
    /// where the old save left them. A game opts in by keeping its place in that variable.
    public let carriedCheckpoint: Bool

    public init(
        sourceSignature: UInt32,
        destinationSignature: UInt32,
        slots: [Slot],
        orphanedSourceBanks: [Int],
        droppedNames: [String],
        addedNames: [String],
        carriedCheckpoint: Bool = false
    ) {
        self.sourceSignature = sourceSignature
        self.destinationSignature = destinationSignature
        self.slots = slots
        self.orphanedSourceBanks = orphanedSourceBanks
        self.droppedNames = droppedNames
        self.addedNames = addedNames
        self.carriedCheckpoint = carriedCheckpoint
    }
}

public struct GBStudioSaveMigrationResult: Equatable, Sendable {
    public let save: Data
    public let report: GBStudioSaveMigrationReport

    public init(save: Data, report: GBStudioSaveMigrationReport) {
        self.save = save
        self.report = report
    }
}

public enum GBStudioSaveMigrationError: Error, Equatable {
    /// Saves are 32 KiB, and both must be the same size.
    case unexpectedSaveSize
    /// The old save has no slot carrying a signature that belongs to the old build.
    case noSourceSlots
    /// More than one signature in the old save could belong to the old build; pass it in.
    case ambiguousSourceSignature([UInt32])
    /// The destination save has no slot, so it can't say what the new build's runtime looks like.
    case noDestinationSlots
    /// The old save and the new build's first save have no slot in common, so no progress can move.
    case noCommonSlots
    /// Both builds sign their saves the same way, so the old save already loads.
    case signaturesMatch
    /// A signature appears away from a bank start, which is how a build that packs several
    /// slots into one bank lays them out. Only one slot per bank is understood.
    case unsupportedSlotLayout
    /// The two saves were written by engines that lay a slot out differently, so a variable's
    /// position in one isn't its position in the other.
    case layoutMismatch
}

/// Carries the global variables of a GB Studio battery save from one build into a save the new
/// build wrote, matching variables by name.
///
/// GB Studio's `data_save` writes each slot as a build-specific 4-byte `save_signature`, then a
/// raw memory dump (4.3 builds put a 5-byte header, starting with the blob's length, between the
/// signature and the dump; see `variableOffset`): `script_memory` first (the globals, 16-bit little-endian words indexed by
/// variable), then script contexts, the current scene, actors and other runtime state that hold
/// addresses of the build that wrote them. The engine rejects a slot whose signature isn't its
/// own. So the old runtime state can't move; the new build's own save (the donor) supplies a
/// signature and runtime state it can load, and only the named variables come from the old save.
public enum GBStudioSaveMigration {
    public static let bankSize = 0x2000
    /// `SRAM_BANKS_TO_SAVE` in the engine: banks that can hold a slot.
    public static let slotBankCount = 3
    public static let saveSize = 0x8000
    private static let signatureSize = 4
    private static let wordSize = 2
    /// Byte offset of the first variable in a slot: right after the signature in the layout GB
    /// Studio 4.1 and 4.2 write, and after a 5-byte header in the 4.3 layout.
    private static let legacyVariableOffset = 4
    private static let sizedVariableOffset = 9
    /// `script_memory` is 768 heap words and 16 context stacks of 64 words, so a blob's length
    /// field is never below this plus the header.
    private static let scriptMemoryByteCount = 3584
    private static let erased: Set<UInt32> = [0, 0xFFFF_FFFF]

    /// The little-endian signature at the start of a bank, or nil past the end of the save.
    public static func signature(in save: Data, bank: Int) -> UInt32? {
        let start = save.startIndex + bank * bankSize
        guard bank >= 0, start + signatureSize <= save.endIndex else { return nil }
        return (0..<signatureSize).reduce(UInt32(0)) { $0 | UInt32(save[start + $1]) << UInt32(8 * $1) }
    }

    /// The signature a build wrote its slots with. A save also holds data left by other builds,
    /// so the candidates are the bank-start signatures, narrowed to those that appear in that
    /// build's ROM, where the engine keeps its `save_signature`.
    public static func signature(save: Data, romImage: Data) throws -> UInt32 {
        let candidates = candidateSignatures(in: save)
        let inROM = candidates.filter { containsLittleEndian($0, in: romImage) }
        if inROM.count == 1 { return inROM[0] }
        if inROM.isEmpty { throw GBStudioSaveMigrationError.noSourceSlots }
        throw GBStudioSaveMigrationError.ambiguousSourceSignature(inROM)
    }

    /// Whether a build whose ROM is `romImage` would accept `save`: one of its slots carries a
    /// signature that appears in that ROM. A save written by another build is turned away by the
    /// engine, which then starts the game as if it had no save.
    public static func isReadable(save: Data, by romImage: Data) -> Bool {
        (try? signature(save: save, romImage: romImage)) != nil
    }

    public static func candidateSignatures(in save: Data) -> [UInt32] {
        var seen: [UInt32] = []
        for bank in 0..<slotBankCount {
            guard let value = signature(in: save, bank: bank), !erased.contains(value), !seen.contains(value) else { continue }
            seen.append(value)
        }
        return seen
    }

    /// Where a slot's variables start. The 4.3 layout follows the signature with the blob's
    /// 16-bit length, then each saved block's 16-bit size and 1-byte ID, and `script_memory` is
    /// the first block, ID 0. A slot counts as 4.3 only when all three agree, so the older
    /// layout's first variables would have to spell out that whole header to be mistaken for it.
    static func variableOffset(in save: Data, bank: Int) -> (offset: Int, blobLength: Int?) {
        let start = save.startIndex + bank * bankSize
        guard start + sizedVariableOffset <= save.endIndex else { return (legacyVariableOffset, nil) }
        let length = Int(save[start + 4]) | Int(save[start + 5]) << 8
        let firstBlock = Int(save[start + 6]) | Int(save[start + 7]) << 8
        if length >= sizedVariableOffset + scriptMemoryByteCount, length <= bankSize,
           firstBlock == scriptMemoryByteCount, save[start + 8] == 0 {
            return (sizedVariableOffset, length)
        }
        return (legacyVariableOffset, nil)
    }

    /// Banks whose first four bytes are `signature`.
    public static func slotBanks(in save: Data, signature value: UInt32) -> [Int] {
        (0..<slotBankCount).filter { signature(in: save, bank: $0) == value }
    }

    public static func migrate(
        source: Data,
        sourceSignature: UInt32,
        destination: Data,
        destinationSignature: UInt32,
        sourceGlobals: GBStudioGlobals,
        destinationGlobals: GBStudioGlobals
    ) throws -> GBStudioSaveMigrationResult {
        guard source.count == saveSize, destination.count == saveSize else { throw GBStudioSaveMigrationError.unexpectedSaveSize }
        let sourceBanks = slotBanks(in: source, signature: sourceSignature)
        guard !sourceBanks.isEmpty else { throw GBStudioSaveMigrationError.noSourceSlots }
        guard sourceSignature != destinationSignature else { throw GBStudioSaveMigrationError.signaturesMatch }
        let destinationBanks = slotBanks(in: destination, signature: destinationSignature)
        guard !destinationBanks.isEmpty else { throw GBStudioSaveMigrationError.noDestinationSlots }
        try requireOneSlotPerBank(source, signature: sourceSignature)
        try requireOneSlotPerBank(destination, signature: destinationSignature)

        let sourceLayout = variableOffset(in: source, bank: sourceBanks[0])
        let destinationLayout = variableOffset(in: destination, bank: destinationBanks[0])
        guard sourceLayout.offset == destinationLayout.offset, sourceLayout.blobLength == destinationLayout.blobLength else {
            throw GBStudioSaveMigrationError.layoutMismatch
        }
        let variableStart = sourceLayout.offset

        guard sourceBanks.contains(where: destinationBanks.contains) else { throw GBStudioSaveMigrationError.noCommonSlots }

        let common = Set(sourceGlobals.indexByName.keys).intersection(destinationGlobals.indexByName.keys)
        var output = destination
        var slots: [GBStudioSaveMigrationReport.Slot] = []
        for bank in sourceBanks where destinationBanks.contains(bank) {
            slots.append(carry(
                bank: bank, variableStart: variableStart, from: source, into: &output, names: common,
                sourceGlobals: sourceGlobals, destinationGlobals: destinationGlobals
            ))
        }
        return GBStudioSaveMigrationResult(
            save: output,
            report: GBStudioSaveMigrationReport(
                sourceSignature: sourceSignature,
                destinationSignature: destinationSignature,
                slots: slots,
                orphanedSourceBanks: sourceBanks.filter { !destinationBanks.contains($0) },
                droppedNames: Set(sourceGlobals.indexByName.keys).subtracting(common).sorted(),
                addedNames: Set(destinationGlobals.indexByName.keys).subtracting(common).sorted(),
                carriedCheckpoint: common.contains(Self.checkpointName)
            )
        )
    }

    /// The variable a game uses to remember where the player was, so a migrated save can resume there.
    static let checkpointName = "VAR_CHECKPOINT"

    // MARK: Internals

    /// Reads every value from `source` before writing any, so names that swap indices between
    /// builds can't overwrite each other.
    private static func carry(
        bank: Int,
        variableStart: Int,
        from source: Data,
        into output: inout Data,
        names: Set<String>,
        sourceGlobals: GBStudioGlobals,
        destinationGlobals: GBStudioGlobals
    ) -> GBStudioSaveMigrationReport.Slot {
        var planned: [Int: UInt16] = [:]
        var conflictingIndices = Set<Int>()
        var outOfRange = 0
        for name in names.sorted() {
            guard let from = sourceGlobals.indexByName[name], let to = destinationGlobals.indexByName[name] else { continue }
            guard (0..<GBStudioGlobals.scriptMemoryWordCount).contains(from), (0..<GBStudioGlobals.scriptMemoryWordCount).contains(to) else {
                outOfRange += 1
                continue
            }
            let value = word(in: source, bank: bank, variableStart: variableStart, index: from)
            if let existing = planned[to], existing != value { conflictingIndices.insert(to) }
            planned[to] = value
        }
        for index in conflictingIndices { planned[index] = nil }
        for (index, value) in planned {
            let offset = output.startIndex + bank * bankSize + variableStart + index * wordSize
            output[offset] = UInt8(value & 0xFF)
            output[offset + 1] = UInt8(value >> 8)
        }
        return GBStudioSaveMigrationReport.Slot(
            bank: bank, migratedVariables: planned.count, skippedOutOfRange: outOfRange, conflicting: conflictingIndices.count
        )
    }

    private static func word(in save: Data, bank: Int, variableStart: Int, index: Int) -> UInt16 {
        let offset = save.startIndex + bank * bankSize + variableStart + index * wordSize
        return UInt16(save[offset]) | UInt16(save[offset + 1]) << 8
    }

    /// A signature away from a bank start means slots are packed within a bank.
    private static func requireOneSlotPerBank(_ save: Data, signature value: UInt32) throws {
        let pattern = (0..<signatureSize).map { UInt8((value >> UInt32(8 * $0)) & 0xFF) }
        let limit = slotBankCount * bankSize
        var index = save.startIndex + 1
        while index + signatureSize <= save.startIndex + limit {
            if index % bankSize != 0, Array(save[index..<index + signatureSize]) == pattern {
                throw GBStudioSaveMigrationError.unsupportedSlotLayout
            }
            index += 1
        }
    }

    private static func containsLittleEndian(_ value: UInt32, in data: Data) -> Bool {
        let pattern = Data((0..<signatureSize).map { UInt8((value >> UInt32(8 * $0)) & 0xFF) })
        return data.range(of: pattern) != nil
    }
}
