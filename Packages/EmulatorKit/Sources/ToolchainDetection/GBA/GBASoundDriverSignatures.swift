/// Byte signatures of Game Boy Advance sound drivers, from `gba.cfg` in vgmid
/// (https://github.com/turboboy215/vgmid), written as there: `??` is any byte. `THIRD_PARTY_NOTICES.md`
/// has its license and says which of its signatures are left out, and why.
enum GBASoundDriverSignatures {
    static let vgmidRevision = "96a9197"

    /// Drivers with a name of their own, which developers licensed or shared.
    static let tools: [(name: String, bytes: String)] = [
        ("GAX Sound Engine", "3B 00 1C 82 2E 0D 1C EA 27 1A 1C 53 27 27 1C BE 2C"),
        ("Krawall", "73 5C A7 AE 73 E3 64 C9 73 97 28 E4 73"),
        ("Krawall", "AB 7B E8 7B 83 42 1B ?? 04 A9 0A 22 AC 5E 03 91 40 46 21 1C 06 DF"),
        ("MusyX", "20 81 46 00 24 ?? 48 03 68 4A 46 91 00 18 1C ?? 30 42 18 11 68 40"),
        ("MusyX", "58 46 3B 08 8C 47 3B 08 1C 49 3B 08 88 84 2F 08"),
        ("GBAModPlay", "16 07 08 07 FC 06 EE 06 E2 06 D6 06 C8 06 BC 06"),
        ("GBASS", "04 CC 00 00 04 0A 4B 0B 49 0B 4C 0C 4D 68 78 0C 4A 00 28 00 D0"),
        ("Apex Audio System", "B2 42 00 DB 1F 22 5D 01 4B 19 91 02 5D 18 ?? 46 15 80 02"),
        ("Apex Audio System", "B2 42 09 DA 8B 68 44 46 1B 1B 1B 12"),
        ("SCM3LT", "82 72 82 62 82 6C 82 52 82 6B 82 73"),
        ("RADriver", """
        A1 E8 04 30 53 E2 FC FF FF 1A ?? 11 9F E5 ?? 21 9F E5 02 30 51 E0 04 00 00 0A ?? 11 9F E5 01 00
        B1 E8 01 00 A2 E8 04 30 53 E2 FB FF FF 1A ?? 11 9F E5 0F E0 A0 E1 11 FF 2F E1
        """),
        ("UGBA Player", "30 80 BD 18 72 FD FF EB 83 FD FF EB 30 40 BD E8 B2 FC FF EA 70 40 2D E9 42 F3 FF EB 3D F8"),
        ("QuickThunder", "80 00 37 49 09 18 37 4A 4C 78 01 34 D3 7F 9C 42"),
        ("NMod", "49 42 80 27 7B 1A 43 43 00 2B ?? DB ?? E7"),
        ("Pimpmobile", "24 23 FE 56 3C 1C 08 34 AF 4B 20 1C ?? F0 ?? FC"),
        ("maPlay2", """
        45 48 00 88 38 80 44 4B 1A 88 FF 21 11 40 D0 24 A4 01 22 1C 11 43 19 80 08 30 00 04 00 0C ?? F0
        ?? FF
        """),
        ("AFM MOD Player", "97 01 00 EB 4E FF FF EB 30 68 1B E9 1E FF 2F E1"),
    ]

    /// Texts these drivers leave in a ROM, most of them found through agbinator
    /// (https://github.com/loveemu/agbinator).
    static let texts: [(name: String, text: String)] = [
        ("GAX Sound Engine", "GAX Sound Engine "),
        ("Krawall", "$Id: Krawall"),
        ("GBAModPlay", "6V/GBAMOD1"),
        ("GBAModPlay", "Logik State"),
        ("SCM3LT", "SCM3LT Ver"),
        ("RADriver", "[RADriver]"),
        ("UGBA Player", "UGBA Player Copyright"),
    ]

    /// Drivers known only by the studio or person who wrote them.
    static let studios: [(name: String, bytes: String)] = [
        ("AlphaDream", "78 01 20 10 43 08 70 31 68 C9 18 ?? 19 0A 78 FD 20 10 40 08 70 0E 48"),
        ("Bit Managers", "C9 0E 2B 0F 8D 0F EE 0F 4F 10"),
        ("BrainStorm", "E1 69 A0 69 40 18 02 78 01 31 E1 61 05 48 12 18 10 78 20 84 80 22 12 02 11 1C 1A ??"),
        ("BrainStorm", """
        C7 0F 12 4A 22 40 14 1C 12 4E 12 4D 28 88 81 00 09 18 89 00 30 1D 09 18 0B 68 00 2B 08 ?? 90 00
        80 18 80 00 31 1C 08 31 40 18 00 68 12 ?? 57 ??
        """),
        ("Brownie Brown", "02 00 51 E1 00 10 A0 43 02 10 41 50 00 10 C0 E5 A1 22 A0 E1 02 32 A0 E1 02 20 83 E0"),
        ("Engine Software", "1C 35 22 35 29 35 2F 35 35 35 3B 35 41 35 47 35 4D 35 54"),
        ("Frontline", """
        00 00 51 E3 ?? 00 00 0A 00 B0 A0 E3 01 B0 C2 E4 01 10 51 E2 ?? FF FF CA FF B0 A0 E3 0E F0 A0 E1
        """),
        ("Ignition", """
        0E 00 2D E9 ?? ?? 51 E3 C0 00 A0 A1 C1 10 A0 A1 FB ?? ?? ?? 38 20 9F E5 01 11 92 E7 01 14 A0 E1
        90 31 C2 E0 02 00 A0 E1 0E 00 BD E8 1E FF 2F E1
        """),
        ("Konami (KCE Japan)", "50 18 01 88 80 20 80 01 08 40 00 04 05 0C 00 2D"),
        ("Konami (KCE Japan)", "F0 7B 48 43 04 13 30 88 00 19 38 80 70 88 78 80 B0 78 F8 80"),
        ("Konami (KCE Japan)", "08 0D 98 80 1D 60 60 42 30 80 80 20 C0 01 02 40 00 2A"),
        ("Konami (KCE Kobe)", "68 69 00 28 01 ?? 04 4B C0 18 07 14 A8 69 00 28 17 ?? 01 4C 00 19 14 ??"),
        ("Lucky Chicken Games", """
        00 2E 27 ?? 08 89 80 46 4B 78 45 46 58 19 85 42 20 ?? 18 4F 18 48 29 01 00 68 44 18 20 78 00 28
        11 ?? 01 3E 39 68 61 80 22 79 49 01 13 48 09 18 E0 68 08 30 D2 00 00 93 03 F0 14 F9
        """),
        ("Mark Cooksey", "9D 07 6B CA 23 78 C7 12 59 9C DB 17 4F 84 B6 E5 12 3C 64"),
        ("Natsume", "FF E1 01 E2 4E DE E2 4F DD E1 02 D6 D4 D2 FF E1 01 E2 4D DE E2 4E"),
        ("Natsume", "FF F7 BF FD FD F7 6B FD 02 48 00 68 02 BC 08 47"),
        ("Nintendo R&D2", """
        08 1C 10 28 11 ?? 6A 88 9A 18 28 79 30 1A 00 06 01 21 61 74 80 0D 80 18 81 78 21 74 00 88 18 18
        20 60 80 88 25 ??
        """),
        ("Nintendo Software Technology", """
        A0 79 01 23 03 40 00 2B 08 ?? 20 68 E2 79 00 23 00 93 80 21 01 91 02 93 0C 21 06 ??
        """),
        ("Paul Tonge", """
        04 60 56 E2 ?? FF FF 1A 2A 28 82 E0 ?? 20 83 E5 ?? A0 83 E5 00 A0 A0 E3 BA A1 C3 E1 01 00 A0 E3
        F0 47 BD E8 0E F0 A0 E1
        """),
        ("Pocket Studios", "1C A0 9F E5 00 A0 9A E5 ?? 40 8A E5 FF 4F BD E8 1E FF 2F E1"),
        ("Quintet", """
        F0 B5 4F 46 46 46 C0 B4 00 20 80 46 1E 4E 20 21 89 19 89 46 00 27 30 1C 1C 30 3D 18 29 68 01 20
        """),
        ("Sennari", """
        30 B4 10 4B 1A 78 10 4C 80 28 09 ?? FF 2A 00 ?? 00 22 01 32 22 60 10 2A 0B ?? 00 20 FF 22 08 ??
        """),
        ("Torus Games", "0B 1C 18 78 C1 08 24 D3 04 22 12 06 BC 32 ?? 69 40 08"),
        ("Torus Games", "1A D0 18 78 C1 08 18 D2 D8 68 40 08 14 D2 04 22 12 06"),
        ("Ubisoft Milan", "02 F0 B5 4F 46 46 46 C0 B4 83 B0 81 46 0E 1C 77 1C 71 78 78 78 00 02 01 43"),
        ("Vast Fame", """
        4A C0 D0 E5 0C 00 51 E1 4A 30 C0 05 01 10 82 02 04 10 80 05 03 ?? ?? ?? 01 10 8C E2 4A 10 C0 E5
        18 10 90 E5 04 10 80 E5 03 00 A0 E1 0E F0 A0 E1
        """),
        ("Visual Impact", """
        00 70 C1 E5 01 10 81 E2 00 80 90 E5 10 70 D0 E5 11 70 C0 E5 04 80 80 E5 00 70 A0 E1 0C 00 90 E5
        06 60 46 E0 0C 60 87 E5 00 80 90 E5 08 60 90 E5 00 50 90 E5 05 50 86 E0 10 70 D0 E5
        """),
        ("Webfoot Technologies", "70 B5 01 25 85 70 05 70 00 22 42 70 C1 60 04 1C 48 7C"),
        ("Webfoot Technologies", "70 B5 10 4C 01 26 A6 70 05 1C 00 20 E6 70 60 70 E5 60"),
    ]
}
