# Press Any

Press Any is an iPhone-first Game Boy and Game Boy Color emulator for players and for people
making Game Boy games. Its library keeps one Game across every ROM revision, patch and hack.

Try the [public beta on TestFlight](https://testflight.apple.com/join/Csv8kc87). It needs iOS 17.4
or later.

## Features

Games hold Builds (ROM revisions, patched versions and hacks), and Save Profiles hold battery
saves that Builds can share or copy. A save state belongs to the exact Build, profile and core
version that made it.

Importing a ROM analyzes it and shows a review before anything is committed, so duplicates are
caught and a new revision attaches to its existing Game. Bundled No-Intro data identifies known
dumps by SHA-1 and names their Game, region and revision. Suggest Names and Suggest Game Merges
apply the same naming to Games already in the library. IPS, BPS and UPS patches create new Builds and
keep the source ROM and the patches, so a patched Build can be rebuilt and checked against its
recorded hash.

Quick Play runs a ROM outside the library, optionally with a copy of a library save, and opens
straight on the game. A session can be promoted into the library later. Toolchain detection, a
Swift port of gbtoolsid, identifies GB Studio, GBDK, audio drivers and other tools a ROM was
built with.

Library Backup exports the whole library or a single Game to a `.zip` and restores it after a
review. Game Genie and GameShark cheats are kept per Build.

Press Any can open ROM and patch files from Files and other apps. Emulation is SameBoy behind a
replaceable core boundary, with Metal video, audio, GBC color correction, DMG palettes, touch
controls in portrait and landscape, game controllers and rumble. Each Build stays pinned to the
core version it first ran on.

The app is free, including its Nostalgic, Accurate and Clean gameplay presets and screen
palettes. An optional one-time purchase, Press Any Plus, adds changing a preset's settings one by
one, alternate app icons, Auto State history, Timed States, screen recordings longer than a minute,
more print backgrounds, a longer history of prints and screenshots, rewind, slow motion, a layout
editor, Super Game Boy borders, GB Studio save migration, and a choice of hardware to run each
game on, from the Game Boy Pocket to the Super Game Boy and Game Boy Advance.

## For GB Studio developers

A GB Studio build rejects a save written by another build, so Press Any carries progress over by
matching variables by name. Ship a ZIP with the ROM, its `globals.i` and a first-boot `.sav`, and
have the game write a no-progress save as soon as it boots, and a player's old save migrates the
moment they import the new build. [GB Studio builds](docs/gb-studio-builds.md) has the details.

## For any web page

The [web player](WebPlayer/README.md) puts a Game Boy or Game Boy Color game in a web page with Press
Any's emulator and touch controls, for an itch.io page, a site of your own, or GB Studio's web export.

## Building

Clone with submodules, since SameBoy and mGBA are two:

```bash
git clone --recurse-submodules https://github.com/thisjustin816/press-any.git
```

In an existing checkout, run `git submodule update --init`.

The Swift package tests run anywhere Swift 6.1 or later is installed:

```bash
make test-core
make test-sameboy-bridge   # Linux only
```

The app needs macOS with Xcode, XcodeGen and RGBDS (`brew install xcodegen rgbds`):

```bash
make bootstrap   # builds SameBoy's open boot ROMs and generates PressAny.xcodeproj
make test
```

To install it on your own iPhone with a free Apple ID, follow
[Installing Press Any on an iPhone](docs/device-build.md). For TestFlight uploads and App Store
screenshots without a Mac, follow [TestFlight and App Store screenshots](docs/testflight.md).

## Documentation

- [Privacy policy](PRIVACY.md)
- [Product](docs/product.md): what the app is and how it behaves, including what v1 still needs.
- [Backlog](docs/backlog.md): what's built and what's left.
- [Acceptance matrix](docs/acceptance-matrix.md): the L1-L4 evidence levels CI and device checks
  use.
- [CI](docs/ci.md): what each CI job runs.
- [Release](docs/release.md): TestFlight uploads, releases and refreshing the No-Intro data.
- [TestFlight and App Store screenshots](docs/testflight.md): signing, uploads, beta releases and
  the Screenshots workflow.
- [Installing on an iPhone](docs/device-build.md): building from a Mac with a free Apple ID.
- [Device checks](docs/mvp-verification.md): physical-iPhone regression checks.
- [GB Studio builds](docs/gb-studio-builds.md): what to ship so a player's save migrates.
- [App detection](docs/app-detection.md): how a game can tell it's running in Press Any.
- [Web player](WebPlayer/README.md): adding it to a page, its options, and building it.
- [Screen recording](docs/screen-recording.md): what a recording keeps and its file layout.
- [File types and other emulators](docs/file-types.md): which types Press Any registers, and why
  it lists other emulators' types.
- [Library Backup format](docs/backup-format.md): what a backup or Game package contains.
- [Naming](docs/NAMING.md): product, technical and persistent names.
- [Test ROMs](TestROMs/README.md): the original test ROMs and how they're built.
- [AGENTS.md](AGENTS.md): rules for coding agents working in this repository.

## Dependencies

- [SameBoy](https://github.com/LIJI32/SameBoy), a git submodule at
  `Packages/EmulatorKit/Dependencies/SameBoy`. Only its core and open boot ROMs are built.
- [mGBA](https://github.com/mgba-emu/mgba), a git submodule at
  `Packages/EmulatorKit/Dependencies/mGBA`. Only its Game Boy Advance core is built.
- [GRDB.swift](https://github.com/groue/GRDB.swift) through Swift Package Manager.
- [gbtoolsid](https://github.com/bbbbbr/gbtoolsid), ported to Swift. Its tests run against the
  original in CI.
- No-Intro's [DAT-o-MATIC](https://datomatic.no-intro.org) Game Boy, Game Boy Color and
  Game Boy Advance data, reduced to `KnownDumps.json` by `Scripts/generate-known-dumps.py`. No ROMs ship.

[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) records the pinned versions and their licenses.

## License

Press Any's own source is licensed under [Apache-2.0](LICENSE). Dependencies keep their own
licenses. The repository contains no commercial game images, saves or Nintendo boot ROMs.
[TestROMs](TestROMs/README.md) holds small original test ROMs built from source.
