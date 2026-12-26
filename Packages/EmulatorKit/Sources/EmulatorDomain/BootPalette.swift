/*
Expat License

Copyright (c) 2015-2026 Lior Halphon

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*/

/// One of the palette combinations a Game Boy Color's boot ROM holds for Game Boy games, by its
/// number there. Players know the numbers from lists of the games and buttons that pick each one.
///
/// The colors and their numbering are copied from the pinned SameBoy `BootROMs/cgb_boot.asm`, whose
/// combinations from 51 up are SameBoy's own and are left out.
public struct BootPalette: Hashable, Sendable, Identifiable {
    public static let numbers = 0...50
    public static let all = numbers.compactMap(BootPalette.init)

    public let number: Int
    public var id: Int { number }

    public init?(number: Int) {
        guard Self.numbers.contains(number) else { return nil }
        self.number = number
    }

    /// RGB555 in Game Boy shade order (0-3), with background, OBJ0 and OBJ1 rows.
    public var colors: [[UInt16]] {
        let (object0, object1, background) = Self.combinations[number]
        return [background, object0, object1].map { Array(Self.colorData[$0..<($0 + 4)]) }
    }

    /// The games a Game Boy Color gives this combination, by title.
    public var games: [String] { Self.games.filter { $0.palette == self }.map(\.title) }

    /// The buttons held during the Game Boy Color's logo that pick this combination.
    public var buttons: String? {
        DMGPalette.allCases.first { $0.bootNumber == number && $0.isPickedWithButtons }?.originDescription
    }

    /// Where each combination's OBJ0, OBJ1 and background colors start in `colorData`. A few start
    /// between two rows, as in the boot ROM.
    private static let combinations: [(Int, Int, Int)] = [
        (16, 16, 116), (72, 72, 72), (80, 80, 80), (96, 96, 96), (36, 36, 36), // 0
        (0, 0, 0), (108, 108, 108), (20, 20, 20), (48, 48, 48), (104, 104, 104), // 5
        (64, 32, 32), (16, 112, 112), (16, 8, 8), (12, 16, 16), (16, 116, 116), // 10
        (112, 16, 112), (8, 68, 8), (64, 64, 32), (16, 16, 28), (16, 16, 72), // 15
        (16, 16, 80), (76, 76, 36), (15, 15, 44), (68, 68, 8), (16, 16, 8), // 20
        (16, 16, 12), (112, 112, 0), (12, 12, 0), (0, 0, 4), (72, 88, 72), // 25
        (80, 88, 80), (96, 88, 96), (64, 88, 32), (68, 16, 52), (111, 0, 56), // 30
        (111, 16, 60), (76, 91, 36), (64, 112, 40), (16, 92, 112), (68, 88, 8), // 35
        (16, 0, 8), (16, 112, 12), (112, 12, 0), (12, 112, 16), (84, 112, 16), // 40
        (12, 112, 0), (100, 12, 112), (0, 112, 32), (16, 12, 112), (112, 12, 24), // 45
        (16, 112, 116), // 50
    ]

    private static let colorData: [UInt16] = [
        0x7fff, 0x32bf, 0x00d0, 0x0000,
        0x639f, 0x4279, 0x15b0, 0x04cb,
        0x7fff, 0x6e31, 0x454a, 0x0000,
        0x7fff, 0x1bef, 0x0200, 0x0000,
        0x7fff, 0x421f, 0x1cf2, 0x0000,
        0x7fff, 0x5294, 0x294a, 0x0000,
        0x7fff, 0x03ff, 0x012f, 0x0000,
        0x7fff, 0x03ef, 0x01d6, 0x0000,
        0x7fff, 0x42b5, 0x3dc8, 0x0000,
        0x7e74, 0x03ff, 0x0180, 0x0000,
        0x67ff, 0x77ac, 0x1a13, 0x2d6b,
        0x7ed6, 0x4bff, 0x2175, 0x0000,
        0x53ff, 0x4a5f, 0x7e52, 0x0000,
        0x4fff, 0x7ed2, 0x3a4c, 0x1ce0,
        0x03ed, 0x7fff, 0x255f, 0x0000,
        0x036a, 0x021f, 0x03ff, 0x7fff,
        0x7fff, 0x01df, 0x0112, 0x0000,
        0x231f, 0x035f, 0x00f2, 0x0009,
        0x7fff, 0x03ea, 0x011f, 0x0000,
        0x299f, 0x001a, 0x000c, 0x0000,
        0x7fff, 0x027f, 0x001f, 0x0000,
        0x7fff, 0x03e0, 0x0206, 0x0120,
        0x7fff, 0x7eeb, 0x001f, 0x7c00,
        0x7fff, 0x3fff, 0x7e00, 0x001f,
        0x7fff, 0x03ff, 0x001f, 0x0000,
        0x03ff, 0x001f, 0x000c, 0x0000,
        0x7fff, 0x033f, 0x0193, 0x0000,
        0x0000, 0x4200, 0x037f, 0x7fff,
        0x7fff, 0x7e8c, 0x7c00, 0x0000,
        0x7fff, 0x1bef, 0x6180, 0x0000,
    ]
}

extension BootPalette {
    /// A Game Boy game the boot ROM recognizes by its title.
    public struct Game: Hashable, Sendable, Identifiable {
        public let title: String
        public let palette: BootPalette
        public var id: String { title }
    }

    /// The recognized games SameBoy's boot ROM source names, in title order. The boot ROM knows
    /// more titles, which nobody has matched to a game there.
    public static let games: [Game] = [
        ("Alleyway", 4),
        ("Arcade Classic No. 1: Asteroids & Missile Command", 25),
        ("Arcade Classic No. 4: Defender & Joust", 42),
        ("Balloon Kid", 2),
        ("Baseball", 35),
        ("Battle Arena Toshinden", 42),
        ("Battletoads in Ragnarok's World", 27),
        ("Donkey Kong", 20),
        ("Donkey Kong Land", 39),
        ("Donkey Kong Land 2", 39),
        ("Donkey Kong Land III", 39),
        ("Dr. Mario", 15),
        ("Dynablaster", 26),
        ("F-1 Race", 5),
        ("For the Frog the Bell Tolls", 12),
        ("Galaga & Galaxian", 6),
        ("Game Boy Camera", 9),
        ("Game Boy Wars", 32),
        ("Golf", 25),
        ("Kid Icarus", 24),
        ("Killer Instinct", 40),
        ("King of the Zoo", 26),
        ("Link's Awakening", 44),
        ("Mario's Picross", 5),
        ("Mega Man", 42),
        ("Mega Man III", 42),
        ("Mole Mania", 17),
        ("Mystic Quest", 41),
        ("Othello", 41),
        ("Picross 2", 5),
        ("Pinocchio", 16),
        ("Pocket Bomberman", 23),
        ("Pokémon Blue", 11),
        ("Pokémon Green", 14),
        ("Pokémon Red", 13),
        ("Qix", 31),
        ("Radar Mission", 10),
        ("Soccer", 34),
        ("SolarStriker", 6),
        ("Space Invaders", 6),
        ("Star Wars", 45),
        ("Street Fighter II", 42),
        ("Super Mario Land", 22),
        ("Super Mario Land 2", 37),
        ("Super R.C. Pro-Am", 42),
        ("Tennis", 34),
        ("Tetris", 3),
        ("Tetris 2", 31),
        ("Tetris Attack", 29),
        ("Tetris Blast", 2),
        ("Tetris Plus", 0),
        ("Top Rank Tennis", 34),
        ("Vegas Stakes", 41),
        ("Wave Race", 38),
        ("X", 7),
        ("Yakuman", 5),
        ("Yoshi", 19),
        ("Yoshi's Cookie", 30),
    ].compactMap { (title: String, number: Int) in
        BootPalette(number: number).map { Game(title: title, palette: $0) }
    }
}
