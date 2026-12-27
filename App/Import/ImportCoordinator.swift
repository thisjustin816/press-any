import EmulatorApplication
import EmulatorDomain
import Foundation
import Importing
import UniformTypeIdentifiers

@MainActor
final class ImportCoordinator {
    let analyzer: ROMImportAnalyzer
    let committer: ImportCommitter
    private let assetStore: any AssetStore

    init(analyzer: ROMImportAnalyzer, committer: ImportCommitter, assetStore: any AssetStore) {
        self.analyzer = analyzer
        self.committer = committer
        self.assetStore = assetStore
    }

    func analyzeROM(at url: URL, targetGameID: UUID? = nil) throws -> ROMImportAnalysis {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try analyzer.analyzeROM(at: url, targetGameID: targetGameID)
    }

    func discard(_ analysis: ROMImportAnalysis) {
        try? assetStore.removeIfExists(analysis.stagedURL.deletingLastPathComponent())
    }
}

extension AppContainer {
    /// Import Review for an analyzed ROM, against the library as it is now.
    func importReview(of analysis: ROMImportAnalysis, variableMapURL: URL? = nil) throws -> ImportReviewViewModel {
        ImportReviewViewModel(
            analysis: analysis,
            games: try repositories.games.fetchGames(),
            coordinator: ImportCoordinator(analyzer: importAnalyzer, committer: importCommitter, assetStore: fileStore),
            existingBuilds: { self.builds(in: $0) },
            artworkURL: { self.artworkURL(for: $0) },
            setArtwork: { _ = try self.gameArtwork.set(gameID: $0, imageData: $1, fileExtension: $2) },
            fetchArtwork: fetchArtworkAfterImport,
            proposeArtwork: proposeImportArtwork,
            applyArtworkProposal: applyImportArtworkProposal,
            variableMapURL: variableMapURL,
            attachVariableMap: { _ = try self.attachVariableMap.execute(buildID: $0, sourceURL: $1) },
            knownDumps: knownDumps,
            releasePreference: (try? ReleasePreferenceStore(store: repositories.settings).load()) ?? ReleasePreference()
        )
    }
}

extension UTType {
    static let gameBoyROM = UTType(importedAs: "com.thisjustin816.emulator.rom.gb", conformingTo: .data)
    static let gameBoyColorROM = UTType(importedAs: "com.thisjustin816.emulator.rom.gbc", conformingTo: .data)
    static let gameBoyAdvanceROM = UTType(importedAs: "com.thisjustin816.emulator.rom.gba", conformingTo: .data)
    static let gameBoySave = UTType(importedAs: "com.thisjustin816.emulator.save", conformingTo: .data)
    static let ipsPatch = UTType(importedAs: "com.thisjustin816.emulator.patch.ips", conformingTo: .data)
    static let bpsPatch = UTType(importedAs: "com.thisjustin816.emulator.patch.bps", conformingTo: .data)
    static let upsPatch = UTType(importedAs: "com.thisjustin816.emulator.patch.ups", conformingTo: .data)

    static let sharedRecording = UTType(exportedAs: "com.thisjustin816.emulator.recording", conformingTo: .data)

    /// What the file picker accepts. Another installed app can export its own type for an
    /// extension, and Files then labels the file with that type instead, so the type the system
    /// resolves for each extension is accepted too.
    static let romFileTypes = withResolvedTypes([.gameBoyROM, .gameBoyColorROM], extensions: ["gb", "gbc"])
    static let patchFileTypes = withResolvedTypes([.ipsPatch, .bpsPatch, .upsPatch], extensions: ["ips", "bps", "ups"])
    /// Battery saves: `.sav`, and `.srm` as RetroArch names them.
    static let saveFileTypes = withResolvedTypes([.gameBoySave], extensions: ["sav", "srm"])
    static let gameBoyAdvanceFileTypes = withResolvedTypes([.gameBoyAdvanceROM], extensions: [GBAROMHeader.fileExtension])
    /// What Quick Play accepts.
    static var quickPlayFileTypes: [UTType] {
        romFileTypes + (GameBoyAdvancePlay.isOn ? gameBoyAdvanceFileTypes : [])
    }
    /// Everything Import Files accepts: ROMs, patches, saves, zips holding them, and shared
    /// recordings.
    static var importFileTypes: [UTType] {
        quickPlayFileTypes + patchFileTypes + saveFileTypes + withResolvedTypes([.zip], extensions: ["zip"]) + [.sharedRecording]
    }

    private static func withResolvedTypes(_ own: [UTType], extensions: [String]) -> [UTType] {
        var types = own
        for type in extensions.compactMap({ UTType(filenameExtension: $0) }) where !types.contains(type) {
            types.append(type)
        }
        return types
    }
}
