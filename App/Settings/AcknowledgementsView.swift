import GameIdentity
import SwiftUI

/// Third-party code, artwork, data and online sources, with credits and licenses.
struct AcknowledgementsView: View {
    fileprivate struct Component: Identifiable {
        enum License {
            case bundled(file: String)
            case publicDomain(credit: String)
            case freeData(credit: String)
            case rightsNotice(credit: String)
        }

        let name: String
        let use: String
        let license: License
        var id: String { name }
    }

    private let components: [Component] = [
        Component(
            name: "Wood Table",
            use: """
            Printer background photograph by Dimitrios Savva, from Poly Haven.
            Source: https://polyhaven.com/a/wood_table
            License: CC0 1.0 Universal (public domain).
            """,
            license: .bundled(file: "PrinterWood-CC0")
        ),
        Component(
            name: "SameBoy",
            use: """
            Game Boy, Super Game Boy, Game Boy Color and Game Boy Advance emulation, boot ROMs,
            boot palettes and the color LCD shader by Lior Halphon.
            Source: https://github.com/LIJI32/SameBoy
            """,
            license: .bundled(file: "SameBoy-LICENSE")
        ),
        Component(
            name: "mGBA",
            use: """
            Game Boy Advance emulation by Jeffrey Pfau and contributors.
            Source of the version used, unmodified: https://github.com/mgba-emu/mgba/tree/ebad43b94f4d240c13646b787bc56562e81e7973
            License: Mozilla Public License 2.0.
            """,
            license: .bundled(file: "mGBA-LICENSE")
        ),
        Component(
            name: "inih",
            use: "Settings parsing inside mGBA, by Ben Hoyt. Source: https://github.com/benhoyt/inih",
            license: .bundled(file: "inih-LICENSE")
        ),
        Component(name: "GRDB.swift", use: "The game library’s database", license: .bundled(file: "GRDB-LICENSE")),
        Component(
            name: "Corporatus",
            use: """
            Wordmark lettering by Alex Rosario and Roc Mitchell.
            Source: https://asr.me/font/corp.html
            License: Desktop license for static artwork; the font file is not bundled.
            """,
            license: .bundled(file: "Corporatus-LICENSE")
        ),
        Component(
            name: "gbtoolsid",
            use: "Detecting which tools a game was made with",
            license: .publicDomain(credit: """
            gbtoolsid by bbbbbr (https://github.com/bbbbbr/gbtoolsid) is in the public domain under \
            the Unlicense (https://unlicense.org). \(AppBrand.displayName)’s toolchain detection is a \
            Swift port of its detection logic and signature tables.
            """)
        ),
        Component(
            name: "vgmid",
            use: "Byte signatures of Game Boy Advance sound drivers, by turboboy215, based on SIDId by Lasse Öörni (Cadaver). Source: https://github.com/turboboy215/vgmid. The texts some of these drivers leave in a game were found through agbinator by loveemu (https://github.com/loveemu/agbinator).",
            license: .bundled(file: "vgmid-LICENSE")
        ),
        Component(
            name: "libretro LCD shaders",
            use: "The idea behind the Pixel Grid, RGB Subpixels and Backlit GBA SP LCD grids",
            license: .publicDomain(credit: """
            \(AppBrand.displayName)’s pixel grids are its own shader code, modelled on the LCD shaders \
            in libretro’s slang-shaders collection for RetroArch \
            (https://github.com/libretro/slang-shaders), among them lcd3x by Gigaherz, which is in \
            the public domain. No shader code was copied from them. They are credited here anyway.
            """)
        ),
        Component(
            name: "Authentic GBC",
            use: "The Game Boy Color LCD’s subpixel shapes and defaults, by fishku (fishcu), from version 2.2, ported to Metal. Source: https://github.com/libretro/slang-shaders/tree/master/handheld/shaders/authentic_gbc",
            license: .bundled(file: "AuthenticGBC-LICENSE")
        ),
        Component(
            name: "CRT-Lottes",
            use: "The model for the CRT 240p, CRT 480p, Scanlines, Curved Scanlines and Slightly Curved Scanlines treatments, by Timothy Lottes. They are this app’s own shader, using its Gaussian beam, sRGB light and mask approach. Source: https://github.com/libretro/slang-shaders/blob/master/crt/shaders/crt-lottes.slang",
            license: .bundled(file: "DisplayShaders-PublicDomain")
        ),
        Component(
            name: "GBA and SP101 color profiles",
            use: "The Game Boy Advance and backlit Game Boy Advance SP (AGS-101) screen colors, by Pokefan531 and hunterk, optimized by crashGG. Source: https://github.com/libretro/slang-shaders/tree/master/handheld/shaders/color",
            license: .bundled(file: "DisplayShaders-PublicDomain")
        ),
        Component(
            name: "BGB screen measurements",
            use: "The Monochrome LCD’s Game Boy and Game Boy Pocket screen colors",
            license: .rightsNotice(credit: """
            BGB’s reality page by beware (https://bgb.bircd.org/reality/) measures the screens \
            of a Game Boy and a Game Boy Pocket from photos taken under color-accurate light and \
            corrected with a color checker. \(AppBrand.displayName)’s Monochrome LCD is its own \
            shader, brightened from those measured colors. No code or images from BGB are included.
            """)
        ),
        Component(
            name: "OKLab",
            use: "The color space Soft color correction works in",
            license: .publicDomain(credit: """
            OKLab by Björn Ottosson (https://bottosson.github.io/posts/oklab/) is in the public \
            domain, and also available under the MIT license. Soft uses its published conversion \
            matrices.
            """)
        ),
        Component(
            name: "Game Boy Printer disassembly",
            use: "How the Game Boy Printer behaves",
            license: .rightsNotice(credit: """
            Raphaël Boichot’s Game-Boy-Printer-disassembly \
            (https://github.com/Raphael-Boichot/Game-Boy-Printer-disassembly) documents the protocol \
            the printer’s firmware implements and runs that firmware in an emulator. \
            \(AppBrand.displayName)’s printer is its own code, built from that documentation and \
            checked against the emulator. No code from the project is included.
            """)
        ),
        Component(
            name: "GB Studio save migration",
            use: "Carrying a GB Studio save’s progress into another build",
            license: .rightsNotice(credit: """
            Jaboc.gb’s Save Migration Tool (https://jabocgb.itch.io/save-migration-gbstudio) is the \
            technical reference. Its page says: “Free and open! Poke around, adapt it, build on it, \
            package it with your game updates... Do whatever you want with it!” \(AppBrand.displayName)’s \
            migration is its own code, built the way the tool documents: the new build writes a save, \
            and the old save’s named variables are moved into it through each build’s globals file.

            The idea was shown for GB Studio games by Playtiles’ Save Carry. The December 2025 \
            community discussion with Gumpy Function, jmkdev and Wes of Playtiles led to the feature \
            request. No Playtiles code is used.
            """)
        ),
        Component(
            name: "No-Intro",
            use: "Recognizing known Game Boy, Game Boy Color and Game Boy Advance releases",
            license: .freeData(credit: AcknowledgementsView.noIntroCredit)
        ),
        Component(
            name: "Libretro thumbnails",
            use: "Optional online box art for recognized games",
            license: .rightsNotice(credit: """
            Source: https://github.com/libretro-thumbnails/libretro-thumbnails
            Service: https://thumbnails.libretro.com

            Credits: the Libretro thumbnail community's scanners, collectors and contributors.
            Upstream also credits MobyGames and Fandom as sources.

            \(LibretroArtworkProvider.rights)

            No game artwork is bundled in \(AppBrand.displayName). Selected downloads are kept \
            in your local library with their source URL and rights notice.
            """)
        ),
    ]

    /// The data's source and date, read from the bundled file so a refresh updates it.
    private static var noIntroCredit: String {
        let systems = (try? KnownDumpIndex.bundled())?.catalog.systems ?? []
        let versions = systems.map { "\($0.dat) \($0.version) (\($0.games) games)" }.joined(separator: "\n")
        return """
        Game identification data from No-Intro’s DAT-o-MATIC (https://datomatic.no-intro.org):

        \(versions)

        DAT-o-MATIC’s Data Usage License lets the data be used, copied, modified and \
        distributed by anyone for any lawful purpose, without attribution. \(AppBrand.displayName) \
        credits it anyway. No-Intro is not affiliated with \(AppBrand.displayName).
        """
    }

    var body: some View {
        List(components) { component in
            NavigationLink {
                LicenseTextView(component: component)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(component.name)
                    Text(component.use)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .scrollOverflowCue()
        .navigationTitle("Acknowledgements")
    }
}

private struct LicenseTextView: View {
    let component: AcknowledgementsView.Component

    var body: some View {
        ScrollView {
            Text(text)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .scrollOverflowCue()
        .navigationTitle(component.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var text: String {
        switch component.license {
        case .publicDomain(let credit), .freeData(let credit), .rightsNotice(let credit):
            return credit
        case .bundled(let file):
            guard let url = Bundle.main.url(forResource: file, withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8)
            else { return "This build is missing the license text." }
            return text
        }
    }
}
