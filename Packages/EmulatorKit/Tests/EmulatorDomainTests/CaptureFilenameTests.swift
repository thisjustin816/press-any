import EmulatorDomain
import XCTest

final class CaptureFilenameTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    /// 2026-12-19 23:55:12 UTC.
    private let takenAt = Date(timeIntervalSince1970: 1_797_724_512)

    func testTheNameLeadsWithTheGameThenTheKindAndTheLocalTime() {
        XCTAssertEqual(
            CaptureFilename.name(game: "Tetris", kind: .screenshot, takenAt: takenAt, fileExtension: "png", timeZone: utc),
            "Tetris Screenshot 2026-12-19 at 23.55.12.png"
        )
        XCTAssertEqual(
            CaptureFilename.name(game: "Tetris", kind: .recording, takenAt: takenAt, fileExtension: "mp4", timeZone: utc),
            "Tetris Recording 2026-12-19 at 23.55.12.mp4"
        )
        XCTAssertEqual(
            CaptureFilename.name(
                game: "Tetris", kind: .print, takenAt: takenAt, fileExtension: "png", timeZone: TimeZone(identifier: "Asia/Tokyo")!
            ),
            "Tetris Print 2026-12-20 at 08.55.12.png"
        )
    }

    func testATitleThatWouldMakeFoldersOrHideTheFileIsCleanedAndAMissingOneIsLeftOut() {
        XCTAssertEqual(
            CaptureFilename.name(game: "..Zelda: Link's\nAwakening / DX", kind: .print, takenAt: takenAt, fileExtension: "png", timeZone: utc),
            "Zelda- Link's Awakening - DX Print 2026-12-19 at 23.55.12.png"
        )
        XCTAssertEqual(
            CaptureFilename.name(game: nil, kind: .screenshot, takenAt: takenAt, fileExtension: "png", timeZone: utc),
            "Screenshot 2026-12-19 at 23.55.12.png"
        )
        XCTAssertEqual(
            CaptureFilename.name(game: " \t", kind: .screenshot, takenAt: takenAt, fileExtension: "png", timeZone: utc),
            "Screenshot 2026-12-19 at 23.55.12.png"
        )
        let long = CaptureFilename.name(
            game: String(repeating: "A", count: 300), kind: .screenshot, takenAt: takenAt, fileExtension: "png", timeZone: utc
        )
        XCTAssertEqual(long, String(repeating: "A", count: 80) + " Screenshot 2026-12-19 at 23.55.12.png")
    }

    func testFilesSharedTogetherAreNumberedWhenTheirNamesRepeat() {
        XCTAssertEqual(
            CaptureFilename.unique(["Tetris Print 1.png", "Tetris Print 1.png", "Tetris Print 1 2.png", "Tetris Print 1.png", "Other.mp4"]),
            ["Tetris Print 1.png", "Tetris Print 1 2.png", "Tetris Print 1 2 2.png", "Tetris Print 1 3.png", "Other.mp4"]
        )
    }
}
