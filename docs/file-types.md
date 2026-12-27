# File types and other emulators

iOS gives each file one type, and the share sheet offers an app only when its `CFBundleDocumentTypes`
lists that type. When another emulator is installed and declares the same extension under its own
type, Files can give the file that type, and Press Any stays out of the share sheet unless it lists
that type too. Import Files in the library's + menu doesn't depend on any of this, so it is the way
around a missing share sheet entry. How Press Any Works, in Settings, says so.

The registrations live in `Config/PressAny-Info.plist`. `testAppRegistersTheFileTypesUsedByItsPickers`
checks them.

## Types Press Any registers

| File | Type | Rank | Where it comes from |
| --- | --- | --- | --- |
| `.gb` | `com.thisjustin816.emulator.rom.gb` | Owner | Press Any's own, in `UTImportedTypeDeclarations` |
| `.gbc` | `com.thisjustin816.emulator.rom.gbc` | Owner | Press Any's own |
| `.gba` | `com.thisjustin816.emulator.rom.gba` | Owner | Press Any's own |
| `.sav`, `.srm` | `com.thisjustin816.emulator.save` | Owner | Press Any's own |
| `.ips`, `.bps` | `com.thisjustin816.emulator.patch.ips`, `.bps` | Owner | Press Any's own |
| `.ips` | `com.apple.ips` | Alternate | iOS 27.2 types `.ips` as its own crash-report type, which takes the place of Press Any's in Files; listing it at Alternate offers Press Any for patches while crash reports keep opening where they did |
| `.zip` | `com.pkware.zip-archive`, `public.zip-archive` | Alternate | Files types a `.zip` as the first; listing only the second left Press Any out of the share sheet |
| `.parec` | `com.thisjustin816.emulator.recording` | Owner | Press Any's own format, so it's in `UTExportedTypeDeclarations`; `testAppOwnsTheTypeItsSharedRecordingsHave` checks it |

## Other emulators' types

Each is listed beside Press Any's own so its files are offered too. Except where the table says
otherwise, they were read from the emulator's own `Info.plist` on GitHub on 2026-12-04.

| Emulator | Type | Covers | Rank | Source file |
| --- | --- | --- | --- | --- |
| Delta | `com.rileytestut.delta.game.gbc` | `.gb` and `.gbc` ROMs | Owner | rileytestut/Delta, `Delta/Supporting Files/Info.plist`. Its zip entry uses `com.pkware.zip-archive`, which is listed. No save or patch type. |
| Delta | `com.rileytestut.delta.game.gba` | `.gba` ROMs | Owner | The game type Delta's skins name for the GBA, which for the Game Boy is also its file type. Not read from its `Info.plist`. |
| Provenance | `com.provenance.rom.gb`, `com.provenance.rom.gbc` | ROMs (`.gbc` also maps `.sgb`) | Owner | Provenance-Emu/Provenance, `Provenance/Provenance-Info.plist` on `develop`. No save or patch type. |
| SameBoy | `com.github.liji32.sameboy.gb`, `com.github.liji32.sameboy.gbc` | ROMs | Owner | LIJI32/SameBoy, `Cocoa/Info.plist`. No save, patch or zip type. |
| RetroArch | `com.retroarch.gb`, `com.retroarch.gbc` | ROMs | Owner | libretro/RetroArch, `pkg/apple/iOS/Info.plist`. No save, patch or zip type. Also declares `com.retroarch.cgb` and `.sgb`, not listed. |
| Manic EMU | `public.aoshuang.game.gb`, `public.aoshuang.game.gbc` | `.gb` and `.gbc` ROMs | Owner | Manic-EMU/ManicEMU, `ManicEmu/ManicEmu/Resources/Info.plist` |
| Manic EMU | `public.aoshuang.gamesave` | `.sav`, `.srm` and other systems' saves (`.dsv`, `.nvr`, `.flash`, `.eep` and more) | Alternate | same file |
| Manic EMU | `public.aoshuang.zip` | `.zip`, `.7z`, `.rar` | Alternate | same file. Its arcade, DOS, C64, Amiga and BIOS types also claim `.zip`; they aren't listed. |

Folium declares no document or file types. No emulator read here declares `.ips` or `.bps`.

Alternate, not Owner, where one type spans many systems or formats (saves, zips), so a tap on a file Press Any
doesn't play keeps opening in the app that owns it.

## Adding another emulator's type

1. Get the identifier from the emulator's own `Info.plist` (an open-source app's repository) or from
   Files: long-press the file, Get Info, and read Kind. Record where it came from in the table above;
   a type guessed from a name is a bug waiting to happen.
2. Add it to the matching `CFBundleDocumentTypes` entry, or to its own Alternate entry when it
   spans other systems' files.
3. Add it to `testAppRegistersTheFileTypesUsedByItsPickers`.
4. On a device with that emulator installed, share the file from Files and confirm Press Any is
   offered (More if needed) and opens the right screen.

Listing `public.data` instead would offer Press Any for every file on the phone, so it isn't used.
