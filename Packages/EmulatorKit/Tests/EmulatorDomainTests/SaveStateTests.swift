import EmulatorDomain
import Foundation
import XCTest

final class SaveStateTests: XCTestCase {
    private let saved = Date(timeIntervalSince1970: 1_000)

    private func profile(hasSave: Bool = true) -> SaveProfile {
        SaveProfile(
            id: UUID(), gameID: UUID(), displayName: "Main", persistentSaveAssetID: hasSave ? UUID() : nil,
            createdAt: saved, modifiedAt: saved
        )
    }

    private func state(at date: Date, restoredFromBackup: Bool = false) -> SaveState {
        SaveState(
            id: UUID(), buildID: UUID(), saveProfileID: UUID(), core: .init(identifier: "test", version: "1"),
            stateSerializationVersion: "1", stateAssetID: UUID(), kind: .manual, playtimeSeconds: 0, createdAt: date,
            restoredFromBackup: restoredFromBackup
        )
    }

    func testAStateMadeBeforeTheSaveTakesItBack() {
        XCTAssertTrue(state(at: saved.addingTimeInterval(-1)).predatesSave(in: profile()))
        XCTAssertFalse(state(at: saved).predatesSave(in: profile()))
        XCTAssertFalse(state(at: saved.addingTimeInterval(1)).predatesSave(in: profile()))
    }

    func testAStateFromABackupCountsAsOlderThanAnySave() {
        let restored = state(at: saved.addingTimeInterval(1), restoredFromBackup: true)
        XCTAssertTrue(restored.predatesSave(in: profile()))
        XCTAssertFalse(restored.predatesSave(in: profile(hasSave: false)))
    }
}
