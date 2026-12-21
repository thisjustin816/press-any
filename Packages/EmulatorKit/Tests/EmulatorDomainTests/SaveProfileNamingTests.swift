import EmulatorDomain
import Foundation
import XCTest

/// A save made from another one for a Build is named "<base> for <Build>", where the base is the
/// name its lineage started with.
final class SaveProfileNamingTests: XCTestCase {
    private var saves: [UUID: SaveProfile] = [:]

    private func save(
        _ name: String, copiedFrom: SaveProfile? = nil, pendingFrom: SaveProfile? = nil, migratedFrom: SaveProfile? = nil
    ) -> SaveProfile {
        let profile = SaveProfile(
            id: UUID(), gameID: UUID(), displayName: name, copiedFromProfileID: copiedFrom?.id,
            pendingMigrationFromProfileID: pendingFrom?.id, migratedFromProfileID: migratedFrom?.id,
            createdAt: .now, modifiedAt: .now
        )
        saves[profile.id] = profile
        return profile
    }

    private func build(_ name: String) -> Build {
        Build(
            id: UUID(), gameID: UUID(), system: .gameBoy, displayName: name, imageAssetID: UUID(),
            imageSHA256: String(repeating: "a", count: 64), sourceKind: .importedImage, createdAt: .now, modifiedAt: .now
        )
    }

    private func copyName(of source: SaveProfile, for buildName: String) -> String {
        SaveProfileNaming.copyName(of: source, for: build(buildName)) { self.saves[$0] }
    }

    func testASaveWithNoLineageIsNamedForTheBuild() {
        XCTAssertEqual(copyName(of: save("Main"), for: "B"), "Main for B")
    }

    func testACopyOfACopyIsNamedFromTheOriginalSave() {
        let main = save("Main")
        let forA = save("Main for A", copiedFrom: main)
        let forB = save("Main for B", copiedFrom: forA)
        XCTAssertEqual(copyName(of: forA, for: "B"), "Main for B")
        XCTAssertEqual(copyName(of: forB, for: "C"), "Main for C")
    }

    func testMigrationsAndCopiesMixInOneLineage() {
        let main = save("Main")
        let migrated = save("Main for 2026-12-17", migratedFrom: main)
        let pending = save("Main for 2026-12-18", pendingFrom: migrated)
        XCTAssertEqual(copyName(of: migrated, for: "2026-12-18"), "Main for 2026-12-18")
        XCTAssertEqual(copyName(of: pending, for: "2026-12-19"), "Main for 2026-12-19")
        let copied = save("Main for 2026-12-19", copiedFrom: pending)
        XCTAssertEqual(copyName(of: copied, for: "2026-12-20"), "Main for 2026-12-20")
    }

    func testTheMigrationSourceWinsOverTheCopySource() {
        let main = save("Main")
        let other = save("Other")
        let both = save("Main for A", copiedFrom: other, migratedFrom: main)
        XCTAssertEqual(copyName(of: both, for: "B"), "Main for B")
    }

    func testARenamedSaveKeepsThePlayersName() {
        let main = save("Main")
        let renamed = save("Boss Run", copiedFrom: main)
        let forB = save("Boss Run for B", copiedFrom: renamed)
        XCTAssertEqual(copyName(of: renamed, for: "B"), "Boss Run for B")
        XCTAssertEqual(copyName(of: forB, for: "C"), "Boss Run for C")
    }

    func testANameThatOnlyStartsLikeTheParentsIsKept() {
        let main = save("Main")
        XCTAssertEqual(copyName(of: save("Main Copy", copiedFrom: main), for: "B"), "Main Copy for B")
        XCTAssertEqual(copyName(of: save("Mainframe for A", copiedFrom: main), for: "B"), "Mainframe for A for B")
    }

    func testAMissingParentEndsTheWalk() {
        let gone = SaveProfile(id: UUID(), gameID: UUID(), displayName: "Main", createdAt: .now, modifiedAt: .now)
        let orphan = save("Main for A", copiedFrom: gone)
        XCTAssertEqual(copyName(of: orphan, for: "B"), "Main for A for B")
    }

    func testALineageLoopEndsTheWalk() {
        let first = SaveProfile(
            id: UUID(), gameID: UUID(), displayName: "Main", copiedFromProfileID: UUID(), createdAt: .now, modifiedAt: .now
        )
        let second = save("Main for A", copiedFrom: first)
        saves[first.id] = SaveProfile(
            id: first.id, gameID: first.gameID, displayName: "Main", copiedFromProfileID: second.id,
            createdAt: .now, modifiedAt: .now
        )
        XCTAssertEqual(copyName(of: second, for: "B"), "Main for B")
    }
}
