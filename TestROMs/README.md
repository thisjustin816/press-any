# test-roms-v1

Small original Game Boy, Game Boy Color and Game Boy Advance test ROMs for screenshot-testing an emulator app.
Each gameplay ROM shows its name, the SDK and its exact version, and "GB" or "GBC", plus a bouncing sprite and a
pressed-button indicator, so gameplay screenshots look alive and input is visible. Everything is built
from the source in `src/`. No commercial ROMs, boot ROMs, fetched games, toolchain installs or build
caches are included.

`manifest.json` lists every ROM and patch with filename, system, SDK, SDK version, mapper, SHA-256,
size, `hero` and `tags`, and each ROM's header flags: CGB flag, SGB flag, old licensee and new
licensee. Game Boy Advance ROMs are under `gba_roms`, without the Game Boy header flags. Patch entries name their source and target ROM. `SHA256SUMS` covers
everything in `roms/` and `patches/` (`sha256sum -c SHA256SUMS` from this directory).

## Layout

| Path | Contents |
| --- | --- |
| `roms/` | the built `.gb`, `.gbc` and `.gba` files, flat |
| `patches/` | `.ips` and `.bps` patches |
| `globals/` | GB Studio 4.3.2 globals exports for the original DMG and GBC projects, bundled only in app tests |
| `src/<rom-name>/` | source, `build.sh` and `LICENSE` (plus `NOTICE` and any third-party license text) for each ROM |
| `src/patch-tools/` | builds and self-checks the IPS and BPS patches |
| `src/release-tools/` | `roms.json` (tags, heroes, SDK names) and `make_manifest.py` |
| `build.sh` | rebuilds everything from clean |

## ROMs

| File | System | SDK and version | Mapper | Notes |
| --- | --- | --- | --- | --- |
| `gbdk450-dmg.gb` | GB | GBDK-2020 4.5.0 | ROM ONLY | hero |
| `gbdk406-dmg.gb` | GB | GBDK-2020 4.0.6 | ROM ONLY | older 4.0.x |
| `palette-dmg.gb` | GB | RGBDS 1.0.4 | ROM ONLY | four BG shades and OBP0/OBP1 sprite rows; A maps sprite color 1 to shade 0 |
| `rgbds-dmg.gb` | GB | RGBDS 1.0.4 | ROM ONLY | pure assembly, hero |
| `sgb-packets.gb` | GB | RGBDS 1.0.4 | ROM ONLY | SGB flag, licensee 0x33; sends a Super Game Boy palette and border |
| `header-sgb-licensee-00.gb` | GB | RGBDS 1.0.4 | ROM ONLY | SGB flag with old licensee 0x00, which the Super Game Boy ignores |
| `header-licensee-01.gb` | GB | RGBDS 1.0.4 | ROM ONLY | old licensee 0x01 (Nintendo) |
| `header-licensee-33-01.gb` | GB | RGBDS 1.0.4 | ROM ONLY | old licensee 0x33, new licensee "01" (Nintendo) |
| `header-sgb-licensee-33-01.gb` | GB | RGBDS 1.0.4 | ROM ONLY | SGB flag and Nintendo's new licensee |
| `gbstudio-dmg.gb` | GB | GB Studio 4.3.2 | MBC5+RUMBLE+RAM+BATTERY | mono mode, hero |
| `hugedriver-dmg.gb` | GB | hUGEDriver a3cbd0c, RGBDS 1.0.4 | ROM ONLY | plays hUGEDriver's sample song |
| `zgb-dmg.gb` | GB | ZGB v2023.0 on GBDK-2020 4.1.1 | MBC1 | |
| `gbdk450-gbc.gbc` | GBC | GBDK-2020 4.5.0 | ROM ONLY | GBC-only, header 0x143 = 0xC0 |
| `gbdk450-dual.gbc` | GBC | GBDK-2020 4.5.0 | ROM ONLY | dual-mode (0x80), inverted gray on DMG, color on GBC, hero |
| `gbdk450-link.gbc` | GBC | GBDK-2020 4.5.0 | ROM ONLY | dual-mode (0x80), trades the D-pad with a linked console |
| `gbdk450-trade.gbc` | GBC | GBDK-2020 4.5.0 | ROM ONLY | dual-mode (0x80), trades blocks of data with a linked console |
| `ir-link.gbc` | GBC | RGBDS 1.0.4 | ROM ONLY | GBC-only, trades blocks of data with another console by infrared |
| `knock.gbc` | GBC | RGBDS 1.0.4 | ROM ONLY | dual-mode (0x80), knocks at 0xFF64 to learn whether it runs in the app |
| `rgbds-gbc.gbc` | GBC | RGBDS 1.0.4 | ROM ONLY | GBC-only (`rgbfix -C`) |
| `header-sgb-cgb.gbc` | GBC | RGBDS 1.0.4 | ROM ONLY | dual-mode (0x80) with the SGB flag and licensee 0x33 |
| `gbstudio-gbc.gbc` | GBC | GB Studio 4.3.2 | MBC5+RUMBLE+RAM+BATTERY | color mode, hero |
| `mbc5-battery.gb` | GB | GBDK-2020 4.5.0 | MBC5+RAM+BATTERY | 8 KB cart RAM; save counter +1 per boot and per A press, hero |
| `gbdk450-rev-v1.0.gb` | GB | GBDK-2020 4.5.0 | ROM ONLY | revision pair v1.0, hero |
| `gbdk450-rev-v1.1.gb` | GB | GBDK-2020 4.5.0 | ROM ONLY | v1.1: new text, faster ball |
| `gbdk450-badsum.gb` | GB | GBDK-2020 4.5.0 | ROM ONLY | header checksum (0x14D) deliberately wrong |
| `gba-buttons.gba` | GBA | Clang, LLD and llvm-objcopy 18.1.3 | SRAM save | ten button indicators, a tone on each side, a sampled tone and a save counter |
| `gba-tilt.gba` | GBA | Clang, LLD and llvm-objcopy 18.1.3 | none | tilt readings, and a square that rolls toward the low edge |
| `gba-turn.gba` | GBA | Clang, LLD and llvm-objcopy 18.1.3 | none | turn reading, and a motor that A and B run |
| `gba-light.gba` | GBA | Clang, LLD and llvm-objcopy 18.1.3 | none | light reading, and a square that moves right in more light |
| `gba-clock.gba` | GBA | Clang, LLD and llvm-objcopy 18.1.3 | 128 KB flash save | the date and time, and counts of boots and A presses |
| `gba-link.gba` | GBA | Clang, LLD and llvm-objcopy 18.1.3 | none | the buttons held on each of up to four linked consoles |

`patches/gbdk450-rev-v1.0-to-v1.1.ips` and `.bps` turn v1.0 into v1.1. The bad-checksum ROM is
rejected by PyBoy ("Cartridge header checksum mismatch") and runs once the byte is corrected.

## Toolchain versions (pinned)

Versions were chosen on 2026-10-04 from the upstream tag lists (the GitHub API is not reachable from
the build environment, so "latest" means the highest release tag listed).

| Tool | Version | Source |
| --- | --- | --- |
| GBDK-2020 (latest 4.x) | 4.5.0 | release `gbdk-linux64.tar.gz`, sha256 `d7857a5f6d135ee4c249043ca26aad9f2ec8ab5d4106d97720d404114f42605c` |
| GBDK-2020 (older 4.0.x) | 4.0.6 | release `gbdk-linux64.tar.gz`, sha256 `fecdadbeb5dcab5ceebff67ff4a7630bf6f572880d4e86ac600585d8064dc7c1` |
| GBDK-2020 (for ZGB) | 4.1.1 | release `gbdk-linux64.tar.gz`, sha256 `221d0b0834709db65717f98f3eb10fc0d60039b054aa76eb93d020d0ae7bfa5a` |
| RGBDS | 1.0.4 | release `rgbds-linux-x86_64.tar.xz`, sha256 `3e19e50ea602e316be709160acaf0a708b1fa6d32d219ec541f244442895dbb7` |
| GB Studio | 4.3.2 | `gb-studio-cli` built from tag `v4.3.2` (commit `ccb891b2670134ba8237416772eea4ed09d34e1e`), Node 22.22.0, bundled GBDK 4.5.0 |
| hUGEDriver | untoxa/hUGEDriver commit `a3cbd0cea48e6784d7f625066d0300f7cb075926` | fetched by `src/hugedriver-dmg/build.sh` and hash-checked, not kept in the repository |
| ZGB | tag `v2023.0`, commit `ffca1a1bcb8407a592ec559d5dfac9bebc543836` | not vendored; `ZGB_PATH` |
| ZGB-Template | commit `37a5da36e04ed6551ce15cb94804450c3b77c7dc` | structural reference only, nothing copied |
| LLVM | 18.1.3 | Ubuntu 24.04 packages `clang`, `lld` and `llvm` |
| Python | 3.11.15 | asset scripts, patch tools, manifest |
| PyBoy | 2.7.0 | used to check the ROMs, not needed to build |

ZGB v2023.0 does not link with GBDK 4.5.0 (duplicate `.refresh_OAM`) and needs `sdcc -msm83`, which
4.0.6 lacks, so it is built with 4.1.1.

## Rebuilding

Install the toolchains above somewhere with a short path (GBDK-2020 4.5.0 aborts on long paths), then:

    GBDK_450=/opt/gbdk GBDK_406=/opt/tc/gbdk406 GBDK_411=/opt/tc/g411/gbdk \
    RGBDS_HOME=/opt/tc/rgbds ZGB_PATH=/opt/tc/zgb GBSTUDIO_CLI=gb-studio-cli ./build.sh

`build.sh` deletes `roms/`, `patches/`, `manifest.json` and `SHA256SUMS`, builds every ROM, builds and
self-checks the patches (each is applied back to v1.0 and compared with v1.1), then regenerates the
manifest and checksums. Each ROM also builds on its own with `OUT_DIR=<dir> sh src/<rom-name>/build.sh`.

To repackage: `cd ..; zip -X -r test-roms-v1.zip test-roms-v1`.

Reproducibility: two clean runs gave identical bytes for every ROM except the two GB Studio ones, whose
bytes differ between builds (not investigated). The shipped GB Studio hashes are the ones in
`manifest.json`; a rebuild changes them and the manifest with them.

The palette fixture draws background shade 0..3 at x=0,8,16,24 on y=0. Sprite rows at y=32
and y=48 use OBJ0 and OBJ1 respectively, with raw colors 1..3 at x=0,8,16. Holding A maps
sprite color 1 to shade 0, covering all four entries despite transparent raw color 0. The
SameBoy package tests check its pixels headless with the boot logo shown and skipped.

`gba-buttons.gba` uses no SDK. It lights an indicator for each held button and slides a square
along the bottom. Holding L plays 440 Hz on the left, R plays 880 Hz on the right, and A plays a
512 Hz sampled tone on both, so a test can tell the shoulder buttons, the sides and the console's
two kinds of sound apart. Its counter is saved as `PA` and a 16-bit little-endian number at the
start of SRAM, and goes up by one at each boot and each A press. The header leaves out Nintendo's
logo, so a real console's boot program refuses it.

`gba-tilt.gba`, `gba-turn.gba` and `gba-light.gba` are one program in `src/gba-sensors/`. Emulators pick a
cartridge's extra hardware by its game code, so the first has the code of a game with a tilt sensor
(`KYGE`), the second that of a game with a turn sensor and a motor (`RZWE`) and the third that of a
game with a light sensor (`U3IE`), whose reading falls in more light. They hold nothing else of those
games. The readings are on screen and at 0x02000000 as 16-bit tilt x, tilt y, turn and light. In
`gba-turn.gba` A runs the motor all the time and B for half of each frame. The files the GBA ROMs
share are in `src/gba-common/`.

`gba-clock.gba` checks what edited copies of Pokémon Emerald need, a 128 KB flash save and a cartridge
clock. Emulators turn both on for an unknown image with that game's `pokemon emerald version` text at
0x108, which is all it holds of the game. The first byte of the save counts boots, and the first of its
second 64 KB counts A presses. The clock's seven BCD bytes are at 0x02000000.

`gbdk450-link.gbc` shows its own D-pad and the linked console's. Each console waits on the other's clock
until Start makes one of them drive it, and B and Start together use a Game Boy Color's fast clock.
Every byte holds the D-pad and a three-bit count of the bytes received so far. The report at 0xDE00
has the bytes and the counts that were wrong as 16-bit numbers, then the last byte, whether this
console drives the clock, whether it is the fast one, and a mix of every byte received.

`gbdk450-trade.gbc` links the way a trading game does. A on either console starts, and that one drives
the clock. In each round the consoles trade a 436-byte block at once in both directions, then their
D-pads once a frame for 120 frames. What a block holds depends on everything received before it. The
report at 0xDD00 has the rounds, the blocks and D-pads that came through wrong, a mix of every block
received and the frames the latest block took as 16-bit numbers, then the last D-pad, whether this
console drives the clock (1) or not (2), and the most frames one byte took.

`ir-link.gbc` talks through the Game Boy Color's infrared port. A sends a 16-byte block, a long flash
and then a short flash per bit with a short gap for 0 and a long one for 1, and the other console
answers with a block of its own. The screen is blue at first, green after a good block and red after a
broken one or no answer. The report at 0xDE00 has the good and the bad blocks as 16-bit numbers, the
D-pad held on the other console, whether the sensor sees light, and a mix of every byte received.

`knock.gbc` follows [docs/app-detection.md](../docs/app-detection.md). It reads 0xFF64 16 times,
knocks there and reads 16 more, shows both sets in hexadecimal, and ends with the name it was given or
`NO ANSWER`. The bytes are at 0xDE00 and 0xDE10. After an answer it gives the controller green and
indigo buttons. On a console every one is FF.

`gba-link.gba` runs on two to four linked consoles in the serial port's multiplayer mode. Player 1
starts eight transfers a frame, and each console sends its held buttons and a five-bit count of the
transfers it has seen. The report at 0x02000000 has the transfers, the counts that were wrong and a
checksum of everything received as 32-bit numbers, then the last transfer's four words, the player
number and whether every console is ready as 16-bit ones. Holding Select and Start switches the port
in and out of multiplayer mode over and over.

The six `automatic-model` ROMs come from one program in `src/sgb-automatic/`, assembled with each
one's text and given its header flags by `rgbfix` (`-c` Game Boy Color, `-s` Super Game Boy, `-l` old
licensee, `-k` new licensee). Each shows its name and flags above four shade bars. Every one sends a
Super Game Boy its border (CHR_TRN, PCT_TRN) and then PAL01, which colors the picture cream, orange,
teal and navy; other hardware ignores the packets, and the Super Game Boy itself ignores them unless
the header has the SGB flag and licensee 0x33. The border is a purple and gold checker with a light
frame around the picture. `Scripts/tests/sameboy_sgb_border.c` runs `sgb-packets.gb` on SameBoy's
Super Game Boy 2 with the border drawn and checks both, and the SameBoy package tests check the
palette and, on a Super Game Boy 2 and a Game Boy Player, the border. The package's header tests check which model the app's Automatic
picks for every ROM here.

## What was checked

The gameplay ROMs were run headless in PyBoy 2.7.0 and screenshotted: text legible, the sprite moves
between frames, and holding buttons changes the indicator. The dual-mode ROM was run with `cgb=True` and
`cgb=False`. The battery ROM was power-cycled three times with `pb.stop(save=True)`: the counter reached
1, then 5 after three A presses, then 6, and the save file is the 8192-byte `.ram`. hUGEDriver output
was confirmed non-silent in PyBoy's sound buffer. The IPS and BPS patches were verified only with the
round-trip in `src/patch-tools/make_patches.py`, which is my own implementation of both formats; no
third-party patcher (Flips, beat) was available to cross-check. Nothing was run on hardware, and audio
was not listened to.

`gba-buttons.gba` was run headless on mGBA. The mGBA package tests check its picture, both sides'
sound, its save and a state. They check the readings in `gba-tilt.gba`, `gba-turn.gba` and
`gba-light.gba`, the motor, and the save and clock in `gba-clock.gba`, too, and link two copies of `gba-link.gba`.

Text is small on the GBDK, RGBDS, hUGEDriver and ZGB ROMs (8x8 tile fonts at 20 columns). The GB Studio
ROMs use scaled background art and have the largest text.

## GB Studio globals regression

The `globals/gbstudio-dmg.i` and `globals/gbstudio-gbc.i` fixtures are captured from
`$TMPDIR/_gbsbuild/build/rom/globals.i` immediately after each project's `build.sh` runs.
Capture each before building the next project, which replaces that temporary directory.
They exercise the real compiler's format, including engine constants and `MAX_GLOBAL_VARS`.
The iOS app tests package each with its original ROM in a generated ZIP, import it, and check
the exact-Build attachment. The fixtures contain no game variables; small generated maps test
named variables separately. The existing CI iOS app-test job runs both cases on every code PR.

## Licenses

* Original code and assets in every `src/<rom-name>/`: MIT (`LICENSE`, "Copyright (c) 2026 Press Any test
  ROM authors").
* GBDK-2020 runtime and library linked into the GBDK ROMs (and into GB Studio and ZGB ROMs): GNU GPL v2
  with a linking exception, so the ROM is not itself put under the GPL. The notice is in each GBDK-built
  directory as `THIRD_PARTY_GBDK_LICENSE.txt`; GB Studio and ZGB directories carry theirs in `NOTICE`.
* GB Studio engine and runtime in the `gbstudio-*` ROMs: MIT, Chris Maltby and contributors (see each
  `NOTICE`).
* ZGB engine in `zgb-dmg.gb`: MIT, Gonzalo de Santos Garcia (`src/zgb-dmg/LICENSE-ZGB.txt`).
* hUGEDriver and its sample song: public domain (see `src/hugedriver-dmg/NOTICE`).
* RGBDS is a build tool only; nothing from it is linked into the ROMs.
