# File types and other emulators

iOS gives each file one type, and the share sheet offers an app only when its `CFBundleDocumentTypes`
lists that type. When another emulator is installed and declares the same extension under its own
type, Files can give the file that type, and Press Any stays out of the share sheet unless it lists
that type too. Import Files in the library's + menu doesn't depend on any of this, so it is the way
around a missing share sheet entry. The Welcome screen says so.

The registrations live in `Config/PressAny-Info.plist`. `testAppRegistersTheFileTypesUsedByItsPickers`
checks them.

## Types Press Any registers

| File | Type | Rank | Where it comes from |
| --- | --- | --- | --- |
| `.gb` | `com.thisjustin816.emulator.rom.gb` | Owner | Press Any's own, in `UTImportedTypeDeclarations` |
| `.gbc` | `com.thisjustin816.emulator.rom.gbc` | Owner | Press Any's own |
| `.sav`, `.srm` | `com.thisjustin816.emulator.save` | Owner | Press Any's own |
| `.ips`, `.bps` | `com.thisjustin816.emulator.patch.ips`, `.bps` | Owner | Press Any's own |
| `.zip` | `com.pkware.zip-archive`, `public.zip-archive` | Alternate | Files types a `.zip` as the first; listing only the second left Press Any out of the share sheet |

## Other emulators' types

Each is listed beside Press Any's own so its files are offered too.

| Emulator | Type | Covers | Rank | Source |
| --- | --- | --- | --- | --- |
| Delta | `com.rileytestut.delta.game.gbc` | `.gb`, `.gbc` ROMs | Owner | Added with the first share-sheet work; not re-read since |
| Provenance | `com.provenance.rom.gb`, `com.provenance.rom.gbc` | ROMs | Owner | Same |
| SameBoy | `com.github.liji32.sameboy.gb`, `com.github.liji32.sameboy.gbc` | ROMs | Owner | Same |
| RetroArch | `com.retroarch.gb`, `com.retroarch.gbc` | ROMs | Owner | Same |
| Manic EMU | `public.aoshuang.gamesave` | `.sav`, `.srm` and other systems' saves (`.dsv`, `.nvr`, `.flash`, `.eep` and more) | Alternate | Manic EMU's `Info.plist`, `UTExportedTypeDeclarations`, read on 2026-12-04 from github.com/Manic-EMU/ManicEMU at `ManicEmu/ManicEmu/Resources/Info.plist` |

Alternate, not Owner, where one type spans many systems or formats, so a tap on a file Press Any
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
