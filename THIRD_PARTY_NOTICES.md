# Third-Party Notices

Press Any uses these third-party projects, artwork and data. Dependencies are pinned without
copying source snapshots into this repository. Adapted code, artwork and data carry their source notices.

## SameBoy

- Project: SameBoy
- Author: Lior Halphon
- Upstream: https://github.com/LIJI32/SameBoy
- Location: git submodule at `Packages/EmulatorKit/Dependencies/SameBoy`
- Pinned commit: `ea667ad79aa28409f034b1fd6da7304e1844750d`, the `v1.0.5` release tag
  (2026-11-02)
- Why this release: it is the first release with the fixes the previous pin, master commit
  `19a7b14` (`v1.0.4-53-g19a7b14c`), was taken for. Upstream `ecd0b5f` stops a WX register write
  from also landing in `hram`, where it overwrote a byte of the Game Boy Camera's dither matrix;
  MBC3 and TPP1 clocks stop counting time while a game has halted them; six-digit Game Genie
  codes and cheats in cartridge RAM banks apply; the camera's shoot flags are exposed; Super Game
  Boy `MLT_REQ` is fixed; truncated states are refused with an error; and the infrared sensor is
  modeled more closely. Since `19a7b14`, 1.0.5 brings Game Boy (DMG) audio closer to the hardware
  (upstream #790: DAC envelopes, the mixer disconnecting while every channel's DAC is off, latched
  pulse duty and noise feedback, inactive wave reads, DMG-B wave RAM corruption on retrigger),
  keeps an NR50 or NR51 write from changing a silent channel's DC offset on every model, applies
  key changes in the emulation loop rather than when they are set (upstream #774), and validates
  ISX files. States saved by the previous pins (`213a12c` and `19a7b14`) load with the same
  registers and memory; 1.0.5 adds APU fields to its states, which it checks on load.
- Usage: only `Core/` is compiled, behind Press Any's `SameBoyBridge`. The boot ROMs are built
  from the submodule's `BootROMs/` sources. Nothing from SameBoy's iOS frontend (`iOS/`), whose
  license needs the author's written permission for App Store distribution, is compiled,
  bundled or adapted. The Game Boy Color boot palettes copy the RGB555 values, the 51 numbered
  combinations and which games they belong to from `BootROMs/cgb_boot.asm` into
  `EmulatorDomain/BootPalette.swift`, which carries the Expat notice. Their background/OBJ0/OBJ1
  use is checked against Pan Docs:
  https://gbdev.io/pandocs/Power_Up_Sequence.html#compatibility-palettes.
  Press Any's controller layouts and artwork are its own.
- License: Expat (MIT-style); see the submodule's `LICENSE`.

## mGBA

- Project: mGBA
- Authors: Jeffrey Pfau and contributors
- Upstream: https://github.com/mgba-emu/mgba
- Location: git submodule at `Packages/EmulatorKit/Dependencies/mGBA`
- Pinned release: 0.11.0, tag commit `d93e4449b8b2ed334e70bd1eb629d3a4484851cb`
- Why not an earlier one: 0.10.5 and older compile blip_buf into their audio. blip_buf is under the
  LGPL, whose relinking terms a statically linked App Store app can't meet. 0.11.0 is the first
  release without it.
- Usage: only the Game Boy Advance core and the shared code it links are compiled, unmodified, from
  the files `Package.swift` lists, behind Press Any's `MGBABridge`. Nothing from mGBA's frontends is
  compiled. It runs on mGBA's own replacement for the console's BIOS, so no BIOS file is needed or
  bundled.
- License: Mozilla Public License 2.0; see the submodule's `LICENSE`, bundled as
  `App/Acknowledgements/mGBA-LICENSE.txt`. The source of the compiled version is at
  https://github.com/mgba-emu/mgba/tree/d93e4449b8b2ed334e70bd1eb629d3a4484851cb.
  A change to one of its files would have to be published under the same license.
- Compiled files under other terms:
  - `src/third-party/inih/ini.c`: New BSD license, Copyright (c) 2009 Ben Hoyt, bundled as
    `App/Acknowledgements/inih-LICENSE.txt`.
  - `src/util/crc32.c`: Copyright (C) 1986 Gary S. Brown, usable without restriction.
  - `src/util/hash.c`: MurmurHash3 by Austin Appleby, public domain.

## GRDB.swift

- Project: GRDB.swift
- Upstream: https://github.com/groue/GRDB.swift
- Pinned version: 7.12.1
- Usage: SQLite persistence through Swift Package Manager.
- License: MIT; see the pinned upstream package for the authoritative license text.

## Libretro thumbnails

- Source: https://github.com/libretro-thumbnails/libretro-thumbnails
- Service: https://thumbnails.libretro.com
- Usage: optional online box-art lookup using recognized GB/GBC release names. No game
  artwork or thumbnail repository is bundled in the app or committed as a fixture.
- Credits: the Libretro thumbnail community's scanners, collectors and contributors;
  upstream also credits MobyGames and Fandom as sources.
- Rights: original game and promotional artwork belongs to the respective developers and
  publishers. The repository does not establish a blanket artwork redistribution license.
  A fetched image keeps its source URL and this rights notice in the player's local library.
  This credit grants no additional rights to the app or its users.

## Corporatus wordmark

- Authors: Alex Rosario and Roc Mitchell.
- Source: https://asr.me/font/corp.html
- Typeface version: Corporatus Regular 1.002, copyright (c) 2017 Alex Rosario.
- Usage: fixed wordmark artwork in the library, welcome screen, controller menu button and
  placeholder cartridge plaques.
- Location: outlined PDFs in the `Wordmark`, `WordmarkRecess` and `WordmarkPlaque` image sets
  in `App/Assets.xcassets`. The font software is not included in the repository or app.
- License: purchased Desktop license for static artwork. The supplied copyright notice and
  published Desktop terms are bundled in `App/Acknowledgements/Corporatus-LICENSE.txt`.
- Export: `Scripts/render-wordmark.py` takes a separately licensed font outside the checkout,
  reads the display name from `project.yml` and colors from the named assets, and exports
  fixed outlines. The controller recess tones are defined in the export script.

## gbtoolsid

- Project: gbtoolsid (Game Boy Toolchain ID)
- Upstream: https://github.com/bbbbbr/gbtoolsid
- Ported revision: `v1.5.5-14-g5ff49ad` (`5ff49ad1282178eaebf47314d0c775c2b13d98b8`), an
  untagged commit on main. No release includes its GB Studio 4.3+ detection yet, so the port
  follows main rather than the v1.5.5 tag.
- Usage: `Packages/EmulatorKit/Sources/ToolchainDetection/GB` is a Swift port of its detection
  logic. `GBToolsIDData.swift` is generated from its `src/entry_names_*.h` signature tables by
  `Scripts/generate-gbtoolsid-data.py`; the `check_*` functions are translated by hand. The
  app links the port and runs it in process; no gbtoolsid source or binary ships, and the app
  never runs the gbtoolsid tool.
- Verification: `Scripts/test-toolchain-detection-differential.sh` builds gbtoolsid at the
  ported revision and requires the port to produce identical results on its test ROMs and on
  synthetic ROMs. The test ROMs are fetched at run time and never committed here.
- License: public domain, under the Unlicense (https://unlicense.org).

## vgmid

- Project: vgmid, by turboboy215, based on SIDId by Lasse Öörni (Cadaver)
- Upstream: https://github.com/turboboy215/vgmid
- Revision: `96a9197e4b02ad99994193766ceec7b5a7ebc9fd`
- Usage: `Packages/EmulatorKit/Sources/ToolchainDetection/GBA/GBASoundDriverSignatures.swift` holds
  the byte signatures of `gba.cfg` that name one driver reliably. The search and the rules for naming
  a driver are Press Any's own, and none of vgmid's code is used. Left out are the signatures vgmid
  marks as uncertain (`?`), those with fewer than ten known bytes, those of MusicPlayer2000 and
  Maxmod, which are recognized by their own marks, and those that are ordinary code a compiler or
  another library also produces: the wrappers for BIOS calls (Digital Eclipse, Mass Media, Music
  Wave), copying, arithmetic and loop endings (one for Apex Audio System, Cosmigo, Frontline's FUH,
  GSM Player, gvsong, one for Sennari), and the register saves for Rare.
- `gb.cfg` isn't used. The drivers with a name of their own that it covers are nearly all recognized
  through gbtoolsid, and its others are short: one names a different driver in games made with GB Studio.
- License: the BSD-style license in vgmid's `README_sidid.txt`, copyright 2006-2015 by SIDId's author
  and contributors, bundled as `App/Acknowledgements/vgmid-LICENSE.txt`. vgmid states no other license
  for the signatures added since.

## agbinator

- Project: agbinator, by loveemu
- Upstream: https://github.com/loveemu/agbinator
- Revision reviewed: `ec56b1ecfebddd29131f4934f65a94dfabcaf65d`
- Usage: it showed which texts GAX, Krawall, GBAModPlay, SCM3LT and the UGBA Player leave in a ROM. The
  same detector looks for those texts with its own code. vgmid's README credits agbinator for some of
  its signatures too. No code from agbinator is used.
- License: none stated.

## Marks of Game Boy Advance tools

- Usage: `Packages/EmulatorKit/Sources/ToolchainDetection/GBA/GBAToolSignatures.swift` holds up to 48
  bytes of a function or startup code, or a text, from each tool below, only to recognize it in a ROM. Press Any
  runs and links none of their code through it.
- Sources: devkitARM's `gba_crt0.s` (https://github.com/devkitPro/devkitarm-crtls), libgba
  (https://github.com/devkitPro/libgba), libtonc (https://github.com/gbadev-org/libtonc), libugba
  (https://github.com/AntonioND/libugba), libseven (https://github.com/sdk-seven/libseven), Butano
  (https://github.com/GValiente/butano), agb (https://github.com/agbrs/agb), the `gba` crate
  (https://github.com/rust-console/gba), ZigGBA (https://github.com/wendigojaeger/ZigGBA),
  gba-link-connection (https://github.com/afska/gba-link-connection), PocketNES
  (https://github.com/Dwedit/PocketNES), Goomba Color (https://github.com/Dwedit/GoombaColor), and
  GCC's `libgcc`, today's and the one in https://github.com/pret/agbcc. Nintendo's marks were
  read from commercial games and from https://github.com/pret/pokeemerald.

## No-Intro data

- Project: No-Intro's DAT-o-MATIC (https://datomatic.no-intro.org)
- Data: the DB exports for "Nintendo - Game Boy" and "Nintendo - Game Boy Color", and the DB export
  or standard DAT for "Nintendo - Game Boy Advance". The versions in use are in the header of `Packages/EmulatorKit/Sources/GameIdentity/Resources/KnownDumps.json`.
- Usage: `Scripts/generate-known-dumps.py` reduces them to each game's canonical name, title,
  region, languages, development status, version, aftermarket and unlicensed flags, family root,
  and each file's SHA-1, size and bad-dump flag. The app bundles that file and matches imported
  ROMs against it. No ROM, image or other No-Intro content ships.
- License: DAT-o-MATIC's Data Usage License (updated 2026-09-11) permits the data to be "freely
  used, copied, reproduced, modified, adapted, combined, published, distributed, and otherwise
  reused by anyone for any lawful purpose", commercially or not, with no attribution required.
  The app credits No-Intro in Acknowledgements anyway.
- Refreshing: `docs/release.md`, "Refreshing the No-Intro data".

## Test ROMs

- Location: `TestROMs/`. Not part of the app or its tests' build.
- Original code and assets: MIT. The ROMs link the GBDK-2020 runtime (GPL v2 with a linking
  exception), and the GB Studio and ZGB ROMs link those engines (MIT). Each directory under
  `TestROMs/src/` carries the notices; `TestROMs/README.md` lists the versions.
- hUGEDriver (public domain) is fetched at a pinned commit by its ROM's build, not kept here.

## Accuracy test ROMs

- Projects: [Blargg's test ROMs](https://github.com/retrio/gb-test-roms) and the
  [Mooneye Test Suite](https://github.com/Gekkio/mooneye-test-suite) (MIT), assembled with
  [WLA DX](https://github.com/vhelin/wla-dx), at the commits
  [game-boy-test-roms](https://github.com/c-sp/game-boy-test-roms) v7.0 uses, and
  [vibe-gb-tests](https://github.com/vulcandth/vibe-gb-tests) (MIT) from its v1.0.0 release
  archive, pinned by SHA-256.
- Usage: `Scripts/test-accuracy-roms.sh` fetches and builds them at run time to check the core's
  results. None of them is committed here or ships in the app.

## Display filters

`App/Gameplay/Shaders.metal` and `App/Gameplay/DisplayShaders.h` hold the gameplay display
filters. Sources not in this repository are pinned below; nothing GPL-licensed is copied or
ported. libretro's `lcd1x`, `crt-geom`, `crt-easymode`, `crt-pi`, `crt-aperture`, `zfast_lcd` and
`crt-guest-advanced` headers declare the GPL, so Press Any uses none of their code.

- Pixel Grid, RGB Subpixels and the grid of Backlit GBA SP LCD: Press Any's own shader code,
  written for this project and unchanged from v1.0's LCD 1x and LCD 3x. Inspiration: the LCD
  shaders in libretro's slang-shaders collection (https://github.com/libretro/slang-shaders),
  closest to `handheld/shaders/lcd3x.slang` by Gigaherz, whose header says "License: Public
  domain". No code is copied; the app credits them in Acknowledgements anyway.
- Game Boy Advance LCD: SameBoy's `Shaders/LCD.fsh` by Lior Halphon, ported to Metal with its
  default constants, at the SameBoy pin above. It is outside SameBoy's restricted `iOS/`
  directory, so its Expat license applies; the bundled `App/Acknowledgements/SameBoy-LICENSE.txt`
  covers it.
- Monochrome LCD: Press Any's own shader. Its Game Boy and Game Boy Pocket colors start from
  the measured screen colors on BGB's reality page by beware (https://bgb.bircd.org/reality/),
  read from its swatches; `docs/display-presets.md` lists them and how the app brightens them.
  They are cited measurements: no BGB code or images are included. Settings > Acknowledgements
  credits the page anyway.
- Game Boy Color LCD: the subpixel geometry of Authentic GBC v2.2 by fishku (fishcu), copyright
  2024-2025, "Public domain license (CC0)", from `handheld/shaders/authentic_gbc/`, with its
  default brightness 0.6 and smoothing 0.3 and host subpixel rendering off. Authentic GBC also
  includes `misc/shaders/coverage/coverage.inc`, which carries no license statement, so Press
  Any does not use it: the pixel coverage math is the app's own. The declaration and the CC0 text
  are bundled in `App/Acknowledgements/AuthenticGBC-LICENSE.txt`.
- Game Boy Advance and backlit Game Boy Advance SP (AGS-101) colors: the sRGB matrices and
  luminance of `handheld/shaders/color/gba-color.slang` and `sp101-color.slang`, by Pokefan531
  and hunterk, optimized by crashGG, "License: Public domain". Core color correction is off in the
  presets that use them, so colors are corrected once.
- Soft color correction: Björn Ottosson's OKLab color space
  (https://bottosson.github.io/posts/oklab/), whose conversion matrices
  `Packages/EmulatorKit/Sources/SameBoyBridge/SameBoyBridge.c` uses. The page puts its code in the
  public domain and also offers it under the MIT license. Settings > Acknowledgements credits it.
- CRT 240p, CRT 480p, Scanlines, Curved Scanlines and Slightly Curved Scanlines: Press Any's
  own shader, modelled on CRT-Lottes by Timothy
  Lottes (`crt/shaders/crt-lottes.slang`), whose header reads "PUBLIC DOMAIN CRT STYLED
  SCAN-LINE SHADER ... Please take and use, change, or whatever." It uses CRT-Lottes's approach
  (a Gaussian beam across each line, a Gaussian reconstruction along it, light in linear sRGB and
  a phosphor mask) and, for CRT 240p, its default scanline hardness, with its own geometry
  (a warp derived from published tube radii, in `docs/display-presets.md`), sharper horizontal
  reconstruction, source-locked masks and glow.
- The libretro sources above are pinned to `53deb2efcb79f4fc3e94e9602d5974b4b64e8f94`:
  https://github.com/libretro/slang-shaders/tree/53deb2efcb79f4fc3e94e9602d5974b4b64e8f94. The
  public-domain declarations and source URLs are bundled in
  `App/Acknowledgements/DisplayShaders-PublicDomain.txt`, and Settings > Acknowledgements credits
  every author.

## Game Boy Printer firmware research

- Project: Game-Boy-Printer-disassembly, by Raphaël Boichot
- Upstream: https://github.com/Raphael-Boichot/Game-Boy-Printer-disassembly
- Revision consulted: `990c3b6`
- Usage: `Packages/EmulatorKit/Sources/SameBoyBridge/SBGameBoyPrinter.c` models the Game Boy
  Printer from the protocol its firmware implements, as `Printer_protocol.md` documents it from
  a disassembly of the printer's ROM, and from timings measured with its firmware emulator
  (`emulator/gbprinter_emu.py`). The model is Press Any's own code: no source, ROM or binary
  from the project is copied or shipped. Its replies were checked byte for byte against that
  emulator running the printer's firmware; the check ran outside this repository. One rule
  departs from that reading: a data packet after a finished Print needs an Init first, because a
  physical printer refused one without it.
- License: the project states none. Nothing is copied; it is credited in Acknowledgements.

## GB Studio save migration

- Sources: the [Save Migration Tool](https://jabocgb.itch.io/save-migration-gbstudio) by Jaboc.gb
  (itch.io user jabocgb), and the Save Carry feature of [Playtiles](https://get.playtil.es/console.html).
- Jaboc.gb's page ships no license file. It says: "Free and open! Poke around, adapt it, build on
  it, package it with your game updates... Do whatever you want with it!" The migration here is
  Press Any's own Swift code (`GBStudioSaveMigration`), written against GB Studio's save format and
  checked on real saves. It follows the tool's documented approach, a donor save from the new build
  with named variables moved in through each build's `game_globals.i`, and credits it.
- Playtiles demonstrated this kind of migration for PocketWare in January 2026. Its source is
  proprietary and none of it is used, copied or ported here. The credit is for the idea.
- The December 2025 community discussion with Gumpy Function, jmkdev and Wes of Playtiles led to
  the feature request by Press Any's developer.

## In the web player

`WebPlayer/` includes SameBoy and its boot ROMs at the commit the app version in
`WebPlayer/APP_COMMIT` pins, the logo's outlined Corporatus lettering, and what its compiler adds:

- Project: Emscripten
- Authors: The Emscripten authors (`AUTHORS` in its repository); musl by Rich Felker and others
- Upstream: https://github.com/emscripten-core/emscripten
- Version: 7.0.5, set in `.github/workflows/web-player.yml`
- Location: the generated `emulator.js` and `emulator.wasm`, which aren't in this repository
- Usage: its JavaScript loader and its C library, which is musl
- License: MIT or University of Illinois/NCSA for Emscripten, MIT for musl

`WebPlayer/build.sh` gathers all of these licenses into the `licenses.txt` that ships with the player.

## In the app

Settings > Acknowledgements lists the code, artwork and data used in the app. SameBoy's,
GRDB.swift's and Corporatus's notices are bundled in `App/Acknowledgements/`, as are the display
filters' (see Display filters) and the license of vgmid's signatures; gbtoolsid, which is in the public domain, No-Intro, the libretro LCD
shaders, OKLab, the Game Boy Printer firmware research and the GB Studio save migration sources
get a credit.

## Updating a dependency

Updating a pin is an explicit change: update it, copy its license into `App/Acknowledgements/`
if it changed, run the platform-independent tests and the device checks in
`docs/mvp-verification.md`, and record the reason here. A SameBoy update is a
core migration candidate: existing Builds keep their pinned core until they are migrated
deliberately. An update that keeps the state format and the behavior saves depend on, checked by
loading states from the previous pin, can instead name the previous version in the core's
`replacedDescriptors`: Builds pinned to it then run on the new one and their states load.
`1.0.5` replaces 1.0.3 this way, and 1.0.4 and `1.0.5-prerelease.53+19a7b14`, the two labels
the previous pin, `19a7b14`, shipped under.

A pin on a release tag takes that version as its core version, such as `1.0.5`. A pin between
releases takes the next patch version as a prerelease numbered by the commits since the last tag,
with the commit after `+`: `1.0.5-prerelease.53+19a7b14` is 53 commits after `v1.0.4`. It sorts
before the release it leads to and after earlier pins, and never claims to be a release.


## Printer wood background

- Asset: Wood Table
- Author: Dimitrios Savva
- Source: https://polyhaven.com/a/wood_table
- Download: https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/wood_table/wood_table_diff_1k.jpg
- Location: `App/Resources/PrinterWood.jpg` (original 1K photograph)
- SHA-256: `f81642ae141958feac6c5acac03e2aeb6cfe049dff301d0627e3c17f2dc5c7a5`
- Usage: optional Wood background behind exported printer slips.
- License: CC0 1.0 Universal, https://polyhaven.com/license and
  https://creativecommons.org/publicdomain/zero/1.0/; the legal text is bundled in
  `App/Acknowledgements/PrinterWood-CC0.txt`.
