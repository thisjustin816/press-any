import EmulatorDomain
import Foundation
import Importing
import XCTest

final class ImportBatchTests: XCTestCase {
    private func rom(_ title: String, _ sha: String, system: GameSystem = .gameBoy, family: String? = nil,
                     new: Bool = true, separate: Bool = false) -> ImportBatchROM {
        ImportBatchROM(id: UUID(), sha256: sha, system: system, familyKey: family, title: title,
                       startsNewGame: new, staysSeparate: separate)
    }

    func testTwoVersionsOfOneGameMakeOneGame() {
        let first = rom("Moon Garden", "a"), other = rom("Pixel Pond", "b")
        let second = rom("moon garden", "c", system: .gameBoyColor), third = rom("Moon Garden", "d")
        let roles = ImportBatch.roles(of: [first, other, second, third])
        XCTAssertEqual(roles[first.id], .onItsOwn)
        XCTAssertEqual(roles[other.id], .onItsOwn)
        XCTAssertEqual(roles[second.id], .build(of: first.id))
        XCTAssertEqual(roles[third.id], .build(of: first.id), "every later version joins the first, not the one before")
    }

    func testKnownDumpsFollowTheirFamilyAndNotTheirTitle() {
        let world = rom("Moon Garden", "a", family: "Moon Garden (World)")
        let japan = rom("Tsuki no Niwa", "b", family: "Moon Garden (World)")
        let namesake = rom("Moon Garden", "c", family: "Moon Garden (Japan)")
        let hack = rom("Moon Garden", "d")
        let roles = ImportBatch.roles(of: [world, japan, namesake, hack])
        XCTAssertEqual(roles[japan.id], .build(of: world.id))
        XCTAssertEqual(roles[namesake.id], .onItsOwn, "No-Intro says these are two games")
        XCTAssertEqual(roles[hack.id], .build(of: world.id), "an unknown ROM has only its title")
    }

    func testTheSameBytesAreImportedOnce() {
        let first = rom("Moon Garden", "a"), copy = rom("Moon Garden copy", "a")
        let owned = rom("Pixel Pond", "b", new: false), ownedCopy = rom("Pixel Pond", "b", new: false)
        let roles = ImportBatch.roles(of: [first, copy, owned, ownedCopy])
        XCTAssertEqual(roles[copy.id], .sameFile(as: first.id))
        XCTAssertEqual(roles[owned.id], .onItsOwn)
        XCTAssertEqual(roles[ownedCopy.id], .sameFile(as: owned.id))
    }

    func testUnrelatedROMsStayApart() {
        let game = rom("Game", "a"), otherGame = rom("game", "b")
        let colors = rom("Moon Garden", "c", system: .gameBoyColor), advance = rom("Moon Garden", "d", system: .gameBoyAdvance)
        let separate = rom("Moon Garden", "e", separate: true), joining = rom("Moon Garden", "f", new: false)
        let roles = ImportBatch.roles(of: [game, otherGame, colors, advance, separate, joining])
        XCTAssertEqual(Set(roles.count == 6 ? roles.values.map { $0 == .onItsOwn } : [false]), [true],
                       "a generic name, another console, the player's choice and a Game in the library each stand alone")
    }

    func testASaveGoesWithTheROMItIsNamedAfter() {
        let red = UUID(), blue = UUID(), blueCopy = UUID()
        let redSave = UUID(), blueSave = UUID(), stray = UUID()
        let owners = ImportBatch.ownerIDs(
            ofSaves: [(redSave, "red.SAV"), (blueSave, "Blue.srm"), (stray, "Green.sav")],
            among: [(red, "Red.gb"), (blue, "Blue.gb"), (blueCopy, "Blue.gbc")]
        )
        XCTAssertEqual(owners, [redSave: red], "a name two ROMs share picks neither")

        let twoSaves = ImportBatch.ownerIDs(ofSaves: [(redSave, "Red.sav"), (stray, "Red.srm")], among: [(red, "Red.gb")])
        XCTAssertTrue(twoSaves.isEmpty)
    }
}
