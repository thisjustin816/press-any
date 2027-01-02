# Press Any

Press Any is an iPhone-first Game Boy and Game Boy Color emulator. It's built for ordinary play,
and it's strongest for the people who make and test homebrew and ROM hacks: a Game keeps one
identity while its ROM changes, saves stay safe across versions, and patches keep their sources.

This document says what the app is and how it behaves. Where something isn't built yet, it
carries its target release (v1.0, v1.1, v2.0 or later); `docs/backlog.md` tracks what's done and what's
left. When a decision changes how the app behaves, update the section it touches in the same
change. There is no separate decision log.

## Principles

- **Simple by default, deep when wanted.** Presets and good defaults come first. Finer controls
  live under Customize, context menus, Advanced and Developer Mode. Don't expose a setting just
  because the code has a knob for it.
- **A ROM file is never the library identity.** The library is Game → Builds → Save Profiles.
- **Saves are never put at risk silently.** Anything that could lose or roll back a save either
  works on a copy or asks first.
- **Correct, full-speed emulation wins** over optional effects, and works fully offline.

## Platform and releases

v1.0 is published on the App Store. Development after it targets v1.1. The larger unfinished
roadmap targets v2.0 tentatively; `docs/backlog.md` separates these scopes.
Game Boy Printer emulation with printed-slip image export is prioritized for v1.1.

- iOS 17.4 or later, iPhone first. iPad keeps working but gets no special design until later.
- SameBoy 1.0.5 for GB and GBC, at the release tag `THIRD_PARTY_NOTICES.md` records, built from
  its `Core/` only. Builds pinned to the earlier 1.0.3, or to 1.0.4 or
  `1.0.5-prerelease.53+19a7b14` (the master commit before the release, under its two labels), run
  on it, and their states load. SameBoy's `iOS/` directory needs its author's written permission to ship
  on the App Store, so none of its code, artwork or layouts are used.
- mGBA 0.11.0 for GBA, at the release tag `THIRD_PARTY_NOTICES.md` records, built from its GBA core only.
  See Game Boy Advance games. Other
  systems aren't planned, but the library, storage, input and core abstractions
  mustn't rule them out.
- Light and Dark appearance. Pink actions, navy brand lettering and warm gray controller and
  icon bodies share the named colors described in `docs/NAMING.md`; native text, surfaces and
  status colors follow iOS.
- TestFlight first, then the App Store. The app is free, with one optional in-app purchase,
  Press Any Plus (see Pricing); the project's own source stays Apache-2.0 (`LICENSE`).
- The library, Game Details, Settings and every sheet are portrait. Gameplay also turns to
  landscape (see Landscape).

v1 is a good core experience: the library model with search, sorting and favorites, saves and
states with Library Backup, patching, cheats, Quick Play, Fast Forward, rumble, Bluetooth controllers,
landscape, the built-in layouts, clean screenshot sharing and artwork from a chosen game frame.
v1.2 adds screen recording, screenshots kept in a Game's Captures, carrying a GB Studio save's
progress into another build, and collections the player names and fills. v2.0 adds custom Game Boy
palettes, Super Game Boy borders, rewind, slow motion, a layout editor, tags on Games and
controller shortcuts. The larger roadmap
tentatively targets it too: local link cable play and infrared between linked games, iCloud sync,
the Community Catalog and metadata providers, smart collections, broader archive and
multi-asset imports, additional artwork providers and documents, frame advance and Quick
Actions, curated shaders, gameplay notes, external displays,
crash reporting and usage counts, and Developer Mode. The Plus screen's roadmap lists these
features, so change it with this paragraph (see Pricing).

## Pricing

Press Any is free to download and play. **Press Any Plus** is one non-consumable in-app purchase,
product ID `com.thisjustin816.PressAny.plus`, with Family Sharing on. It costs $0.99. The price
lives in App Store Connect, never in code: the app shows the App Store's localized price.

In the v1.1 development build, Plus includes:

- **Custom gameplay**: changing the settings a Gameplay preset sets one by one: Display Filter,
  Frame Blending, Color Correction, Game Boy Advance Colors, Button Bounce and Audio Filter (see
  Picture and Sound). Every
  preset (Nostalgic, Accurate and Clean) is free, and so are the Game Boy palettes under Screen
  Colors.
- **App icons**: Berry, Grape, Teal, Kiwi and Dandelion colorways of the home-screen icon, in
  Settings > App Icon. All six use a smooth, nearly front-facing button with an A printed below
  it and a closed oval well around it, with Light, Dark and Tinted variants and matching settings
  previews. The default icon is always available.
- **Auto State history**: Keep Auto States at 3, 5 or 10 (see Save states and lifecycle). Without
  Plus a game keeps its latest Auto State.
- **Timed States**: an Auto State every 1, 2, 5 or 10 minutes of library play, with Off as the
  default. Pausing restarts the interval (see Auto State).
- **Rewind**: go back through the last 5 seconds to 5 minutes of play, 30 seconds unless changed
  (see Rewind). Without Plus games keep no rewind history, and a stored length is kept.
- **Slow Motion**: 0.25×, 0.5× and 0.75× from the game menu (see Speed).
- **Model**: run Game Boy and Game Boy Color games on a Game Boy, Game Boy Pocket, Super Game Boy,
  Super Game Boy 2, Game Boy Color, Game Boy Advance or Game Boy Player (see Settings). Without
  Plus, games play on Automatic and a stored choice is kept. Automatic is free and picks the
  hardware that suits each game.
- **Print backgrounds**: Wood, Printer, Game Artwork and Custom backgrounds for Game Boy Printer
  prints (see Game Boy Printer). Transparent, Light and Dark are free.
- **Print history**: Keep Prints at 25, 50 or 100 prints and screenshots per Game (see Library).
  Without Plus a Game keeps its latest 10.
- **Layout editor**: move the Game Boy and Game Boy Advance layouts' buttons and picture, and resize
  the picture (see Layout editor). Without Plus the built-in layouts play, and stored changes are
  kept.
- **GB Studio save migration**: Migrate a Copy, Migrate to Build… and Quick Play with My Progress,
  which carry a GB Studio game's saved variables into another Build (see Build switching and
  compatibility). Migrating makes something new from a save that stays as it was, so without Plus
  that save still plays, copies, backs up and exports, and Start a New Save is free. A migration
  that has started finishes without Plus, and a migrated save stays when Plus is lost.
- **Longer recordings**: screen recordings past a minute (see Screen recording). Without Plus a
  recording stops and is kept at 1:00; recording, playing, exporting and sharing are free.

Everything else is free: play, saves, manual, Quick and slot states, close and background Auto
States, Library Backup and every export, patches, cheats, controllers, landscape, Quick Play,
Fast Forward, Frame Blending, Screen Colors, the built-in layouts, screen recordings up to a minute, and the
Game Boy Printer with its Transparent, Light and Dark backgrounds, Save or Share, Captures, pins
and the Printer Log.

Plus also includes everything on its roadmap and anything added later, at no extra cost. Some of
it will be free for everyone, too. The roadmap on the Plus screen is the v2.0 list above, without
crash reporting and usage counts, and without link play, which is free. Playing GBA games is free
too, and is separate from the Game Boy Advance Model, which is Plus and runs GB and GBC games.
Before a purchase, Buy comes above the lists, and a locked option opens the screen with that
option's feature first.
`App/Plus/PlusRoadmap.swift` holds the lists.

Plus follows these rules:

- No pop-up at launch or during play, no countdowns and no fake discounts.
- Nothing that's free is taken away.
- Data safety is never gated: saves, states, backups and exports stay free, and losing Plus never
  deletes or hides anything the player made.
- Plus is one entry in Settings, Settings > Press Any Plus. Each Plus setting shows a small Plus
  badge, and a Plus choice in a menu reads "(Plus)".
- Without Plus, Plus choices stay listed. Choosing one opens the Plus screen once and saves
  nothing; nothing reminds the player after it closes. A Plus action, such as Migrate a Copy, runs
  once Plus is bought on that screen, and closing it without buying returns to the choice the
  action was in.
- A stored Plus choice is kept without Plus, so buying or restoring brings it back. A stored LCD
  filter plays as Off, Timed States stops writing, Keep Auto States reads 1, a stored print
  background shows and exports as Transparent, and Keep Prints reads 10.
- Losing Plus, through a refund, a revocation or leaving Family Sharing, deletes nothing at that
  moment. The next Auto State write keeps the latest unpinned one and moves the rest to Recently Deleted, and
  a Game's next print moves its unpinned prints past the latest 10 to Recently Deleted. The
  chosen app icon stays until the player changes it, since iOS shows an alert for every icon
  change; the picker just locks.
- Until the App Store has answered at launch, Auto State and print history are kept, so a state
  or print written in that moment never prunes a paying player's history. Without an answer,
  features still show locked.

The Plus screen lists what Plus includes now, the roadmap with its promise, and, until it's owned,
the price with Buy and Restore Purchases. Once owned it thanks the player. If the product can't load, offline or without an App Store account,
it says so calmly with Try Again.

Ownership comes from StoreKit 2: `Transaction.currentEntitlements` at launch, then
`Transaction.updates`. Verified transactions are finished, and revoked or refunded ones don't
count. Restore Purchases calls `AppStore.sync()`. StoreKit's own on-device cache keeps Plus
working offline; there's no receipt storage, purchase server or analytics. StoreKit handles
purchase network calls; optional artwork lookups use Libretro separately. Debug builds take
`-GrantPlus YES` for screenshots and UI tests, and
`-ScreenshotLCDFilter` and `-ScreenshotModel` (a Model raw value, such as `dmg` or `mgb`, for every
game in the capture) imply it. `Config/PressAnyPlus.storekit` defines the product for Xcode
runs.

## Library model

### Game

A Game is what the player thinks of as the game. It survives ROM replacement, patching, new
versions, regional and revision variants, and Builds moving in or out. It has a UUID, a primary
title, a system, a preferred Build and a default Save Profile. A promoted hack is titled by its own
name; the base game's title stays as lineage. A hack that becomes an existing Game's Preferred
Build, in Import Review or Open Patch, offers its title for the Game ("Use Game Title: Mole Mania
DX"), on by default, only when that title is the Game's followed by more words. A hack titled
"Better" or "Co-op sync patch" leaves the Game's title alone and leads its Build's name instead
("Co-op sync patch v0.1"). Accepting keeps the old title as an alias and makes the new one the
player's, so regional title proposals leave it alone.
Moving that hack out with Make Separate Game, which suggests the hack's title for
the new Game, gives the original Game back the title the hack was made from, as long as it still
holds it as an alias; a copy leaves the title alone. A patch without hack tags offers its title only
when the words it adds to the Game's hold no digits.

A Game keeps alternate titles as aliases in an indexed table, ready for the later FTS5 index.
Library search already matches them. A No-Intro family's other regional titles become aliases
when a release joins the Game, so "Pocket Monsters Crystal" finds Pokémon Crystal. Rename Game,
in Game Details' menu or a Game's long-press menu in the library, keeps the former title as an
alias and records the player's title choice. Typing a new Game's title over the one Import Review
suggests keeps the suggestion as an alias the same way, unless it's a generic name like "game".

A Game stores whether it is a favorite. Merging Games keeps the survivor a favorite if either
was, and Make Separate Game carries the source Game's favorite state. Game titles and Build
metadata keep provenance. Documents and typed artwork come in v2.0.

A collection is a name and the Games in it, held by their IDs. A Game can be in any number of
collections, and a collection can be empty. Two collections can't share a name, ignoring case.
Merging Games moves the merged Game's memberships to the survivor; a copy merge changes none. Make
Separate Game leaves the new Game out of the source Game's collections, unless it moves the Game's
only Build, which renames the Game. A Game in Recently Deleted leaves its collections and returns
to them when restored. Deleting a collection keeps its Games, and the collection doesn't go to
Recently Deleted. Collections are free.

A Game has any number of tags. A tag is only a name on its Games: it exists while a Game has it, and
two spellings that differ in case or accents are one tag, with the library's existing spelling.
Renaming a tag to a name another tag has is refused. Merging Games keeps the tags of both, Make Separate
Game copies the source Game's, and a Game in Recently Deleted keeps its own. Library Backup carries
them with the Game. Library search matches tags. Tags are free.

A Game's statistics sum playtime across its live Builds and session counts across its live Save
Profiles. Last Played is the latest profile's last-played date; Added is the Game's creation date.
Recently Deleted Builds and profiles don't count until restored. No permanent session log is kept.

### Build

A Build is one exact playable image within a Game. It has its own UUID, and its image identity,
the SHA-256 of its bytes, never changes once committed. Changing the bytes or a patch stack makes
a new Build. A Build is either an imported ROM or a patch recipe's result. It stores a concise
name, region, language, revision and version, lineage, toolchain detection, a preferred Save
Profile, its pinned core, settings overrides, and when it was added.

- **Preferred** is the Build Play starts. It's the player's explicit choice, never changed just
  because another Build was played.
- **Base** marks the clean original that patches build from. A Game has at most one Base Build:
  marking or importing a new one demotes the old. A Game made only of hacks may have none.
  Recipes keep their exact source Build and hash whatever happens to the Base mark.
- A Game holds one Build per image.

Each Build has one plain-text note, shown and edited in Build Details (Build Info in its menu). Saving
preserves whitespace; Cancel leaves the stored note alone, and saving an empty note clears it.
FTS5 search over notes comes later. Build Details also shows its accumulated playtime. A session
adds the same played time to its Build and Save Profile on background and close, counting only
time since the last write. Playtime is real time spent playing: Fast Forward adds only the time
that passed, not the faster game time, and paused time adds nothing. Game Details shows the Game's combined statistics. A separate
statistics screen comes later.

v2.0 adds a lightweight timeline (versions, hashes, parents, notes, import and activation history)
and a Build comparison screen. The comparison engine (changed bytes and ranges, size, banks,
header) exists; the screen doesn't yet.

### Save Profile

A Save Profile is a named playthrough with one current battery save, such as Main, Nuzlocke or
Testing. Profiles can be blank, duplicated, imported from a `.sav` or `.srm`, or promoted from Quick Play,
and they're listed flat, with a subtle "copied from" note rather than a tree. Compatible Builds
can deliberately share one. A Build remembers its preferred profile and falls back to the Game's
default.

Each profile records playtime, session count and last played. Once played, its row in Game Details
shows playtime and a relative last-played time under its name.

Each profile records the Build that last wrote its battery save. Save compatibility declarations
belong to a symmetric pair of Builds, so they apply to every profile played between that pair.
They leave save states scoped to their exact Build.

There is no rolling battery-save history. Isolation comes from duplicating profiles. A profile
can carry only narrow playthrough settings (cheats, RTC offset, rewind where it makes sense; all
v2.0), never a full fifth settings layer.

Steps that change a save keep it first in a safety copy: loading a state that takes the save back,
rewinding past an in-game save, switching Builds, Replace from File, replacing a save from Quick Play, Use It Anyway and a restore
that replaces it. A safety copy is a Save Profile that records the step that kept it. A profile has
one copy for each step, which the next step of that kind refreshes and renames after its source's
current name. Before switching Builds, each Build that wrote the save has its own copy, so going
from A to B and back to A keeps A's save as well as B's. A restore makes a new copy each time. A
library upgraded from a version that didn't record the step marks a copy by its name: one copied
from another save whose name ends with a step's words, such as "before import".

Game Details lists a save's safety copies folded under it as Kept Copies, and leaves them out of
Play with Save and Preferred Save. A copy whose source was deleted is listed on its own. Put Back on
a copy writes its save, writer and clock back into the profile it came from, after keeping that
profile's save as "<profile> before putting back", so putting that copy back undoes it. The copy
put back stays as it is. A safety copy the game saves into, or that the player renames, becomes a
playthrough of its own: it leaves the group and the next step makes a new copy.

### Save state

A save state belongs to one exact context: Build, Save Profile, image hash, core and state
serialization version. States never load across Builds, even when the Builds share a battery
save. Each state records its time and playtime. Manual, Quick, slot and Auto States also keep a
thumbnail and an optional name. Each Build + Save Profile can keep one Quick State, replaced by
Quick Save, and one state per numbered slot. A state records its slot number, if it has one, and
whether it is pinned against automatic cleanup. Manual states, Quick States, slot states,
lifecycle Auto States and crash-recovery checkpoints are separate kinds.

### Patch recipe

A recipe records its exact base Build and hash, its ordered IPS, BPS or UPS patches, each step's
enabled state, each enabled step's input SHA-256, and the hash of its result. The executable
identity is the result's hash, not the recipe.

### Cheat

A cheat belongs to one Build, because its codes only fit that Build's exact ROM. The
`build_cheats` table keeps its name, its codes (one per line, applied
together), whether it's on, its place in the list, and when it was made and last changed. Each
Build also has a Cheats On switch for all of its cheats. Copying a Build copies its cheats, and
moving a Build or merging Games keeps them. They go to Recently Deleted with their Build, come
back with it, and are purged with it.

### Managed assets

Every binary (ROMs, patches, saves, states, thumbnails, artwork, variable maps) is a managed file
with a content hash, kind, size, relative path, original filename, provenance and integrity
status. Source assets are irreplaceable; generated patched ROMs are rebuildable cache.

The `image_fingerprints` table stores each source image's SHA-256, bank size, 64-bit bank hashes
in one blob, header title, cartridge type, RAM size code and CGB flag. Import records this evidence;
launch fills missing rows from existing source files and retries unreadable images next launch.
A backup carries them, so a restore without ROMs can still match a new Build to its Game in
Import Review, which matches on them. An older backup without them has them rebuilt from the ROMs
it placed, as soon as the restore finishes. Purging a source image removes its fingerprint. Patched Builds use their imported base's evidence;
generated images receive no fingerprint. These records are metadata, so Check Library Files does
not treat them as files.

## Storage and integrity

- Metadata lives in GRDB and SQLite. Binaries live in a managed folder in Application Support,
  never in the database and never in Files, where content-addressed paths could be renamed.
- Exact duplicate images share one file. A Build's UUID, not its hash, owns user records, so a
  copied Build can share a file without sharing saves.
- Files are placed before the database points at them, so a failed commit can leave an orphan to
  clean up but never a record pointing at a missing file. A failed import leaves no half-made Game
  or Build.
- Atomic writes use `F_FULLFSYNC` where available and sync the directory after the rename.
- The battery save is written whenever the game changes it, checked at most every five seconds of
  play, on its own queue so writes don't disturb frame pacing. An MBC3 cartridge's clock is saved
  after its RAM with the time it was read, so the save reads differently every second; a save whose
  RAM is the same and whose clock only kept time doesn't count as a change, so it isn't rewritten
  and a state isn't older than it. A game that sets or halts its clock does change it.
- Battery saves and save states are checked against their recorded SHA-256 before they reach the
  core, hashing the bytes already read. A mismatched battery save stops the launch, and a
  mismatched state isn't loaded, so the game boots from its battery save and says the resume point
  was kept. Either file is marked corrupt and left untouched: loading a damaged save would let the
  next flush write it back as the player's save.
- Before writing a battery save, the app writes the hash it's about to have to a `.pending` file
  beside it, and removes that file once the database records the hash. If the app closes in
  between, the next load finds a file matching the pending hash, records it and plays it, including
  a profile's first save. A file the pending hash doesn't match is treated as damaged.
- A mismatch with no matching pending hash can still be a good save, such as one written by an
  older version that closed before recording it, so the stopped launch asks: Use It Anyway, Start a
  New Save, or Cancel. Use It Anyway first keeps the file as found in "<profile> before playing",
  then records it as the profile's save and starts the game. The alert also points to Replace
  from File on the Game's page.
- Launch rehashes the ROM and patches it's about to use. Settings > Check Library Files rehashes
  every ROM and patch on demand, marks damaged ones, reports missing files, and removes files
  nothing uses and temporary files an interrupted write left over ten minutes ago. It runs only
  when asked, since rehashing a big library at every launch would slow startup. Missing generated
  ROMs aren't reported as missing or damaged because launch can rebuild them.
- Automatic cleanup removes only disposable data: expired Quick Play sessions and staged copies
  an interrupted import left, and patched ROMs when space is short. It never touches source ROMs,
  patches, saves, documents, artwork or captures.
- When the device has less than 500 MB free for important use, patched ROMs are removed from the
  cache, least recently played first, until there's 500 MB free again or nothing more can go. A
  patched ROM's last play is its Builds' newest save state, since every game closed normally
  leaves an Auto State, or else when it was made. This runs at launch and before a patched ROM is
  written, and follows Clear Patched ROM Cache's rules: it keeps the running game's ROM and one
  whose base ROM or patch file is missing.
- Cleanup leaves alone the files an operation is placing or playing. Expired Quick Play sessions
  and staged copies go at launch, before any game, import or Quick Play session can start. Imports,
  patched Builds and variable maps hold the files they place until the library records them, and a
  running game holds its ROM, so cache trimming, Clear Patched ROM Cache and Check Library Files
  skip them. Check Library Files also looks a file up again before removing it, since an import
  may have recorded it during the check. Anything that reads a patched ROM (export, the save
  check, toolchain refresh, patch matching, Technical Info's header) holds it until it's read,
  along with any patched ROM it's rebuilt from.
- Settings > Library > Storage shows the library's total and the device's available space.
  Your Data lists Game ROMs, Patches, Saves, Save States (including thumbnails), Artwork and
  Other (including variable maps). Rebuildable and Temporary lists Patched ROM Cache and the
  Quick Play workspace, including kept sessions. Empty categories read None. Quick Play opens
  the existing Sessions list for resume, promotion and discard.
- Clear Patched ROM Cache asks first, then removes generated ROM files while keeping their
  asset records, base ROMs and patches. A generated ROM whose base ROM or patch file is missing
  stays, since it's then the only copy. It protects the running session's ROM, including copies
  of a Build that share the file, and refreshes the sizes. Launch and ROM export rebuild a missing
  patched ROM and check its recorded hash. Recently Deleted files count in their asset categories.

### Exports and the Files folder

Export ROM on a Build and Export Save on a Save Profile open the system share sheet, whose Save to
Files keeps the file wherever the player picks. The file is temporary and goes when the sheet
closes, so a canceled share leaves nothing behind. Both are free. Export Save shares the battery
save as a `.sav`, and Export ROM the Build's ROM (the original, or the rebuilt patched ROM).

Export ROM goes straight to the share sheet when there's nothing to bundle. When the Game has a
save, or the Build has a GB Studio globals file, it first offers two switches, both off:

- **Include Save** adds a save. With several, Save Profile picks which, starting from the save the
  Build plays; safety copies aren't listed. Save Size offers the sizes Export Save would.
- **Include Variable Map** adds the globals file attached to the Build most recently, the one a save
  migration uses. A symbol file isn't offered.

With both off the ROM is shared on its own. With either on, the share is a ZIP with the files at its
root. The ZIP and the save take the ROM's name, whatever the save's size, so an emulator that pairs
files by name loads the save. The globals file is always `globals.i`, the name ZIP import looks for,
so opening the ZIP in Press Any offers Attach Variable Map.

A ROM is shared under its canonical name:

Names use No-Intro for the game and GoodTools' codes for what was done to it:

- A good copy of a known dump takes No-Intro's name with GoodTools' verified mark, "Moon Garden
  (USA) (Rev 1) [!].gbc", and a bad one adds `[b]`. Import Review suggests the same name.
- A hack or translation of a known dump takes that dump's name, then the modification in brackets.
  A hack names itself with its author and version, "[Night patch by Jane v0.3]", or "[Hack by Jane
  v1.3]" without a title of its own, as when its title is the Game's. A translation takes
  GoodTools' form, "[T+Eng1.03_Jane]", with a three-letter language code. A patched copy with
  nothing recorded about it adds "[Hack]", so it never passes for the dump.
- Anything else is named from its metadata in No-Intro's order and spelling: "Title (Region)
  (En,Fr) (Rev A) (v1.2) (Beta 2)", with a date version after the status as No-Intro writes it,
  "(Beta) (2000-02-21)", an ASCII title, a leading article moved to the end ("Legend of Zelda,
  The") and "Proto" for a prototype. Only letters that become ASCII lose their accents, so
  Japanese titles keep their kana as written. A hack keeps the base game's name with the
  modification after it, as above, unless it lives in a Game of its own titled as the hack: then
  it's named by that title, with its version, status, author and translation, "Pokemon PureGreen
  (v2.7.8).gbc", and the base dump's region and revision stay out. A patch named for what it
  fixes, or a hack in its base game's Game, keeps the base name. Import Review's Suggested
  Filename follows the same rules.
  Title matching folds accents and reads "Moon Garden, The" as "The Moon Garden", so an exported
  file finds its own Game again.

A save exports at the size the library holds it, under a plain name, "Moon Garden - Main.sav". A
cartridge writer sizes a save from the cartridge, so a 128 KB save written to a cartridge with a
32 KB chip wraps over its own data, and an 8 KB save may need to be 32 KB for a chip that size.
For a cartridge with plain banked RAM, Export Save therefore asks for a size when the save can
change size, with every real RAM size (8, 32, 64 or 128 KB) in one list, smallest first: from the
smallest that holds everything but an erased `0xFF` tail, marked minimum, through the original,
marked original, to the most the cartridge's mapper reaches, which is 32 KB for MBC1 and MBC3 and
128 KB for MBC5. A smaller file is the start of the original. A larger file is the original
followed by erased `0xFF` bytes, the same bytes the core fills missing RAM with. Either has its
size in its name, "Moon Garden - Main (8 KB).sav", and loads back into Press Any at the size the
game declares. The original keeps the plain name. No size below the data is offered. The save is
exported at its own size, with no question, when nothing else is offered: when the cartridge
keeps a clock after its RAM, is MBC2, MBC7, MMM01, TPP1 or HuC3, or has a mapper whose limit isn't
known, when its length isn't what the header declares, or when the header can't be read. The
header comes from the Build that last wrote the save, else the Game's preferred Build. Every size
is free, and an export never changes the profile.

Press Any has a folder in the Files app for the backups it writes, with an Exports folder inside.
Settings > Library > Back Up Library writes an ordinary `.zip` backup there and offers sharing.
Game Details > More > Export Game writes a Game package in the
same format. ROMs are off by default; including them makes the backup personal and unsuitable
for sharing. A summary shows counts and approximate size before export, and progress appears
while the archive is written. A backup adds a numbered copy when a filename already exists.
Later bug reports land in the same folder.

The Exports folder is the app's own Documents folder, which Files shows under Press Any, so
deleting the app deletes it with the library. The outcome of Back Up sits in a card pinned to the
bottom of the screen, outside the list, so it shows however far the list is scrolled: progress
while the archive is written, then either "Backup saved" with its filename, a share button and a
note that the copy goes with the app and should be shared to iCloud Drive or another place to keep
it, or "Backup failed" with the reason. A success or failure also taps the haptic. How Press Any
Works, in Settings, says where exports and backups go.

## Importing

The pipeline is Analyze → Import Plan → Import Review → transactional commit. Analysis never
changes the library; review shows what will happen; commit is all or nothing.

### Sources and safety

- Import Files in the library's + menu, and Share Sheet / Open In, for `.gb`, `.gbc`, `.ips`,
  `.bps`, `.sav`, `.srm`, `.zip` and `.parec` (a shared recording). Import Files picks one or more files. Two or more
  ROMs open together as one list (see Import list). Any other file is handled as if it had been
  shared, except that a ROM goes straight to Import Review instead of offering Quick Play first. The ROM, patch and save document types are registered in Info.plist with
  `LSHandlerRank = Owner`, and zip at Alternate. Each keeps
  `CFBundleTypeRole = Viewer`: opening stages a copy for play or import, so it needs no Editor
  role. Manic EMU's save type (`public.aoshuang.gamesave`, one type for `.sav` and `.srm` and other systems' saves), the system's `.ips` crash-report type (`com.apple.ips`, which iOS 27.2 gives `.ips` files) and zip are listed at Alternate, so Press Any is offered in the share sheet for those files and taps keep opening where they did. The extension mappings stay in `UTImportedTypeDeclarations`; Press Any does not own
  these formats and does not export their types.
- An empty library says the app comes with no games and offers Import Files, and under "Need
  something to play?" two links that open the browser: Homebrew Hub (hh.gbdev.io) and itch.io's
  Game Boy ROM tag. The app downloads nothing from them. They show only when the library is
  empty, not for an empty collection, or a search or Favorites Only with no match. The in-app browse and download
  described under v2.0 is separate, and takes on Guideline 4.7's index, filtering and age rules.
- Every picked or shared file is untrusted. Its size is checked before it's read, against a limit
  for its kind: 8 MB for a GB or GBC ROM (the most a header can declare), 32 MB for a GBA ROM
  (the most its cartridge can hold), 64 MB for a patch, 4 MB for a battery save (TPP1 cartridges
  can declare 2 MB of RAM), 20 MB for artwork and 4 MB for a variable map.
- Staging copies only regular files, never links or folders, under a fixed name. The sender's file
  is never changed. The staging folder is emptied at launch.
- An IPS patch's trailing size can only truncate the result. A patch result over 8 MB,
  or 32 MB for a GBA game, fails when the Build is made.
- Artwork is decoded when it's set and stored as a PNG no larger than 1024 pixels on its long
  edge; a file that isn't a readable image is refused.
- The SameBoy bridge refuses images over 8 MB and checks the memory SameBoy will allocate first,
  and hands battery saves to the core zero-padded, because SameBoy reads up to 48 bytes past the
  cartridge RAM.

### Import list

Import Files opens one list when it's given two or more ROMs, counting those inside zips. Every ROM
gets the same analysis and plan as in Import Review, and one tap on Import All takes them.

- A row shows the title, the version read from the filename, and what the ROM becomes: a new Game,
  another Build of a Game in the library, or another Build of a Game earlier in the list. A ROM already in the library, or the
  same file twice, says so and adds nothing. A row that may belong to a Game in the library asks
  for a look and stays a new Game until the player chooses.
- ROMs with the same No-Intro family, or the same system and title, join the first one's Game. Tapping
  such a row offers a Game of its own instead.
- Tapping any other row opens its Import Review, where Done keeps the changes. The checkmark leaves a
  ROM out.
- A save named after a ROM in the list, or beside it in a zip, comes in with it. It becomes the
  preferred save only in a Game that has none, and a save the Game already holds is skipped. Other
  picked files open afterward, one at a time.
- A file that fails doesn't stop the rest. The list then stays open and names each problem; otherwise
  it closes by itself. Nothing is imported before the tap on Import.
- The list doesn't offer to carry GB Studio progress over to a new Build. The launch prompt does
  that when the Build is played.

### Import Review

- For a new Build, the first page shows an editable Build Name below the destination and above
  artwork. Low-confidence suggestions show the original filename and any different suggested
  filename. Details holds Build roles and metadata, Match Game, the variable map, the ROM's
  header and what it was made with.
- **Choosing the destination.** The first row opens a list with New Game at the top, then Likely
  Matches when there are any, then the rest of the library by title. Each Game shows its artwork,
  system and number of Builds, and search looks through titles and aliases. Choosing one returns to
  review, where the row reads "Add Build to" and the Game's title. Quick Play's Add to Library uses
  the same list.
- **Matching an existing Game.** Exact duplicates keep their existing Build. A known No-Intro dump
  joins the one Game holding its family or recorded base lineage; several Games require a choice.
  Unknown ROMs compare their filename title, header title and hack base title with Game titles and
  aliases, using whole titles and ignoring case, punctuation and spacing. Development matching
  treats a header title unique to one Game, a Game title or alias match, and at least half of the
  smaller image's distinct 16 KB banks shared with one Build as strong signals. A Game whose title
  matches nothing still counts as a title match when the title in an earlier Build's filename
  matches, so a Game retitled from "Brainrot Port" still takes "Brainrot Port 2026-10-14.gb".
  Generic filename titles like "game" don't count. Matching cartridge
  type and RAM size, color support, toolchain with the same detected engine, and at least a quarter
  of banks shared provide supporting evidence. Banks count even when they move; entirely 0x00 or
  0xFF banks do not count, and neither do banks already in two Games, which are engine or library
  code. When both ROMs share a detected engine, such as GB Studio, shared banks only support, since
  that engine's banks are the same in unrelated games. Short, common placeholder and shared header
  titles provide no header evidence. Different high-confidence toolchains or exclusively
  incompatible DMG/CGB support rule out a suggestion. High confidence requires two strong signals,
  or one strong signal with two supporting signals, and a clear lead. It preselects the Game. Medium
  confidence keeps New Game selected and lists the candidate under Likely Matches. The
  evidence line below the destination reads "Likely another build of Moon Garden: same header title,
  87% of ROM banks shared, both GBDK" or "Possibly another build of ..." and explains the signals.
  Ranked candidates precede other Games in score order, after No-Intro family Games. Shared banks
  counted as supporting, with two other supporting signals, also qualify as medium. Equal evidence
  suggests neither Game. Base and Preferred suggestions follow the chosen destination, including in
  Quick Play promotion. The player confirms Import before a ROM is attached.
- **Match Game.** A ROM with no No-Intro match can be marked as a hack or another Build of a known
  game. Search the library and bundled No-Intro data, choose the base game, then confirm Import.
  A recorded base keeps its title, system and, when known, No-Intro family and release even if its
  ROM isn't in the library. The ROM stays Unknown; this choice never invents an image match or a
  patch source. Importing a release of that base family later offers the Game and a Base mark in
  review. Several Games with that lineage leave the destination to the player.
- **Regional proposals.** For No-Intro releases, the app's region and language order suggests the
  display title among the Game's releases and whether the arriving Build should be Preferred.
  A higher-ranked release offers the better title and Preferred mark in review; each can be
  declined before Import confirms them. Ties keep the existing choice. A player-set title is
  never replaced, and changing the setting doesn't rename or change Preferred in existing Games.
  Preexisting titles without recorded provenance also stay protected during import; Suggest Names
  lets the player opt them into regional title proposals.
- **Roles.** Other new Builds default to Preferred. A Build defaults to Base when the Game has none,
  unless it's a ROM hack. Where the Game has a Base, a No-Intro release leaves it alone, and so
  does anything arriving where a No-Intro release is the Base. Any other file is a homebrew or
  development build, and the newest is the Base: it replaces the Base unless its version or date
  sorts before the Base's. ROM hacks and
  patch-created Builds are Preferred but not Base. A ROM explicitly matched as a hack or another
  Build starts without a Base mark. A role the player sets stays when the destination changes.
- **Metadata.** Region, language, revision, version and status fill from a matched No-Intro dump
  or the filename (see Naming). Without a match, a missing filename revision falls back to a
  nonzero header revision, except in an image built with GBDK, GB Studio or ZGB: GBDK writes 1
  there unless the developer sets it, so the byte names no release. Builds stored with that
  header value lose it at launch, unless the player has changed it. The player can correct or
  clear the fields. Unknown tags stay as written.
  Review labels its fields and explains Base Build and a wrong header checksum.
- **Toolchain detection** runs when an image becomes a Build, and review shows what it found.
- **Artwork.** Review can add the Game's artwork from Photos or Files. The image is checked and
  downscaled when it's chosen, so an unreadable one is refused before importing, and it's set
  once the ROM is in the library, replacing an existing Game's artwork only when the player
  chose one. An exact duplicate doesn't offer it.
- **Duplicates.** An exact duplicate image never makes a second file or Build. Its existing Build
  keeps its metadata. A matching GB Studio globals file in its ZIP can attach to that existing
  Build. In v2.0, a duplicate import also inspects other files that came with it
  (saves, artwork, documents, patches).
- **GB Studio globals in ZIPs.** A folder containing exactly one ROM and one `globals.i` or
  `game_globals.i` (case insensitive) offers Attach Variable Map in Import Review, on by default.
  It attaches through the same action as the Build's menu (ROM and Patches) after the ROM import succeeds. The file
  belongs to that exact Build, including an existing duplicate. Different folders never share
  a map; multiple ROMs or maps in one folder leave attachment to the player. Unrelated include
  and symbol files are ignored. Globals count toward the ZIP's 32 matching-file cap and keep
  the 4 MB variable-map limit. A failed attachment reports that the ROM is in the library and
  explains how to attach the map manually. Canceling review removes its temporary files. Quick
  Play does not attach maps to the library.
- A file shared while another sheet is open, such as Import Review mid-edit or the Resume prompt,
  waits until that sheet closes.

### Planned (v2.0 unless noted)

- 7z through libarchive, as a temporary container that isn't kept, with the same limits as zip.
  RAR is tentative.
- Multi-asset review that groups ROMs, patches, saves, artwork, documents, READMEs, changelogs,
  and variable maps in one review, and compares existing,
  fetched and packaged artwork visually.
- Importing while a game plays shows New Build Ready with Switch Now or Later; Developer Mode adds
  Restart into New Build. ROM bytes are never swapped in a running core.
- Sharing an itch.io page or a GitHub page with a ROM download offers its downloads, and the
  library's + menu browses itch.io's Game Boy tag and Homebrew Hub.

## Identity and naming

### No-Intro data

The app bundles No-Intro's Game Boy, Game Boy Color and Game Boy Advance data. DAT-o-MATIC's Data Usage License
allows any lawful use, commercial included, with no attribution required; the app credits
No-Intro in Acknowledgements anyway, with the data's date.

- The source is DAT-o-MATIC's DB export for each system. It lists every file No-Intro knows,
  trusted dumps and scene releases, with each game's title, region, languages, status, version and
  flags, and marks bad copies file by file. A generator turns the exports into one compact
  bundled file: per game its canonical name, those fields and its family's root, and per file its
  SHA-1, size and bad flag. The key is SHA-1 because the export lacks SHA-256 for many GBC files.
- Game Boy Advance data can also come from the standard DAT, which lists only No-Intro's own
  dumps, so a scene release it hasn't dumped stays Unknown. The DAT has no separate fields; the
  generator reads them from each name by No-Intro's naming convention, including the language a
  name leaves out because it's the region's own. A boot ROM in it isn't a game.
- Refreshing is a human step, about every three months: a maintainer downloads the exports in a
  browser, runs the generator and opens a pull request. Nothing downloads from DAT-o-MATIC
  automatically, because it bans clients it takes for bots and lifts bans only by email. CI warns
  when the data is more than 90 days old. Signed downloadable updates wait for a host and a
  signing key.
- Each imported image stores its SHA-1 beside the SHA-256 that stays its identity. Dump status and
  family membership are looked up from the bundle when needed. Family titles are kept as searchable
  Game aliases when a release joins, and explicit Match Game choices keep base-game lineage even
  without the ROM. Refreshing the data never renames a Game or replaces a player's title.
  Suggest Names can offer the best regional title among releases already held by the Game.
- At launch, a changed bundled version quietly refreshes that system's matched Builds. Region,
  language, revision, version and status follow No-Intro when their recorded source is No-Intro,
  Filename or ROM Header. An omitted value clears the field. Player values and fields without
  provenance stay protected, and names and base titles stay unchanged. A field already holding
  No-Intro's value keeps its recorded date. Each system's applied
  version is stored only when its refresh succeeds; a failure is retried on the next launch.
- A known dump takes its canonical name ahead of the filename, and a Game created from one is
  titled by its regional title. The original filename is always kept.
- A dump's status is No-Intro's development status (Beta, Proto, Demo, Sample, Debug), spelled as
  the filename parser spells it, so "Proto" reads "Prototype". Aftermarket and Unl describe the
  release, not its development, so they never become a status, and neither does Pirate.
- A Build's Technical Info shows Verified (with the dump's name), Bad Dump, Modified (patched from
  a verified dump) or Unknown. The app never alters a ROM to make it match.

### Naming rules

Settings > Library > Regions and Languages starts with USA, Europe, Japan. Both lists can be
reordered, added to or cleared; languages break a region tie, starting with En, Fr, De, Es, It, Ja.
A release listing several regions or languages uses its best-ranked tag; World is available in
every region. Unlisted tags sort after listed ones. These preferences supply suggestions applied
only after confirmation in review. Existing titles with no recorded provenance stay protected
during import. The player can opt into the order by accepting a regional title in Suggest Names.

Filenames are evidence, not truth. The same rules name Builds in Import Review, Quick Play promotion
and Open Patch, and each records the source of Game titles and Build names, region, language,
revision, version, base title, hack title, author, translation and status. Each recorded field keeps
the value its source offered and the time it was recorded. No-Intro values have high confidence;
filename fields keep their own confidence. Explicit tags can remain high confidence when other
fields conflict. Inferred version and status suffixes have at most medium confidence. ROM-header fallbacks and patch filenames
have their own sources. Review edits and later player corrections use the player source and retain
the earlier offered value. A Game's title is protected as the player's exactly when its recorded
source is player. Existing fields without a row have no recorded provenance. Identity and bytes
never change.

A Build's Technical Info opens Metadata Details: the Game title followed by each Build field,
with its current value, source, recorded confidence and date. A field without provenance reads
"Not recorded". An offered value that differs appears below the current value. Tapping a field
edits it; saving a correction records the source as You and keeps the earlier offered value.
Empty text clears optional fields. Use Offered Value appears on a player field whose offered
value differs from its current one, and keeps the source as You, because the original source
isn't stored.

- Balanced groups keep nested credits together. Conflicting tags leave that field unresolved.
  When separately credited patches name different versions, a separate Build version takes
  precedence. Without one, Version stays empty across launches unless the player fills it in.
  The original groups stay intact on ROM export, including after a player supplies a Version.
  Incomplete groups keep the original name.
  Dates must be valid calendar days. Free-form variants stay with their version or date on export.
- Region and language groups, "Rev 1" or "Rev A" (a retail revision), "v1.2" and "Version 1.2"
  are recognized. A dotted "Rev 0.2.0" is a homebrew version. Versions keep a semver suffix such
  as "-beta.3" and sort by their numeric part. In parentheses or brackets, a dotted number needs no
  "v", and words beside a version or date are the status: "[v1.2 beta]", "[unfinished 2026-12-23]".
  Loose forms such as "r2" or a bare trailing number stay in the title, since "R-Type" and "Mega Man 2" look the same.
- A name with no spaces, as homebrew downloads often have, is spaced out: underscores become
  spaces, camel case splits into words and an all-lowercase name is capitalized. Hyphens stay, so
  "Pac-Man" keeps its title.
- In a name joined by hyphens or underscores, a "v5" or "v1.2" word mid-name becomes the version
  and the words after it the status: "Moon-Garden-Coop-v5-Stability" is "Moon Garden Coop",
  version 5, status Stability. A dotted number needs no "v": "pixel-pond-live-0.3.0+live1" is
  "Pixel Pond Live", version 0.3.0+live1, with an all-lowercase name capitalized and words such as
  DX and SGB kept in capitals. Underscored or hyphenated numbers after a "v" word are its dotted
  parts: "mole_mania_dx_v1_3" is "Mole Mania DX", version 1.3. A lone "v2" is never the whole
  title.
- A version is still read when a download changes the name around it: dots for spaces, as GitHub
  names release files ("Moon.Garden.v1.4.0"), brackets turned into underscores, hyphens or nothing,
  dots in the version turned into underscores ("[v1_4_0-rc1]"), and a copy's "(1)", " 2" or
  " copy", which is dropped. A dotted name with no version keeps its
  dots, so "Dr.Mario" keeps its title.
- Words after the first tag are read as one more tag: "Moon Garden (USA) v1.2" is version 1.2. When
  a tag already gives the version, they are the status, so "Moon Garden [v1.0] night fix" is
  "v1.0 · night fix". Without a version they are ignored.
- A date stamp after the title, as in "AeonMetalFighters_20261006_classic" or
  "brainrot-port-2026-10-14", becomes the version, shown as "2026-10-06" and sorted by date; the
  words after it become the status. No-Intro's date group, "(2000-02-21)", counts the same way.
  Only a valid eight-digit or hyphenated date counts, and never as the whole title. A dash left
  before a stamp is dropped: "Brainrot Port - 2026-10-14" is "Brainrot Port".
- A numbered status can introduce a variant. For example, `game_beta2_easy_mode.gbc` suggests
  “Beta 2 Easy Mode”.
- A status ending a name with no version, as in "Pixel-Pond-GBC-alpha.21", "game_beta2" or
  "game-rc1", becomes the status: "Alpha 21", "Beta 2", "RC 1". "alpha" and "beta" count on their
  own; "demo", "preview", "proto" and "rc" need a number, since they could end a title. A name
  with a version reads the status the same way: "…-0.4.0-alpha.21" is "v0.4.0 · Alpha 21".
- A system, region and language ending a joined name are tags, not title: "Pixel_Pond_GBC_World_
  En_Rev_0.4.0-alpha.19" is "Pixel Pond", region World, language En, version 0.4.0, status Alpha
  19. A "Rev" or "Version" word before a version belongs to it. The run is only read when it names a
  system ("GB", "GBC", "DMG", "CGB") or holds both a region and a language, so "Super_Mario_World"
  keeps its title.
- A hack or translation is recognized in the bracket it's released with: "[Night patch by Jane
  v0.3]", "[Night patch v0.3]" or "[Hack by Jane]" for a hack, GoodTools' "[T+Eng1.03_Jane]" or
  "[T-En by Jane v1.0]" for a translation. The words before "by" are the hack's title unless they
  only say "Hack". In parentheses a credit needs a version or a word such as hack or patch, so
  "(Music by Izma)" stays a tag, and "[T-Rex Runner]" isn't a translation. A bracket like these
  follows the base game's full name, so "Pokemon - Crystal Version (USA) [Hack by Jane]" keeps
  the whole name as the base; only a bare "[Hack]" or "(Hack)" splits "Base - Hack" at its dash.
  Every name the app exports reads back as the same fields.
- GoodTools names are read as No-Intro fields: a short region such as "(U)" is USA and "(UE)"
  is USA, Europe ("(JUE)" is World), and "(V1.1)" is a version. "(Nl)" stays No-Intro's Dutch. Its dump codes are understood
  and left out of the title: "[!]", "[a1]", "[b1]", "[o1]", "[p1]", "[x]", GoodGBx's "[C]" and
  "[S]", "(M3)" and "(PD)" describe the copy, and "[h1]", "[h1C]", "[hI]", "[t1]" and "[f1]" mark
  a modified one, which imports as a hack. Verification still comes from hashing, not the tags.
- A file with no version tags is named "Original" when it is the Game's first Build, so a release
  that is not in the No-Intro data isn't labelled with the day it was imported. An untagged Build
  joining a Game that already has Builds, such as another revision of a dev build, is named for the
  day it's added, "2026-10-06", then the time for another the same day. A hack with nothing else
  to name it is "Hack".
- A patch's Build is named by its title, followed by any version or other tag: "Mole Mania DX
  v1.3". When the patch's title is the Game's own, only the tag remains, so "Example (Rev 1)"
  applied to Example is "Rev 1". A tag joined to the Game's title by a hyphen, a colon
  or a spaced dash is the name on its own: "Moon Garden-coop-sync" applied to Moon Garden is
  "Coop Sync".
- A patch whose result the Game already holds, such as a zip carrying both a ROM and the patch
  that made it, is refused before anything is written, naming the Build that already has it.
- A suggested name that repeats one already in the Game gains the day ("v1.0 · Oct 6"), then the
  time, then a number. A name the player typed is left alone. A Build sharing its name with
  another shows its date and time in the list.
- Suggest Names, in Settings > Library, shows Game title suggestions above Build names.
  A Game with No-Intro releases gets a title suggestion when its best-ranked release under the
  app's region and language order has a different title. This uses the same selection as Import
  Review, including stable ties; missing Build region or language fields use the matched release's
  data. Titles recorded as the player's, including accepted patch and hack titles, get no regional
  suggestion. Older titles without recorded provenance are included because choosing Rename is
  an explicit opt-in. Games without a No-Intro release get no title suggestion.
  Each row shows the current title, proposed title and release region. Accepting the proposed
  title keeps the old title as an alias and leaves the Game following the order, so later imports
  can offer regional title proposals again. An edited title is the player's and stays protected;
  skipping leaves the Game unchanged. Preferred Builds are untouched.
  Build names still use the import naming rules for names that look generated: URL escapes, the
  bare source filename, repeats, "Original" and "Hack" with a date added, an "Original" that
  follows another Build, or the day a Build was added when its filename gives a version or tag. A
  Game's first "Original" and a lone "Hack" look right. Both kinds can be accepted, edited or skipped; nothing changes until Rename. With neither kind to suggest, review says
  Game titles and Build names look right.
- At launch, an imported Build with an empty Version gets the one its original filename gives, with
  Filename as its source. It is skipped when No-Intro lists the Build or when a Version was ever
  recorded, so one the player cleared stays empty. The Build's name doesn't change.

### Planned (v1)

- Richer ROM-hack metadata (hack title, author, version from bracket conventions) and a
  normalized filename suggestion, without inventing fields.
- v2.0: Rename File to Canonical Name as an explicit action; bulk rename later.
- v2.0: artwork by region and patch review offering the Game's other regional Build when a patch
  expects it.
- v2.0: quiet metadata refreshes from providers beyond the bundled No-Intro data, preserving the
  player's values. Build version ordering from semantic versions, build numbers and dates is also
  planned.

## Restructuring Games

- **Make Separate Game** promotes a Build to its own Game, by Move (default) or Copy, without
  re-importing. Build-scoped data (states, recipes, toolchain reports, variable maps, settings,
  notes, playtime and metadata provenance) always follows the Build. Copies keep copies of its
  provenance rows, and merges keep the surviving Game's title provenance. A review sheet chooses
  the Game-level things: it offers copies of the Game's artwork and Save Profiles, selecting the artwork and the profiles
  the Build plays or last wrote. Copies get their own files. The promoted Build plays its copy of
  the profile it played, and its states move to those copies, keeping their save times so Auto
  States still resume. The new Game records Split From, which survives the source Game's deletion.
  Promoting a Game's only Build by Move just renames the Game.
- **Merge into Another Game** reviews in its own sheet: Move or Copy, the target, and the profiles
  and artwork that come along. Move takes every profile, since the source Game goes away; the
  target keeps its artwork unless Use <source>'s Artwork is on. Copy offers the source's artwork
  and profiles. When the target already holds the same image, Copy skips that Build and Move is
  refused, since moving would drop the Build's states or let them cross Builds.
- **Suggest Game Merges**, in Settings > Library, lists Games whose Builds are images from
  the same No-Intro family. A hack patched from a release stays out, since it's its own Game. Review chooses the subset, the Game to keep
  and its surviving title. Merge confirms moves through Merge into Another Game; lineage,
  profiles, states and artwork follow that path. The survivor keeps its artwork, or the first
  available source artwork fills it. Duplicate images are refused before moving a family group.
  Merely opening the review changes nothing. A failed operation refreshes the remaining list;
  completed groups stay merged and can be reviewed in the library.
- Build Preferences in a Build's menu has Mark as Base Build and Unmark as Base Build, beside
  Set as Preferred Build.
- Save compatibility declarations follow the original Build IDs through Move in Make Separate
  Game and Merge into Another Game, including when the pair ends up in separate Games. A Copy
  gets no declarations. Deleting either Build hides its declarations; restoring it from Recently
  Deleted brings them back while the other Build is live. Purging either Build removes the pair.

## Patching

- IPS, BPS and UPS, through a pluggable format system; IPS32, xdelta and others later.
  Unsupported formats are identified and reported.
- Patching keeps the base ROM, the original patch files, the recipe and the result's hash. A
  patch's result is always a new Build, and toolchain detection runs on it.
- A base mismatch warns and allows an explicit Apply Anyway. For BPS and UPS, the warning compares the
  expected and selected input sizes and CRC32s.
- A patched Build's system comes from the patched ROM's own header, so a patch can turn a GB game
  into a GBC one or the reverse. A result too short for a header is refused.
- Generated ROMs are cache: kept for launch speed, evicted safely, rebuilt and hash-checked
  before launch. Rebuilding requires the preserved base ROM and patches.
- Open Patch (from a Game or a shared patch) requires choosing a Game and an explicit base Build.
- Each enabled step records the SHA-256 of the bytes it receives. Disabled steps have no input
  hash. Rebuilds check each recorded hash before applying its step and stop on a mismatch,
  naming the step and showing the expected and actual hashes together. Apply Anyway still checks
  the recorded input; it only bypasses the patch's own base check. Recipes without recorded input
  hashes still rebuild and check the final result.
- Build Technical Info lists the ordered patch filenames, Enabled or Disabled, and each expected
  input SHA-256 (touch and hold to copy), or Not recorded.
- v2.0: editable stacks (reorder, enable, disable, add, remove), each edit making a new Build;
  patch metadata with confidence, catalog over README over filename; BPS generation from a base
  and a modified Build. Future: Quick Play a patch without making a Build.

## Saves

### Profiles

- Tapping a profile, or touching and holding it, opens its menu. Rename changes its name. Badge
  opens a grid of about 150 common emoji in groups, marks the current one and offers Remove when
  a badge is set; there is no text field, since iOS gives an app no emoji picker. A badge is one
  emoji, shown before the name everywhere. Neither change touches the profile's modified time,
  since that time decides whether an Auto State can restore.
- Deleting a profile asks first, naming it, and sends it to Recently Deleted with its save and
  states. A Game or Build that played it plays the Game's default instead.
- **Replace from File** asks first when the profile has a save, keeps it in "<profile>
  before import", then writes the file. A blank profile fills without asking. An imported save
  records no writing Build, so it never raises the compatibility warning, and since it's newer
  than any Auto State, the next launch boots from it.
- A Game's default profile is starred, as its preferred Build is, and Play names the Build and
  save it will start, reading "New Save" when it will make one.
- The cartridge clock lives inside SameBoy's save, so games with a clock work. It keeps real
  time, as the cartridge's own battery does: it runs on while the game is paused, in the
  background or closed, and loading a state rewinds the Game Boy but not the clock. A clock the
  game halts stays halted through all of these. v2.0 adds a per-profile RTC offset and Developer
  Mode RTC controls.

### Build switching and compatibility

Each profile records which Build last wrote its save. Launching a Build with a save another Build
wrote checks the pair. A Shares Saves declaration skips the prompt. A Doesn’t Share Saves declaration always
asks, even when the inferred checks would pass. With no declaration, it's risky when either
Build was made with GB Studio, when detection names different tools or engine versions, or when
the headers declare different save hardware (bytes 0x147 and 0x149).

When both Builds of the same Game have a recorded version, playing a Build whose version is older
than the one that last wrote the save adds a reason: "This Build is version 1.0, older than the
version 1.2 that last saved. An older version may not read a newer save." Versions compare as they
sort, with prereleases before their release; build metadata after "+" is ignored, so 1.2+2 and 1.2
are the same release. A newer Build reading an older save is the usual upgrade and isn't flagged.

A GB Studio Build is pinned to its own Save Profile the first time it launches on a profile that has
no save yet or that it wrote itself, so it keeps that save when the Game's default profile moves.
It is never pinned to a save another Build wrote, or to a save that records no writer: the prompt above handles that, and Migrate a Copy or
Start a New Save pins it then. This rests on a GB Studio build rejecting any other build's save, so
revisit it after a major GB Studio update (the code comment on `PinGBStudioBuildToSave` says the same).

A different region or language adds a reason to the same prompt when both Builds have a region
recorded. Regions differ only when their lists share no entry, so a "USA, Europe" save on a
"USA" Build doesn't count, and World matches every region; languages compare the same way. The reason names both releases: "This save was last written by the Japan release.
This Build is the USA release." A language difference is compared only when both languages are
recorded and names them in the reason. A save with no recorded writer, or either Build with no
region, never raises this reason. A Shares Saves declaration clears it with the other risks.

A risky launch asks: Play with a Copy, Start a New Save, Always Use Saves Between These Builds,
Use This Save Anyway, or Cancel. Always Use Saves Between These Builds records Shares Saves
for the pair and launches with the same profile; it's available when the two Builds belong to
the same Game. Use Anyway applies to that launch alone. The prompt says that using the profile here first
keeps its current save as a copy. Play with a Copy names the copy "<profile> for <Build>". The name
comes from the save the copy's lineage started at, so playing "Main for A" with a copy on B makes
"Main for B", not "Main for A for B". A " for <Build>" part is dropped only while the name still matches
the save it was made from; a save the player renamed keeps that name as its base, and a save whose
source was deleted keeps its whole name. Start a New Save names the blank save "New Save", as Play
does, numbered from 2 when the Game already has one. A copy or a new save becomes that
Build's default, and the Game's preferred save when that Build is the Game's preferred Build; each
other Build that played the Game's preferred save is then pinned to the save it had. A migrated
copy follows the same rule. A save with no recorded writer, or an inferred check that fails, never blocks
play. Detection adds caution and never proves two saves compatible.

Before any library launch plays a save another Build wrote, prompted or not (for a GB Studio save with no recorded writer, the Build whose ROM holds the save's signature counts as its writer), the save is kept in
"<profile> before switching Builds", so the switch can be undone with Put Back. A profile keeps one
such copy for each Build that wrote its save, refreshed in place when that switch comes again; a
copy the player renames is left alone and a new one is made. No copy is made when the playing Build wrote the save, when the save has no
recorded writer that no Build in the Game can be matched to by signature, when the profile is itself that copy, or when the profile it was copied from still
holds the same save, as after Play with a Copy. A launch that can't keep the copy doesn't play.

Build Details has a Save Compatibility section listing this Build's declarations by the other
Build's current name and Shares Saves or Doesn't. Add Declaration picks another Build of the
same Game and sets either choice, replacing any declaration for that pair. Swipe left on a
declaration to remove it and return to inferred checks. Declarations work in both directions.

A Build can keep variable maps (Attach Variable Map): GB Studio's `game_globals.i` or `globals.i`,
an RGBDS `.sym` or a GBDK `.noi`, stored immutably on that exact Build and listed in Technical
Info. ZIP imports can offer a GB Studio globals file beside its ROM in Import Review. Standalone
maps use Attach Variable Map on a chosen Build; their filenames do not identify a Build.
GB Studio games with a globals map on both Builds can carry a save over by name. A GB Studio build
rejects a save signed by another build and keeps absolute addresses in its runtime state, so this
Build can't read the old save as it is, and the new Build runs first with the old variables moved
into its own save. When a launch would play a save another Build wrote, both Builds have a GB Studio
globals map, and the new Build's ROM doesn't hold the save's signature, the prompt offers only
Migrate a Copy, Start a New Save and Cancel: a copy, a shared save or Use Anyway would all start the
game with no progress. The prompt says the Build that saved it still plays the save as it is, with or
without Plus. Where it points to Attach Variable Map, it names the Build's menu under ROM and Patches. Where a check can't be made, or the Build reads the save as it is, the usual
choices stay. Migrating is part of Plus: without it, Migrate a Copy, Migrate to Build… and Quick
Play with My Progress read "(Plus)" and open the Plus screen, and the rest of this section applies
once Plus is bought. Saying which Builds lack a globals map, or that no Build can take a save, needs
no Plus.

- Migrate a Copy makes a new Save Profile, "<profile> for <Build>", named from the lineage the same way
  as Play with a Copy, and the original profile and its
  save are never changed. It first runs the new Build headless for up to ten emulated seconds, with
  no save, to see whether the game writes one as it boots. Nothing from that run is kept. If it does,
  the variables move at once and the game starts on the migrated save. The report appears as the game's
  opening message, and a result reached when the game closes appears in an alert once it has closed,
  because an alert raised while the game screen is changing can be dropped.
- Import offers the same thing. When a Build is imported into a Game that already has a save another
  Build wrote, both Builds have globals maps (the map is attached during the import) and the new ROM
  doesn't hold the save's signature, the boot probe runs in the background. If the game saves at boot,
  "Carry Your Progress Over?" names the save and the Build and offers Migrate a Copy or Not Now, and Migrate a Copy uses the probe's
  save, so the game isn't run twice. The probe takes the save once two checks in a row see the same
  bytes, so a save still being written isn't used. If starting the migration fails, the same alert
  says so before Import Review closes. Without a boot save no offer appears; the launch prompt covers it.
  A save imported as a file records no writer, so the Build in the Game whose ROM holds the save's
  signature stands in for it. The offer takes the newest profile this Build can carry over, so a newer
  profile it already reads, or that has no map, doesn't hide an older one that works. Safety copies
  are never the source.
- Saying Not Now at import changes nothing. The way back is the launch prompt, or a Save Profile's
  "Migrate to Build…" action in the Game's page, shown only for a save in a Game where a Build has a
  globals map, and never for a profile still waiting on a migration. It lists the Game's Builds that can take that
  save (both have a globals map, and the Build can't already read it) and starts the same
  migration. With no such Build it says why: a missing variables file, a Build that already reads the save, or a Build that already has a migrated copy of it. A save that records no writer, such as one
  imported as a file, is checked at launch too: the Build whose ROM holds its signature stands in as
  the writer, and a declared share between the two Builds skips the prompt.
- Only the named variables move. The new Build's first-boot save supplies the signature, the size
  field and header, and every runtime record (scene, scene stack, script contexts, actors, music), so
  the player resumes from the new Build's boot state with the old variables in place. A game whose
  title routes Continue from its variables, such as a fixed story checkpoint, resumes
  there with the story progress kept. Resuming the exact place isn't built; `docs/gb-studio-builds.md`
  says why and what a game can do instead.
- A Build is migrated from a save once. A migrated profile keeps a link to the profile it came from
  (a migration that moved nothing leaves none), so importing the same ZIP again or choosing Migrate
  to Build a second time makes no second copy: it points the Build back at the existing one and says
  so, and neither the import offer nor the Migrate to Build list shows that Build for that save.
- If the game doesn't save at boot, the profile has no save and a pending marker naming the original.
  The prompt says to play until the game saves, which depends on the game: many save only when the player does. The first time the
  game saves, a toast says the old progress can carry over now. Closing the game moves it; keep
  playing and anything done in the meantime is replaced by the old values for the variables both
  Builds share. If finishing the move fails, the player is told, the profile stays pending, and the
  next launch tries again. When the original save or a ROM can't be read, the report doesn't claim the
  original is unchanged, since it may be what's gone.
- Each Build's signature is the bank-start value that appears in its ROM. Variables are matched by
  name through the two globals maps, so a variable that changed index lands at its new one. A
  variable only the new Build has keeps its value, one only the old Build has is dropped, and the
  runtime state is the new Build's, so the old save's spot isn't kept unless the game stores its place
  in `VAR_CHECKPOINT`, which then carries by name like any variable and the summary says so.
- Only save slots both saves have move. A slot of the old save the new Build hasn't saved to stays
  behind and the report names it; when no slot is shared nothing moves and the report says to save in
  the slot to carry over, then migrate again.
- A report says how many variables moved, how many had no match and where play resumes. When the
  new Build hasn't saved, closing says to keep playing until it does. When the two Builds lay out
  their variables differently (GB Studio 4.1 and 4.2 against 4.3), a Build has no map or a save can't
  be read, nothing moves, this Build keeps its own save and the report says why.
- Only the Build the migration was started for finishes it: starting one makes the pending profile
  that Build's default, and a save another Build wrote into it first stays as that Build's play,
  with nothing moved and the report saying why.
- The pending marker belongs to the device and isn't kept in backups. If the game closes without
  finishing, the next launch of the profile finishes it. In a backup, whatever had chosen a pending
  profile with no save chooses the original save again, so the restored device offers the migration
  again; the profile itself is left out unless it was played or a state, capture or copy uses it. A pending profile
  that already holds a save is kept as an ordinary save beside the original.

Version gating: only GB Studio saves whose slots hold the signature and variable layouts above
migrate. Other variable maps (RGBDS `.sym`, GBDK `.noi`) are kept for later and migrate nothing.

## Save states and lifecycle

- **Saving and loading.** Taking a manual, Quick, slot or Auto State writes the battery save first.
  Manual, Quick and slot state actions stop frames until they finish. Loading asks first when the
  game has saved since the battery save was last written, or when the state is older than the
  profile's save. Continuing keeps the current save in "<profile> before loading state", one copy that
  each such load refreshes with the save it replaces. A game with no save makes no copy. A state that
  fails partway puts the latest save back in the game, and removes
  a copy that load made but keeps one an earlier load made.
- **Undoing a load.** Every load keeps where the game was, and its message offers Undo for eight
  seconds, or until it's dismissed when VoiceOver is on. Undo puts the game and its save back. A save
  the game made since the load goes to "<profile> before loading state" first. The moment is in memory
  only: it isn't listed in States, doesn't count toward Keep Auto States, needs no Plus, and goes when
  another state loads, the game restarts or it closes.
- **Save modified time.** A profile's modified time moves only when its save changes. Backgrounding or
  closing a game whose save didn't change leaves it alone, so a state is older than the save only when
  the game saved after the state was taken. The save is still written each time, since a cartridge clock
  keeps time in it. A state loaded while the game is paused shows its
  own picture at once, without the game moving on.
- **Quick Save and Quick Load.** In the game menu's top row, Quick Save replaces the exact
  Build + Save Profile's Quick State in place, with no naming prompt, and confirms "State saved."
  Quick Load uses the same load checks and backup prompt as loading any state, and is disabled
  when there is no Quick State. Quick States appear as "Quick Save" with their date in the game
  menu's States and in Save States. Later Quick Saves keep its name and pin. Deleting sends the
  state to Recently Deleted; restoring it when another Quick State exists makes the restored
  state ordinary and keeps both.
  Quick States are never chosen automatically at launch, by Resume Games, or for crash recovery.
- **Slots.** Settings > Saves and States offers Slots Off (the default), 3, 5 or 10, at App
  scope only. When on, the game menu's States shows Slots after Save New State. Each numbered
  slot shows its date or "Empty", with Save to Slot and Load Slot; an empty slot cannot load.
  Saving replaces the slot in place, preserves its name and pin, discards the old files and
  confirms "Saved to Slot <n>." Loading uses the usual checks and backup prompt. Slots shown in
  the submenu do not repeat in the list below. Lowering the count deletes nothing: higher slots
  remain in Save States and the game menu's list, and return to Slots when the count increases.
  Restoring or reassigning a state into an occupied slot makes it manual with no slot, keeping
  both states. Slots are never chosen by launch, Resume Games or crash recovery. Quick Play
  shows Slots when enabled, with its save and load actions disabled, and States still says "Add
  to Library to save states".
- **Naming new states.** Name New States in Settings > Saves and States is App-only and off by default.
  When on, Save New State opens "Name This State", with a "Save State" text-field placeholder,
  Save and Cancel. Empty text saves without a name; Cancel saves nothing. The game stays paused
  while the alert is open. Quick Save and slot saves never ask for a name.
- **Save States screen.** A profile's menu opens its states on every Build, newest first, with
  picture, Build and date. A state can be renamed (an empty name gives back "Save State", "Quick
  Save", "Slot <n>" or "Auto State") or deleted to Recently Deleted. Tapping one plays from it, with
  the Build and Save Profile it was made with. The game resumes where the player left off and loads
  the state before its first frame, so the usual Undo goes back there. A state older than the save
  asks first, as in the game menu, and Cancel returns to the list; the newer save is kept as a copy.
  A state made on other hardware says what it needs and doesn't open the game.
  Opening a state skips Ask and keeps a safe resume point for Undo even with Never. If another
  Build’s save may be incompatible, the player can cancel or open the state anyway. A failed load
  or Undo could use that save. Select shows checkboxes and a Delete (n) bottom button for one confirmation across the selection. Pin and Unpin are in each row's
  context menu and leading swipe. Pinned rows show a pin here, and the game menu's list marks
  them "Pinned" beside their date, keeping their pictures. A pin prevents automatic cleanup;
  deleting a pinned state still works. Crash-recovery checkpoints are hidden from both state
  lists. Timed states appear as Auto States with a small "Timed" note. The note survives a rename
  or Library Backup restore.
- **Auto State.** Backgrounding, closing and switching sessions write the battery save and an
  Auto State. With Plus, Keep Auto States in Settings > Saves and States keeps 3, 5 (the default) or 10
  unpinned Auto States per Build + Save Profile; without it, the latest one is kept, the row reads
  1 with a Plus badge, and choosing a number opens the Plus screen. The stored choice is kept for
  when Plus returns. Pruning runs at each Auto State write, so losing Plus deletes nothing until
  the next one. Pinning is free, and pinned Auto States survive and do not count toward the
  limit. Each write past the limit replaces the oldest unpinned Auto State, which is removed
  permanently. When fewer are kept than before, as after losing Plus or lowering Keep Auto States, the next
  write moves all the extra ones to Recently Deleted in one entry named "Older Auto States". A
  restored Auto State comes back pinned. Each step is attempted even if an earlier
  one fails, so the Auto State can recover progress a failed battery write lost. A close that
  fails keeps the game open, to retry or close without saving.
  Timed States in Settings > Saves and States is Off by default, or every 1, 2, 5 or 10 minutes, inherited
  at App, System, Game and Build scopes. It needs Plus: without it, the row has a Plus badge and
  choosing an interval opens the Plus screen without saving the choice. During library play,
  it writes into the same Auto State history and uses the same Keep Auto States limit and pin
  rules. Only running wall time counts, including Fast Forward; paused time, menus, covering
  sheets and background time do not. Each resume starts a full interval. The periodic save
  queue writes the battery save first and then the state off the main and frame-pacing threads.
  A failed write is retried without consuming the interval. Quick Play never writes timed states.
  Losing Plus stops timed writing and keeps its stored interval and every existing state;
  later close or background Auto States still apply the usual retention rules. Restoring and
  Resume Games choose the newest eligible Auto State, whether timed or taken when leaving.
- **Cleanup.** Keep Save States in Settings > Saves and States is App-only: All (the default), 10, 25 or
  50 unpinned manual states per Build + Save Profile. After a successful manual save, the oldest
  unpinned manual states beyond the limit move to Recently Deleted in one entry per cleanup.
  Pinned, Quick, slot, Auto and crash-recovery states do not count. Restoring a manual state while
  a limit is set pins it so the next cleanup keeps it. Manual and Auto cleanup are housekeeping:
  a failure keeps the save that triggered it. Changing either keep setting removes nothing;
  the next save of that kind applies it.
- **Restoring.** A library launch restores the newest Auto State for its Build and profile only
  when the profile's save hasn't been written since; otherwise it boots from the save and keeps
  the state. A SameBoy state carries the cartridge RAM it was taken with, so restoring an older
  one would roll a newer save back. A failed restore boots normally, keeps the state, and says so.
  If iOS ended the app after a library game went to the background and its Auto State was written,
  the next launch reopens that Build and Save Profile. A game the player closed does not reopen.
- **Resume Games** (Always by default; Ask or Never; App, System, Game or Build) decides whether a
  restorable Auto State is used, offered or ignored, at launch, on a background-session reopen,
  and when returning to the app. Crash recovery is a separate, explicit choice.
- **Menu order.** The game menu keeps one order however it opens: Fast Forward, Quick Save and
  Quick Load, States, Cheats, Speed, Capture, Link Cable, Settings, then Close Game, Restart and Resume.
  In landscape those three come second (see Game menu). iOS reverses a menu that opens upward
  unless told otherwise, so the menu's button asks for a fixed order: it sits in one place and always
  opens upward. Every other menu keeps the system's default, which puts the first item nearest
  where it was opened, as in Photos and Files.
- **Closing.** Close Game and Quick Play's Add to Library wait for the game menu to finish
  dismissing before saving and leaving gameplay. Chosen in the menu, they always wait, for up to
  a second if the menu never reports closing. The menu morphs out of its button and closes into a
  capsule preview of it, so from its opening to the end of its closing animation the button holds
  its place and look: a layout or theme change that arrives meanwhile, such as a rotation or a
  controller connecting, applies once the menu has closed. A button that is hidden, off screen or
  out of its window, and the clear game-picture target, close with the system's default
  animation. The button fills the menu in just before it opens, so it is complete as it
  presents, rather than through a deferred element that fills in afterwards; the deferred
  element stays as the fallback. A change to Reduce Motion or Reduce Transparency while the menu is open is logged
  with the button's state, in the GameMenu category, and changes nothing else.
- **Restart and Start Over.** Restart, beside Close Game in the game menu, asks first, then starts
  the game again from its boot and plays. The cartridge keeps its save through a reset. A library
  game first keeps where the player was as an Auto State, so States can go back to it; Quick
  Play keeps only what the game itself saved. Start Over, beside Play in a Game's menu, under
  Play Options in a Build's menu and on a long press of a Game's Play button, boots from the save
  whatever Resume Games says and keeps the resume point, as the Ask prompt's Start Over does.
- **Pausing.** The game pauses whenever its scene goes inactive and lets go of every held button.
  After only an overlay (Control Center, Notification Center, a call banner) it resumes on its own
  unless the player had paused it; after the background, Resume Games decides. Backgrounding
  clears the open-session marker only after the Auto State is written; returning to play marks
  it open again. An audio interruption (a call, an alarm, Siri), or the output device going away
  (headphones unplugged, a Bluetooth speaker lost), pauses the game as the game menu does, even
  while the scene stays active. It stays paused until the player chooses Resume, so sound never
  restarts on its own when the interruption ends. In the background, Resume Games decides.
- **Screen lock.** While the game runs, the phone doesn't dim or lock on its own, even when play
  goes untouched for a while or comes from a controller. Paused, closed, or stopped by an error,
  Auto-Lock works as usual.
- **Game Mode.** The app is categorized as a game and declares support for Game Mode
  (`LSSupportsGameMode`, with `GCSupportsGameMode` for iOS 18.0 to 18.5), which minimizes background
  activity on iPhones running iOS 18 or later. Declaring it makes the app eligible; iOS decides when
  to turn it on, so Press Any never turns it on itself or shows a setting for it.
- **Crash recovery.** During library play, one hidden `SaveStateKind.crashRecovery` checkpoint
  for the exact Build and Save Profile refreshes about once a minute of play, replacing the
  previous one in the existing state storage. A successful Auto State or clean close removes it.
  Starting a library game records an open session; clean close clears it.
  On the next launch, an open session with a checkpoint offers Recover Session or Start Normally.
  Recover Session opens that game from the checkpoint. Start Normally opens the library and keeps
  the checkpoint until the next launch of that Build, when it is removed. A crash never launches
  a game automatically, including a crash while recovering. Quick Play sessions are not recovered.
- One emulator session at a time.
- v2.0: switching Build or profile from the game through the compatibility check and a relaunch.

## Quick Play

Quick Play plays a ROM without adding it to the library: the fast way for a developer to try a
fresh build.

- **Time to first frame is the primary metric.** Timing starts when the new launch begins, after
  any prompt to close the current game. Time spent choosing a file or answering prompts is excluded.
  The launch reads the image once, validates the
  header from that buffer, writes the sandbox copy, hashes the same buffer, and boots the core past
  the boot logo: the boot ROM still runs, unthrottled and undrawn with its chime dropped, and GBC
  uses SameBoy's `cgb_boot_fast`. A session resumed from its autosave doesn't boot at all. Nothing
  optional (shaders, artwork, metadata, toolchain detection) runs before the first frame;
  detection runs only when Technical Info or Add to Library opens. Library launches show the boot
  logo unless Settings > Skip Boot Logo is on.
- A Quick Play session lives in a temporary workspace and never writes a library save. Using an
  existing save copies it in.
- The game menu shows Quick Save and Quick Load grayed out. **Add to Library…**, "To use states
  and cheats", is its first row, where a library game has States and Cheats, and Link Cable is grayed
  out with "Add to Library to link games". A promoted
  session's Build starts with no cheats. Add to Library closes the game and opens promotion. The session
  screen opens the ROM's Technical Info.
- Closing offers Keep for Later. Sessions expire after 24 hours; v2.0 makes that Immediately,
  24 hours or 7 days.
- Quick Play Sessions has Select, checkboxes and Discard (n) in the bottom bar. One confirmation
  discards the selected sessions and warns that it can't be undone. Tapping a row while selecting
  changes its selection; Done returns to opening sessions.
- An autosave records the battery file it was taken with and is skipped once that file is newer.
  Its record also holds the state's hash. The record goes to `autosave.pending.json` before the
  state is written and to the main record after, so a session closed partway resumes from the
  state the pending record describes. A state that neither record describes is skipped.
- **Add to Library** runs Import Review and can keep the library's existing save, replace it after
  a "<profile> before Quick Play" copy, or create a new profile. A new profile is named "<profile>
  from Quick Play" after the library save the session started from, and records it as the save it
  was copied from when both are in the same Game; a session that started without one names it "New
  Save". Kept progress becomes what the
  promoted Build plays, even when its ROM was already in the library; the Game's default and other
  Builds don't change. The session's autosave becomes the Build's Auto State for that profile, and
  a session with only a resume point can keep it in a new profile. Keeping the existing profile
  brings no state, since the state holds the discarded save. If the resume point can't move, the
  Build and save are still added and the session is kept.
- v1.2: screenshots in a session, moved over on promotion as prints are. A screenshot that can't
  move keeps the session, as for prints and recordings.
- v2.0: notes and debug captures in a session, moved over transactionally on promotion.

### Game Boy Advance games

`GameBoyAdvancePlay.isOn` turns the feature on for the whole app; without it GBA games already in the
library still play.

- Quick Play, the library's importer and shared files, zips included, take `.gba` files up to 32 MB.
  A file whose header lacks the fixed byte every cartridge has is refused.
- The game runs on mGBA with its built-in replacement for the GBA's BIOS, so no BIOS file is needed.
- In the library a GBA game has Builds, Save Profiles, states, Auto State, patches, artwork,
  exports, cheats and backups like any other. A Quick Play session joins it through Add to Library with its
  save and where it left off. Gameplay recording works as in other games, and its video is 960×640.
  Variable maps are for GB and GBC games, and Made With recognizes other tools in a GBA
  game (see Toolchain detection).
- A Game holds GBA Builds or GB and GBC Builds, never both, because its Builds share Save Profiles.
  Import Review and Merge offer only Games of the same kind.
- Its settings leave out what only a Game Boy has: Model, Screen Colors, Game Boy Advance Colors, Button
  Bounce, the audio filter, Skip Boot Logo and the camera. App Settings has a Game Boy Advance page
  beside the other systems. The Model chosen for all games doesn't apply to it.
- The presets set its screen, Frame Blending and Color Correction as they do for a Game Boy Color
  game with Game Boy Advance features (see Picture), because GBA games brighten their colors for the
  same dark screen: Nostalgic is the Backlit GBA SP LCD with Modern Accurate, Accurate the Game Boy
  Advance LCD with Original, and Clean the game's own colors. Color Correction under Customize offers
  the same choices as for that game.
- Technical Info shows the header's title, game code, maker code, revision and checksum. A wrong
  header checksum is noted in Import Review and doesn't stop the import.
- The picture is 240×160. Controller Layout offers Game Boy Advance, which takes the place of Game
  Boy, and Playtiles, both with L and R (see Controller layouts). A controller's shoulder buttons
  are L and R.
- The cartridge clock is the iPhone's own time. mGBA picks a game's kind of save and clock by its game
  code, and gives an edited Pokémon Ruby, FireRed or Emerald the 128 KB save and the clock.
- Rumble, tilt and turning work in the games that shipped with them, which mGBA knows by game code
  (see Motion cartridges, and Controllers, haptics and rumble). Rumble's strength is the share of
  each frame the motor runs.
- **Sunlight** in the game menu, shown only for a game with a light sensor, such as Boktai, sets how
  much sun it senses: Dark, steps of 10%, or Full Sun. It starts at 50% and keeps the last choice for
  the next game, on this phone. The iPhone's own sensors aren't used.

## Gameplay

### Controller layouts

Settings > Controller Layout (App, System, Game or Build; Game Boy by default) picks one of two
built-in layouts. Each also decides where the game picture goes.

Playtiles requires an active screen at least 68 mm wide, as specified in the
[manufacturer's FAQ](https://get.playtil.es/faq.html). App, System, Game and Build settings show
Playtiles disabled with an explanation on narrower phones. A saved or inherited Playtiles choice
uses Game Boy controls there without rewriting the preference. The compatibility check uses native
screen classes, independent of rotation and Display Zoom: the shorter native edge must be at least
1242 pixels. This is the narrowest qualifying iPhone display class, at approximately 68.9 mm
([iPhone XS Max: 1242 pixels at 458 ppi](https://support.apple.com/en-us/111880)). SE, mini and
regular-size iPhones below that class remain supported with Game Boy controls. Native pixel width
identifies the supported iPhone screen classes; it is not a direct physical measurement.

A connected controller uses Game Boy while it drives the game, even when Playtiles is chosen,
so the picture and Orientation setting fit playing without the physical overlay. Disconnecting
restores the chosen layout when it fits the phone, without restarting the game, which pauses as
for any unexpected disconnect.

- **Game Boy** follows an original DMG-01's front panel, measured from Evan-Amos's public-domain
  photograph (`File:Game-Boy-FL.jpg` on Wikimedia Commons) and scaled to its 90 mm width. The
  D-pad (22.9 mm) and A and B (10.8 mm) are drawn at the hardware's size, about 6.1 points per
  millimeter, with A and B 16.8 mm apart on a 24.6° slope and SELECT and START tilted 18°,
  centered under the logo. Across the width the controls keep the Game Boy's proportions, pulled
  in so nothing leaves the screen. The picture sits at the top, the controls centered between its
  bezel and the logo, and touch areas reach 10 to 12 points past the drawn controls without
  overlapping.
- **Playtiles** uses the Playtiles GBC Delta skin's control frames, scaled to the screen, with
  START and SELECT in Game Boy order in portrait. In portrait, A is larger than B, as in the skin,
  and controls respond across both the frame and the artwork. A raised alignment guide marks where the physical overlay
  sits. Landscape fits two sideways tiles with their D-pads at the top, each with its own guide.
  The skin's artwork isn't used.
- **Game Boy Advance** is what Game Boy becomes for a GBA game: an open Game Boy Advance SP
  (AGS-001) in portrait and a Game Boy Advance (AGB-001) in landscape (see Landscape), both measured
  from Evan-Amos's photographs on Wikimedia Commons and drawn at about 6.1 points per millimeter. In
  portrait the hinge runs below the picture with L and R at its ends, coming in from the screen's
  sides. The D-pad sits in a round hollow and A and B in a slanted one, all three the size of the
  Game Boy layout's, and at its height wherever the picture leaves room. SELECT and START are round
  buttons side by side at the bottom, named above. The space a GBA picture's shorter shape leaves
  goes to the lid: a deeper bezel, and body above and below it. A screen
  too short for the hardware's spacing moves SELECT and START up and leaves out the speaker holes.
- **Playtiles** for a GBA game puts L and R on the alignment guide, just above the physical
  controller, where the Delta skin has its Quick Save and Quick Load buttons. A touch above them, out
  to the screen's edge, counts too. The picture's frame is the skin's width and as tall as the wider
  picture needs.

The controls are drawn in code on a controller body behind them. Every control is raised like
the menu button: a face lit from above, light along the inside of its top edge and shade along its
bottom (deeper on bigger controls, up to 3 points), a thin rim and a shadow below. Pressed, it
goes flat, sinks a point, its shadow shrinks and its top edge shades the face. In portrait, SELECT
and START are rubber pills, so they shade more from top to bottom, and Playtiles presses their labels into
them. The cross-shaped D-pad tilts as one piece toward the held side, diagonals included. That end is drawn
a little smaller, sinks a point and darkens, and the well it sits in shows around it. The far end is
drawn a little bigger and catches the light. Each arm has an arrow pressed into
it, and the dip at the center is lit as a hollow. The Game Boy layout prints "A" and "B" below the
buttons along their tilt and "SELECT" and "START" level below their pills; portrait Playtiles keeps
unlabeled buttons and labeled pills. Landscape Playtiles labels each remapped button with the
input it sends. The Game Boy Advance layout's buttons are all one gray, like the hardware's, with A, B,
L and R pressed into their faces.

**Controller Theme** (app-wide, Match System by default): Classic uses an original Game Boy's
form with the app's colors (warm gray body, gray lens, pink A and B, dark
D-pad, gray pills, navy lettering); Dark is the same design on a near-black body with a charcoal
bezel and a lighter channel behind A and B. Match System picks Classic in Light Mode and Dark in
Dark Mode.

Touch: a sliding D-pad, sliding between A and B, and A+B together. Game Boy (portrait and
landscape) and Playtiles share the same direction rule: the weaker axis must exceed 67% of the
stronger one as well as the center dead zone to count as a diagonal. Away from the dead zone,
each diagonal spans about 22.5° around a corner (45°), and each cardinal spans about 67.5°.
The center dead zone stays at 16% of the pad's half-width on each axis.
When opposite directions are held at once, by two thumbs or by the D-pad and a controller, the game
gets only the newest; the older one returns if it is still held after the newer is released.
The controller layout keeps the name Game Boy because it describes the hardware it recreates; the
App Store name, keywords and icon carry no Nintendo trademarks.

v2.0: Minimal, Fullscreen and one-handed presets; layout sharing through Files; per-device calibration for passive
accessories such as Playtiles and GameBaby, which are chosen by hand (an identifiable accessory
may suggest a preset, never switch to it); optional gestures, off by default; optional Turbo A
and B, not in the default layout.

Skins, such as Delta's and Manic's, aren't imported or planned.

v2.0: when the chosen layout fits a physical controller over the bottom of the screen, as Playtiles
does (and any later layout like it), the whole app moves into the top part of the screen that
stays visible: the library, Game Details, Settings, sheets and menus fit above the controller, and
its buttons move a focus through them, so the app can be used without taking the controller off.

### Layout editor

Edit Layout (Plus), in the open game's Settings, closes the settings and outlines everything that moves: the D-pad,
each button and the game picture. Dragging one moves it, and the controller redraws under the
finger. A small panel over the picture has Smaller and Larger for the picture, Cancel, Reset and
Done. It fades while something is dragged, and sits where it hides the fewest controls. VoiceOver
finds each piece by name with Move Up, Down, Left and Right.

- The Game Boy layout and, for GBA games, the Game Boy Advance layout can be edited. Playtiles
  can't, since its buttons sit under the physical ones, so Edit Layout is dimmed there and says why.
- Changes apply to every game, and a Game Boy or Game Boy Color game's layout, a GBA game's,
  portrait and landscape each keep their own. Turning the phone while editing brings up the other
  orientation, and Done saves both. Reset puts the layout on screen back to the built-in one.
- The picture's sizes are whole device pixels per game pixel, so its pixels stay even, from one
  point per game pixel to the largest that fits. Its glass follows it.
- Everything stays on the screen, inside the safe area or as far out as the built-in layout puts it,
  and nothing covers the Press Any button, so the menu always opens. A button may sit over the
  picture.
- A moved button takes its touch area along. The area stops halfway to a neighbor drawn apart from
  it, so one touch doesn't press both.
- A and B lose the channel that joins them once they move apart. The SP's hinge and speaker holes
  go when something moves onto them, and the hinge when L or R leaves it.
- Changes are stored in points from the built-in places, in the library's settings, so backups
  include them and a phone of another size keeps them within its own screen.

### Landscape

Gameplay with either layout turns to landscape, following Settings > Display > Orientation:
Automatic (the default, turning with the phone within its rotation lock), Portrait, or Landscape,
which turns the game at once even with the phone held upright and follows it between the two
sideways directions. Orientation inherits App, System, Game and Build, and a change from the game's
Settings sheet applies when the sheet closes. The library
and every sheet stay portrait whatever it says; closing a game held sideways returns to a portrait
library. With a controller connected, the Game Boy layout follows Orientation even if Playtiles
is the chosen layout.

The Game Boy layout uses the Game Boy Advance (AGB-001) arrangement in landscape: the
picture centered in its bezel at Screen Scaling's size, the D-pad on the left, A and B on the right,
and the Press Any button near the bottom, centered horizontally in the space between the bezel
and the screen's right edge. That space runs past the side safe-area inset, which leaves room for
the Dynamic Island at mid-height, to 12 points from the glass, clear of the rounded corner; the
activity capsule grows to fill it (see Activity on the logo). Its bottom aligns
with the bezel's bottom, and it clears the bezel by at least 24 points. The picture uses the full available
height between the safe areas and bezel margins. START and
SELECT are the Game Boy Advance's small round buttons, START above SELECT, right of the D-pad's
center and below it, each named on a recessed plate slanting down to the right beside it, placed
from a front photograph of an AGB-001; a tap on the plate counts. The D-pad and A and B keep the
Game Boy layout's sizes and drawing, and the game controls clear the phone's safe areas. Rotating
releases held input and keeps the game running or paused as it was, with Resume centered on the
picture. A connected controller still hides the touch controls.

For a GBA game the layout follows the hardware's own sizes too: a 19.4 mm D-pad, and A and B at
9.1 mm on its 18.6° slope, moved a little closer together to leave the picture more
room. L and R come down from the top edge above each side's controls. The bezel bows out above and
below the picture and is deeper below it, and the Press Any button sits under A and B, where the
hardware has its speaker.

Playtiles landscape uses two copies of the measured portrait control band, turned clockwise with
both D-pads at the top. Each physical tile is 40 mm tall in portrait, so its full body takes 40 mm
across the phone when turned sideways. The game picture fits above the menu and between the full
tile bodies and their guides, with at least eight points of clearance. The tiles sit close to the
picture, with both bodies inside the phone's edges; smaller phones may need a smaller picture.
Each tile has one compact raised T-shaped guide. The center nub keeps the measured shape of the
controller's indent. Rounded shoulders join it on each side and extend past the Dynamic Island,
above and below it in landscape, independent of the phone's edges. The controller meets the
shoulders' flat faces while the center nub extends into its notch. The menu fits between the
tiles, clear of both bodies.
The left D-pad sends directions. On the right D-pad, Up and Right send A;
Left and Down send B.
The physical A button on each tile sends START, and each physical B button sends SELECT. The
portrait layout's software START and SELECT pills are omitted. Duplicate buttons combine with
other touches and release independently. The menu is centered beneath the game picture,
clear of both overlays. For a GBA game, L and R sit at the top of the screen in line with each
tile's guide, L beside the picture and R at the right edge. Neither tile covers them, so index
fingers reach them over the top while the thumbs stay on the tiles.

### Game menu

- The Press Any wordmark is a raised button with the wordmark pressed into it, on
  both layouts and themes, with or without a controller. Its tap area is 44 points tall. Settings
  > Tap Game for Menu (off by default) lets a tap on the picture open it too, but only for a touch
  that lands there, so a sliding thumb doesn't. VoiceOver finds it as the Game Menu button. The
  first game played says "Tap Press Any for the menu" once.
- Opening the menu stops frames and audio and releases held input. A row of buttons at the top,
  each with a name under its icon, holds Fast Forward (named by its speed, "2× Speed", and highlighted
  while on), Quick Save and Quick Load. Below it, States
  opens Save New State, Slots when enabled, and the remaining states, newest first, with their
  pictures and dates; then Cheats, Speed (see Speed), Capture, Link Cable and Settings, and a second
  row of buttons with Close Game, Restart and Resume. Speed names a speed other than normal, and
  Link Cable a link.
- **Link Cable** is one row on every console. On a Game Boy it also has Game Boy Printer, which plugs into
  the same port, under its own heading.
- In landscape the menu is taller than a small iPhone's screen, so the row with Close Game comes right
  after the top one, where it shows without scrolling.
- A cartridge with its own hardware adds one row above States: Recenter Tilt, Sunlight or Game Boy
  Camera.
- The menu has at most six rows between its rows of buttons, and seven with a cartridge's own, which keeps
  Close Game on screen in portrait at the default text size. A new feature goes inside a row: a moment to go back to
  in States, how the game runs in Speed, something to keep in Capture, something plugged in under
  Link Cable, codes and memory in Cheats, and a choice made once in Settings.
- Choosing a speed plays on, and so does Quick Save once the state is saved. Otherwise the game stays
  paused after the menu closes and after returning from another app, until the player chooses Resume. A paused game's Resume
  button sits centered on the game picture, with a Rewind button to hold beside it (see Rewind). With that overlay exposed, any fresh non-directional
  controller button press resumes too: face buttons, Start/Menu, Select/Options, shoulders,
  triggers and stick clicks, and so does a press of A, B, START or SELECT on the on-screen controls.
  Directional input leaves it paused. The resume press is consumed until released.
- **Cheats** opens the Build's cheats over the paused game at half height (see Cheats and memory tools).
- **Settings** opens over the paused game at half height. A library game edits its Game's
  settings; Quick Play edits its system's. Every Game, the last section, has Sound and Edit Layout (see
  Layout editor), which apply to every game. Layout, scaling, the Gameplay preset, display filter,
  frame blending, Screen Colors, Button Bounce and the audio filter apply at once; the rest at the
  next launch.
- The controller's Menu button opens the menu; pressing it again closes the menu and resumes.
  The Home button is reserved for the system. Button customization uses iOS Settings (see
  Controllers, haptics and rumble).

### Link cable

**Link Cable** in the game menu links the open library game to a game on a nearby iPhone, or to
another game on the same one. Link play is free, infrared included.

#### Nearby iPhone

Two people each play their own game, with their own save, on their own iPhone. No ROM, save or
state is sent, only what a link cable would carry.

- **Nearby iPhone…** opens the Link Cable sheet. Bringing the tops of the iPhones together while it
  shows offers the link through SharePlay, and the other iPhone links once its person accepts. With
  no game open there, the app asks for one and links when it opens; an invitation lasts 5 minutes.
  SharePlay delivers only the invitation.
- Without the bump, both people open the sheet. Each sheet shows its own four-digit code and lists
  the other iPhones that are looking. Choosing one asks the person holding it, and two people who
  choose each other link at once. An iPhone playing the other kind of game is listed, says so and
  can't be chosen. After 15 seconds with nobody found the sheet says what to check, and with Local
  Network off for the app it says so and offers **Open Settings**.
- The iPhones connect to each other directly, on their Wi-Fi network or without one, never over the
  internet or cellular. Both need a version of the app that speaks the same link format; otherwise
  the sheet says to update.
- A Game Boy or Game Boy Color game links to either kind, and a Game Boy Advance game to another
  Game Boy Advance game.
- Each iPhone runs ahead of what the other has sent and corrects its own game when that differs, so
  the delay between them doesn't slow play. When one iPhone falls quiet or its game pauses, the other
  game waits, and the logo's capsule reads **Waiting…** instead of **Linked**.
- Games that trade by infrared, such as Mystery Gift in Pokémon Gold, Silver and Crystal, use the
  same link. Once both games switch on their infrared sensors the two consoles face each other, and
  when one switches it off for two seconds or uses its link port they are back on the cable. The
  picture can stand still for a moment as they turn. Both games have to run on a Game Boy Color,
  unless the cartridge has an infrared port of its own.
- A save is written only from a moment both iPhones agree on. When the cable comes out, each game
  goes back to the last such moment, at most a fraction of a second, and carries on alone.
- **Unplug** in the game menu takes the cable out on both iPhones. So do closing the game and a lost
  connection. The other iPhone says which it was, and its capsule reads **Unplugged** or **Link lost**
  until its game menu has been open.
- States, Auto State, Timed States, session recovery, Restart, Fast Forward, Slow Motion, rewind,
  gameplay recording and the Game Boy Printer are off while linked. The game menu keeps their items,
  disabled, with "Off while linked". A recording in progress stops and is kept. Plugging in
  keeps an Auto State first. A changed Model waits for the game's next start.

#### Two games on one iPhone

**Another Game on This iPhone…** picks the second game,
its Build when it has several, and its Save Profile; New Save Profile makes one named “Player 2”.
A Game Boy or Game Boy Color game links to either kind, and a Game Boy Advance game to another Game
Boy Advance game. The same Game can be on both sides, with a different Save Profile on each.

- Both games run at once, and one is on screen. The logo's capsule reads **Game 1** or **Game 2**
  for as long as they are linked, and its **Switch** button changes which game is seen, heard and
  controlled; the game menu has the same choice by name. The other game runs along silently with no
  buttons held. Each game shows with its own settings.
- Game Boy Color games also see each other's infrared light, as if the two consoles faced each other,
  for games that trade that way, such as Mystery Gift in Pokémon Gold, Silver and Crystal. Start it in
  one game, Switch, and start it in the other. It needs both games to run on a Game Boy Color, since a
  Game Boy Advance has no infrared port, unless the cartridge has one of its own.
- Fast Forward, pausing and going to the background cover both games, and Fast Forward stays as it
  was through Switch. Restart restarts the game on screen, leaves the cable in and keeps no Auto
  State.
- Each game writes its own save as usual. States, Auto State, Timed States and session recovery are
  off while linked, since a state holds one console and the other would carry on without it. So are
  rewind, Slow Motion, gameplay recording and the Game Boy Printer, whose port the cable takes. Screenshots, cheats and
  the sensors work in the game on screen. A changed Model waits for the game's next start.
- Plugging in keeps an Auto State of the first game, unless it can't be written, which cancels the
  link. If iOS ends the app while linked, the first game reopens on its own from there, or from its
  save when it has saved since.
- **Unplug** saves and closes the second game with an Auto State and leaves the first playing. When
  the second game's save can't be written, the games stay linked. Close Game unplugs, then saves and
  closes both, each with an Auto State.
- A save that needs a decision first, because another Build wrote it, it waits for a GB Studio
  migration or its file may be damaged, isn't linked; the picker says to play it on its own.

Neither kind of link works in Quick Play, which has no Save Profile to link and says to add the game
to the library.

- Not supported: more than two consoles, Game Boy Advance games that send themselves to a console
  with no cartridge, the Wireless Adapter, and linking a Game Boy Advance game to a Game Boy one.

### Game Boy Camera

A camera cartridge sees through the iPhone camera as soon as it opens. **Game Boy Camera**
(App, System, Game or Build; Rear by default) chooses Rear, Front or Off. It is on App
Settings' Display page, on each system's page, and in the settings of a Game or Build whose
cartridge is a camera; other games don't show it. The first camera game opened with a camera
chosen brings up iOS's camera permission, and only then does iPhone Settings list Camera for
Press Any. The game menu adds Game Boy Camera in library play and Quick Play, with Rear
Camera, Front Camera and Off. A choice there applies at once and lasts until the game closes;
the next launch starts from the setting again. A change to the setting in the game menu's
Settings applies at once and replaces it. Choosing the current camera again retries it after
access was turned on or capture failed. Choosing a camera while paused
leaves capture stopped until gameplay resumes. Front Camera mirrors the image, and capture
follows the gameplay orientation. No microphone or Photos access is requested.

Frames are center-cropped to the sensor's 128 by 112 aspect ratio and supplied as RGB through
`CameraCapability`. Ordinary exposures use their brightness. SameBoy handles the camera's
exposure, gain and dithering. Each shot holds one sensor image while the cartridge reads it.
Off supplies neutral gray;
denied access, a missing camera or an interrupted capture leaves the game playable and explains
how to try again. With access denied, each camera game that opens with a camera chosen says
so, until access is allowed or the setting is Off. Other cartridges show no camera controls and never request access.

Photo! DX's Game Boy Color ROM supports automatic RGB capture on Game Boy Color and Advance
models. Turn on Color in the ROM's camera menu: it saves red, green and blue exposures as a
single color group using three photo slots, without physical filters. Press Any implements
the [version-1 SRAM handshake](https://github.com/thisjustin816/gb-photo/blob/38c346be573388d9c528b96c16954e8238ddcb74/README.md#rgb-camera-handshake).
It acknowledges fresh requests for brightness or a color channel and leaves unsupported or
stale requests unchanged. One source image stays frozen from red through blue, even as live
frames change or gameplay pauses. The ROM handles color rendering and photo grouping.

Capture hardware stops when gameplay pauses or becomes inactive. The last sensor image and
any unfinished RGB group's frozen image stay in memory so resuming can finish that group.
Off, choosing another camera, closing or a capture failure clears them. Resuming restarts an
authorized camera choice.
Raw frames stay in memory and are never uploaded or exported automatically. Photos saved by
the game live in its cartridge RAM and follow normal Save Profile saves, exports and backups.
Quick Play keeps them temporary until Add to Library.

### Picture

From System settings down through Game and Build, settings start with **Gameplay**: Preset,
Model, Screen Colors and Customize. A preset sets the display filter, frame blending, color
correction, Game Boy Advance Colors, Button Bounce and the audio filter for the hardware the game
runs on:

- **Nostalgic**, the standard, "As you remember it, polished for today's screens": the game as
  people remember it, idealized, on a bright modern screen. Every setting no level sets plays as
  Nostalgic, so a new or untouched library shows Nostalgic, never Custom.
- **Accurate**, "As the original looked and felt": the original hardware late in its life, on its
  own screen or on the television a Super Game Boy or Game Boy Player showed on.
- **Clean**, "Just the game, with no effects added": the game's pixels with no filter, frame
  blending, color correction or button bounce, and its sound with no audio filter.
- **Custom** shows when the settings under Customize match no preset. It isn't a choice in the
  menu; changing a setting under Customize makes it, and returning every value to a preset's
  shows that preset again.

Each preset's description shows under the Preset row and under its option in the Preset menu.
The descriptions name no hardware, since one preset means the same on every model, and speak of
more than the screen, since a preset also sets frame blending, Button Bounce and the audio filter.

Every preset is free. Customize lists the preset's settings for this hardware, and changing one
needs Plus: without it, every value there is marked Plus, choosing one opens the Plus screen and
saves nothing. A stored value plays with or without Plus. Screen Colors' palettes are free, and no
preset sets or reads them, so choosing a preset keeps the player's palette. Model has its own Plus
rule (see Settings). Choosing a preset stores the preset at that level, not its values, so each
game below plays the preset's values for the hardware it runs on. That matters wherever games run
on different models: on Automatic, Accurate chosen in Game Boy settings gives a Super Game Boy
game CRT 240p, a Nintendo game the Game Boy Color LCD and every other game the Monochrome LCD, and
the same holds for a Game whose Builds run on different models. A setting changed under Customize
is stored at that level and wins over the preset there. Settings resolve App -> System -> Game ->
Build: at each level a stored setting comes first, then that level's preset. Where games here run
on several models, the menu shows a preset only when every one of them plays it, and Accurate
reads "As the original looked and felt". The last choice in the Preset menu, "Same as All Games", "Same as
Game Boy" or "Same as Its Game", clears the preset and the Customize settings at this level. Choosing Nostalgic where nothing above sets
another preset stores nothing. When Model changes at a level that stores Customize settings that
made a built-in preset, that level gets the preset instead, which then follows the new hardware; a
level that inherits keeps inheriting.

| Hardware | Nostalgic | Accurate | Clean |
|---|---|---|---|
| Game Boy | Pixel Grid, Blend, bounce on | Monochrome LCD, LCD Ghosting, bounce on | Off |
| Game Boy Pocket | Pixel Grid, Blend, bounce on | Monochrome LCD, Blend, bounce on | Off |
| Game Boy Color | Pixel Grid, Blend, Soft, bounce on | Game Boy Color LCD, Blend, Reduce Contrast, bounce on | Off, Original |
| Game Boy Advance | Backlit GBA SP LCD, Blend, Original, As on a Game Boy Color, bounce on | Game Boy Advance LCD, Blend, Original, As on a Game Boy Advance, bounce on | Off, Original |
| Game Boy Advance, picked by Automatic for a game's Game Boy Advance features | Backlit GBA SP LCD, Blend, Modern Accurate, As on a Game Boy Advance, bounce on | Game Boy Advance LCD, Blend, Original, As on a Game Boy Advance, bounce on | Off, Original |
| Super Game Boy and Super Game Boy 2 | Curved Scanlines, Balanced, bounce on | CRT 240p, Balanced, bounce on | Off, Original |
| Game Boy Player | Slightly Curved Scanlines, Balanced, As on a Game Boy Color, bounce on | CRT 480p, Original, As on a Game Boy Advance, bounce on | Off, Original |

Frame blending is Off on the television models and in Clean. Button Bounce is on in Nostalgic and
Accurate on every model, the television models included, and off only in Clean. So is the audio
filter: Accurate in Nostalgic and Accurate, Off in Clean. On a Game Boy or
Pocket the presets leave color correction alone, since those show a palette. On a Game Boy Color,
Nostalgic's Soft is Modern Accurate made softer, the game's colors as a bright backlit screen
shows them, and Accurate's Reduce Contrast is close to BGB's measurement of a Game Boy Color in light (see
[Display presets](display-presets.md)). Under Automatic the presets follow the model it picks for
each game (see Settings): a Super Game Boy game gets the Super Game Boy row, a Nintendo Game Boy
game the Game Boy Color row, other Game Boy games the Pocket row, and a Build that kept a Game Boy
from an earlier version the Game Boy row. A Game Boy Color game with Game Boy Advance features
gets its own Game Boy Advance row: the game brightens its own colors for that darker screen, which
Nostalgic's usual Original shows washed out, so Nostalgic darkens them again with Modern Accurate
and As on a Game Boy Advance, the closest match to the same scene on a Game Boy Color in
Nostalgic. Those values are Nostalgic for that game, so its Preset row reads Nostalgic, not
Custom. The same applies when Model is set to the Game Boy Advance by hand for one of those
games; for any other game a hand-set Game Boy Advance gets the usual row. The Game Boy Light and the
backlit Game Boy Advance SP (AGS-101) run as a Pocket and a Game Boy Advance, so they aren't
models: the Light's look is the Teal (Light) palette, and the SP's is the Backlit GBA SP LCD
filter, which Nostalgic uses on a Game Boy Advance.

**Display Filter** (under Customize) offers every filter on every model:

- **Off**: the game's pixels.
- **Pixel Grid** and **RGB Subpixels**: a faint grid between pixels, and the grid with red, green
  and blue bands in each pixel. A filter saved as LCD 1× or LCD 3× in an earlier version is these.
- **Monochrome LCD**: a Game Boy's or Pocket's screen as BGB measured it, brightened for a
  phone, with each pixel a square and the unlit LCD, lighter and yellower than a dark pixel, in
  the gaps between them; the Pocket's gaps are thinner. With the hardware's own palette, Green
  (DMG) on a Game Boy or Olive (Pocket) on a Pocket, it shows the measured screen's colors,
  lightest first: #89b13d, #64a25c, #3e7a64 and #2d5e58 on a Game Boy (4:1), and #c9deaa,
  #a5b789, #717c63 and #515953 on a Pocket (7.1:1). Each pixel's average, gap included, is its
  shade. Any other palette keeps its own colors and takes only that screen's brightness and
  contrast. Every other model, given the filter under Customize, shows its game's colors with the
  original Game Boy's brightness and contrast. The filter reads the palette only to draw it; no
  preset sets or reads Screen Colors.
- **Game Boy Advance LCD**: SameBoy's color LCD filter with the Game Boy Advance color profile.
- **Game Boy Color LCD**: Authentic GBC's notched subpixels.
- **Backlit GBA SP LCD**: the Pixel Grid with the AGS-101 SP's color profile.
- **Scanlines**: sharp scanlines on a flat picture, with no curve, rounded corners, mask, glow
  or vignette.
- **Curved Scanlines** and **Slightly Curved Scanlines**: the same sharp scanlines on a curved
  screen with small rounded corners, the first curving more. Nostalgic uses the first on a Super
  Game Boy and the second on a Game Boy Player.
- **CRT 240p**: a 1990s consumer television, as a Super Game Boy on a SNES showed: a visibly
  curved spherical tube with rounded corners, one beam per line with dark gaps, a slot mask,
  slightly soft horizontal reconstruction, a faint glow and a vignette.
- **CRT 480p**: a 2000s television, as a Game Boy Player showed: a flatter tube that still
  curves a little, with rounded corners, each line drawn twice as the player's 480-line output
  does so the gaps nearly close, a finer aperture grille, a fainter glow and a light vignette.
  It shows no interlacing: a CRT shows the two fields of 480i one after the other, so they never
  comb, and the player's 480p over component draws the same lines.

The curves follow research into the televisions of each hardware's day, in
[Display presets](display-presets.md). Measured on the picture, the Super Game Boy treatments
curve more than the Game Boy Player ones, Nostalgic's curve less than the same hardware's
Accurate, all four curve visibly and Scanlines not at all. Both CRTs keep pixel art readable at
a phone's scale: a one-pixel outline stays dark, and the phosphor mask follows the game's
pixels, so every pixel carries the same stripes and the mask never shimmers against the
picture.

The filters that imitate a physical screen work in linear light from the GPU's sRGB conversion,
so they cost no per-sample power function; with frame blending, they mix light, as a slow screen
does. CRT glow reads a mipmap of the frame; Low Power Mode or a serious or critical thermal state
turns the glow off until that ends. The sources, their licenses and the alternatives considered
are in [Display presets](display-presets.md). A phone can't reproduce a reflective screen under
every light or a particular television, so the device checks in `docs/mvp-verification.md`
compare the looks by eye. The Game Boy Advance models here run GB/GBC cartridges; native GBA
emulation is later work.

- **Screen Scaling** (App, System, Game or Build; Integer by default). Integer draws each Game Boy
  pixel as the largest whole number of device pixels that fits, centered on device pixels, falling
  back to Fill when not even one whole multiple fits. Fill draws as large as the frame allows at
  10:9, sampling each pixel flat and blending only across its edges. On the Game Boy layout the
  frame itself follows the setting.
- **Super Game Boy Borders** (App, System, Game or Build; Off by default; On needs Plus; outside the
  presets) draws the border a game sends a Super Game Boy around the picture. A television shows it,
  so it appears on the Super Game Boy, Super Game Boy 2 and Game Boy Player, and Automatic picks one
  of those for a game with Super Game Boy support (see Model). The bordered picture is 256×224 and
  takes the 160×144 picture's place in its frame, so the layouts and controls don't move and the game
  is smaller; Screen Scaling and the display filter apply to the whole of it, as a television would.
  On a Super Game Boy the border is live: its own until the game sends one, then the game's, with the
  fade between them and any later border. A game sends no border to a Game Boy Player, so a hidden
  Super Game Boy 2 plays the first ten seconds of it in the background each time it starts, and the
  border it was sent then shows for the whole game. A game that sends none in that time, as one that
  waits for a button does, plays without a border. The setting changes the open game at once. A
  screenshot includes the border; artwork, state thumbnails, recordings and exported videos show the
  160×144 picture. Without Plus borders are off whatever is stored.
- **Screen Colors** (System, Game or Build; free) is a different setting for each kind of hardware, and
  only the one for the hardware the game runs on shows: in Game Boy or Game Boy Color settings,
  and in the Settings of a Game, a Build or the open game. Under Automatic that's the hardware
  Automatic picks for the game; with another Model see Settings. App Settings doesn't show it, and a choice made there in
  an earlier version became that system's setting. Screen Colors opens a scrolling list inside
  Settings, including from the in-game menu. The first row restores the inherited value and names
  its source, or says Default when no parent sets it. A checkmark marks the selected row; choosing
  a value keeps the list open so the paused picture stays visible above the half-height sheet.
  - Original Game Boy games choose Green (DMG), Olive (Pocket), Teal (Light),
    twelve button-combo boot palettes, and six game palettes: Olive & Orange (Mole Mania),
    Red & Green (Link's Awakening), Tan & Red (Super Mario Land), Pastel & Orange (Super Mario
    Land 2), Blue & Orange (Donkey Kong Land), and Amber (Game Boy Camera). Donkey Kong Land
    1, 2 and 3 share the same combination. Unset, the palette follows the hardware: Olive on a
    Game Boy Pocket, Green everywhere else, so choosing the Pocket as the Model shows its screen.
    The list groups Console Palettes, Button Palettes
    and Game Palettes. Color names appear above a smaller subtitle with the console, button
    combo or game in parentheses, such as Brown (Up)
    and Black & White (Left + B). Black & White is the only grayscale choice there; saved legacy
    grayscale selections resolve to it in the list. Each choice includes an aligned thumbnail showing
    four background swatches above the two sprite palettes, in Game Boy shade order (0-3).
    Thumbnails use uncorrected colors. No buttons need to be held. The palettes keep separate
    background, OBJ0 and OBJ1 colors, work with Skip Boot Logo on or off, and use the resolved
    color correction setting. Game Boy Color games keep their own colors and correction choices.
    Below them, **All Game Boy Color Palettes** lists all 51 palettes the Game Boy Color's boot ROM holds for
    Game Boy games, by their number there (0 to 50) and by the games it gives them to, and searches
    both: 17 and Mole Mania find the same one. A number that is already a built-in palette selects
    that one.
    **Your Palettes**, right after Default, holds the player's own. New Palette starts from the colors in use and sets four
    shades each for the background and the two sprite palettes over a small scene drawn with them, or
    copies a built-in palette's; the pencil edits one, and deleting one asks first. A custom palette shows exactly the
    colors picked, whatever the Color Correction, and the lightest background color while the game
    has the screen off. Palettes are kept once for the whole library and chosen by reference, so
    editing one changes every game that uses it, and where a deleted one was chosen the setting
    inherits again. A library backup carries them, and restoring keeps the palettes on both sides; a
    Game package doesn't, so there the Game inherits. All of this is free, as every palette is, with
    no limit on how many.
  - On a Game Boy Color, Advance or Player, and in a GBA game, colors are **Color Correction**, a
    preset setting under Customize: Balanced (SameBoy's Modern Balanced, and the default outside a
    preset), Modern Accurate, Soft, Boost Contrast, Reduce Contrast, Low Contrast, or Original, which shows
    the colors as the game stores them. Soft, described in the list as "Modern Accurate made
    softer, like a bright modern backlit screen", takes a fifth of Modern Accurate's color away
    and lifts the middle tones a little, keeping black and white (see
    [Display presets](display-presets.md)). Its colors are in the picture the core draws, so
    screenshots, shares, artwork taken from a frame, thumbnails and save state previews show what
    gameplay shows. On a Super Game Boy, Soft plays as Modern Accurate.

  Both change the open picture at once, including behind a paused Settings sheet, and stay
  applied through reset and state loads. A boot palette changes only the displayed colors;
  loading a state made with another palette restores the game with the current Screen Colors
  choice. It does not change the emulated hardware, battery save or state format. Palette and
  correction values inherit App -> System -> Game -> Build, including stored App values; the
  Screen Colors lists stay in System, Game and Build settings.
- **Frame Blending** (under Customize; the preset's value by default): Blend averages each frame with the one before,
  as the slow LCD does, so a sprite drawn on alternate frames stays steady; LCD Ghosting weights
  the newest frame 0.5 and the two before 0.3 and 0.2. Both mix emulated frames, so 60 Hz and
  120 Hz look the same.
- The renderer is one plain Metal pass from SameBoy's 160×144 frame. Frames run on the display's
  refresh: each refresh adds the time since the last one, measured on the display's clock, and the
  game runs whole frames while it's owed one, then shows the newest. The game keeps its native
  59.73 Hz; on a 60 Hz screen one frame repeats about every four seconds. After a stall, a refresh
  longer than four frames counts as one frame, so the game doesn't race to catch up. A ProMotion
  screen refreshes at up to 120 Hz, but while Low Power Mode is on or the device's thermal state
  is serious or critical it's held to 60 Hz, and returns to 120 Hz when that ends, with no restart.
  The game's speed is the same either way.
- v2.0: a curated, RetroArch-compatible shader library chosen after a community survey and device
  comparison (pixel-transparency variants are candidates; PT-SkyWalker541 is a
  candidate to audit), downloaded from pinned, license-checked sources with hashes and preserved
  licenses; independent inheritance of pipeline components and parameters; named presets; live
  switching from Quick Actions; a system-authentic default with raw pixels a tap away. Arbitrary
  `.slang` import is later. Every shader that ships is credited by its author in Settings >
  Acknowledgements and `THIRD_PARTY_NOTICES.md`, with its license text, whether or not the
  license asks for it. Pixel-AA is a candidate to stack with the display filters, on a
  recommendation from fishku, who asked to be credited for it if it ships.

### Sound

- Game sound plays through a buffer that starts at 40 ms. Each time playback runs dry the buffer
  grows 20 ms, up to 160 ms, and waits to refill, so a device under load gets one short gap
  instead of crackle; after 30 seconds without a shortfall it shrinks 20 ms. Playback runs up to
  0.5% fast or slow to track clock drift. The game's speed never changes for the sound. Sound more
  than three times the target behind is skipped. The app asks for 10 ms hardware buffers.
- Sound never jumps to or from silence: when playback runs dry, skips stale sound or is cleared for
  a speed change, the last sound fades out over 4 ms, and sound fades back in over 4 ms. A pause
  or stop cuts the output, so sound after it fades in from silence. Each second with a shortfall,
  a skip, a silent stretch or a clear is written to the device log (Gameplay, Audio) with the
  frames written and read.
- **Audio Filter** (under Customize; the preset's value by default): Accurate passes the sound
  through the output capacitor a Game Boy has, which removes the steady level a game leaves on a
  sound channel switched on at volume 0; Off plays the sound as the chip makes it, steady level
  included, and in those games any gap in playback clicks. Changes apply to the open game at once
  and last through restarts, state loads and Model changes. SameBoy's third mode, Remove DC
  Offset, isn't offered: in 1.0.5 it removes the wrong level when a game routes channels unevenly.
- **Sound** (app-wide): Follow Silent Switch by default, Always On, or Always Off, which mutes the
  game. Every choice plays alongside other apps' audio, so music keeps playing under a game and a
  system sound such as Background Sounds doesn't interrupt it. It's in App Settings and in
  the open game's Settings, where a change applies to the open game at once and becomes the app-wide setting.
- Game sound stays muted during connected calls reported by CallKit, including calls on hold.
  After the last call ends, the current Sound setting applies again. Call activity alone never resumes play.
- Genuine audio interruptions pause; route changes are handled without restarting. A started
  interruption, or an output device that goes away, pauses the game and leaves it paused for
  Resume. Other route changes, such as a device arriving, don't interrupt play.

### Speed

- **Speed** in the game menu lists 0.25×, 0.5×, 0.75×, Normal and Fast Forward with a check mark on
  the one in use. Normal ends either of the others. With two linked games on one iPhone the slow
  speeds are off, and with a nearby iPhone all of Speed is.
- **Fast Forward**, in Speed and the menu's top row, runs at Fast Forward Speed: 1.5×, 2× (default), 3×, 4×, 8× or
  Unlimited, inheritable, applied at once when changed from the game's Settings.
- **Fast Forward Audio**: Muted by default; Accelerated plays the sound sped up, pitch rising, up
  to 4×, and stays muted beyond.
- **Slow Motion** (Plus) is the 0.25×, 0.5× and 0.75× in Speed. Choosing Fast Forward replaces it. The logo's capsule shows the speed. It ends when the game closes
  and isn't part of a state.
- **Slow Motion Audio**: Muted by default; Slowed plays the sound slowed down with the game, its
  pitch falling. Inheritable, applied at once when changed from the game's Settings.
- A controller button can fast forward while held or turn it on and off (see Controller shortcuts).
- v2.0: Fast Forward from layouts and gestures through Quick Actions; frame advance and a frame
  counter.

### Rewind

- Holding any of these goes back through the game, and letting go continues from there: the left
  trigger on a controller, the **Rewind** button beside Resume on a paused game, and, with
  Settings > Controls > **Hold Game to Rewind** on (off by default), the game picture. Tap Game for
  Menu gives the picture to the menu, so it turns Hold Game to Rewind off while it's on. A game that was paused stays paused.
- It goes back at twice the game's speed for the first three seconds held, then at 8×. A badge on the
  picture shows how far back the game is and how much is left. VoiceOver's Rewind button goes back
  about two seconds each time, and VoiceOver says how far the game went and how much is left. A
  touch of the button too short to see says to hold it.
- Without Plus, Speed in the game menu lists **Slow Motion (Plus)** and **Rewind (Plus)**, which open the Plus screen, and the paused game
  shows no Rewind button.
- **Rewind Length** (Plus): Off, 5, 15 or 30 seconds (default), or 1, 2 or 5 minutes, inheritable and
  applied to an open game at once. History takes at most 64 MB, so a game that changes a lot of
  memory can keep less than 5 minutes, and an iOS memory warning drops the older half.
- Rewinding is silent. It makes no sound, rumble or print, and time spent rewinding counts as
  playtime. The picture steps about 15 times for each second of the game.
- History belongs to the open game, on its Build and Save Profile. It lasts through pausing, a trip to
  the background and loading a state, so a loaded state can be rewound. Restart and closing the game
  clear it, and it is never saved.
- The game's save is written before rewinding starts and isn't written again until it ends. Going
  back past an in-game save takes the save back too, so the newer one is kept as "<profile> before
  rewinding", one copy that each such rewind refreshes, and a message names it. When the save or the copy can't be written,
  the game stays where it was and says so. Quick Play keeps no copy.
- Linked games can't rewind (see Link cable), and an unplugged one can't go back past the link.
- A recording keeps nothing while the game rewinds and carries on from where it lands. A print in
  progress ends there. A GB cartridge's clock isn't moved back.

### Motion cartridges

A cartridge with a tilt sensor, such as Kirby Tilt 'n' Tumble (MBC7) or the GBA's Yoshi
Topsy-Turvy, reads the iPhone's tilt while the game runs, in library play and Quick Play. The way the phone is held when play starts is
level, and turning the screen to another orientation makes the new position level. **Recenter
Tilt** in the game menu, shown only for these cartridges, makes the current position level. Tilt
beyond 2 g reads as 2 g. A GBA cartridge that senses turning, such as WarioWare: Twisted!, reads how
fast the iPhone turns like a steering wheel, with nothing to recenter. The motion sensor runs only while the game runs and needs no permission.

### Controllers, haptics and rumble

- Apple's GameController framework: Xbox, PlayStation, Switch-compatible, MFi and generic
  controllers. The D-pad and left thumbstick both drive the Game Boy D-pad; the stick has a radial
  dead zone of 25% and eight equal direction sectors. The controller's A and B buttons are Game Boy
  A and B; X is START, and Options or Y is SELECT. A PlayStation controller has no
  lettered buttons, so Circle is A and Cross is B, where a Game Boy has them, Triangle is START
  and Square is SELECT. Menu opens the game menu; pressing Menu again while it is open closes it
  and resumes, as Resume does. This works with touch controls hidden and uses no combo. The
  exposed Resume overlay accepts any fresh non-directional button press, and so does the
  on-screen A, B, START and SELECT. A menu, sheet, alert, inactive scene or state operation blocks
  that shortcut, and its press is consumed until released.
  Every Game Boy button keeps a controller button. The shoulders are L and R in a GBA game. The left
  trigger rewinds while held (see Rewind); with rewind off it resumes a paused game like the other
  buttons.
- **Controller shortcuts**: Settings > Controls > Shortcuts gives the buttons no game uses an action:
  the right trigger, a press of either stick, and the shoulders, which stay L and R in a GBA game. Each
  is None, Hold to Fast Forward, Toggle Fast Forward, Quick Save or Quick Load. The right trigger is
  Hold to Fast Forward and the rest None until changed. They are free and app-wide, and a change
  applies to the next game opened.
  Letting go of a held Fast Forward returns to the speed from before, Slow Motion included. Quick Save
  and Quick Load do what the game menu's do, with the same message after a save. On the paused overlay a
  press resumes the game and does nothing else, and with a menu or sheet open it does nothing. While
  linked, in Quick Play or with no Quick Save yet, a message says why the action isn't available.
- Button mapping belongs to iOS: Settings > General > Game Controller customizations apply,
  including per-app ones, and are how a player moves any button. Press Any's defaults above are fixed: beyond the
  shortcuts it has no button mapping of its own and won't add one. It declares Extended Gamepad support, which iOS
  needs for per-app customizations.
- Touch and controller input reach the core once per frame, at the start of vblank. **Button
  Bounce**, when on, then makes the button chatter for about 4.5 scanlines after
  each press and release, as the hardware's contacts do. A game that reads the joypad more than
  once in vblank can count one tap twice on real hardware and with Button Bounce on. Turning it off
  makes each press and release one clean change. It's a preset setting under Customize (on in
  Nostalgic and Accurate on every model, off in Clean), applies to an open game at once, and
  Quick Play uses the App and System value.
- With a controller connected the touch controls hide and the body stays. A touch outside the
  logo brings them back until the next controller button press. Settings > Controls > Hide Touch
  Controls, under With a Controller, is on by default.
- An unexpected disconnect pauses the game, releases held controller input, restores the chosen
  touch layout and shows a notice.
- Touch Haptics: Off, Light (default) or Medium. The on-screen buttons tap back at that strength,
  and a controller in use turns them off. Off also silences the app haptics below, which stay the
  same under Light and Medium and don't depend on a controller.
- App haptics: the library, Game Details and their sheets tap when a selection changes (ticking
  items in Select mode, the favorite star, a badge picked) and as an alert reports a failure. Library
  Backup's success also taps. A finished import, rename or delete taps nothing, since the screen
  already shows it. The iOS haptics switch silences all of them too.
- Cartridge rumble goes to the controller when it can, the phone otherwise.
- v2.0: choosing Player 1 among several controllers (Player 2 is reserved for link play); Phone,
  Controller, Both or Off rumble routing with separate intensities.

### Quick Actions (v2.0)

One action registry powers the in-game menu, controller hotkeys and layout buttons: save and load
state, rewind, Fast Forward, slow motion, screenshot, note, manual, cheats, shader, Build and
profile switching, Build info, watches, frame advance, layout editing. It's reorderable, with
favorites. No separate command paths for menus, controllers and layouts.

## Settings

Settings inherit App → System → Game → Build, the more specific winning. A level stores only
explicit overrides, the UI shows where an inherited value comes from, and the first choice
in each setting's menu clears an override. The System level covers Game Boy and Game Boy Color. Save Profiles get only
the narrow playthrough overrides above. Sound is app-wide.

Inheritable today: controller layout, Orientation, Screen Scaling, Super Game Boy Borders, Screen Colors (lists from
System down), the Gameplay preset's settings (Display Filter, Frame Blending, Color Correction, Game Boy
Advance Colors and Button Bounce, from System down in Settings), Model, Fast Forward Speed and
Audio, Slow Motion Audio, Rewind Length, Resume Games, Timed States and Skip Boot Logo.
App-wide: Controller Theme, Sound, Tap Game for Menu, Hold Game to Rewind, Touch Haptics, Hide Touch Controls with a
Controller, controller shortcuts, and the region and language order.

App Settings is a short list, like the iPhone's own Settings. What applies to every game comes first,
in this order:

- **Preset**: the Gameplay preset for every game, stored at the App level. A note names the systems
  whose own preset or Customize settings win over it.
- **Display**: Orientation and Screen Scaling; Model, Super Game Boy Borders (needs Plus) and Skip Boot
  Logo under Game Boy Hardware; and Game Boy Camera.
- **Controls**: Controller Layout and Controller Theme; Touch Haptics, Tap Game for Menu and Hold Game
  to Rewind (needs Plus) under Touch; Hide Touch Controls and Shortcuts under With a Controller.
- **Sound and Speed**: Sound; Fast Forward's Speed and Audio; Slow Motion's Audio, which needs Plus.
- **Saves and States**: Resume Games; Rewind's Length, which needs Plus; Save States (Slots, Name New
  States, Keep Save States and Keep Auto States, all App-only; Timed States is inheritable and needs
  Plus); and Keep Prints under Prints and Screenshots (App-only, needs Plus).
- **Only for One System**: Game Boy, Game Boy Color and Game Boy Advance, each a page with that
  system's settings, starting with its own preset. A system with a setting of its own reads Changed.
- **Library**: a page grouped into Backup and Restore (Back Up Library, Restore from Backup and Last
  Restore, with the date of this iPhone's last backup), Preferences (Artwork and Regions and
  Languages), Organization (Suggest Names and Suggest Game Merges), and Files (Storage, Check
  Library Files and Recently Deleted). Its row shows the date of the last backup.
  Artwork holds Find Artwork on Import and the Find Missing Artwork review.
- **Press Any Plus**: the Plus screen, with Restore Purchases (see Pricing).
- **App Icon** (Plus): the default icon and its colorways, each with a preview.
- **About**: What's New, How Press Any Works, the Privacy Policy and Acknowledgements.

The settings for a Game, a Build or the open game are a sheet, short enough to sit at half height over
a paused game. It starts with **Changed for This Game** (or This Build, or the system in Quick Play), the
settings with a value of their own, each with a note naming the value it changed from, such as "Default
is 2×". Then come the settings players change most: Preset, Screen Colors where the hardware shows a
palette, Controller Layout and Fast Forward Speed. A setting is listed once, and moves under Changed
the next time the sheet opens, not while it's being changed. A line under them says that the rest
follows Settings and what a change here reaches. **All Settings** opens the whole form.

The whole form is also a system's page in App Settings. It's grouped under Gameplay (Preset, Model, Screen
Colors where the hardware shows a palette, and Customize: Color Correction and Game Boy Advance Colors on
the models that have them, Display Filter, Frame Blending, Button Bounce), Display (Orientation, Screen
Scaling, and, outside Game Boy Advance settings, Super Game Boy Borders and Skip Boot Logo), Controls
(Controller Layout), Fast Forward (Speed, Audio), Slow Motion (Audio), Rewind (Length), Saves and States
(Resume Games, Timed States), and Game Boy Camera for a camera game. There, a note under each setting's
name says where its value comes from, such as "From Game Boy settings", or that it's set here.

**Model** is the hardware a game runs on, set like the other settings at every level. It's one
setting, chosen from a list grouped by console: Automatic on its own, with "Game Boy Color for
color and Nintendo games, Game Boy Advance for color games with extras there, Super Game Boy 2 for
Super Game Boy games, Game Boy Pocket for the rest" under it; then Game Boy (Game Boy, Game Boy
Pocket, Super Game Boy, Super Game Boy 2), Game Boy Color, and Game Boy Advance (Game Boy Advance,
Game Boy Player). The list shows no model numbers. App Settings has it on the Display page.

- Automatic, the default and free, first plays a Game Boy Color game with Game Boy Advance
  features on a **Game Boy Advance**, with its handheld look, borders or not. A game learns it's
  on one only from a register the boot ROM leaves, which its own startup code reads, so nothing in
  the header says so, and the games are a list (`GameBoyAdvanceFeatures`): Wendy: Every Witch Way
  (Advance World, three more levels), Shantae ("GBA Enhanced!" and a Tinkerbat transformation),
  and The Legend of Zelda: Oracle of Seasons and Oracle of Ages (the Advance Shop). Every
  cartridge release of each is listed by its No-Intro name and SHA-1: Wendy (USA, Europe);
  Shantae (USA) and its later cartridge reprint; and the European, American and Japanese
  releases of both Oracle games. The two images No-Intro took from Shantae's later re-release on
  another console, including its "(GBA Enhanced)" one, aren't cartridges and aren't listed, nor is
  the Shantae beta. A Build is one of these games when its own image is listed; when it was
  patched from a Build that is, following its patches back to the start; when its Game's Base
  Build is; or when it was imported already patched and matched to a listed release as its base
  game. A homebrew or hack with the same title and nothing tying it to a listed release isn't,
  and a hack that removes the feature still plays on the Game Boy Advance. Quick Play checks the
  image itself.
- Otherwise Automatic reads the cartridge header and picks the first match, as SameBoy's Mac and
  SDL apps do:
  1. A game made for the Game Boy Color (CGB flag 0x143 with bit 7 set, 0x80 or 0xC0): **Game Boy
     Color**. With Super Game Boy borders on, one that also supports the Super Game Boy (as in
     rule 2) plays on a **Game Boy Player**, with its television look. Borders are a setting
     (`superGameBoyBorders`) that inherits like the others and is off by default (see Picture).
  2. A game that supports the Super Game Boy (SGB flag 0x146 = 0x03 with old licensee 0x14B =
     0x33): **Super Game Boy 2**, which runs at the Game Boy's own speed and pitch, where the
     original Super Game Boy runs about 2.4% fast. The licensee check matches the hardware, which
     ignores the SGB flag unless the old licensee is 0x33.
  3. A game published by Nintendo (old licensee 0x01, or 0x33 with new licensee "01" at 0x144):
     **Game Boy Color**, for the palette the Game Boy Color's boot ROM gives Nintendo's Game Boy
     games.
  4. Everything else: **Game Boy Pocket**.

  Automatic never picks the original Game Boy or the Super Game Boy, picks the Game Boy Advance
  only for the listed games, and picks the Game Boy Player only with borders on. A Build that
  already had save states when Automatic began reading the header keeps the hardware its newest
  state was made on, of any kind and with any Save Profile, so its states keep loading, borders or
  not and listed or not, when that hardware is a Game Boy or Game Boy Color, the only models
  Automatic picked before. A newest state made on any other model was made with Model set by hand,
  which needs Plus, so that Build follows the rule and a state never keeps a model chosen with
  Plus. A Build without states moves to the rule. Which of the two a Build gets is recorded the first time it starts, so later states never
  pin it, and a Build whose Model was set by hand then records the rule, for when Model goes back
  to Automatic. A Build on the rule follows the borders setting when it changes; that moves a game
  only between a Game Boy Color and a Game Boy Player, whose save states load on each other. Battery saves are the
  cartridge's on every model and aren't affected. The note under the Model list says so: "On
  Automatic, a game with save states from an earlier version stays on the Game Boy or Game Boy
  Color its newest state was made on, so they keep loading." A patched Build whose image isn't on disk yet shows the
  system's choice in Settings until it starts: Game Boy Color for a Game Boy Color game, otherwise
  Game Boy Pocket.
- Each model boots its own SameBoy boot ROM, so a game finds the hardware it checks for, such as a
  Game Boy Color game brightening its colors on a Game Boy Advance. The Game Boy Player is SameBoy's
  model of a Game Boy Advance inside one. There's no promise that a Game Boy Color-only game works
  on a monochrome model. For a game whose header marks it for a Game Boy Color only (CGB flag 0xC0),
  the Game Boy models stay selectable, with "This game is made for a Game Boy Color. On these models
  it may play in black and white, or only show a message that it needs one." under them. The flag
  doesn't stop a game from running on a Game Boy: Dragonyhm is marked 0xC0 and plays in black and
  white there. A Game's settings show the note only when every Build is marked.
- Changing Model in an open game's settings restarts the game on the new hardware when the sheet
  closes, as SameBoy does, with "Restarted on Game Boy Advance." Like Restart, it keeps where the
  player was as an Auto State first, and the battery save, cheats and display settings carry over.
  Several changes in one visit restart once, and a change that leaves the hardware the same, such
  as Automatic to Game Boy Color for a Game Boy Color game, doesn't restart. Changed anywhere else,
  Model applies the next time the game starts.
- Model is a setting, not part of a Save Profile: the battery save is the cartridge's, so every
  model reads and writes the same save, and a profile shared by Builds on different models works
  as it does on real hardware.
- A save state loads only on the kind of hardware it was made on: Game Boy and Pocket; Super Game
  Boy and Super Game Boy 2; or Game Boy Color, Advance and Player. Loading one on another kind says
  which models it needs, before any question about the save. Resume Games doesn't offer an Auto
  State made on another kind: the game starts from its battery save, a message says where that
  point can load, and the state stays in States. Crash recovery behaves the same way.
- Screen Colors follows the hardware the game runs on. On a Game Boy or Pocket it lists the Game
  Boy palettes, for Game Boy Color games too. On a Game Boy Color, Advance or Player the colors are
  Color Correction, under Customize, for Game Boy games too, which those color as their boot ROM
  does. On a Super Game Boy
  or Super Game Boy 2 the row can't be changed: it says "Set by the game or the Super Game Boy"
  with Super Game Boy as its value. Without Plus every game plays on Automatic, so the row follows
  the model Automatic picks for it. On a Game Boy Pocket the default palette is Olive (Pocket), its
  own screen; on a Game Boy it is Green (DMG). Where the games at a level run on several models, as in Game Boy settings on
  Automatic, the palettes show if any of them shows one, and Customize lists Color Correction if
  any of them corrects colors.
- A Game Boy Advance's screen is darker than a Game Boy Color's, and SameBoy colors a game on a
  Game Boy Advance or Player for that darker screen. When a game's Model is one of those, Customize has **Game
  Boy Advance Colors**: As on a Game Boy Advance, the default, or As on a Game Boy Color, which
  colors the picture as a Game Boy Color would with the same Screen Colors correction. The game
  still runs on a Game Boy Advance and can tell. Original colors look the same on both. Game Boy
  Color settings on Automatic list it too, since Automatic plays the listed games on a
  Game Boy Advance, whose Nostalgic uses As on a Game Boy Advance (see Picture).
- A Super Game Boy game on Automatic plays on a Super Game Boy 2 in the colors it sends, and inside
  its border with Super Game Boy Borders on.
- Quick Play always uses Automatic, and its preset settings follow the hardware Automatic picks,
  a listed release's image included. Resuming its autosave keeps the hardware the autosave was
  made on.
- Choosing a model other than Automatic needs Plus (see Pricing). Without it, every model but
  Automatic carries a Plus badge in the list, choosing one opens the Plus screen, and the note
  under the list says so.

## Deletion

- Games, Builds, Save Profiles, save states and prints are deleted into Settings > Recently Deleted for 30
  days, with Restore and Delete Now, and purged at launch after that.
- Deletion is dependency-aware: the confirmation names patched Builds and emptied Games that go
  too, and a Game can't go while another Game's patch is built from it.
- Builds, Save Profiles and save states can also be deleted with a swipe to the left on their
  rows, and a Quick Play session discarded the same way. The swipe asks first, as the row's
  menu does. In Recently Deleted, swiping left is Delete Now and swiping right is Restore.
- Select in Recently Deleted adds checkboxes, Restore (n) and Delete Now (n). Restore brings back
  Games before Builds, then Save Profiles and states, and reports anything it still can't restore.
  Delete Now asks once for the selection and warns that it can't be undone.
- Batch deletion plans every selected item before asking. The confirmation gives the count and
  reasons for skipped items; if nothing can go, it offers only Cancel. Each deleted item keeps its
  own Recently Deleted entry. Selecting every Build uses the last Build's deletion behavior,
  including its Game and remaining Save Profiles. Done or an empty list leaves selection mode.
- A state deleted on its own comes back only once its profile and Build are back. Purging a
  profile or Build for good takes all its states, including ones waiting in another deletion.
- Purging writes a permanent tombstone so a deleted record can't come back from another device;
  tombstone expiry never counts as safe removal from an arbitrarily offline device.
- v2.0: lightweight Undo for recent structural changes.

## Shared files

- Press Any claims `.gb`, `.gbc`, `.ips`, `.bps`, `.sav` and `.srm` as an Owner handler. iOS has no user setting
  for a default app per file type. When two installed apps claim a type, iOS chooses which opens
  on a tap in Files; Owner rank does not guarantee Press Any wins. Share > Press Any (under More
  if needed) explicitly sends the file here.
- ROM document types also accept the identifiers in the public emulator plists below, so
  Press Any remains a handler when iOS resolves an extension to one of those types. Delta's
  current plist maps both `.gb` and `.gbc` to its `.game.gbc` identifier; it declares no separate
  `.game.gb`. No dedicated IPS, BPS or UPS identifiers were verified in these plists, so patches keep
  Press Any's imported identifiers only.

| Public Info.plist source | `.gb` identifier | `.gbc` identifier |
|---|---|---|
| [Delta](https://github.com/rileytestut/Delta/blob/c1d3d068e019e6493eed45654569db3cc5beb86a/Delta/Supporting%20Files/Info.plist) | `com.rileytestut.delta.game.gbc` | `com.rileytestut.delta.game.gbc` |
| [Provenance](https://github.com/Provenance-Emu/Provenance/blob/975f004a1e7a9a1b13db7d5c4899510a6fd866ae/Provenance/Provenance-AppStore-Info.plist) | `com.provenance.rom.gb` | `com.provenance.rom.gbc` |
| [SameBoy](https://github.com/LIJI32/SameBoy/blob/c458e7c5d2d350fb37a1931c40da9f758d28d240/iOS/Info.plist) | `com.github.liji32.sameboy.gb` | `com.github.liji32.sameboy.gbc` |
| [RetroArch](https://github.com/libretro/RetroArch/blob/2a515ab854de947bd3dad625c66e145a9d1a400b/pkg/apple/iOS/Info.plist) | `com.retroarch.gb` | `com.retroarch.gbc` |

- A shared zip, the way ROM hacks and homebrew are downloaded, opens each ROM, patch and save
  inside it in turn. One ROM and one GB Studio globals file in a folder offer a variable-map
  attachment in Import Review. Readmes, folders, links and macOS
  metadata are skipped unread, even when the zip tool stored them in a form this app can't open. Zip is registered at Alternate rank, so other zips keep opening where they did. It lists
  `com.pkware.zip-archive`, the type Files gives a .zip, as well as `public.zip-archive`. The
  zip is read in memory and never kept: at most 32 MB, its entries stored or deflated, each held
  to its own kind's size limit before it's inflated and checked against its CRC32. An encrypted,
  Zip64 or damaged selected game file or globals file is refused. A zip with a root
  `backup-manifest.json` is a Library Backup instead and opens Restore Review.
- A shared ROM offers Quick Play or Import to Library. A shared patch opens Open Patch, which
  needs a Game and a base Build. A BPS or UPS patch records its base ROM's size and CRC32, so Open Patch
  preselects the Build whose image matches, checking only images of that size. Without one, a
  Game whose title matches the patch's is preselected with its Base Build. A shared save opens
  Open Save, which imports it as a new Save Profile in the chosen Game. The Game is preselected
  when the save is named like exactly one Game's ROM file, as emulators name saves, or when its
  title matches one Game. A switch, on by default, makes the profile the Game's preferred save so
  Play uses it; turned off, the Game's current preferred save stays. Import Save File… on a Game's
  page opens the same Open Save with that Game fixed. When a save in the chosen Game already holds
  the same bytes, Open Save names it and its button reads Import Anyway. Existing profiles and saves
  are never changed. Both choose the Game from the list Import Review uses, with the preselected
  Game under Likely Matches.
- A file shared mid-game opens over the game, which pauses as for the game menu and stays paused
  afterward. Quick Play from that sheet reads "Close Game and Quick Play": the running game closes
  the normal way, saving first, and a Quick Play session still offers Keep for Later before the new
  ROM starts.

## Library

- A square box-art grid (Show Titles on by default, and one column at accessibility text sizes) and
  a compact list, with search by primary title, aliases and tags. Cartridges without artwork take a color
  per system and print the title on the label; Game Boy Advance ones have their own wide shape.
- The toolbar holds Settings, the wordmark, More and Add, as Photos and Files arrange theirs. More
  opens Select, with Reorder in the list under Manual; Grid and List as a row of icons; Sort By;
  Show Titles in the grid; Favorites Only; and, once a Game has a tag, Filter by Tag. Add opens Import Files and New Collection, then Quick Play ROM, Quick
  Play with a Save and Quick Play Sessions. The wordmark shrinks to fit rather than losing letters
  at large text sizes.
- The wordmark uses rounded Corporatus artwork with a pink A and navy lettering in Light Mode,
  and lighter pink and lettering in Dark Mode. The welcome screen and controller menu button share it.
- Select adds checkboxes in the list and checkmark circles on the artwork in the grid. Done takes
  Add's place in the toolbar and ends it, and stays there during a search. Tapping while selecting changes the selection without opening or playing a Game. A bar above
  the search field says how many Games are chosen and offers Select All / Deselect All for the
  visible Games, Collections, Tags and Delete, which asks once. Search stays available, and chosen Games
  stay chosen when a search, Favorites Only, tags or another collection hides them: the bar says how many
  aren't on screen, in fewer words at the accessibility text sizes, and so does the question before deleting, which names up to three. Inside a collection, Remove takes Delete's place and
  opens a choice of Remove from the collection or Delete from Library. Tiles read Selected or Not
  selected to VoiceOver. The bar's labels stop growing at the largest standard text size and
  enlarge on touch and hold.
- Touching and holding a Game offers Play and Start Over; Add to Favorites or Remove from
  Favorites, Collections, Tags, Rename and Game Settings; then Delete Game. Inside a collection it also
  offers to remove the Game from that collection. A list row swipes right to Play and left to
  Delete, or inside a collection to Remove from it.
- Sort By remembers Title (the default), Recently Played, Recently Added, Recently Changed,
  Playtime, System, Hack Author, Version or Manual. Recent play, added, changed and playtime sort
  largest first. Recently Played uses the later of the Game's date added and last played, so new
  imports appear at the top. Games never played go last under Playtime. Recently Changed
  uses the newest Build added or edited in the Game. Hack Author sorts by the Preferred Build's
  author, A to Z, and Version by its version, newest first; Games without one go last. System groups Game Boy before Game Boy Color. Ties use title
  order. A collection, tags, search and Favorites Only filter the sorted list. List rows show the system under Title,
  System and Manual, relative last played under Recently Played, the relative last change under
  Recently Changed, playtime under Playtime, the date added under Recently Added, the author under
  Hack Author and the version under Version. Grid tiles keep their usual appearance.
- Manual is the player's own order. In the list, Reorder shows drag handles and Done, in place of Add, ends it; the
  grid shows the same order. Games hidden by a collection, tags, search or Favorites Only keep their places
  while the visible ones move. Games never placed, new ones included, follow the placed Games in title order.
  A deleted Game keeps its position in Recently Deleted and takes it back when restored.
- Once there is a collection, a bar above the Games names the one on screen, All Games or a
  collection. Tapping it opens a sheet that lists them with how many Games each holds, New Collection
  first, and a search once there are more than eight. Beside the name, a collection's own menu has Add
  Games, Rename Collection and Delete Collection. Search, Sort By and Favorites Only apply inside a
  collection, which has no order of its own. The library opens at the collection last on screen, or
  All Games if it's gone. The bar shows a star beside the name while Favorites Only is on, and when that
  leaves no Games, a button turns it off. A collection made without Games, from Add or the bar, is shown at once.
- Add Games, also a button on an empty collection, opens a list of the whole library in the library's
  order, with its own search. Several Games can be chosen, one search after another, and Add (n)
  adds them. Games the collection already has come last under their own heading, with dimmed artwork; with none
  left to add, a message says so instead. Favorites Only doesn't change, and the library's own search is cleared if it would hide the added Games.
- When a Game joins the library where a collection, tags, search or Favorites Only would hide it, as an
  import can, the library clears what hides it.
- Adding Games with Add Games, or taking Games out of a collection, shows a brief message, such as
  "Added 2 Games to Homebrew", with a tap, and VoiceOver speaks it. After a removal it offers Undo and
  stays longer, longest with VoiceOver on.
- A collection is named in a sheet. Create and Save stay off while the name is blank. A name another
  collection has stays in the field with the reason below it.
- Collections, in a Game's long-press menu, Game Details' More menu and the bar while selecting, opens
  a sheet that checks each collection the Games are in, or marks one that holds only some of them.
  Tapping one adds the Games or takes them out, and a marked one comes back to the Games it held on
  the third tap. The sheet names the Game or how many are chosen, and stays open until Done. New Collection
  there starts with those Games. Changing the selected Games' collections or tags ends selecting.
- Tags, in the same three places, opens the same kind of sheet for tags. New Tag comes first, and
  naming one the library already has adds that tag. A tag taken off its last Game stays listed, to put
  back, until the sheet closes, and then it's gone.
- Filter by Tag, in the More menu, lists the library's tags with how many Games have each. The library
  shows the Games that have every chosen tag, within the collection, search and Favorites Only on
  screen. A row under the collection's bar names the chosen tags: tapping it opens the list again and
  its button clears them, as Clear Tags does when no Game matches. The library opens with none chosen.
  Touching and holding a tag in the list renames it on all its Games or deletes it, which keeps them.
- Game Details starts with the artwork, or the cartridge for a Game without any, beside the title, the
  system, and when and how long it was played; then Play, which starts the preferred Build with its
  preferred save. The title moves to the bar once it scrolls away.
- A Game with one Build and one save has no lists. Under Play come its Captures and two rows. **Save**, with
  when it was last played, opens a page with Save States and their number, Export Save, Replace from
  File, any Kept Copies, and New Save… and Import Save File… under Another Save; its More menu has
  Rename, Badge, Duplicate and Delete. **Versions and Patches** opens a page with the Build, its version
  and size and its menu; Apply Patch… and Import Another Version…, which opens Import Review with the
  Game chosen; and ROM Details and Export ROM…. A second Build or save closes the page and brings the
  lists.
- With more than one Build or save, Play names the two it starts, and Builds and Save Profiles are listed
  under it, before Captures. The Build and the save Play starts come first and are marked **Plays**. Each
  row has a More button with its menu. The other Builds follow with the Base first, marked "Clean ROM for
  patches", then newest first: higher versions, then Builds without a version, most recently added first.
  Tapping a Build plays it. **Add a Save…** offers New Save… and Import Save File….
- After that, a last section names the Game's tags, whose row opens the Tags sheet, the base game of a
  hack, and the Game it was split from, each only when there is one.
- The toolbar has a Favorite star and More (Game Settings, Rename Game, Collections, Tags, Artwork, Merge
  Into Another Game, Delete Game), and Select while the lists show. Select edits the Builds and Save
  Profiles sections with one selection across both and Delete (n) in the bottom bar. Build taps select
  instead of playing.
- Save Profiles are listed with the one Play starts first, then the one played most recently; a save never
  played counts from when it was made, and the Play with Save and Default Save menus use the same order by
  play. Each row shows the Build that saved it when there are several ("No save yet" before the first
  save, or "Waiting for its first save" for a migrated copy whose Build hasn't saved yet) and when it was
  last played, or when it was made if it never was or shares its name. Further lines say which other
  Builds it plays with, and "Migrated from", "Will carry over progress from" (a migration still waiting on
  its first save) or "Copied from", so saves that share a name can be told apart.
- A Build's menu has eight entries, with an icon on each: Play, Play Options, Build Info, Cheats,
  Build Preferences, ROM and Patches, Organize and Delete Build. Play Options groups Start Over
  and Play with Save; Play with Save appears only when the Game has Save Profiles. Build
  Preferences groups Set as Preferred Build, Preferred Save, Mark as Base Build and Build
  Settings. Preferred Save picks which save this Build plays: the Game's preferred save, named,
  or one of its own. ROM and Patches groups Apply Patch, Attach Variable Map, Export ROM and,
  for patched Builds, Remove Generated Image. Organize groups Rename Build and Make Separate
  Game. Play, Build Info, Cheats and Delete Build remain directly available.
- A Save Profile's menu, which a tap or a touch and hold opens, has Play with This Save; Save
  States, Set as Preferred Save, Rename, Badge and Duplicate; Replace from File and Export Save,
  which asks for a size when the save can change size; then Delete Save Profile. Duplicate names the copy
  "<profile> Copy", then "<profile> Copy 2" and on; a copy of "Main Copy" is the next free "Main Copy
  N", never "Main Copy Copy". Play uses the Game's preferred save unless a Build picks its own.
- Build Info opens Build Details, which links to Technical Info. Technical Info shows hashes (four
  groups of 16 on two lines, copied by touch and hold), the stored metadata, verification, when
  the Build was added, the cartridge header, read-only, and Made With: an engine such as GB
  Studio above the toolchain it runs on, then a GBA game's libraries, names as their projects spell them, version ranges as
  "x to y" or "x or later".
  The Header section reads the Build's resolved image, so a patched Build shows its own header:
  title, Game Boy, Game Boy Color compatible or Game Boy Color only, the cartridge type by name
  such as "MBC5 + RAM + Battery", ROM and RAM size, revision number, and the header and global
  checksums with their stored value and Valid or Invalid. An unreadable header shows one row,
  "Header unavailable".
- When a Game has prints, recordings or screenshots, a **Captures** section shows
  the newest three as thumbnails with **Show All**. Captures shows them newest first in a grid, each print
  with its paper and margins, each recording with its first frame and length and each screenshot as
  it was taken, with a Build menu when captures came from more than one Build and a kind menu (All
  Captures, Prints, Recordings, Screenshots) when there is more than one kind. Tapping a print opens
  the print preview with its backgrounds, Save or Share and Discard; tapping a recording opens it
  with Play, Export Video and Delete (see Screen recording); tapping a screenshot opens it as large
  as it fits with Share, whose sheet offers Save Image and Save to Files, Share at Original Size and
  Delete. Touch and hold
  a print or screenshot to **Pin** or **Delete** it, and a recording to **Delete** it. **Select**
  marks several of those shown, with **Select All**. **Share** opens one share sheet with each print
  as the image Save or Share writes, on the background the print preview last used, each screenshot
  as a PNG at six times the game's size, and each recording as the video Export Video shares, with a progress bar and Cancel
  while the videos are made. **Delete** asks once, naming how many Recordings, Prints, Screenshots
  or Captures, then moves each to Recently Deleted.
  Every shared print, screenshot and video, from gameplay or from Captures, is named for the Game,
  the kind and when it was made, as in "Tetris Screenshot 2026-12-19 at 23.55.12.png". Quick Play
  uses the file's name without its extension. Slashes and colons in a title become hyphens, and
  files shared together with the same name are numbered.
  Prints are stored as the printer's rows, so any background still applies later. A Game keeps
  its newest 10 unpinned prints and screenshots, counted together. With Plus, Keep Prints in
  Settings > Saves and States keeps 25, 50 (the default) or 100 for every Game; without it the row reads 10
  with a Plus badge, choosing a number opens the Plus screen, and the stored choice is kept for when
  Plus returns. A Game's next print or screenshot moves its oldest unpinned prints and screenshots
  past the limit to Recently Deleted, in one entry named "Cleaned-up Prints", "Cleaned-up
  Screenshots" or, with both, "Cleaned-up Captures", and pinned ones never count. Recordings never
  count. Changing Keep Prints, losing Plus or unpinning removes nothing until then. Deleting a Game
  takes its captures; deleting a Build or profile leaves them with the Game. Storage lists them as
  Captures.
- Game Details shows when the Game was last played and its playtime under its title, and played Save
  Profiles their last play under their names. A day or so back reads "yesterday". These refresh when the
  library changes and when a game closes. Build Details has each Build's playtime.
- Favorites appear as a small star on grid tiles and list rows, including tiles with titles hidden.
  The star in Game Details' toolbar and Add to Favorites or Remove from Favorites in the library's
  long-press menu change the same Game flag. Favorites Only in the More menu works with title and
  alias search.
- Menu items end in an ellipsis only when they ask for something more before acting: a file, a
  name, a choice in a form. Items that open a screen, and deletions that only confirm, have none.
- A welcome screen on first launch says three things in one screen: the app comes with no games and
  Import Files adds them, each game keeps its versions, patches and saves together, and tapping the
  logo opens the game menu. It shows once, never after an update, never in automated runs, and never
  ahead of a shared file or game.
- Settings > What's New lists each version's App Store text, newest first, from the files in
  `docs/app-store/whats-new`, which the app bundles. After an update its row has a dot until it's
  opened. No pop-up announces it, and a new player's row starts without the dot.
- Settings > How Press Any Works explains the library, Builds, saves, Quick Play, the game menu,
  how the screen looks (the gameplay presets), linking and exports, and the first game shows "Tap Press Any for the
  menu" once. v1 has nothing to opt into; the v2.0 opt-ins (crash reports, usage counts) and
  Developer Mode bring their own introductions.
- v1: a separate statistics screen (no permanent session log).
- v2.0: sorting by release year, developer and publisher, which metadata providers supply; SQLite
  FTS5 live search across titles, aliases, filenames, hack title, author, version,
  system, region, Build names, tags and document titles, title matches ranked first; smart
  collections (GB, GBC, Homebrew, ROM Hacks, Favorites, Recently Played, Builds with updates);
  tags on Builds; an optional Developer view.

## Toolchain detection

For GB and GBC games, a port of gbtoolsid's fingerprint logic and data, never its command-line
tool. The same detection serves Import Review, Technical Info, Quick Play and the save check. A Build keeps one report per
detector; Technical Info detects again and keeps a changed result, and "not recognized" is a
stored result. Each finding carries a version or range, evidence, and a confidence from its own
signatures: high for two or more, medium for one, low when inferred. Layers can coexist (GB
Studio over GBDK, with an audio driver). RGBDS detection isn't guaranteed.

Made With also identifies the SegWave library from its first complete marker in a GB or GBC
image. The version describes the linked scheduler. The music driver has its own detection.

For GBA games it recognizes sound drivers. Nintendo's MusicPlayer2000 (`Smsh`), also called Sappy or
m4a, and Maxmod (`*maxmod*`), common in homebrew, write a name into every ROM that has them. Other
drivers with a name of their own, such as GAX with its version, Krawall and MusyX, are found by their
texts or by byte signatures chosen from vgmid (`THIRD_PARTY_NOTICES.md` says which). A driver known only by
the studio or person who wrote it, such as Natsume, is named only when nothing else was found and no
second studio matches: no name is better than a wrong one.

It also recognizes the tools a GBA game was built with (`GBAToolsDetector`):

- Startup code, compared only where the console starts running the ROM: Nintendo's SDK, devkitARM,
  libugba, and the engines agb, ZigGBA and the Rust `gba` crate.
- Texts: Nintendo's Link Cable and Wireless Adapter libraries, Butano, agb and gba-link-connection
  with their versions, the source paths Rust and Nim keep for failed checks, GBFS, PocketNES and
  Goomba Color.
- Library functions: GCC's division routines, in the form Nintendo's compiler has and GCC's present one,
  and the interrupt handlers of libtonc, libgba and libseven.

Homebrew copies the texts of Nintendo's save and clock libraries, such as `FLASH1M_V103`, so that
emulators pick the right hardware. They are named only in a ROM that shows Nintendo's SDK another way.
Engines and SDKs can hide these marks, so a missing one means nothing. For the same reason, a
difference between two GBA Builds' tools doesn't warn about their saves or decide which Game an
imported ROM belongs to.

Detection never names or groups a Game and never proves two saves compatible.

## App detection

A GB or GBC game can ask whether it's running in Press Any and which version, by writing a fixed
sequence to an address no console uses. [App detection](app-detection.md) has the exchange for game
makers. A game that doesn't ask runs exactly as it would without it, and there is no setting. GBA games
can't ask.

A game that found the app can color the on-screen controller: one color for A and B, and one for the
D-pad, START and SELECT. The body and its lettering stay in the Controller Theme, and text on a button
turns dark or light to stay readable. When the game opens, its colors fade in under a glint of light
that crosses the buttons, with one tap at the Touch Haptics strength. Reduce Motion leaves the glint
out. While a game controller hides the on-screen buttons, there is no glint or tap. The colors last until
the game closes, and Press Any remembers them for each ROM so a resumed game has them too. This is
free, for any game that sends colors.

## Planned areas

Areas marked v2.0 are tentative roadmap work. The backlog records which existing features
belong to v1.0 and v1.1.

### Cheats and memory tools

Each Build has its own cheats, opened from Cheats in the game menu or in the Build's menu. The
list shows each cheat with its own switch, above a Cheats On switch for the whole Build. Its
footer says once that cheats can change a game's save, and that a backup or a second Save
Profile protects it. Add Cheat… asks for a name and codes, one per line, in Game Genie
(`XXX-XXX` or `XXX-XXX-XXX`) or GameShark (`01VVAAAA`) format. SameBoy checks each line before
anything is saved, and the first that doesn't read is named in place ("Line 2 isn't a Game Genie
or GameShark code"). A GBA game takes GameShark and Action Replay codes (`XXXXXXXX YYYYYYYY`,
encrypted or not), CodeBreaker codes (`XXXXXXXX YYYY`) and `address:value`, checked by mGBA. Its
codes can span lines and depend on earlier ones, so each cheat is read on its own as a whole: a
master or encryption code goes in the cheat that needs it, and a code that stops partway is
refused. Codes that wait for a button on the cheat device are refused too. Touch and hold or swipe a cheat to edit or delete it; Reorder lets the list
be dragged. A change applies as soon as it's made, from the next frame of a running game,
without a restart. A game starts with its Build's cheats that are on, before its first frame.
Save states don't record cheats, so loading one keeps the cheats that are on now. Playtime and
statistics count as usual. Quick Play has no cheats. SameBoy's own cheat file format isn't
imported.

v2.0 adds a pluggable cheat database keyed to verified ROMs, adding selectively and never enabling
anything on its own; optional groups and search; and states that record their cheat configuration.
It also adds memory search: exact, unknown, changed, unchanged, increased, decreased, by an
amount, greater or less, in signed or unsigned 8 and 16-bit and hex; results can be edited,
frozen, watched, turned into a cheat or copied. Named searches last for the session. A watch list
with an optional Developer HUD and short in-memory history. Developer Mode writes take effect at
once, with Undo Last Write and a clear frozen marker. A full debugger, disassembler and VRAM
viewer are later.

### Screenshots, notes and debug context

When the paused picture has room, **Take Screenshot** and **Start Recording** sit beside Resume. A screenshot keeps the game paused. Starting a recording resumes play. **Stop Recording** saves it and leaves the game paused. On narrow pictures or with large text, a play icon replaces the Resume label. The Capture menu remains available.

The game menu's Capture submenu offers **Take Screenshot**: a PNG at the core frame's native size,
with its current screen colors and no touch controls, menu, display filter or frame blending. It
works in library games and Quick Play, requires a frame, and leaves the game paused until Resume.
The screenshot is kept in library play in the Game's Captures with the Build and Save
Profile, which the item's subtitle "Kept in the Game’s Captures" says, and in Quick Play with the
session ("Kept with this Quick Play"), moving to the Game's Captures on Add to Library.
The Press Any button shows **Screenshot saved** for five seconds. **Share** pauses the game and
opens the share sheet for the latest screenshot. Taking another keeps both and restarts the timer.
If the screenshot can't be kept, a separate message offers Share until the player shares or
dismisses it or another notice replaces it. Only this failure opens the share sheet immediately
on a controller layout with no room for messages.
Share enlarges each pixel to a sharp six-by-six square. A Game Boy screenshot shares at 960×864,
or 1536×1344 with a Super Game Boy border on the 256×224 picture. Game Boy Advance shares at 1440×960.
Captures keeps the original, available with Share at Original Size.
**View Captures**, in a library game's Capture submenu, opens the Game's Captures over the paused
game.
The temporary PNG remains available until the system share sheet closes, then is removed. The
share sheet's Save Image adds the screenshot to Photos; the app declares add-only access and never
reads the photo library. Sharing and setting artwork are free.

### Screen recording

The Capture submenu also offers **Start Recording**, and **Start Recording from Earlier**, which
begins up to 10 seconds before it was chosen: while a game runs, the app keeps its last 10 seconds.
That action is unavailable until a second has played. While recording, the logo shows a red dot,
the time so far and a red **Stop** button; the Capture submenu reads Recording, and **Stop Recording**
shows the time too.
Time counts the game's own time: a pause adds nothing, and fast-forward or slow motion records
frames at their normal length.

A recording keeps the game's frames, buttons, sound and a state every two seconds rather than a
rendered video (`docs/screen-recording.md`), so exports can apply display choices later, as prints
do with backgrounds. In library play, stopping saves it to the Game's **Captures** with the Build and
Save Profile it was made with. The logo keeps the recording's place: it reads **Saving…**, then
**Recording saved** (**Saved** when compact) with a green check and **View**, which opens Captures
over the paused game, for five seconds before the wordmark comes back. Where Captures can't open
over the game, a banner says where the recording is kept instead. In Quick Play it stays with the session and moves to the Game's
Captures on Add to Library. Closing the game stops a recording and keeps it. Leaving the app
writes every frame recorded so far before iOS can end it. When iOS ends the app while a library
game that is recording is in the background, and the next launch reopens that game from the Auto
State it wrote as it left, the recording carries on in the same file: the logo shows it with its
time so far, and it picks up on the reopened game's first frame. If the reopened game starts over
or can't restore that Auto State, or another game opens first, the recording is kept in Captures as
it stands. Any other library recording the app couldn't finish, because it ended mid-recording or
the copy into Captures failed, is kept at the next launch with every chunk it wrote. A recording
stopped before a frame was recorded is not kept, and one that can't be written says so once; what
was written before the failure is kept when it stops. A recording stops writing when it would leave
less than 500 MB free, so battery saves always have room, and needs 64 MB more than that to start;
one whose ending couldn't be written says so when it stops.

Without Plus, a recording holds up to a minute of play, counted from its first frame, so the
seconds Start Recording from Earlier adds count toward it, as does the time a carried-on recording
already has. Start Recording says "Up to 1:00 without Plus". At a minute the recording stops on its
own and is kept, and the logo reads **Saved at 1:00**; nothing offers Plus during play. With
Plus a recording runs until it's stopped. Whether Plus is owned is read when a recording starts or
carries on; until the App Store has answered at launch it records without a limit, so an owner's
long recording carried on at launch keeps going. Recordings already made keep their full length,
play and export without Plus.

A recording in Captures shows its first frame, length and date. **Play** makes the movie and plays it
in the system player. **Playback Speed** starts at 1× and offers 0.25×, 0.5×, 1×, 1.5×, 2× and 4×.
Changing speed preserves the playback position and leaves a paused movie paused. **Save Screenshot**
stores the current frame as a native-resolution PNG in the same Game’s Captures, including after
scrubbing. It keeps the recording’s Build and Save Profile when available. Recording,
sharing the recording and Play On keep the game's timing. **Export Video** writes an MP4 at
four times the game's size with H.264 video and AAC sound. At a different playback speed, choose
Original Speed (1×) or Playback Speed. Only the latter makes a temporary copy with picture and
sound retimed together. A progress bar shows while making a movie and Cancel stops it. The
native movies are kept, so playing then exporting, exporting
again, or opening a recording again later doesn't wait twice. Together they stay within 1 GB, in
storage the system can reclaim: past that, the movies used longest ago are removed first, and
deleting a recording removes its movie. Leaving the app while the movie is being made pauses it, because iOS stops video
encoding in the background, and it starts again from the beginning on return. A failure says to
free up space only when the iPhone ran out of storage. The system share sheet offers Save Video,
which adds it to Photos, Save to Files and the other share actions. **Share for Press Any** sends the
recording itself as one `.parec` file, named as the video is. The screen says that the game's save goes
with it, including any name the player entered, and that the game doesn't. A recording whose Build was
deleted can't be shared this way, since nothing says which ROM it needs. **Delete** moves the recording
to Recently Deleted. Recordings never count toward the print limit and are never cleaned up: a
recording stays, taking about 9 MB a minute, or up to about 15 MB for a Game Boy Advance game, until
the player deletes it, so they have no Pin.

Opening a `.parec` file from the share sheet, Files or Import Files shows the game's title, the length
and the date it was recorded. Play makes and plays the movie, with no ROM needed. **Play On** needs a
Build in the library whose ROM is exactly the one that was running; without one it names the game to
import. A slider picks a point, showing the frame there, and Play from 0:34 starts a Quick Play session
from the state kept at or just before it, at most about two seconds earlier. The session has the save the
recording was made with and runs on the same hardware, the player's own saves stay as they are, and Add
to Library keeps it as any Quick Play session. A state the core can't load says so instead of starting
the game over. The file isn't kept: closing the screen removes its copy and its movie. Sharing and
opening are free, and a zip holding one leaves it out.

v2.0 adds an in-app gallery where every capture belongs to its exact Build, exported clean,
with metadata, or with a rendered Build Info or Bug Report strip. An optional capture context records selected
watches, named variables when maps exist, memory ranges, registers, frame and time, Build, hash
and patches, RTC, cheats, profile, core and settings; a full RAM snapshot is opt-in in Developer
Mode. Bug-report exports preview a checklist, and memory, saves and notes need explicit inclusion.
Game notes and timestamped gameplay notes; each Build already has a plain-text note in Build Details.

### Game Boy Printer (v1.1)

Link Cable in the game menu has **Game Boy Printer** in library play and Quick Play. **Connect Printer**
toggles the attachment for the current session; it starts connected. The game prints through its normal link-port
commands. The logo shows **Receiving print...** and **Printing...** with a spinner while data is
transferred and printed. When output arrives it shows **Print ready** and a **View** button, which
opens the preview directly; the game keeps running until that button is tapped. Print ready clears after
five seconds, when viewed or when another job starts. The print remains available in View Prints.
**View Prints** in the game menu also opens the preview over the paused game. Closing the preview leaves the game paused until Resume.

### Activity on the logo

While something is going on, the wordmark logo on the controller turns into a dark capsule that
shows it. The pink A from the wordmark stays at its start as a round key, and pressing anywhere on
the capsule except its end button opens the game menu, as the logo does. The capsule shows a
recording first, then a screenshot, the printer, the active linked game, a link, a lost link and
Fast Forward's or Slow Motion's speed. **+1** indicates another activity. The five-second timer
starts when each confirmation reaches the front, so Stop Recording stays available. VoiceOver
reads the status on the logo and identifies the separate Share Screenshot or View Print button.
Where the logo is narrow, as in landscape, the capsule grows evenly on both sides into the free
space around it, as far as the tighter side allows with 12 points to spare, so it stays centered
where the logo is and never covers the game picture, its frame or a control. In Game Boy landscape
that space ends 12 points before the rounded corner, past the safe-area inset, so on an iPhone 16
Pro the capsule reaches about 195 points. It takes the logo's
own size back when the activity ends. A capsule still under 180 points is compact: its button
shows only a symbol, the printer reads **Page 2** or **Ready**, and **+1** is left to the menu.
Its fill is the same dark color on every controller theme. Growing and shrinking is one move of
about a third of a second, with the shadow following: the wordmark fades out as the capsule starts
to widen and the activity fades in as it settles, and the reverse when the activity ends. One
activity giving way to another, such as a recording to **Saving…**, dissolves in place. With Reduce
Motion the capsule changes size at once and only fades, and the recording dot doesn't pulse. VoiceOver reads the
activity as the Game Menu button's value, and the end button is its own control, such as
**Stop Recording** or **View Print**.

Brief messages share one banner style and one place, which is never
over the game picture or its frame and never over a control. It is the free space nearest the
bottom of the screen's frame: the band below it on most portrait layouts, an open corner beside
the controls in landscape. Where only a thin gap is free, the banner is compact, with its action
shown as a symbol. With Playtiles, banners stay in what the tiles leave visible; a layout with no
such room shows none. A banner with an action, or one that asks the player to free up space, stays
until it is used or closed; any other fades.

The preview shows the session's latest 10 slips. Commands with no bottom feed margin
join the next command when it has no top margin. A command's copies stay on one slip, with its top
margin before the first copy only and its bottom margin after each copy. A new top margin, a
disconnect, a reset or a state load starts another slip. A slip is limited to 2,048 native feed rows; a longer print reports
an error and keeps the paper already received. Later prints in the same delivery are retained.

Each slip is also kept as soon as paper comes out, and kept again when the game feeds more paper
onto it. In library play it goes to the Game's **Captures** with the Build and Save Profile that
printed it; the preview says so and offers **All Prints**, which opens them. In Quick Play it is
kept with the session and moves to the Game's Captures, with the new Build, on Add to Library; a
print that can't move keeps the session, and the promotion says so. A print that can't be kept
shows a message once per session, and the slip stays in the preview to save or share.

**Discard** removes the print shown, after asking. In library play it moves to Recently Deleted;
in Quick Play, or with nowhere to keep prints, it is gone. Paper the game feeds after a discard
starts a new slip, and a discarded print is never saved again. A print the game stopped partway,
by sending Break, comes out as the paper fed before the stop, as on the printer, and Discard
removes it like any other.

**Save or Share** exports a PNG with a **Transparent**, **Light**, **Dark**, **Wood**, **Printer**,
**Game Artwork** or **Custom** background, shown as a row of previews under the print with the
selected one outlined. Transparent is the default until another background is chosen; the preview
then opens with the last one chosen, in any game. A remembered Game Artwork or Custom background
that isn't offered, as in Quick Play or after removal, shows Transparent and stays remembered.
Wood, Printer, Game Artwork and Custom need Plus (see Pricing). Without it they stay in the row
with a Plus badge, and choosing one, or the empty Custom tile, opens the Plus screen and saves
nothing. A remembered Plus background shows and exports as Transparent and comes back with Plus;
a saved Custom image can still be removed, not replaced. Wood uses Dimitrios Savva's CC0 Wood Table
photograph from Poly Haven, bundled for offline use with its license and credit in Acknowledgements. **Printer** draws
the slip coming out of a squat, stylized Game Boy Printer that keeps the machine's features. A
smoked lid with the paper roll showing through and a darker rim rises above a body in the
Classic controller's Game Boy gray. Under the lid, a black panel holds the slot window, with a serrated cutter in front of
the paper whose teeth are the shape of the paper's torn edge. The Press Any wordmark, with its A
in the buttons' magenta, sits over a larger "printer" in light lettering, the two centered
together, with a red power light and BATT. at the panel's right. Below the panel are an
embossed, race-track-shaped PRESS ANY badge, a Feed button in the A and B buttons' magenta with
FEED pressed into it, and a POWER slide switch with ON and OFF arrows.
A short slip comes out under the lid; a long one rises above the printer.
The image includes near-white thermal paper with torn feed edges, subtle grain, slight bottom-edge
shading and a soft shadow. The printed content keeps its pixel grid and four tones at 4x integer
scale, without smoothing or simulated ink loss. Paper styling stays outside the printed content.
Game-provided feed margins are preserved, with space around the paper for its torn edges and shadow.
Transparent exports retain alpha outside the paper. Save Image uses add-only Photos access; Save to
Files and the other share actions use the system share sheet. Printer controls, export, Captures
and the Printer Log are free.

`PrinterCapability` supplies each printed copy through the core's serialized worker.
Attachment changes, resets and state loads clear the core queue; display-only frame refreshes
preserve it. The host queue holds 16 copies and reports overflow. The app drains it every frame;
a printer error reports a message without stopping gameplay. Exposure is retained as metadata;
the slip renderer preserves the decoded print tones.

The printer follows the Game Boy Printer's own firmware, not the core's simpler model. Bytes
more than 5.12 ms apart drop the packet, which the game reads as 0xFF. About 125 ms without a
byte while the printer is idle clears what it holds, as Init does. Print needs the empty data
packet first. Status bits, the checksum flag that shows a packet late, packet errors and data sent
while printing all follow the firmware. Data sent after a finished print needs an Init first:
without one, the printer refuses it with a packet error and image full set (status 0x14) and
stores none of it, as a physical printer did on a ModRetro Chromatic, though a reading of the
firmware has it start a new image. A print stays busy
as long as the paper takes: about 0.8 seconds to the end of the first 16-row band, 1.1 to 1.3
seconds for each band after it, and 0.16 seconds for each unit of margin. The top margin feeds
once and the bottom margin after every copy, and each copy after the first feeds about 0.1
seconds before its bands. The slip draws margins only, so that short feed, like the feed before
every copy's first band, adds no paper. Break lets the band being printed finish or stops the paper at its
next feed step, and the bands printed by then come out. The printer keeps its own time, so a
Super Game Boy's faster clock does not shorten it. A game that breaks these rules fails here as
it would on a printer.

A save state holds the Game Boy, not the printer, so loading one leaves the printer as it was, as
a separate device would be: a print under way comes out once, and prints already out stay. A
state loaded while the game was sending a packet ends that packet with an error the game reads,
and a bit that follows a quiet longer than 5.12 ms starts a new byte, so the game's next packet
is read correctly and a game that retries prints. The timings come from the printer's firmware run in an emulator; how far
a margin unit feeds the paper was not measured on a printer.

**Printer Log**, under Game Boy Printer in the game menu's Link Cable, lists what the printer made of the game's
traffic this session, newest first: each packet with its command, size and the status byte the
game read back, its flags named (busy, image full, unprocessed data, packet error and the rest), and
a status check only when its answer changes. Packets the printer dropped or refused carry a line
saying why: data sent while printing, which the printer ignores without an error bit; a packet
error; a checksum that didn't match; bytes more than 5 ms apart; 125 ms idle with unprinted data
cleared; or a packet that didn't begin with 0x88. Copy puts the log on the clipboard as text. It
keeps the newest 200 until the game closes. When the printer reports a problem, a message says what
and the status byte, at most once every few seconds for the same problem. Until the game sends a
complete printer packet, it is using the link port for something else, such as a link cable session,
so its traffic is logged without a message. While two games are linked the printer is
disconnected, and it comes back when the cable is unplugged.

The core reports idle, receiving and printing activity for an indeterminate progress display.
Games that print several pages go idle between them, so the logo changes to **Print ready** only
after the printer stays idle for about a second and a half; more data in that time keeps the
progress display. From the second page the logo reads **Receiving page 2...** and **Printing
page 2...**, and ends with **Print ready**, since pages without a feed margin between them join into one slip. A game does not announce how many pages it will send,
so no total is shown.
**Game Artwork** uses the Game's library artwork as the background when it has any; it is offered
in library play and not in Quick Play. It is cropped like Custom and is not copied or stored.
The last tile is the one **Custom** slot. Until an image is chosen it's an empty dashed tile that
offers **From Photos…** and **From Files…**, as the Game's Artwork menu does; the imported image
fills it and is selected. One custom image is kept on-device and remains available in later
previews. Touching and holding the filled Custom tile offers **Replace from Photos…**, **Replace
from Files…** and **Remove Background**; removing it empties the slot and, while selected, returns
to Transparent. Import accepts images
up to 25 MB and 100 million source pixels, downsamples to 1,536 pixels on the longest edge,
flattens transparency onto white and stores a JPEG without the original metadata. The original
image is left alone, and a failed replacement preserves the saved background. The photo is
centered and cropped to fill the area behind the paper. It stays on-device and is not in Library
Backup; the PNG export includes it when Custom is selected.

Core, session, feed and renderer tests cover this path.

### Documents (v2.0)

Manuals, READMEs, changelogs, guides and maps as managed copies (PDF, CBZ, PNG, JPEG, WebP image
sets, TXT, Markdown), belonging to a Game, a Build or both. A reader opens over the paused game,
remembers the last position, and restores the running or paused state on close. Search in text
formats only if it's easy; no OCR. Side-by-side reading on iPad is later.

### Artwork

The game menu's Capture submenu offers Use Current Frame as Artwork for library games. The
paused frame becomes the Game's manually assigned artwork through the same storage as Photos
and Files. Replacing existing artwork asks first; Cancel leaves it intact. Quick Play must be
added to the library before it can assign artwork. Library tiles and list thumbnails fit the
whole image, with sharp pixels, so a 10:9 game frame is not cropped. The game stays paused.

Import Review puts Artwork second, directly after Destination and before Match Game or Build
Details. When Find Artwork on Import is enabled, it loads the proposed automatic image there,
with its source and rights notice. Import assigns the displayed proposal after the ROM commits;
Photos or Files takes priority, and Remove disables automatic artwork for this import. Changing
the destination, confirmed base game or Preferred Build choice refreshes the proposal. Late
results cannot replace a manual choice or revive canceled review.

Find Artwork on Import in Settings > Library > Artwork is on by default and can be turned off.
The preview never blocks import: if it is still loading, automatic lookup continues after import.
Quick Play promotion starts lookup after the Build is added. A provider fills only an empty Game;
manual artwork chosen in review skips automatic lookup even if saving it fails. Exact duplicate
imports don't start a lookup. Existing artwork and deliberate removals stay, and choices made
during a download win. A failed lookup leaves import intact and can be retried explicitly.

The first online provider is Libretro box-art thumbnails. It uses the preferred Build's No-Intro
release name, including region, then tries the same release without its revision/version tag if
needed. If Libretro's thumbnail server returns 404 or is unavailable, the app checks Libretro's GitHub
repository for the same cover. If neither source supplies a cover and a request failed, artwork
review reports the service failure. If the preferred Build is unknown, it uses the imported Build or
another recognized Build in that Game. A patched image or a player-confirmed base-game reference
can inherit the recognized base's artwork, recorded as inherited. Unknown images and bad dumps
get no guessed title search.
Requests send only the system and canonical release name, never ROM bytes, hashes or edited names.
Libretro and, when the fallback is used, GitHub receive the request and the player's network address.
Downloads are bounded by the artwork size limit, checked as images and downscaled through the
same storage as manually chosen artwork.

Check for New Artwork in a Game's Artwork menu works even with automatic lookups off. It shows
the fetched image and any current artwork; Use Artwork assigns it, and Cancel discards it.
Settings > Library > Artwork > Find Missing Artwork checks all Games without artwork, including
those hidden by search and filters, even with import-time lookups off. It shows search progress,
then previews each proposal with its Game title, source and rights notice. Players can accept or
exclude each image before Use Artwork saves the accepted proposals. Searching changes no library
artwork or choices; Cancel discards the proposals and their temporary files. Existing artwork
stays. Previously removed artwork can be proposed again, but only explicit acceptance restores
it. A new assignment or removal during search or review wins, including another removal of an
already blank slot. A changed Preferred Build or deleted Game cannot receive a stale proposal. Games with no match or a declined proposal
stay unchanged and can be checked again later.
Only the selected image is stored, as user data. Nothing rechecks an assigned image automatically.
Its provider, source URL, fetch date, rights notice and inherited base name stay with the managed
asset through backup, restore and copying between Games. Private artwork is never published.
Removing artwork keeps the placeholder until the player explicitly assigns another image.
There's no paid artwork agreement, and the app bundles no Libretro game artwork.

Remaining v2.0 artwork work adds included-file and Community Catalog providers, OpenVGDB pending
its license, optional SteamGridDB with the player's own key, and a title-screen fallback recorded
as generated. Priority will distinguish the player's choice, hack-specific art, inherited base
art and generated art.

### External display (v2.0)

AirPlay and wired displays show the game as an independent render target with its own scaling,
aspect and shader, while the phone becomes a controller with Quick Actions, the manual, states and
Build switching. Chromecast is out of scope.

### iCloud (v2.0)

Syncs everything except ROMs: metadata, profiles and saves, states, cheats, settings, tags,
artwork and document overrides, patches, layouts, notes, captures and statistics. Field-level
merges where safe; divergent `.sav` files are both kept for the player to choose, keep both as
separate profiles, or duplicate first. Deletions sync as tombstones. iCloud is sync, not hidden
save history.

### Community Catalog (v2.0)

v2.0 reads a signed catalog file offline: Game and Build metadata, expected hashes, lineage and
where to download patches, never ROMs. Playing, importing and patching never depend on it. The
hosted service follows: anonymous reading, an account to contribute, optional attribution,
moderation with reasons for rejections, field-level corrections with evidence, Suggest This
Correction after a local edit (never automatic), and no comments or ratings. Update discovery shows
a quiet badge by default, with optional verified pre-download and per-Game overrides; an update
arrives through Import Review as a new Build, leaving the old one for rollback. No commercial ROM
hosting; creator-published homebrew comes later through its own rights-aware flow. Original
community metadata aims for CC0, and imported data and media keep their own rights.

### Backups

Library Backup uses an ordinary zip with a root manifest, domain-model JSON and managed asset
files. [The backup format](backup-format.md) documents its versions, inventory, checksums and
limits. It carries all live library records, provenance, notes, playtime, profiles, saves,
states, thumbnails, prints, recipes, patches, maps, artwork, reports, declarations, settings and
region/language ordering and image fingerprints. ROM files are optional. Generated patched ROMs, crash
checkpoints, Quick Play, staging, Recently Deleted and device view preferences stay out.

A backup can be up to 2 GB, enough for a library with its ROMs; a zip of game files opened for
import stays at 32 MB. The export sheet shows the approximate size and disables Back Up, with
a note to turn off Include ROMs or export Games one at a time, when a backup would be larger.
A ROM whose file is missing or changed is left out and listed. A missing or damaged save,
state or artwork file stops the backup and names it. If a game is saving while the backup is
written, the backup asks to try again in a moment.

Settings > Library > Restore from Backup opens a file picker. Opening a backup zip from Files
or a share sheet opens the same Restore Review. Its contents, additions, identical records,
conflicts, Builds needing ROMs and items left alone are shown before any changes. Close the
running game first. Each file's length and SHA-256 must match the manifest, and a newer format
asks for an app update. If the library changes during review, restore stops and offers Review
Again.

Merge is the default: records match by stable ID and source files by hash. Identical records
are skipped. Different versions are conflicts, named by Game, Build, profile or setting, with
the newer timestamp suggested; the player can keep the library or backup version per item.
Saves and states require an explicit choice. A Save Profile can be kept as a copy named
`<name> from backup`; a Build cannot. Replacing a battery save keeps `<profile> before
restore`, and replacing a state keeps a named manual copy. A library save or state that is
already missing or damaged is repaired from the backup with no copy kept. A new state for an
occupied slot, or a second Quick State, is kept as a manual state. Items the library has in
Recently Deleted, or deleted for good, are left alone and listed. A Build without its ROM is
restored with its asset row: the report and Check Library Files list it, and importing that
exact ROM later repairs its file through duplicate import. A ROM file still on disk, such as
one Replace left behind, is reconnected.

Replace Entire Library is a separate destructive choice. It writes an automatic backup of the
current library, with its ROMs, to Exports first. The confirmation names that file and says
that Replace removes every Game, Build, Save Profile and state and empties Recently Deleted
for good. Restore rechecks the reviewed library and commits records and its report in one
transaction, with files staged at unused paths. A failure leaves the library unchanged. The
Migration Report shows additions, skips, conflict resolutions, Builds needing ROMs, items left
alone and exclusions; Settings > Library > Last Restore retains it until the next restore.

Game packages merge through the same review. They carry one Game and its data, plus any base
Builds needed to rebuild its recipes, and offer ROMs only when asked. A package is named for its
Game. It cannot replace the whole library, change App/System settings or add unrelated Games;
a package holding such records is refused. Backups have no password, and none is planned; an
archive marked encrypted is refused before changes. Adapters for Delta, Manic, Afterplay and
Playtiles exports come later and report what they cannot carry over.

### Developer Mode (v2.0)

An Advanced toggle with an explanation. Its tools (memory search and editing, watches, hashes,
patch provenance, frame advance, RTC controls, save details) appear in context rather than
replacing the interface.

A performance overlay shows frame time, dropped frames and sound buffer shortfalls while a game
plays. Frame time is measured per emulated frame, and a drop is a stall the frame scheduler
clamped, so the game lost time. A frame repeated because the display refreshes faster than the
game, such as 59.73 Hz on a 60 or 120 Hz screen, is not a drop. The overlay reads only the
device's clocks. A game that overruns its own frame budget still runs each emulated frame on
time, so a slowdown with clean readings comes from the game.

### Privacy and telemetry

Crash reports and anonymous usage counts (v2.0) are both opt-in. Usage counts are numbers only (Games,
Builds per Game, profiles shared by Builds, Quick Play sessions promoted), never titles, hashes,
filenames or library contents; where they go and the privacy copy are still open. Artwork requests
send canonical release names as described above. ROM, save and state bytes, screenshots, memory,
imported filenames, notes and the library database are never uploaded automatically.
Game Boy Camera access is requested only when a camera cartridge opens with a camera chosen. Capture
stops whenever gameplay pauses, and frames are processed on the device. Photos the game saves
remain in its normal save data.
Provider queries and catalog uploads describe their consent accurately. Service keys
stay on servers and user keys in secure storage. Press Any Plus talks only to the App Store,
through StoreKit, and needs nothing in the privacy manifest. The privacy manifest declares the
required-reason APIs the app uses: User Defaults (CA92.1), file timestamps (C617.1) for cleaning
stale temporary files and dating Quick Play recordings, system boot time (35F9.1), and disk space
(85F4.1 for the free space Storage shows, and E174.1 for checking there is room before writing
prints and recordings or trimming caches). `Scripts/verify-required-
reason-apis.py` fails the hygiene check when the code uses one of these APIs and the manifest
doesn't declare its category.

### Accessibility

v1 has Dynamic Type in the normal interface, good contrast and status that doesn't rely on color,
controller remapping through iOS's Game Controller settings, VoiceOver labels for the library and
the game menu, and haptics never as the only feedback. v2.0 adds Reduce Motion, large and
configurable touch targets, Dynamic Type for the on-screen controls, controller navigation of
the app's screens, one-handed layouts, and a fuller VoiceOver pass.
Narrated gameplay isn't planned.

App-owned lists, forms and vertical scroll views show a bottom fade and down chevron while more
content remains below, including the library grid, review sheets, onboarding and license text.
The cue disappears at the end and stays hidden when everything fits. It follows content, viewport
and inset changes, including the keyboard and bottom bars. It does not intercept row taps or
scroll gestures, animate, or add a VoiceOver focus stop. Reduce Transparency keeps an opaque
chevron badge and skips the fade. Text editors and system-owned menus retain their own scrolling.

### Performance

Correct timing comes first. Under thermal pressure (v2.0, with the wider shader set and rewind), optional shaders, rewind
length and background work give way before gameplay, audio or input do; emulation speed and save behavior never change
silently. The default shader must hold full speed on the slowest supported device.

### Architecture seams

- Platform IDs are neutral data values (`gb`, `gbc`, `gba`). Platform, hardware (such as an
  original GBC or a ModRetro Chromatic), distribution and compatibility records are separate
  concepts; core compatibility isn't hardware compatibility.
- Contracts say `GameImage` and `PersistentSave` rather than ROM and battery; GB-specific UI still
  says ROM and .sav. Cores and toolchain detectors have registries; platforms, image analyzers and
  patch formats get theirs in v2.0, with input and memory descriptors.
- A Build pins the core version it first launched with. v2.0 shows a quiet notice when a newer core
  is available and makes migration an explicit, reversible checkpoint that starts a new state
  lineage; rolling back is offered only when the old core can actually run.
- `FeatureEntitlementProvider` keeps StoreKit in the app target, out of the domain, core, storage
  and import code; a game session gets only a yes or no for Auto State history. Losing an
  entitlement never locks away saves, exports or anything the player made.
- Optional Included Games: a small set of rights-cleared homebrew, imported through the normal
  path from a manifest with permission records; a release fails if it packages an unapproved ROM.

## v2.0 and later

- **v2.0:** full-text search and the accessibility work above; the cheat database, cheat search
  and memory tools (above), with states recording their cheat configuration and offering to
  restore it; the app's screens fitting above a controller that covers the bottom of the screen, as
  with Playtiles, and navigable with its buttons; link cable between nearby devices (not built on Multipeer Connectivity), GB Studio
  save migration, RAR, video and GIF
  capture framed like a Game Boy, `.gbproject` import and export, better ROM comparison and BPS
  generation, side-by-side manuals on iPad, itch.io and Homebrew Hub browsing and shared game pages.
- **Later:** network link play, RetroAchievements, a full debugger,
  deterministic replay, arbitrary `.slang` shaders, Apple TV and macOS, creator-published
  homebrew, document annotations and OCR, Save Profile locking, developer tools (a watched folder
  whose new ROMs import as Builds, GitHub releases or CI builds as Builds, a tester bug-report
  bundle) and iOS integration (a Continue Playing widget, Siri and Shortcuts, Spotlight).
- **Out of scope:** Chromecast, getting commercial ROMs, silently repairing ROMs, live ROM
  swapping, and social features in the catalog.

## Rights and dependencies

- Project source is Apache-2.0; that never relicenses dependencies, shaders, artwork or games.
  Prefer permissive dependencies; GPL, AGPL and LGPL components need approval, mGBA's MPL needs
  deliberate compliance, and Delta and Manic format support must not copy their AGPL code.
- GRDB resolves through SwiftPM at a pinned version; SameBoy is a pinned submodule. Upstream
  licenses are kept in `THIRD_PARTY_NOTICES.md`.
- No commercial ROMs or saves as fixtures. `TestROMs/` holds original, redistributable ROMs built
  from source beside them, each listed in `TestROMs/manifest.json`.
- App Store screenshots and previews show homebrew and the original test ROMs only.
- v2.0 adds CONTRIBUTING, SECURITY, a code of conduct and a trademark policy, with DCO sign-off and
  no copyright-assignment CLA.

## Automation

Generated data comes from reviewed, reproducible GitHub Actions workflows with pinned inputs,
recorded provenance and output digests; update jobs open pull requests rather than publishing.
Fork jobs get no secrets. A workflow whose source or rights aren't settled stays honestly disabled
rather than echoing success. `docs/ci.md` lists what runs today; still to come are toolchain
fingerprint updates, the shader catalog, Included Games verification, fixture regeneration,
license and privacy audits, and OpenVGDB (disabled until its license is clear). No-Intro data is
refreshed by hand, as above.

TestFlight builds are signed and uploaded by GitHub Actions from a temporary keychain, so no Mac is
needed. Each commit on `main` uploads once its checks pass, and any branch can be uploaded by hand
to test it on a phone before merging; `docs/release.md` and `docs/testflight.md` cover setup.

## Evidence

`docs/acceptance-matrix.md` defines the evidence levels: L1 domain, L2 persistence and storage, L3
headless SameBoy, and L4 Apple SDK, simulator and physical device, which are never claimed from
syntax checks. `docs/mvp-verification.md` is the device checklist. The architecture proof was
accepted on 2026-10-06; its checks stay as regression coverage for one Game across many Builds,
safe profile sharing and forking, Build-specific states, deterministic patch rebuilds, Quick Play
isolation and promotion, and promote and merge preserving lineage.
