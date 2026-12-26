import EmulationCore
import EmulationSession
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import MGBAAdapter
import SameBoyAdapter
import Testing

/// Rewinding on the real cores.
struct CoreRewindTests {
    struct Game: CustomTestStringConvertible, Sendable {
        let rom: String
        let system: GameSystem
        var testDescription: String { rom }

        func start() throws -> any EmulatorCore {
            let core: any EmulatorCore = system == .gameBoyAdvance ? MGBAAdapter() : SameBoyAdapter()
            // Buttons held now aren't part of a state, so their bounce would differ from the first time.
            (core as? any ButtonBounceCapability)?.setButtonBounce(false)
            try core.loadImage(TestROMFixtures.rom(rom), system: system)
            return core
        }
    }

    static let games = [
        Game(rom: "gba-buttons.gba", system: .gameBoyAdvance),
        Game(rom: "gbstudio-gbc.gbc", system: .gameBoyColor),
        Game(rom: "gbstudio-dmg.gb", system: .gameBoy),
        Game(rom: "mbc5-battery.gb", system: .gameBoy),
    ]

    /// Presses something new every few frames, so no two stretches look alike.
    private func input(_ frame: Int) -> EmulatorInputState {
        let step = frame / 9
        return EmulatorInputState(
            up: step % 7 == 1, down: step % 7 == 3, right: step % 3 == 0, a: step % 5 == 2, start: step % 11 == 4
        )
    }

    @Test(arguments: games)
    func aRewoundGamePlaysOnAsItDidTheFirstTime(_ game: Game) throws {
        let core = try game.start()
        let rewind = GameRewind()
        rewind.setLength(seconds: 30, core: core)
        var pictures: [Data] = []
        var saves: [Data] = []
        var ends: [UInt64] = []
        for frame in 0..<600 {
            let video = try core.runFrame(input: input(frame))
            rewind.ranFrame(lasting: video.emulatedNanoseconds, core: core)
            pictures.append(video.bgra8888)
            saves.append(try core.persistentSaveData())
            ends.append((ends.last ?? 0) + video.emulatedNanoseconds)
        }

        rewind.begin()
        for target: UInt64 in [100_000_000, 2_000_000_000, 6_000_000_000] {
            var progress = try rewind.goBack(0, core: core)
            var shown: EmulatorVideoFrame?
            while progress.rewoundNanoseconds < target {
                progress = try rewind.goBack(33_000_000, core: core)
                shown = progress.frame ?? shown
            }
            let picture = try #require(shown)
            #expect(picture.emulatedNanoseconds == 0)
            #expect(picture.bgra8888.count == pictures[0].count)
        }
        let here = ends[599] - (try rewind.goBack(0, core: core)).rewoundNanoseconds
        let last = try #require(ends.firstIndex(of: here), "rewinding stops at the end of a frame")
        for frame in (last + 1)..<600 {
            let video = try core.runFrame(input: input(frame))
            try #require(video.bgra8888 == pictures[frame], "frame \(frame)")
            try #require(try core.persistentSaveData() == saves[frame], "frame \(frame)")
        }
    }
}
