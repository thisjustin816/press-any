# MVP device regression checklist

The owner accepted the working MVP on 2026-10-06. Keep these physical-iPhone checks as the
regression record; they no longer block v1 work.
Do not commit commercial ROMs, saves, or other copyrighted test content.

## On a physical iPhone

Automated coverage runs in CI (`docs/ci.md`). These checks need a real device.

The `Shared ROM and patch UI flows` CI job automates the share-sheet, queue and return-to-details
scenarios on a simulator. The completed device checks cover the Files/browser variants and physical-iPhone handoff.

The notes and favorites app tests cover editing, canceling, clearing, relaunching, both favorite
actions, and combining Favorites Only with search. Core tests cover the populated v9 upgrade,
repository round-trips, lifecycle playtime and move/copy behavior. The checks below record physical-iPhone coverage.

Verify with a user-supplied legal ROM:

- [x] Generate/open the iOS project from a clean checkout.
- [x] A fresh install opens on the welcome screen, in Light and Dark Mode and at the largest text size; Get Started or a swipe down leaves the library, and later launches skip it. Settings > How Press Any Works explains more.
- [ ] Updating from an earlier version opens on the library, with no welcome screen. In Settings, What's New has a dot, opens with this version's notes first, and has no dot afterward. On a fresh install the row never has the dot.
- [x] Launch a GB game and a GBC game through SameBoy with correct colors, orientation, native speed and audio.
- [x] Touch input works with acceptable latency.
- [x] With Game Boy selected and Controller Theme set to Classic, slide a thumb around the D-pad in portrait and both landscape orientations: cardinals stay clean, diagonals engage only near the corners, and sliding back to a cardinal or the center releases the diagonal without lifting.
- [x] With Playtiles selected and the physical overlay aligned, press left/right/up/down slightly off-center: each stays straight. Deliberate diagonals and sliding back to straight directions still work.
- [x] From Files and a browser's downloaded-file share sheet, open `.gb`, `.gbc`, `.ips` and `.bps` in the app (use More if needed). ROMs offer Quick Play or Import Review; patches require a Game and base Build. Cancelling leaves the sender's file and library unchanged. While gameplay is open, the shared file waits until the game and its session sheet close.
- [ ] On iOS 27.2 or later, Share > Press Any (More if needed) on a legal `.ips` patch in Files opens the patch flow, and tapping a crash report `.ips` from Settings > Privacy > Analytics Data still opens where it did before.
- [x] Install this build alongside another emulator (Manic EMU or Delta). Tap a legal `.gb` in Files and record which app opens, then use Share > Press Any (More if needed). Confirm Quick Play and Import Review both work, and cancellation preserves the source. Repeat sharing with `.gbc`, `.ips` and `.bps`; patches ask for a Game and base Build. Record the iPhone/iOS version, both app versions and each result below. With two claiming apps the default is iOS's choice; Owner rank is not a guarantee.
- [ ] With Manic EMU and Delta both installed, share a `.sav` and an `.srm` from Files: Press Any is offered (More if needed) and opens Open Save. If it isn't, Get Info on the file shows its Kind; add that type under `docs/file-types.md`.
- [x] In Files, share a downloaded hack's `.zip` (a `.bps` with a readme) and confirm Press Any is offered (More if needed): its patch opens Open Patch with the base preselected and the readme is skipped. Share a `.sav` and an `.srm` and confirm each opens Open Save. For a Game that already has a preferred save, import a save with "Use as preferred save" on: Play names the new profile and its star moves. Import another with it off: the star stays where it was. Import a save from the Game's page: it becomes the preferred save. Tapping a `.zip` in Files still opens it where it did before.
- [x] With a Bluetooth controller, the D-pad and left thumbstick both move in all eight directions; slight stick drift does nothing. The controller's A and B are Game Boy A and B, X is START, Options or Y is SELECT, and the shoulders do nothing while the game runs. On a PlayStation controller, Circle is A, Cross is B, Triangle is START and Square is SELECT. With touch controls hidden, press Menu: the game menu opens without pressing START. Press Menu again: it closes and resumes. Hold Menu and press another button: the menu does not toggle again until Menu is released and pressed. Repeat after opening the menu by touch. Disconnect while holding a direction: no button sticks, the touch controls return and the game pauses with a notice. Repeat with a paused game: it stays paused.
- [x] In iOS Settings > General > Game Controller, change a global button mapping and invert the left stick's vertical axis: the game follows both. Add a customization specifically for Press Any and verify it applies only here. Restore the default mapping after the check.
- [ ] In a game that walks, hold Left on a Bluetooth controller's D-pad, then also push its stick Right: the character turns right. Let go of the stick: it turns left again. Repeat with the stick first, and with Up and Down. Do the same in a GBA game, and with two thumbs on the on-screen D-pad.
- [x] Cartridge rumble routes correctly to controller/phone where supported.
- [ ] With a legal camera-cartridge ROM in library play, open the game for the first time: iOS asks for camera access as it opens, and after allowing it the game sees the rear camera with no menu step. The game menu's Game Boy Camera shows Rear Camera. Check the live image and a saved in-game photo. Choose Front Camera and check mirroring. Choose Off, then open the game menu's Settings and back out without changes: the camera stays Off. Close and reopen the game: it starts on Rear Camera again with no prompt, the green camera dot shows, and Game Settings still inherits Rear. Set Camera to Front in Game Settings: the open game switches at once, and later launches start on Front. Rotate to both landscape orientations and verify an upright, correctly cropped picture without stretching. Repeat capture in Quick Play.
- [ ] With a camera selected, open the game menu or Settings, open Control Center, background the app, and close the game. Camera capture stops in each case; returning restarts capture only when gameplay runs. If permission is still being requested when the camera is turned Off or the game closes, a late reply must not start capture. No microphone or Photos permission is requested.
- [ ] Deny camera permission: the notice points to iPhone Settings, where Press Any now lists Camera, and the game remains playable with a gray sensor image. Allow access in Settings, return and choose the camera again in the game menu. Set Camera to Off in App Settings > Display > Game Boy Camera and open a camera game that inherits it: no prompt and no capture. Settings for a normal game have no Game Boy Camera section; the system pages and a camera game's do. Check a simulator or unavailable camera, and an interruption: failure explains how to retry without ending gameplay. A normal cartridge has no Game Boy Camera menu and never requests camera access.
- [ ] Save a photo in the camera game's album, close and reopen that Save Profile, and check it remains. Export/import its battery save and check the album. A second Save Profile keeps its own photos. In Quick Play, photos stay temporary until Add to Library; promotion preserves its album. Check save/load states and Restart with a selected camera, including changing the Model through Settings.
- [ ] With the Photo! DX color ROM on Game Boy Color or Advance, turn Color on in the ROM's camera popup. Take a photo of a colorful scene: capture saves one color group using three slots without asking for physical filters. Move the phone during the sequence and confirm the channels share one frozen source. Open the gallery and thumbnails, then close/reopen the Save Profile: the color photo remains. Repeat with both lenses and in Quick Play. Pausing stops camera hardware while preserving an unfinished group's frozen image; Off, choosing another camera or closing clears sensor images.
- [x] Backgrounding pauses emulation, flushes battery save, and writes lifecycle autosave.
- [x] Play a disposable library Build for more than two minutes. Its Save States screen and the game menu's States show no crash checkpoint. Download the container and check that only one `crashRecovery` state exists for its Build and Save Profile, with its timestamp refreshed; no migration is required. A successful Auto State or clean close removes it.
- [x] On a Debug build, play a library game for at least a minute and choose Crash App (Debug) from the game menu. Relaunch: the library offers Recover Session and Start Normally without opening a game. Recover Session returns to the checkpoint. Crash again during recovery or play: the next launch offers the choice again and never loops into gameplay. Confirm the crash menu item is absent in Release.
- [x] Repeat the crash and choose Start Normally: the library opens. Download the container to confirm the checkpoint remains. Relaunch: no game opens automatically. Start that Build again, including with another Save Profile: its old checkpoint is removed. A crash in Quick Play offers no recovery.
- [x] Play a library game, send the app to the background and let iOS end it after its Auto State is written (use Xcode to terminate the suspended process if needed; do not use a crash during play for this check). Relaunch with Resume Games set to Always, Ask and Never in turn: that game reopens and its Auto State is restored, offered or ignored respectively. A game closed with Close Game does not reopen.
- [x] Foreground autoresume honors Always / Ask / Never behavior.
- [x] Add a modified ROM as a second Build; Game identity remains stable.
- [ ] Touch and hold an imported Build and a patched Build on a small iPhone: the menu offers Play, Play Options, Build Info, Cheats, Build Preferences, ROM and Patches, Organize and Delete Build. Verify Start Over and save choices under Play Options; preferred Build/Save, Base marking and Build Settings under Build Preferences; rename and Make Separate Game under Organize. A Game without profiles has no Play with Save. Base marking is absent for patched Builds; Remove Generated Image is available only for patched Builds. Cancel rename, promotion and deletion once and verify nothing changes.
- [ ] On iOS 17.4 and on iOS 18 or later, check overflow cues in library grid/list, Game Details, Settings and a settings picker, import/backup/review sheets, Save States, Quick Play Sessions, onboarding and license text. Long content shows a bottom fade and down chevron; scroll to the end and both disappear, then return when scrolling up. Short and empty content have neither cue, including during pull-down bounce. Add/remove rows, open the keyboard, show a selection toolbar and change text size: the cue follows the visible content. Row taps and swipes still work through it. At the largest text size with VoiceOver, rows remain reachable without an extra cue focus stop. Reduce Transparency keeps a solid chevron badge without fading; the cue has no animation with Reduce Motion on or off. Check Light and Dark Mode.
- [x] Import two builds of one homebrew project with different filenames. The second preselects the project's Game and shows its evidence below the destination. Cancel once and verify no Build was added, then confirm Import. Import an unrelated homebrew ROM: New Game remains selected.
- [x] Import a known No-Intro regional release, then search by another title in its family: "Pocket Monsters Crystal" finds Pokémon Crystal. Rename Game in Game Details, reopen the app, and verify the new title and the former-title search both work.
- [x] In Settings > Library > Regions and Languages, verify USA, Europe, Japan is the initial region order and reorder both lists. Import Japan then USA releases of one family: review proposes the better title and Preferred mark. Cancel changes nothing; decline either proposal and Import keeps that choice; accept both and reopen the app to verify them. A lower-ranked release doesn't take Preferred, ties stay stable, and a title set with Rename Game never receives a replacement proposal. Changing the order alone leaves existing Games unchanged.
- [x] Keep a protected Japan-titled Game holding a USA release under the default order: import never proposes replacing its title. Settings > Library > Suggest Names shows its current title, proposed USA title and release region above Build names; homebrew and Games already titled by their best release get no Game suggestion. Cancel changes nothing. Accept one title, edit another and skip a third, then Rename and relaunch: accepted titles keep the old title as an alias and allow later regional import proposals, edited titles stay protected, skipped Games stay unchanged, and every Preferred Build stays put. Existing Build name suggestions still accept, edit and skip as before. With neither kind to suggest, the empty state says Game titles and Build names look right.
- [x] Keep regional releases of one family in separate Games. Settings > Library > Suggest Game Merges lists them. Close the review and verify nothing changed; reopen, choose a subset, survivor and title, and Merge. Reopen the app: selected Builds keep their identities, lineage, states and Save Profiles, the survivor keeps its artwork or receives available source artwork, and unselected Games stay separate. A group with duplicate images refuses the move before any Game is merged.
- [x] Import an unknown ROM and choose Match Game. Search the library and No-Intro data, including a base ROM absent from the library, and mark it as a hack or another Build. Before Import, the library is unchanged; after Import and relaunch, the recorded base game remains visible and verification stays Unknown. Import the base later: review offers the Game and Base mark; cancel or decline leaves them alone, and confirming links the clean Base without replacing the hack's lineage. With several Games recording that base, choose the destination explicitly.
- [ ] In Import Files, pick four or more ROMs in Files: two builds of one homebrew game, one already in the library, a new one with a save of the same name, and a `.txt` file. One list opens: each row names the version in its filename, the second build reads "Another Build of" the first, the one you have reads "Already in your library", the new one reads "with its save", and the text file is named under Couldn't Be Opened. Untick one and the button counts the rest. Tap one, change its title, and Done keeps it. Import: the progress counts up, the Games appear with their Builds, and the save plays.
- [ ] After matching a base game in Import Review, choose Match Game… again, in Import Review and in Quick Play's Add to Library: the search opens and stays open.
- [x] Import a ROM with metadata tags, such as `Example (Europe) (En,Fr) (Rev A) [v1.10].gb`. Correct or clear Build Details in review. Reopen the app and confirm Technical Info shows the chosen values.
- [x] Open a Build's Technical Info > Metadata Details and edit a field with a recorded offered value. Relaunch the app: the saved value remains, the source reads You, and the earlier offered value is kept.
- [x] Open a Build's Technical Info and read the Header section: title, color support, cartridge type by name (a battery game reads such as "MBC5 + RAM + Battery"), ROM and RAM size, revision number, and header and global checksums reading Valid for an unmodified ROM. A patched Build shows its own header, and its global checksum may read Invalid.
- [x] Quick Play that ROM, then Add to Library. Build Details uses the picked filename's metadata.
- [x] Share a compatible Save Profile between Builds, then fork it and confirm divergence.
- [x] Launch a Japan Build's save on a USA Build of the same Game. The risky-launch prompt names both releases and any recorded language difference. Cancel keeps the profile and declarations unchanged. Repeat with a save imported from a file (no writer), and with either Build's region cleared: there is no region warning.
- [x] On the risky-launch prompt, choose Always Use Saves Between These Builds. The same save launches. Relaunch and switch in both directions after saving: neither asks again, including a pair with a GB Studio or different-save-hardware risk. Use Anyway on an undeclared pair leaves the next risky launch asking.
- [ ] Give two Builds of one Game versions 1.0 and 1.2. Save on 1.2, then launch 1.0 with that profile: the prompt says 1.0 is older than the 1.2 that last saved. Launching 1.2 on a 1.0 save doesn't ask. Use Anyway, then confirm "<profile> before switching Builds" holds the 1.2 save. Switch back to 1.2 and save there: a second copy holds the 1.0 save, and the first still holds the 1.2 save. Switch to 1.0 again: there are still two copies, and the 1.2 one holds the save from before this switch. Play with a Copy makes no "before switching Builds" profile.
- [ ] Use Play with a Copy from Build A to Build B, then play that copy on Build C with Play with a Copy: the second copy is "<profile> for C", not "<profile> for B for C". Rename a copy, copy it again, and confirm the new name starts with the renamed name.
- [x] Open Build Details > Save Compatibility. Add Declaration lists only other Builds of this Game. Save Shares Saves and verify both Builds list each other's names. Replace it with Doesn't: there is one declaration per pair, and launching asks even for Builds with the same tools, hardware, region and language. Rename the other Build and reopen details: its new name appears. Cancel an addition, then swipe left to remove a declaration: inferred checks return. Relaunch the app and confirm each saved choice persists.
- [x] Declare a pair, then Make Separate Game by Move and merge it back by Move: both Build Details screens retain the declaration. Make Separate Game by Copy and merge another Game by Copy: copied Builds have none. Delete either declared Build: the survivor's declaration disappears. Restore it: the declaration returns. Delete both, purge the other Build, then restore the first: the declaration stays gone.
- [x] Upgrade a disposable populated library from the build that has notes, playtime and favorites. Games, Builds, profiles, states, recipes, assets, settings, toolchain reports, variable maps, aliases and Recently Deleted entries retain their rows and values; there are no declarations until one is added.
- [x] State created on Build A is never loadable on Build B.
- [x] Create an IPS/BPS-derived Build and launch it.
- [x] Apply two IPS patches as one stack. In Build Technical Info, confirm the filenames appear
  in order, both steps say Enabled, and each expected input SHA-256 copies by touch and hold.
  The second hash must describe the first step's result. Evict the generated ROM and launch again.
- [x] Open a BPS patch against the wrong Build from both a Game and a shared file. Confirm the
  Apply Anyway warning shows the patch's expected size and CRC32 beside the selected input's
  size and CRC32.
- [x] Keep Game Details open, share a patch to the app, apply it to that Game and return to details. The new Build appears without backing out and reopening the Game.

- [x] Remove its generated-ROM cache, relaunch, and confirm deterministic rebuild.
- [x] Quick Play a new test build using a copy of Main; mutate the temporary save; Main remains unchanged.
- [x] Promote the Quick Play session and choose whether its save becomes a new/default profile.
- [ ] Quick Play an 8 MB image on device and record the time from starting the launch to the first frame, which the game screen shows as "First frame in N ms"; it opens on the game, not the boot logo, and nothing optional (shaders, custom layouts, detection) loads before it. Then play for a minute and confirm normal speed and audio.
- [x] On both controller layouts and in both themes, the Press Any wordmark looks like a raised button. Tapping it freezes the game and opens the menu with Resume; dismissing the menu leaves the game frozen until Resume. The button remains available with a physical controller. Game-picture taps open the same paused menu only when Settings > Tap Game for Menu is on. Dragging a thumb across either doesn't open it. The first game played shows "Tap Press Any for the menu." once, and never again.
- [ ] On an iPhone SE (2020 or 2022), a mini and a regular-size iPhone below the 68 mm screen minimum, verify Playtiles is disabled with an explanation in App, System, Game and Build settings. Restore a library containing Playtiles preferences at each scope: library gameplay and Quick Play use Game Boy controls, and the stored preferences remain unchanged. Resetting a scoped override to inherit still works. On a qualifying Plus/Max screen (native short edge at least 1242 pixels), Playtiles remains selectable and stored preferences apply. Repeat with Display Zoom and both orientations; availability stays the same.
- [ ] On an iPhone with a Dynamic Island and one without, rotate a library game and Quick Play into both landscape orientations, then back to portrait, while running and while paused. The GBA game controls and picture clear the safe areas; Integer keeps whole pixels and Fill uses the available picture area. Hold a touch control while rotating: it releases, and Resume stays centered on the picture when paused. START and SELECT are small round buttons right of the D-pad's center and below it, START above SELECT, each with its slanted name plate to its left. The menu button has equal gaps to the bezel and actual screen edge, including space inside the side safe-area inset, and its bottom aligns with the bezel's bottom. It stays at least 24 points from the bezel and 44 points tall, clears the cutout and rounded screen corners in both landscape directions, and the taller picture keeps its full size.
- [ ] With rotation lock on, gameplay keeps the locked orientation; with it off, it follows the phone. Close a game in landscape: the library returns to portrait. Settings and a file shared over the game open in portrait. Choose Playtiles with no controller connected: gameplay follows Orientation and uses two sideways tiles in landscape, both D-pads at the top. Set Orientation to Landscape: a game launched with the phone upright turns sideways at once and follows the phone between the two landscape directions only. Set it to Portrait: the game stays portrait when the phone turns. Change it from the game menu's Settings: it applies when the sheet closes.
- [x] Connect a controller in landscape: touch controls hide, the menu and paused Resume remain usable, touching reveals the controls, and the controller's next button press hides them again. Disconnecting releases held input and pauses the game.
- [ ] With Playtiles chosen, connect a controller: the layout becomes Game Boy and follows Orientation (Automatic, Portrait and Landscape). Repeat with a controller connected before launch, in a library game and Quick Play, and with Hide Touch Controls with a Controller off. Change the chosen layout in the game's Settings while connected: Game Boy stays active. Disconnect: the game pauses and the chosen layout returns without a restart; Playtiles follows Orientation, including its two-tile landscape layout. Settings, shared-file sheets and the library stay portrait throughout.
- [ ] Fit two Playtiles clockwise in both landscape directions, with both D-pads at the top. Each tile's 40 mm portrait height becomes its horizontal depth. Both full bodies and their guides stay inside the phone's edges, close to the game picture with at least eight points of clearance. Each compact T-shaped guide keeps the original center nub and joins it to a short rounded shoulder above and below. The controller meets the flat shoulder edges on the same side that the nub protrudes; the nub fits its indent. Both shoulders stay close to the nub across screen sizes. Confirm every physical button stays reachable and clear of the cutout and home indicator with both rotation directions. Both picture and menu clear each body by at least eight points. The left D-pad sends directions; the right pad sends Up/Right = A and Left/Down = B. Physical A = START and B = SELECT on both tiles. Test simultaneous directions and face buttons, A+B, holding a duplicate while releasing the other, sliding between buttons, and rotation releasing every held input. The menu is centered beneath the game picture and remains reachable in both themes. Repeat on the smallest qualifying Plus/Max screen and a larger Pro Max with Integer and Fill.
- [x] Screen Scaling: Integer shows every Game Boy pixel the same size on both layouts; Fill makes the picture larger, most visibly on Playtiles and on Pro Max phones, with even, sharp pixels and no shimmer while scrolling.
- [x] With a Bluetooth controller, pause a game from the menu so the Resume overlay shows. A direction leaves it paused. A fresh A, B, START, SELECT, shoulder, trigger or stick-click press resumes it, and a game button that resumed is not also sent to the game until it is released. A button already held when the overlay appeared does not resume. Open Cheats or Settings over the paused game: no controller button resumes the game behind them until they close and a button is pressed again. Send the app to the background and return: the overlay stays until a fresh press.
- [ ] With no controller connected, pause a game from the menu so the Resume overlay shows. Touching the on-screen D-pad leaves it paused. A fresh touch of A, B, START or SELECT resumes it, and that button is not also sent to the game until you lift your finger and press again. Holding a button before the overlay appeared does not resume. Open Cheats or Settings over the paused game: no on-screen button resumes the game behind them. Repeat with Playtiles chosen.
- [ ] In a game, open the game menu, then Capture > Take Screenshot, and Share in the message that follows: the share sheet lists Save Image next to Save to Files. Choose Save Image: iOS asks once to let Press Any add to Photos, and the screenshot appears in Photos at six times the game's size, 960 x 864 for a Game Boy game, with sharp pixels. Deny the prompt once: the game keeps running and nothing else changes.
- [x] In an original Game Boy game, choose **Left + B** in Screen Colors. Launch with Skip Boot Logo off, then on: both show the same gray background and sprite colors. Change to **Up + A** and check that background and the two sprite palettes use separate colors. Choose **Olive & Orange (Mole Mania)**: the background is olive and the sprites are orange. Load a state made with another palette: the game resumes with the current choice. Check without Plus.
- [x] A Game Boy game starts green. From the in-game menu, open Settings > Screen Colors: a scrolling list groups Console Palettes (DMG, Pocket, Light), Button Palettes (12 boot palettes) and Game Palettes (Mole Mania, Link's Awakening, Super Mario Land, Super Mario Land 2, Donkey Kong Land and Game Boy Camera). Choose each game palette and compare its background and sprite colors with its thumbnail. Each color name has a console, combo or game subtitle and an aligned BG/OBJ0/OBJ1 preview. Check Light and Dark appearance, the largest Dynamic Type size and both sheet heights: names wrap without clipping and previews retain their colors. Choose a palette, go back to Settings, reopen Screen Colors and check the selected row. Use the first row to restore the inherited value. A Game Boy Color game's Screen Colors list offers only its six correction choices and an inherited row. Both lists change the paused picture behind the half-height sheet; neither appears in app-wide Display settings. Reset and load a state; the chosen colors remain. Check that a System choice inherits through Game and Build, and that a Build override wins.
- [x] In a system, Game or Build Settings sheet, switch a few settings between their first menu item and a value of their own. Each row keeps its value on the right, its note reads Default, From ... or Set here, and the menu's first item repeats Default or From ... with the value it would use.
- [ ] Start music in another app, then a game: both play. Sound, at the top of the game menu's Settings, shows the current choice. Pick Always Off and the game goes quiet while the music keeps playing; pick Always On with the phone set to silent and the game plays.
- [x] Turn on Settings > Accessibility > Audio & Visual > Background Sounds and play a game for a minute with each Sound choice. The game never pauses on its own. Close the game and open another: it uses the last choice, and App Settings shows it.
- [x] Settings > Acknowledgements lists SameBoy, GRDB.swift and gbtoolsid, and each opens its license text or credit.
- [x] Controller Theme: Classic shows dark status bar text and Dark light text, and Match System follows Light and Dark Mode. The library behind the game keeps its own appearance.
- [x] A library game shows the boot logo by default; with Settings > Skip Boot Logo on, it opens on the game.
- [ ] In a menu of a game that reads the joypad more than once per frame, tap Down 30 times with Button Bounce on: some taps can move twice. Turn Button Bounce off for that Game: every tap moves once. Check the same in Quick Play with the App setting off.
- [x] On the SameBoy 1.0.5 pin, check input latency and DMG audio by ear.
- [x] Play a game that clicks on a quiet screen in v1.1.1 build 240 (one that leaves a sound channel on at volume 0) for 10 seconds in Nostalgic and record the sound, then do the same in Clean and with Audio Filter set to Off under Customize. Nostalgic and Accurate are silent, with no click train near 60 Hz. Clean and Off may click; compare against a recording from v1.1.1 build 240. Change Audio Filter from the game menu's Settings while the game runs: the change is heard at once, with no restart. Then run `log collect --device --last 10m` and read the Gameplay subsystem's Audio lines: a line in a second with no pause or speed change names what dropped the sound.
- [ ] Make a state, play on to a different screen, then open the game menu and load the state, from a slot, the States list and Quick Load, and once through Load an Older State: the picture behind the menu and the paused overlay changes to the state's at once, before Resume, and the game doesn't move until resumed.
- [x] In a game with a clock (Pokémon Gold, Silver or Crystal), make a state, play a minute without saving in the game, then Load State: it loads without asking "Load an Older State?". Save in the game and load the older state: it asks. Close and reopen the game: the in-game clock kept real time.
- [x] From a Build's long-press menu, open Build Details and Edit Notes. Save several lines containing literal Markdown and spaces: they appear as plain text. Edit and Cancel, then reopen and relaunch: the stored note stays. Save an empty note: it clears.
- [x] Play Build A, background and foreground twice, then Close Game. Build Details shows the accumulated playtime. Download the container and verify Build A and its Save Profile gained the same time, each interval counted once. Play Build B with the same profile: only B gains that interval, and the profile adds it. Reopen the app and confirm both Build totals remain.
- [ ] Play two Games for different lengths of time, closing each. Check Title, Recently Played, Recently Added, Playtime and System under Sort By in the library's More menu, with an unplayed Game present. Recently Played uses the later of date added and last played. Import a new Game and check that it appears first, then play another Game and close it: that Game moves ahead of the import. Playtime puts the longest first and unplayed Games last. System puts Game Boy before Game Boy Color; ties use title order. In list view, check each sort's second line: system, relative played time, date added or playtime. Search and Favorites Only keep that order; relaunch keeps the sort choice. Game Details shows Playtime, Sessions and Last Played. Played profiles show playtime and last played under their names. An unplayed Game has no Statistics section or profile play line. Play again and close: both screens refresh.
- [x] Tap the star in Game Details' toolbar, then long-press the Game in the library: Play, Add to Favorites or Remove from Favorites, and Rename are available. Both actions change the same favorite. Grid and list show a small star, including with Show Titles off. Favorites Only works with title and alias searches; removing the last favorite gives an empty view. Turn the filter off and all Games return. Relaunch and verify favorite state persists.
- [ ] With no collections, the library shows no collection bar. Choose New Collection from Add and name it: the bar appears, and the new collection shows as empty. Tap the bar and choose All Games. Long-press a Game, open Collections and check two collections before Done. In Game Details' More menu, Collections checks the same two; uncheck one there. New Collection in either sheet starts with the Game in it. Create and Save stay off for a blank name, and a name already in use stays with the reason below it.
- [ ] In grid and list, choose Select, pick a Game, search for another and pick it, then clear the search: both are chosen. Switch to a collection without them: the bar says 2 aren't on screen, and Delete names them before asking. In Collections, one that holds only some of the Games shows a dash; three taps go through all, none and back to the dash. Tap once more, then Done: it holds them all and selecting ends. Done, in place of Add, stays on screen during the search, and the wordmark is full size again after Select. The bar fits at the default and largest text sizes, and VoiceOver reads the collection bar's name and value.
- [ ] In an empty collection, tap Add Games. Pick a Game, search for another and pick it, then clear the search: both are still chosen, and Cancel, Add and the collection's name stay on screen during the search. Repeat this on iOS 17 or 18, where search looks different. Add returns to the collection with both, a message says so, and VoiceOver speaks it. Open Add Games again: the two are listed last under Already in the collection and can't be chosen. Cancel changes nothing, and Favorites Only stays as it was. With it on and no favorites in the collection, the bar shows a star and Turn Off Favorites Only shows the Games.
- [ ] Inside a collection, select two Games and choose Remove, then Remove from the collection: they stay in All Games, and Undo in the message puts them back. Remove one from its long-press menu, and one by swiping left in the list. With VoiceOver on, the message says Undo is available and it can be reached in time. Remove, then Delete from Library still asks first. With a collection open, a search typed and Favorites Only on, import a new ROM: the library shows it.
- [ ] Inside a collection, use search, each Sort By order and Favorites Only: only its Games show. Under Manual, reorder it, then choose All Games: the other Games stay where they were. Relaunch: the library opens at the collection last shown, and the collections and their Games are kept. Rename the collection from the menu beside its name, then delete it: the library shows All Games with every Game still there. With more than eight collections, the sheet offers a search. A long name shows on two lines in the bar.
- [ ] Delete a Game that is in two collections, then restore it from Recently Deleted: it is back in both. Merge a Game in a collection into another Game: the survivor is in the collection. Make Separate Game: the new Game is not.
- [ ] Touch and hold a Game, choose Tags and make one. Select two more Games and give them that tag and another. Choose Filter by Tag from the More menu and pick both: only Games with both show, inside a collection too, and the row above them names the tags and clears them. Touch and hold a tag in the list to rename it, then delete it: its Games stay. Relaunch: no tag is chosen. Searching for a tag's name finds its Games.
- [ ] At the largest text size, in portrait, choose a tag with a long name and use Select: the Games, the tag row and the four buttons in the bar all stay usable.
- [x] Choose Manual under Sort By in list view, open Reorder from the More menu and drag three Games into a new order, then tap Done. The grid shows the same order. Turn on Favorites Only, reorder the favorites and turn it off: the other Games stay where they were. Import a Game: it goes after the placed ones. Delete a placed Game, restore it from Recently Deleted and relaunch: it is back in its place. Reorder isn't offered in the grid or under other sorts, and Select still works afterward.
- [x] Menus: the library's More menu shows Select (with Reorder in list view under Manual), a Grid and List icon row, Sort By with the current order, Show Titles (grid only) and Favorites Only. Long-press a Game for Play, Start Over, Favorite, Rename, Game Settings and Delete Game; swipe a list row left to Delete. A Build's menu shows icons and its four groups, with Apply Patch, Attach Variable Map, Export ROM and Remove Generated Image under ROM and Patches. Set as Preferred Save on a second profile moves the star, and a Build's Preferred Save names the Game's preferred save. Items that open a screen or only confirm have no ellipsis.
- [x] Move and copy a favorited Game's Build to a separate Game, then merge into an unfavorited Game. Favorite state, Build notes and playtime follow each move and copy; the merge survivor is a favorite if either Game was. Also promote the only Build by Move.
- [x] Upgrade a populated v9 library containing Builds, profiles, states, recipes, aliases and Recently Deleted records. All old data remains, favorites start off, Build notes are empty and Build playtime starts at zero; old profile totals stay intact. Restore a deleted Build and verify its data.
- [x] Move a Build to its own Game and merge it back; Build identity and data remain intact.
- [x] Make Separate Game shows a review with the Build's own Save Profiles and the artwork selected; the new Game gets copies, shows Split From, and the original Game is unchanged.
- [x] In Import Review for a new Game, choose artwork from Photos, then replace it from Files: the preview changes, and after Import the library tile and the Game show it. Choose a file that isn't an image: review refuses it and the import still works. Add a Build to a Game that has artwork without choosing any: its artwork stays.
- [x] Import a homebrew ROM (GB Studio, GBDK or RGBDS); Import Review and the Build's Technical Info show what it was made with.
- [ ] Back Up Library with a long Contents list, scrolled partway down: while it writes, a progress card shows at the bottom. When it finishes, a green "Backup saved" card shows there with the filename, Share or Save a Copy and a note that deleting the app deletes the copy, with a haptic. Share it to iCloud Drive. Delete Press Any, reinstall, and confirm the Press Any folder in Files is gone and the iCloud copy is not. Make the backup fail, for example by moving a ROM file out of the library, and confirm a red "Backup failed" card names the file.
- [ ] Back Up Library without ROMs, the default, then Replace Library from that backup without relaunching: import a new build of one of its homebrew Games (same header title, a changed ROM). Import Review offers the restored Game as "Likely another build of" it, not a new Game. Repeat with a backup that includes ROMs.
- [ ] Import a homebrew ROM named like "Brainrot Port 2026-10-03.gb", type a different title such as "Steal a Brainrot" in Import Review, and import it. Import "Brainrot Port 2026-10-14.gb", a new build with a changed header: Import Review offers Steal a Brainrot as another build of it. In a library from before this change, where the typed title kept no alias, it offers the Game too, citing the same filename title as a Build.
- [ ] With an empty library, the Library says Press Any comes with no games and shows Import Files, then "Need something to play?" with Free Games on Homebrew Hub and Game Boy Games on itch.io. Each opens its page in Safari. After importing a game the links are gone, and a search with no match shows neither the links nor Import Files.
- [ ] Import a homebrew ROM named like `Pixel-Pond-GBC-alpha.21.gbc`, with no version number: the Build is named "Alpha 21", not "Original". Do the same from Quick Play, Add to Library.
- [ ] Import a ROM that is not in the No-Intro data and has no version tag in its filename, into a new Game: the Build is named "Original", not a date. Import a second untagged file into the same Game, or into a Game that already has Builds with version names: its Build is named for the day it was added, not "Original". Do the same from Quick Play, Add to Library.
- [x] A GBDK or GB Studio homebrew imported before v1.1.1 with Revision 1: after launching v1.1.1, Build Details shows no Revision and Export ROM has no "(Rev 1)" in its name. A newly imported GBDK ROM has no Revision either.
- [x] Export ROM from a hack moved into a Game of its own, titled as the hack: the file is named for that Game with its version, "Pokemon PureGreen (v2.7.8).gbc". A hack still in its base game's Game keeps the base dump's name with the hack in brackets.
- [x] Import a second build of a homebrew game whose filename differs from the first, such as "Game-v5-Stability.gbc"; Import Review suggests adding it to the first Game and reads version 5, status Stability.
- [x] Play Build A of a homebrew Game, then launch Build B, made with different tools, with the same save; the warning appears, and Play with a Copy leaves the original save unchanged.
- [x] Replace from File on a profile with a save asks first and keeps "<name> before import"; on a blank profile it doesn't ask.
- [ ] Open the game menu from the Press Any button a dozen times, closing it by tapping away and by choosing Resume, in portrait and landscape: Fast Forward, Quick Save and Quick Load are always at the top. Close Game, Restart and Resume are always last in portrait and second in landscape, never reversed.
- [ ] Repeat Close Game from library and Quick Play sessions in portrait and landscape, with
  Reduce Motion both off and on. The menu finishes closing before gameplay leaves, no crash
  occurs, and reopening a library game restores its saved progress. Repeat Quick Play's Add to
  Library: its review appears after the menu closes, and Cancel keeps the session available.
- [ ] With a library game open, leave the app until it suspends. Share a newer version of the same ROM from the Files app to Press Any, import it from the sheet over the game, then choose Close Game from the Press Any button: the menu closes and the game closes, with no crash. Builds 179 and 191 crashed here on iOS 27.2.
- [ ] With a library game open, go to the Home Screen and end the app from the app switcher, or wait for iOS to end it. Relaunch: the game reopens. Within a few seconds, tap the Press Any button and choose Close Game: the menu closes and the game closes, with no crash. Repeat with the menu open through a rotation, with a Bluetooth controller connecting while the menu is open, and with Reduce Motion on and off. Builds 213 and 277 crashed on Close Game about five and four seconds after such a launch on iOS 27.2 (issue #199); the menu is now complete before it opens, so repeat this check on the build that adds that. If it crashes again, run `log collect --device --last 1h` right away and read the GameMenu entries before the crash.
- [ ] On iOS 27.2, check the Close Game crash (issue #199) with a shortcut that turns Reduce Motion and Reduce Transparency on and another that turns them off, such as the two actions in a Gaming Focus, on Back Tap double and triple tap. Run each case 10 times, from a build with and without the closing preview. A: both settings on before the game opens, then open the menu and choose Close Game. B: switch them on during play, then open the menu after 0, 1 and 5 seconds and choose Close Game. C: open the menu, switch them on, wait 2 seconds and choose Close Game. D: open the menu, switch them on and choose Close Game within half a second. Also run C with one setting at a time, with both switched off instead of on, closing by tapping away, and choosing Resume. With the closing preview, none crashes, and the menu closes into the Press Any button as a capsule with no large circle, in both themes and in portrait and landscape. After any crash run `log collect --device --last 1h` and read the GameMenu lines, which include both settings and any change to them.
- [ ] The game menu opens with Fast Forward (as its speed, 2× Speed), Quick Save and Quick Load side by side, each name on one line at the default text size, above States, Cheats, Speed, Capture, Link Cable and Settings, and Close Game, Restart and Resume side by side. It fits on screen in portrait. On a small iPhone in landscape, Close Game shows without scrolling. VoiceOver reads each icon's name. States lists Save New State, then each state with its thumbnail.
- [x] Play a library game past its title screen, then choose Restart from the game menu: it asks first, Cancel changes nothing, and Restart boots the game from the beginning with its save intact. States lists a new Auto State that returns to the moment before the restart. With Resume Games set to Always, choose Start Over from the Game's menu: the game boots from its save, and Play afterwards still resumes from the Auto State. In Quick Play, Restart says progress since the game last saved is lost.
- [x] Before saving, the top row's Quick Load is disabled. Quick Save twice at different points: each confirms "State saved.", one "Quick Save" remains with the later date in States and Save States, and Quick Load returns to the later point. Rename it, save again, and check the name stays. Delete it, make a new Quick Save, then restore the deleted one: both remain, with only the new one used by Quick Load. Another Build or Save Profile has its own Quick State. Quick Play disables both, and States shows "Add to Library to save states". Relaunch with Resume Games set to Always and confirm it uses the Auto State, then check Quick Load still uses the Quick State.
- [x] A profile's Badge takes one emoji, shows it beside the name in the profile list and the Play with Save and Preferred Save menus, and refuses text.
- [x] Deleting a profile asks first, naming it; a Build that played it plays the Game's default afterwards.
- [x] Delete a base Build that has a patched Build: the confirmation names the patched Build, and both leave the Game. Settings > Recently Deleted lists it with the days left; Restore brings both back with their save states. Delete Game from a Game's menu, relaunch, and restore it from Recently Deleted with its Builds and saves. Delete Now removes an item for good.
- [x] In Game Details, swipe left on a Build and on a Save Profile: each asks first, Cancel keeps the row, and Delete sends it to Recently Deleted. Do the same on a save state and on a kept Quick Play session (Discard). In Recently Deleted, swipe right to Restore one.
- [x] Library: in both grid and list, choose Select from the More menu, choose several Games and check Delete (n). Select All and Deselect All use only Games matching search and Favorites Only. Tile taps show checkmarks without opening a Game; VoiceOver reads Selected or Not selected and marks selected tiles. Cancel the confirmation, then delete: each Game has its own Recently Deleted entry. Include a Game used by another Game's patch: the confirmation gives the skipped count and dependency reason; selecting only that Game offers Cancel alone. Done and deleting the last visible Game both exit selection.
- [x] Game Details: Select one Build and one Save Profile, check a single Delete (2) action, and confirm that Build taps don't play. Cancel keeps both; Done clears the selection. Select every Build, including a base and a patched Build: the Game goes when its last Build goes, and selected items keep separate Recently Deleted entries. Restore each with its required parents and confirm saves and states return.
- [x] Save States: Select two states and check Delete (2). Cancel keeps both; confirm sends each to its own Recently Deleted entry, leaving an unselected state intact. Done exits selection; deleting the last visible state also exits. Restore the states and check their pictures, names and Build associations.
- [x] Quick Play Sessions: Select kept sessions and check Discard (n). Tapping a selected row never opens or resumes it. The confirmation warns that discard can't be undone; Cancel keeps the sessions, and confirm removes only the selected sessions. Done and discarding the last session exit selection; copied library saves remain intact.
- [x] Recently Deleted: delete a state, its Save Profile and a Build separately, then their Game. Select those entries and tap Restore (n): the Game, Build, profile and state return in dependency order. Select a child without its parent and verify the failure names what must be restored first. Select several entries for Delete Now (n), check the irreversible warning, cancel, then confirm. Done and emptying the list exit selection; single-row swipes still work.
- [x] In Settings > Saves and States, turn on 3 slots, Name New States and Keep Save States 10. Save to Slot 2 twice and confirm there is one Slot 2. Name a new state. Pin one manual state, make 11 more, and confirm the pinned state remains and the oldest unpinned state is in Recently Deleted.
- [x] A Save Profile's Save States lists its states with their pictures, Builds and dates. Rename one and the game menu's States shows the new name; clear the name and it reads "Save State" again. Delete one, then restore it from Recently Deleted. Delete its profile too: restoring the state asks for the profile first.
- [ ] In Save States, tap a state newer than the save: the list closes and the game plays from the state, with "State loaded." and Undo, which goes back to where you left off. Save in the game, close it, and tap the same state: Load an Older State? asks first, Cancel returns to the list, and Load State plays from it and keeps the newer save as a copy. Tap a state of another Build: that Build opens. With Resume Games on Ask, no resume prompt shows. While selecting, a tap only selects.
- [x] The library list labels a Game Boy Color game "Game Boy Color".
- [x] Settings > Check Library Files reports an intact library.
- [x] Open Settings > Library > Storage and compare the category totals with the ROMs, patches, saves, states and artwork imported. Clear Patched ROM Cache, check that it reads None, then play a patched Build and verify it starts normally.
- [x] Fill the device until Storage shows less than 500 MB available, then relaunch: Patched ROM Cache shrinks, starting with the patched Build played longest ago, and that Build still starts normally.
- [x] On a development build with a disposable Save Profile, save in the game and force-quit. In Xcode's Devices and Simulators, Download Container and keep an untouched copy. Change one byte of that profile's `battery.sav` under `Library/Application Support/AppData/UserData/SaveProfiles`, leaving the database unchanged, then Replace Container. Launching with that profile stops and offers Use It Anyway, Start a New Save and Cancel; after Cancel, downloading the container again confirms the altered file was kept unchanged. Launch again and choose Use It Anyway: a profile named "<name> before playing" appears and the game starts. Restore the untouched container before continuing.
- [x] With an intact battery save and an Auto State, force-quit and use the same container workflow to change one byte of the Auto State's `.state` file under `Library/Application Support/AppData/UserData/States`, leaving the database unchanged. With Resume Games set to Always, launch the game: it boots from the battery save, says the resume point was kept, and the altered state remains unchanged. Restore the untouched container after the check.
- [x] Play for five minutes with speaker sound, then with Bluetooth headphones: no crackle, the sound keeps up with the picture, and switching between them keeps the sound. With Low Power Mode on, any gap is short and doesn't keep recurring.
- [x] Play with sound, then receive a phone call or invoke Siri: the game pauses and lets go of held buttons. After the call ends or Siri closes, it stays paused with Resume on the picture, and Resume brings the sound back. Unplugging wired headphones mid-game pauses it the same way.
- [x] On a ProMotion iPhone, turn Low Power Mode on and off from Control Center while a game plays: the game keeps running at its normal speed, and presentation drops to 60 Hz and returns to 120 Hz without restarting (the frame rate shows in Instruments or the Metal HUD).
- [x] With a controller connected the touch controls hide; touching the screen shows them, and the controller's next button press hides them again. With Settings > Hide Touch Controls with a Controller off, they stay shown.
- [x] Touch Haptics: Light by default, Medium is stronger, Off has none, and there are none while a controller hides the touch controls.
- [x] Save in a game with a battery save, wait 10 seconds, then force-quit from the app switcher: relaunching keeps the in-game save.
- [x] Save a state, then save in the game, then load the state: it asks first, and Load keeps the newer save as "<profile> before loading state".
- [ ] In Quick Play the game menu starts with Add to Library…, with no States or Cheats, and it opens the promotion review.
- [x] Settings > Systems > Game Boy Color opens, as a page, settings that apply to every Game Boy Color game without its own.
- [x] Save in a game, then within a few seconds load a state taken before that save: it asks first, Cancel changes nothing, and Load keeps the newer save as "<profile> before loading state".
- [ ] Take a state, background the app and return, then close the game and reopen it without saving in the game: loading that state doesn't ask "Load an Older State?", and Save Profiles shows the profile with the same modified time as before.
- [ ] Load the same state three times with no saving in the game in between: the Game has one "<profile> before loading state" copy, not three. Save in the game and load again: there is still one copy, now holding the newer save.
- [ ] In Game Details, a save with safety copies shows "Kept Copies" folded under it. Unfolded, each copy has Put Back into <save>, and Play with Save and Preferred Save don't list the copies.
- [ ] Put Back a "before import" copy: the save plays from the copy's progress, and "<save> before putting back" appears under it. Put that copy back: the save plays as it did before the first Put Back.
- [ ] Play a kept copy and save in the game, then close: the copy moves out of Kept Copies and is listed on its own. Rename another kept copy: it moves out too. Import into the save again: a new "before import" copy appears and the two moved copies keep their saves.
- [ ] Install over a build without Kept Copies, with existing "before import" and "before loading state" copies: after the upgrade they are folded under their save.
- [ ] Quick Play a ROM with a copy of a library save, then Add to Library into the same Game: the new save is offered as "<save> from Quick Play", and once added Game Details shows "Copied from <save>". Quick Play a ROM with no library save and Add to Library: the name offered is "New Save".
- [ ] In Game Details, Import Save File… opens Open Save with the Game shown and not changeable, a name field and "Use as preferred save" on. Turn it off and import: Plays stays on the previous preferred save. Import the same file again, from Game Details and from Files: both say the save is already in that profile and offer Import Anyway.
- [ ] Duplicate "Main" twice and duplicate "Main Copy": the copies are "Main Copy", "Main Copy 2" and "Main Copy 3". On a risky launch, Start a New Save makes "New Save" (or "New Save 2"), and the destructive button reads Use This Save Anyway. Deleting a save asks with a plain Delete button.
- [x] Quick Play a game with no battery save, play past the title screen, and Add to Library with a new profile: Play on the new Build resumes there.
- [x] Quick Play a ROM already in the library with a copy of its save, play, and Add to Library with a new profile: Play on that Build continues the Quick Play progress, and the Game's other Builds keep their saves.
- [x] A patch that turns a Game Boy game into a Game Boy Color one makes a Game Boy Color Build that boots in color, and still does after Remove Generated ROM.
- [ ] With Auto-Lock at 30 seconds, leave a running game untouched for a minute: the screen stays on. Pause it from the game menu, or close the game, and the phone dims and locks on schedule.
- [ ] On an iPhone running iOS 18.6 or later, play a game for a minute, with a controller connected if you have one, and note whether Game Mode turns on. iOS decides, so a Game Mode that stays off is not a failure; the game must run exactly as before and nothing in Press Any changes.
- [x] Pull down Control Center and Notification Center mid-game: the game stops, and picks up again when they close. With a button held when they open, nothing stays pressed. Lock and unlock, and switch apps, with Resume Games set to Always, Ask and Never in turn. A game paused from the menu stays paused through all of these.
- [x] At the largest accessibility text size, the library shows one column with full titles, and a Game's Builds, saves and Technical Info hashes stay readable.
- [x] In a game, Fast Forward from the game menu runs at the Fast Forward Speed setting: change it between 1.5×, 4× and Unlimited in the game menu's Settings while Fast Forward is on, and the speed follows at once. A Game's own setting overrides App Settings.
- [x] Play Kirby Tilt 'n' Tumble (or another MBC7 game): tilting the phone moves Kirby the way the tilt goes, in portrait and both landscape orientations. Recenter Tilt in the game menu makes the current position level. A game without a tilt sensor has no Recenter Tilt.
- [x] Print from a game, then open Game Boy Printer > Printer Log: each packet shows with its status byte and named flags, newest first, and Copy puts the log on the clipboard. A game that sends data while printing shows "Data sent while printing was ignored" in the log and a message over the game.
- [x] Print twice in a library game, close it, and open the Game: Captures shows both prints. Open one, change the background and share it. Pin one, delete the other, and restore it from Recently Deleted. Print in Quick Play, Add to Library, and the print appears in the new Game's Captures.
- [ ] Open a Game with captures and, as the first thing after the app launches, tap the thumbnails and then Show All: Captures opens and stays open each time.
- [x] Start a print and cancel it in the game partway: the Prints sheet shows the paper fed before the stop. Discard it: the sheet asks first, the print leaves the sheet and the Game's Captures and shows in Recently Deleted, and the next print starts a new slip. Discard in Quick Play removes it from the session.
- [ ] Note a Build's Playtime in Build Details, then play one timed minute with Fast Forward on at 4× and close the game: Playtime grows by about a minute, not four.
- [ ] With Plus, play a minute of a GB, a GBC and a GBA game. Pause and hold Rewind beside Resume: the game goes back smoothly and silently, faster after three seconds, and the badge counts back and shows what's left. Letting go leaves the game paused, and Resume plays on from there with sound.
- [ ] With a controller, hold the left trigger while a game runs, then while it's paused: each rewinds, and letting go plays on or stays paused. With Rewind Length off, the trigger resumes a paused game.
- [ ] With a controller, hold the right trigger in a GB, a GBC and a GBA game: it runs fast until let go. Do it again from Slow Motion: it returns to Slow Motion. Hold it and go to the Home Screen: the game comes back at normal speed.
- [ ] In Settings > Controls > Shortcuts, set the left stick press to Quick Save, the right to Quick Load and a shoulder to Toggle Fast Forward, then open a game: each works, and Quick Load brings back the moment of the save. Pause from the menu so Resume shows: a stick press only resumes. In a GBA game the shoulders are L and R. In Quick Play, Quick Save says to add the game to the library.
- [ ] Hold Game to Rewind is off at first and holding the picture does nothing. Turn it on: holding the picture rewinds in portrait and landscape while the other thumb plays, and a short tap does nothing. A quick tap of the Rewind button says Hold to rewind. With Tap Game for Menu on, the switch is off and says why.
- [ ] Set Rewind Length to 5 Minutes and play six minutes of a GBA game: frames stay smooth, the phone doesn't get noticeably warmer than with it off, and the badge offers about 5 minutes.
- [ ] Save inside a game, rewind to before the save and play on: a message names the copy, Game Details keeps the newer save under Kept Copies as "before rewinding", and closing and reopening the game continues from the rewound play.
- [ ] Rewind a little, leave the app for a few seconds and come back: the game can still be rewound to before leaving.
- [ ] Rewind during a screen recording and after printing: the recording plays with a cut where the rewind was, and no print comes out twice.
- [ ] With VoiceOver, the paused screen's Rewind button is found beside Resume, and a double tap goes back about two seconds and says how far the game went and how much is left.
- [ ] With Plus, Speed in the game menu runs a game at 0.25×, 0.5× and 0.75×, and the logo shows the speed. Fast Forward shows its speed there too. Each choice plays on without Resume. Normal ends either. Without Plus, Slow Motion (Plus) opens the Plus screen.
- [ ] Slow Motion Audio Muted is silent, and the sound returns at normal speed with no burst of old sound. Slowed plays without crackling at all three speeds, lower in pitch.
- [x] Fast Forward Audio Muted is silent while Fast Forward runs, and the sound returns at normal speed with no burst of old sound. Accelerated plays the sound sped up with the game at 2× and 4×, and stays muted at 8× and Unlimited.
- [x] On both layouts, in Classic and Dark, the D-pad, A, B, SELECT and START look raised like the menu button, lit along their top edges. A, B, SELECT and START sink when pressed; the Game Boy D-pad tips instead, its held arm shading toward the end with no hard edge, diagonals included. On Playtiles the alignment guide also looks raised, lit along its top edge with a shadow below. Pausing from the menu shows Resume centered on the game picture on both layouts, clear of the guide and controls.
- [x] A game without artwork shows its placeholder cartridge filling most of the library tile and sitting cleanly in the list row's thumbnail, in both themes, with the name pressed into its plaque.
- [x] Files shows a Press Any folder under On My iPhone. A patched Build's exported ROM matches its Technical Info hash. A Build verified against No-Intro exports under the dump's exact name with `[!]`, and a hack of it under that name with the hack in brackets, such as `[Night patch by Jane v0.3]`. Importing a GoodTools-named file such as `Example (UE) (V1.1) [C][!].gbc` fills region USA, Europe and version 1.1, with no tags left in the title. Import a file named `brainrot-port-2026-10-14.gb`: the title is Brainrot Port and the Build 2026-10-14. Export a hack and import the exported file: Import Review offers the same Game, title, hack fields and version. Opening a ROM from that folder still offers Quick Play or Import.
- [ ] Export ROM on a Build of a Game with no save and no GB Studio globals file opens the share sheet straight away, and so does Export Save on a profile with a save whose size can't change. Save to Files keeps the file under its export name. Cancel another share: Press Any › Exports in Files gains nothing.
- [ ] Export ROM on a GB Studio Build with a globals file, in a Game with two saves: the switches start off, and Share gives the ROM alone. Turn both on, pick the second save and share: a ZIP holds the ROM, a `.sav` with the ROM's name and that save's data, and `globals.i`. Open the ZIP in Press Any: the ROM offers Attach Variable Map.
- [ ] Export Save on a profile whose ROM header declares 128 KB of RAM and whose save is exactly that long asks for a size: 8 KB (minimum), 32 KB, 64 KB and 128 KB (original), with a Cancel. Export each. The original keeps the plain name and the others end with their size, such as `(8 KB).sav`. The profile's modified time and its states are unchanged. Import the 8 KB file as a new Save Profile and play: the save loads. A save with a clock after its RAM (an MBC3 cartridge with a timer) and one imported from a shorter file export straight away at their own size, with no question.
- [ ] Export Save on an MBC5 game whose header declares 8 KB of RAM and whose save is 8 KB asks for a size: 8 KB (original), 32 KB, 64 KB and 128 KB. On an MBC1 game it lists 8 KB (original) and 32 KB only. Export the 32 KB size: the file is 32 KB, starts with the save and ends in `0xFF`. Write it with mrupdater to a cartridge that needs 32 KB, as an 8 KB file has to be converted to 32 KB for it, and play: the game loads the save.
- [ ] Write the 32 KB export to a cartridge with 32 KB of save RAM using FlashGBX with Save Type set to 256K SRAM: the write verifies, the game loads the save, and a backup read from the cartridge is 32 KB.
- [ ] Open Settings: Preset is first, then Display, Controls, Sound and Speed, and Saves and States, then the three systems. Set Fast Forward Speed for Game Boy only: its row reads Changed after going back, and stops once the setting is cleared. Library's row shows the date of the last backup.
- [ ] Open a Game's settings from its More menu: Preset, Screen Colors (a Game Boy game), Controller Layout, Fast Forward Speed and All Settings. Change Fast Forward Speed: the row stays in place and names the default. Close and open the settings again: it's under Changed for This Game. Clear it, and the section is gone the next time. All Settings changes Orientation for the game, which then shows under Changed. Repeat from a Build's Build Settings, from the game menu, and in Quick Play, where Every Game at the end has Sound and Edit Layout.
- [ ] Open a Game with one Build and one save: artwork, title, system and last play over Play, then Captures, Save and Versions and Patches, with no Select and no lists. In Save, open Save States and delete one: the number follows. Rename, export and replace the save from there. In Versions and Patches, open ROM Details, export the ROM and choose Cheats and Build Settings from the Build's menu. Import Another Version opens Import Review with the Game chosen; Cancel changes nothing.
- [ ] From Save, make a new save: the page closes and Builds and Save Profiles are listed, the ones Play starts first and marked Plays. Set the other as the preferred save, then give one Build its own save: Plays follows what Play starts, and the other rows say which Builds they play with. Delete the second save: the two rows return. Repeat by applying a patch from Versions and Patches. Check Dark, Light, the largest text size and VoiceOver, which reads each More button with its Build's name.

## Library Backup device checks

Use a disposable library and keep the exported zip outside the app's folder before deleting
the app. These checks passed on a physical iPhone and remain as regression coverage.

- [x] Back up a library containing legal GB/GBC ROMs, a patched Build, named Save Profiles, battery saves, a saved state with a thumbnail, artwork, notes and settings. Enable Include ROMs and verify the personal-backup footer. Copy the zip out of the app's folder, delete the app, reinstall, and restore into the empty library. Check the Migration Report and Last Restore after relaunch. Play a Game from its saved state and verify its battery save and patched Build still work.
- [x] Export a backup with Include ROMs off. Restore it into a library missing those ROMs. Verify that review, the report and Check Library Files identify the Builds needing ROMs. Import one exact ROM and confirm its existing Build becomes playable, with the restored Save Profile and state still attached.
- [x] Change a Save Profile and a state on both sides. Review the same backup from Settings, Files and the share sheet. Cancel once; choose Library, Backup and Both in separate trials. Verify independent copies named from backup and before restore, then play and save to confirm preserved copies stay unchanged. Export one Game and merge its package into a library with another Game; the other Game and App/System settings remain unchanged.
- [x] Choose Replace Entire Library with a backup that leaves out ROMs. Verify that an automatic backup with ROMs exists in Exports and that the confirmation names it and says Recently Deleted is emptied for good. Cancel once and confirm nothing changed, then tap Replace Entire Library in the dialog and confirm the library is replaced. Restore the safety backup to confirm the prior library's saves and ROMs are recoverable; then run Check Library Files and confirm no ROM is removed. With a game running, restore refuses to commit until the game is closed.
- [x] Choose Backup for a changed Save Profile, then play that profile and save in game. Quit and relaunch: the new save loads, and the before restore copy still holds the library's old save.
- [x] Send a Build that wrote a profile's save to Recently Deleted, then back up the library and merge that backup back with no conflicts. Merge a backup that holds a profile now in Recently Deleted: review lists it under Left Alone and the restore succeeds.
- [x] Back up a library of legal GB/GBC ROMs larger than 32 MB with Include ROMs on, and restore it into an empty library with every ROM playable. Watch memory in Xcode during export and restore: it stays near the size of the largest file, not the archive. A library over 2 GB disables Back Up with the size note.
- [ ] Back up a library with a collection, an empty collection and several Games. Take a Game out of the collection, delete the empty one and merge the backup: the Game and the empty collection return, and nothing else in the library changes. Rename a collection and merge again: review asks which name to keep. Export one of its Games and restore it into a library without collections: the collection arrives with that Game alone. Tags return with their Games.
- [x] Back up while a game is saving to its battery: the backup either succeeds or asks to try again in a moment, never with a file path. Change the library from another screen while a review is open, then merge: the error offers Review Again, which reloads the review.

## Cheat device checks

Use `TestROMs/roms/rgbds-dmg.gb`. GameShark `015001C0` holds its ball's horizontal position, so
the ball only moves up and down. These checks passed on a physical iPhone and remain as regression coverage.

- [x] Import the ROM, open Cheats from its Build's menu, and add a cheat named Hold with `015001C0`. Play the Build: the ball moves only up and down from the first frame.
- [x] In the game menu, open Cheats and switch Hold off: the ball moves sideways again. Switch it back on mid-game and the ball holds again without a restart. Turn Cheats On off and on, and the ball follows. With a controller connected, the sheet works and the controller doesn't open the game menu under it.
- [x] Touch and hold a cheat to edit it, swipe one to delete it, and use Reorder to drag one to the top. Each change shows in the running game at once.
- [x] Close the game, quit Press Any and reopen it. The cheat, its switch and the list order are still there, and the ball holds again when the game starts.
- [x] Add a cheat whose second line is `123-456`. Save is refused with "Line 2 isn't a Game Genie or GameShark code" under the codes, and nothing is added.
- [x] Back up the library and restore the backup with Replace Entire Library, or into a fresh install: the cheat comes back with its switch and order, and holds the ball again. A Game package of the ROM's Game carries the cheat too.

## Press Any Plus device checks

Set up the product in App Store Connect first (`docs/testflight.md`). A TestFlight build buys in
Apple's sandbox with the tester's own Apple Account, for free, and the purchase doesn't carry over
to the App Store. These checks passed on a physical iPhone and remain as regression coverage.

- [ ] Without Plus, with a Game Boy game's Display Filter stored as RGB Subpixels (an LCD 3× choice from v1.0, or set with Plus and then refunded): the game plays with RGB Subpixels, and its Gameplay preset reads Custom (Plus). In Game Boy, Game, Build and game-menu settings, choosing any value under Customize opens the Plus screen once and saves nothing, while Nostalgic, Accurate and Clean, and every Screen Colors palette, work without it. No Plus screen ever opens at launch or during play.
- [ ] Settings > Press Any Plus shows the sandbox price from the App Store, not a fixed one. Buy Plus: the screen thanks you, Customize's values lose their Plus marks at once, also in a game left open behind its settings sheet, and Keep Auto States offers 3, 5 and 10 again with the earlier choice.
- [x] Settings > App Icon: change to Grape and back to Default. iOS confirms each change, and the home screen shows the icon in Light, Dark and Tinted.
- [x] Delete the app and install it again, or install it on a second iPhone with the same Apple Account. Plus is already there; if not, Restore Purchases finds it.
- [x] Family Sharing: a second Apple Account in the same family, with purchase sharing on, gets Plus on its own iPhone without buying it. If the sandbox won't share the purchase, run this check on the first App Store release.
- [ ] Take the purchase back. TestFlight purchases can't be refunded, so this needs a development build from a Mac: buy with a sandbox tester (App Store Connect > Users and Access > Sandbox), clear that tester's purchase history and tap Restore Purchases, or run from Xcode with the StoreKit configuration and refund in Debug > StoreKit > Manage Transactions. Plus locks again: a stored Custom display filter keeps playing and Customize is marked Plus again, the App Icon picker locks but the chosen icon stays, and existing Auto States stay until the next one is written, which leaves the latest unpinned one and every pinned one.
- [ ] With Plus owned, turn on Airplane Mode and launch the app. Plus is still owned and Customize isn't marked Plus.
- [x] With Plus, set Settings > Saves and States > Timed States to Every 1 Minute and Keep Auto States to 3. Play a library game for 90 seconds, pause for 30 seconds, then resume for another 90 seconds (3 minutes of running play). States shows exactly two Auto States marked Timed: one before the pause and one after. The pause adds no timed state and the remaining 30 seconds before it do not carry over. Confirm the save does not hitch gameplay, then repeat with Fast Forward: the interval still takes a minute on the clock. Without Plus, choosing an interval opens the Plus screen; Quick Play creates no timed states.
- [ ] Without Plus, with a GB Studio game whose two Builds both have a globals map: the launch prompt's Migrate a Copy, the import offer's Migrate a Copy, a Save Profile's Migrate to Build… and a zip's Quick Play with My Progress each read "(Plus)" and open the Plus screen. Close it without buying: the launch prompt and the import offer come back, and Start a New Save and Not Now work as before. Choose Migrate a Copy again and buy Plus in the sandbox: when the Plus screen closes, the migration starts and the game opens on the migrated save, and the marks are gone, including in a Game page left open behind it. Take the purchase back afterwards: the migrated save still plays, and a profile still waiting on its migration finishes at its next save.
- [ ] Without Plus, open a library game's Capture menu: Start Recording reads "Up to 1:00 without Plus". Record without stopping: at 1:00 on the logo the recording stops by itself, the banner says it stopped at 1:00 and offers View, and the recording in Captures is 1:00 long and plays and exports. Repeat with Start Recording from Earlier: the earlier seconds count toward the minute. With Plus, record past two minutes: nothing stops it and the menu has no note. Take Plus back afterwards: the longer recording still plays and exports at full length.
- [x] Without Plus, in Airplane Mode, the Plus screen shows the calm unavailable message with Try Again, which loads the price once back online.
- [ ] With Plus, set a Game Boy Color game's Model to Game Boy in its Game settings and open it: it boots the Game Boy logo and shows its monochrome mode or its message that it needs a Game Boy Color. From the open game's settings, set Model to Game Boy Advance and close the sheet: the game restarts on its own with "Restarted on Game Boy Advance.", boots the Game Boy Advance logo, keeps its save, and a game that checks for a Game Boy Advance shows it. Change Model and back in one visit: closing doesn't restart. Load a state made before the change: the message says it was made on a Game Boy Color, Game Boy Advance or Game Boy Player, with no Load an Older State? question first. Close the game, set the Game's Model to Game Boy from Game Details, and open it with Resume Games on Always and then on Ask: it starts from its save with the message about where you left off, and Ask doesn't offer to resume. With the Build on Game Boy Advance, Customize shows Game Boy Advance Colors: As on a Game Boy Color brightens the paused picture at once, and Original colors look the same either way; on any other model the row is gone. Set a game with Super Game Boy support to Super Game Boy: it plays in the colors it sends, with no border, and Screen Colors reads Super Game Boy and can't be changed. Model opens a list grouped under Game Boy, Game Boy Color and Game Boy Advance, with Automatic on its own above them. Set a Game Boy game to Game Boy Color: Screen Colors is gone from Gameplay and Customize lists Color Correction; set a Game Boy Color game to Game Boy: it lists the Game Boy palettes. For a game marked for Game Boy Color only, the note under the Game Boy models says it may play in black and white or only show a message there. Without Plus, Model is marked Plus, every model but Automatic has a Plus badge and opens the Plus screen, Screen Colors follows the model Automatic picks for the game, and a stored model plays as Automatic.
- [ ] On a fresh install without Plus, import `sgb-packets.gb`, `header-licensee-01.gb` and `rgbds-dmg.gb` from `TestROMs/roms`. `sgb-packets.gb` boots the Super Game Boy 2 logo and plays in cream, orange and teal with navy text, with no border; `header-licensee-01.gb` boots the Game Boy Color logo and plays in a Game Boy Color boot palette; `rgbds-dmg.gb` boots the Game Boy Pocket logo in Green (DMG). Under Automatic the Model list reads "Game Boy Color for color and Nintendo games, Game Boy Advance for color games with extras there, Super Game Boy 2 for Super Game Boy games, Game Boy Pocket for the rest". In Game Boy settings choose Accurate: the three play CRT 240p, the Game Boy Color LCD and the Monochrome LCD, and the Preset menu reads Accurate. Game Boy settings show the Game Boy palettes under Screen Colors and Color Correction under Customize.
- [ ] With Plus, turn on Settings > Display > Super Game Boy Borders and open `sgb-packets.gb` and `header-sgb-cgb.gbc` from `TestROMs/roms`. Each shows a purple and gold checker with a light frame around the picture, `sgb-packets.gb` on a Super Game Boy 2 after its default border fades out and `header-sgb-cgb.gbc` in color on a Game Boy Player within a second or two. On both controller layouts, in portrait and landscape, with Integer and Fill, the whole border stays inside the screen's frame, no control moves, and the display filter covers the border too. Turn it off from the open game's settings: `sgb-packets.gb` loses the border behind the sheet, and `header-sgb-cgb.gbc` restarts on Game Boy Color when the sheet closes. A screenshot taken with the border on and shared at its original size from Captures is a 256 x 224 PNG; Use Current Frame as Artwork, a state's thumbnail and a recording show only the picture. Then try your own cartridge dumps: a Super Game Boy game, and a Game Boy Color game that also supports the Super Game Boy.
- [ ] Without Plus, Super Game Boy Borders reads Off with a Plus badge at every level, turning it on opens the Plus screen and saves nothing, and `header-sgb-cgb.gbc` plays on a Game Boy Color.
- [ ] With Plus, open a Game Boy game, then choose Settings and Edit Layout in the game menu: the settings close and the editor opens, in portrait and landscape. Move every button and the picture, use Smaller and Larger, and turn the phone to change landscape too. Nothing leaves the screen or covers the Press Any button. After Done and Resume every moved button works where it is drawn and only it responds, and both orientations stay changed after relaunching, in other Game Boy games and not in a GBA game. Cancel keeps nothing, and Reset puts the built-in layout back. Repeat with a GBA game, L and R included.
- [ ] Without Plus, Edit Layout in the game menu's Settings is marked Plus and opens the Plus screen, and a layout changed with Plus plays as the built-in one. With Playtiles, Edit Layout is dimmed.
- [ ] Record a game with a save, such as `gba-buttons.gba` and a Game Boy game, then in Captures choose Share for Press Any and AirDrop the file to another iPhone with Press Any. There it opens on its own: Play shows the movie with sound, and without the ROM Play On names the game to import. Import the same ROM and open the file again: the slider's picture follows it, and Play from starts Quick Play on that picture with the recording's save. The library's own save is unchanged after closing. Also open the file from Files and Import Files, and with a game running, which Play On closes and saves first.
- [ ] Update over a build from before this one: first, on the older build, leave an Auto State and a Save State in `header-licensee-01.gb` and in `sgb-packets.gb`, and import `rgbds-dmg.gb` without playing it. Install this build: both played games open on a Game Boy, resume where they were and load their states; `rgbds-dmg.gb` opens on a Game Boy Pocket. With Plus, set one of the played games to Game Boy Color and back to Automatic: it returns to the Game Boy.
- [ ] Without Plus, import your own cartridge dumps of Wendy: Every Witch Way, Shantae, and The Legend of Zelda: Oracle of Seasons and Oracle of Ages, each a release Technical Info shows as Verified. Each boots the Game Boy Advance logo under Automatic and reaches its Game Boy Advance feature: Advance World in Wendy, "GBA Enhanced!" on Shantae's title screen and the Tinkerbat transformation in Bandit Town, the Advance Shop open in Horon Village (Seasons) and in Lynna Village in the past (Ages). Their Preset row reads Nostalgic. Screenshot each game's feature screen in Nostalgic, Accurate and Clean, and the same scene with Model set to Game Boy Color in Nostalgic: Nostalgic on the Game Boy Advance isn't washed out next to the Game Boy Color, nor darker than it. A patched Build made from one of them, and a Build imported into the same Game, also boot the Game Boy Advance logo. Updating from v1.0 with a state left in one of them keeps that game on the Game Boy Color.
- [x] Without Plus, print in a library game and open the preview: Transparent, Light and Dark select, show and export as they do with Plus. Wood, Printer, Game Artwork and Custom stay in the row with a Plus badge, and tapping each, or the empty Custom tile, opens the Plus screen once and leaves the selection as it was. No Plus screen opens on its own while printing, viewing prints or browsing Captures, and Save or Share, Discard, All Prints, Pin and the Printer Log all work.
- [x] With Plus, choose Wood, then take the purchase back as above: the open preview and the next one show and export Transparent, and Wood comes back when Plus is bought or restored. With a saved Custom image and no Plus, touch and hold the Custom tile: Remove Background works and Replace isn't offered.
- [x] Without Plus, Settings > Saves and States > Keep Prints reads 10 with a Plus badge, and each number opens the Plus screen and saves nothing. Pin one print, then print 12 more in one library game: Captures keeps the latest 10 and the pinned one, and the 2 oldest are in Recently Deleted as Cleaned-up Prints and restore from there. With Plus, Keep Prints at 25, 50 and 100 each keeps that many after the next print.
- [x] With Plus and Keep Prints at 100, make 15 prints in a Game, then take the purchase back. Captures still shows all 15 after relaunching, after changing Keep Prints and after a failed Restore Purchases. The next print leaves the latest 10 unpinned prints and every pinned one, and the rest restore from Recently Deleted. Buying again shows Keep Prints at 100.

## Capture device checks

These checks cover the Capture submenu.

- [ ] Take a screenshot in a GB game and a GBC game, in portrait and landscape: each says "Screenshot saved." with no share sheet. Share one, Save to Files and verify a 960 x 864 PNG with the current screen colors and no controls, menu, LCD grid or frame blending. Cancel sharing once, then share again. The game remains paused until Resume; a controller cannot resume under the share sheet.
- [ ] Use Current Frame as Artwork on a library game with no artwork. Close the game and confirm the library tile, list row and Game Details show the whole frame with sharp pixels; relaunch and check it remains. Capture a different frame: Replace asks first, Cancel keeps the old artwork and Replace updates it. Back up and restore the Game to confirm the artwork survives.
- [ ] In a library game, Capture > Take Screenshot reads "Kept in the Game’s Captures". Take one, then Capture > View Captures: the screenshot is there with its Build, and tapping it opens it full size with Share (Save Image and Save to Files), Share at Original Size (a 160 x 144 PNG) and Delete. Pin it, delete another, restore that from Recently Deleted, and filter Captures to Screenshots and back to All Captures.
- [ ] Without Plus, with one pinned print, take screenshots and prints in one Game until there are more than 10 unpinned: Captures keeps the newest 10 of them together plus the pinned print, recordings stay, and the oldest go to Recently Deleted as Cleaned-up Prints or Cleaned-up Screenshots.
- [ ] In Quick Play, Take Screenshot reads "Kept with this Quick Play". Take two, then Add to Library: both are in the new Game's Captures. Make a Library Backup, restore it into another library and the screenshots come back with their pins.
- [ ] Quick Play offers Take Screenshot, leaves out View Captures, and disables Use Current Frame as Artwork with Add to Library to use artwork. Without Plus, both capture actions work for library games. VoiceOver reads their names and the submenu stays readable at the largest text size.

## Automatic artwork device checks

- [ ] Settings opens Library as one page with Backup and Restore, Preferences, Organization, and
  Files groups. After Back Up Library, the first group names the time of the last backup. Artwork contains its import toggle and Find Missing Artwork. Suggest Names,
  Suggest Game Merges, file checking, Recently Deleted and backup/restore still open their tools.
  Resume a kept Quick Play session from Storage: Settings closes and gameplay opens.

- [ ] With Find Artwork on Import off and search or Favorites Only hiding some Games, choose
  Settings > Library > Artwork > Find Missing Artwork. Recognized Games without artwork get
  image proposals across the whole library, including Games whose artwork was removed;
  existing artwork stays. Inspect each image and its source, exclude one, then confirm Use Artwork: only
  accepted proposals are saved, including a removed image accepted again. Remove artwork
  again while its proposal is open: acceptance must keep the new blank choice. Cancel a completed review and a slow lookup: no artwork is
  assigned, temporary previews are discarded, and a later search can retry. Progress, previews
  and acceptance controls are readable with VoiceOver and the largest text size. Change a
  Game's artwork, remove it, or change its Preferred Build while review is open: accepting the
  stale proposal keeps the later choice and reports the skipped change.
- [ ] Import Review's first page shows Artwork after the destination, for recognized and unknown
  ROMs, and its row opens the choices. With automatic artwork on, wait for the proposed
  image and inspect its source; Import saves that image. Replace it from Photos or Files:
  the manual image wins. Remove the proposal: import stays blank without another lookup.
  Change destination or base match during a slow lookup: its late result is discarded. Cancel:
  no Game or artwork is saved. Import before the preview finishes: import does not wait.
- [ ] With Find Artwork on Import on, import a recognized GB and GBC release without choosing
  artwork. Import closes without waiting for the network; the correct regional box art appears
  when available, remains after relaunch, and survives backup/restore. Import an exact duplicate:
  its artwork stays and no lookup starts. Choose Photos/Files artwork in review: it wins.
- [ ] Add a recognized Build to a Game with manual artwork: its image stays. During a slow
  download, choose artwork, then remove it: the download must not put artwork back. Disable
  Find Artwork on Import during a download: its result is discarded. Import in Airplane Mode:
  the ROM remains playable, with the normal placeholder.
- [ ] In a Game's Artwork menu, Check for New Artwork shows any current image and the fetched
  image. Cancel preserves the current one; Use Artwork assigns the preview. Repeat with
  automatic artwork off. For an unknown homebrew image, a missing thumbnail and an unavailable
  service, check the empty/error message and use Photos/Files as usual.
- [ ] Quick Play alone makes no artwork request. Add a recognized ROM from Quick Play to the
  library: lookup starts after promotion and keeps the promoted save. A modified Build with a
  recognized base can show inherited art, including a GBC colorization of a GB game.
- [ ] At the largest Dynamic Type size and with VoiceOver, the Artwork setting, lookup progress,
  current/fetched images, Cancel and Use Artwork stay readable and operable without Plus.

## Icon and app color regression checks

- [ ] Check the Corporatus wordmark in the library toolbar, welcome screen, controller menu
  button and cartridge plaques. Light and Dark colors stay distinct, the controller keeps its
  chosen theme, and the toolbar artwork fits at the largest Dynamic Type size. VoiceOver still
  reads the app name and Game Menu button. The wordmark's pressed effect remains visible.
- [ ] Check the library toolbar, welcome screen, Settings, Plus badge and filled buttons in Light
  and Dark appearance, including the largest Dynamic Type size. Pink actions and navy lettering
  remain readable; filled buttons have white labels, and destructive actions stay red.
- [ ] Check Classic, Dark and Match System on both touch-controller layouts. The body, A/B
  buttons and printed lettering match the app colors; pressed states remain distinct. The
  Playtiles guide stands out from the gray body with a lit top edge and shadow below.
- [ ] In Settings > App Icon, check all six previews and choose each icon. Compare the home-screen
  icon with its preview in Light and Dark, then check Tinted appearance. Each uses the same
  front-facing button, closed oval well and centered A. At home-screen size, the sidewall and
  contact shadow read as one raised button; the well stays clear of every edge. The Default icon remains
  available without Plus.

## Game Boy Camera headless evidence

2026-10-16: Photo! DX from `thisjustin816/gb-photo`, commit
`38c346be573388d9c528b96c16954e8238ddcb74`, was exercised through Press Any's actual
SameBoyBridge and pinned SameBoy 1.0.3 core on Linux. The input was Actions artifact
`12071714447` (`photo-dx`, archive SHA-256
`ea75a203dee02e9f799525809322f447728f8f43ee5aa0b8bd043702809f379c`).
No ROM or save is committed or bundled.

| ROM | MD5 | SHA-256 |
|---|---|---|
| Photo! DX (World).gb | `4741146bc9170ba1b07ec90080e86590` | `2dee3081518cb2fe52f0261631fb5b218d73d0e37cbdf33d4b057f24afe4b4aa` |
| Photo! DX (World).gbc | `a3f42cf6f5bd2387e30c47fa3ac5062e` | `e67deea08c870aeb4bcb2037ef20a10aa1f1e8953979838ed20268f464f09f8b` |

The supplied starter save was copied into disposable memory with an empty, checksummed photo
index. Actual open-source DMG, CGB and AGB boot ROMs were used. Inputs were held for three
frames and released for 90. After 600 startup frames, Start dismissed initial settings repair,
A entered the camera, and 120 more frames settled automatic exposure.

- Ordinary capture on DMG, CGB and AGB: two A presses saved one photo. Changing the eight-bar
  grayscale source changed the preview; Off produced a uniform sensor image. Every stock
  metadata checksum and echo matched, and a new core instance restored the saved image pixels.
- RGB on CGB and AGB: Select, Down four times, A, Down, A, Select, Down, A enabled Color through
  the ROM's menus. A and 1,000 frames completed one group without filter-confirmation input.
  All 43,008 stored channel pixels matched eight RGB color bars, and all three markers shared
  one nonzero group ID. Stock checksums passed. B, Right, A opened the gallery; after 600
  frames all 14,336 image pixels matched the expected eight colors. A fresh core loaded the
  save and reproduced both the stored group and every gallery pixel.
- The synthetic bridge test also changes the live RGB source between red and green, verifies
  the frozen channels, preserves that sequence through a paused display preview, checks reset
  and Off, and refuses stale replies, unsupported versions/channels and nonzero reserved bytes
  without modifying their request bytes. It runs under AddressSanitizer via
  `ASAN_OPTIONS=detect_leaks=0 make test-sameboy-bridge`; LeakSanitizer is disabled only for
  this executor's ptrace restriction.
- Camera policy/sampling and driver tests pass in a Linux harness with manual display
  refreshes (11 tests). The Apple display thread and platform session conformances are
  excluded. The driver retains a held image while no new frame is available and serializes
  explicit clearing after frames already in flight.

This is headless core evidence. It does not establish Apple SDK compilation, iPhone camera
delivery, physical orientation/mirroring, microphone/audio-session behavior, or device lifecycle.
Those checks remain unchecked above.


## Game Boy Printer

- [x] In library play and Quick Play, verify the printer starts connected and print through
  a game's own menus. Disconnect and reconnect from Link Cable in the game menu. Check that the game reports success and View Prints opens the output.
- [x] Print a multi-command image with zero feed margins between sections. Verify one continuous
  slip, followed by a separate slip for the next print with a top margin.
- [x] On a fresh install with Plus, verify Transparent is selected initially; check Light, Dark, Wood, Game Artwork (library play with artwork) and Custom backgrounds, each shown as a preview tile. Compare preview and exported PNGs, including
  transparent corners, paper edges, feed spacing and sharp print pixels.
- [x] Use Save Image and Save to Files. Cancel sharing, switch backgrounds and export again.
  Confirm the exported file is readable after the share sheet closes.
- [x] With low storage, check that a failed share-file write shows an error. A failed preview
  render offers Try Again; retry after storage is available.
- [x] Close the preview with Done and by swiping. Gameplay stays paused, orientation returns to
  the gameplay policy and Resume works.
- [x] Print, disconnect, restart and load a state. Completed slips stay available until closing
  the game; output from another run starts new paper. Closing and reopening clears the feed.
- [x] Save a state while a print is printing, wait, then load it: exactly one print comes out. Print
  again: the printer answers and prints.
- [ ] While receiving and printing, the logo shows the printer working with a spinner. When output
  arrives, tap View directly, without opening the game menu. With a game's multi-part print,
  confirm the logo stays on Receiving/Printing until the last page, then shows Print ready once,
  with page numbers from the second page. Print again while Print ready shows: the new progress
  replaces it. Repeat after pausing and resuming, and in landscape.
- [ ] The logo turns into the activity capsule: while recording it shows the pink A key, a pulsing
  red dot, the time and a red Stop button; Stop ends the recording without opening the menu, and
  tapping the A key or the time opens the menu. Record and print together: the capsule shows the
  recording with +1. Check the classic and dark controllers, portrait and both
  landscape layouts, Reduce Motion, and VoiceOver reading "Game Menu" with the activity and Stop
  Recording as its own control.
- [ ] In Game Boy landscape, the logo sits centered between the picture's frame and the rounded
  corner, a little right of the A and B buttons. Start recording: the capsule widens evenly on both
  sides in one smooth move, past the safe edge to about 24 points from the glass, its right end
  clear of the rounded corner with the camera on either side, its shadow and corners with it, the wordmark fading out first and the
  time and Stop fading in as it settles, with clear space to the frame. Stop: it reads Saving… and
  then Saved with a green check and View in place, without shrinking in between, and after five
  seconds shrinks back to the wordmark in one move. View opens Captures. Repeat on the smallest
  and largest phones, with the camera on either side, and with Reduce Motion, which only fades.
- [x] Generate more than 10 separate prints and confirm the oldest leaves the session feed.
- [ ] Start a recording, then print and save a state while it runs. In portrait and landscape, on
  the Game Boy layout and with Playtiles, the recording banner, the print banner and the
  "State saved." message never cover the game picture, its frame or a control; Stop ends the
  recording, and View on the logo opens the recording in Captures, where Play shows it.
- [ ] Export a recording, close it, and open it again: Play and Export Video start without
  preparing. Start exporting another recording and switch to the Home Screen partway: on return the
  progress bar starts again and the share sheet opens, with no error.
- [ ] Start a recording in a library game, switch to Camera and take a few photos, then return. If
  the game reopens from where it was, the recording banner shows the time so far and the recording
  carries on; after Stop, Captures has one recording covering both parts. With Resume Games set to
  Never, the recording is in Captures ending where the app was left.
- [ ] In a Game's Captures with several recordings and prints, tap Select, mark three, and confirm
  each shows a check while the rest dim and tapping one doesn't open it. Delete asks once with the
  count and kind ("Delete 3 Recordings?" when all are recordings), and they leave the grid and
  appear in Recently Deleted. Select All marks only what the Build menu shows, and VoiceOver reads
  a marked one as selected. Mark two recordings and a print and tap Share: a progress bar with
  Cancel shows while the videos are made, then one share sheet offers all three; Save to Photos
  keeps both videos and the print on the background the print preview last used. Switch to the
  Home Screen partway through and return: the progress starts again and the share sheet opens.
  On the smallest iPhone, Deselect All, Share and Delete fit in the bottom bar.
- [ ] Save to Files a print, a screenshot and a recording from a library Game's Captures, plus a
  screenshot and a print from the game menu: each file is named for the Game, the kind and the
  time it was made (a print or video shared again later keeps its original time). From a Quick
  Play of "my game.gbc" a screenshot reads "my game Screenshot …". Share two prints made in the
  same second together and the second ends in " 2". A Game titled with a slash or colon saves
  under one file, not a folder.

Headless checks cover serial packet decoding, completed output, feed margins, reset and
attachment, queue overflow, library and Quick Play worker forwarding, slip assembly, retention
limits and pixel preservation. A Linux driver harness with manual refreshes also verifies that
a printer error reports once and the next print arrives while frames continue. It excludes
QuartzCore and does not establish iOS presentation, Photos or Files sharing, physical printer
behavior or Apple SDK compilation.


### Quick Play launch timing

- [x] From a running Quick Play game, share another ROM and choose Quick Play. Wait at least
  10 seconds on the close-session prompt before confirming. The new game's first-frame time
  excludes that wait while still measuring ROM loading and startup.
- [x] Cancel the close-session prompt. No new launch or first-frame report occurs.
- [x] Start Quick Play from the file picker and with a copied save. Both report launch time;
  resuming a kept session still shows no first-frame timer.

### Game Boy Advance games

- [ ] Quick Play `TestROMs/roms/gba-buttons.gba` from the file picker and from the share sheet, also
  with Delta installed. The picture is wide, sharp and runs at full speed.
- [ ] In portrait the controls look like an open Game Boy Advance SP, and in both landscape
  orientations like a Game Boy Advance, in Classic and Dark. Index fingers reach L and R in landscape
  with the thumbs on the D-pad and A.
- [ ] In portrait, open a Game Boy Color game and then a GBA game: the D-pad, A and B feel the same
  size and stay under the thumbs at the same height.
- [ ] Import your own dump of a GBA cartridge: Import Review shows its No-Intro name, Technical Info
  shows Verified, and box art is offered. Apply a patch to it: the result shows Modified.
- [ ] Set Controller Layout to Playtiles in the Game Boy Advance settings. In portrait, L and R sit on
  the guide just above the controller, and holding either while pressing its buttons works. In
  landscape with two tiles, neither covers L or R, and index fingers reach them.
- [ ] Press every on-screen button in portrait and both landscape orientations. Each lights its
  label; L plays a tone on the left, R on the right and A on both, without crackling.
- [ ] Press A a few times to raise the counter, close with Keep for Later, quit the app and choose
  Keep Playing: the counter and picture carry on. Close again with Add to Library: the library's
  copy opens on the same counter and picture.
- [ ] Import `gba-buttons.gba` from Import Files. Import Review offers no Game Boy game to add it to,
  and Technical Info shows its header. Play it: save a state, raise the counter, load the state and
  the counter is back. Restart keeps the counter and adds one boot. Quit the app and open it again:
  it resumes where it was.
- [ ] Open the game's Settings, from the library and while playing: there's no Model,
  Button Bounce, audio filter, Skip Boot Logo or camera, and Controller Layout offers Game Boy Advance
  and Playtiles. App Settings has a Game Boy Advance page, and a display filter
  chosen there applies to this game and not to a Game Boy game.
- [ ] Pause `gba-buttons.gba` and open Settings: Nostalgic, Accurate and Clean each look different.
  With Plus, each choice under Customize > Color Correction changes the paused picture at once, Clean
  with Original shows plain colors, and a screenshot matches the game. Without Plus the row opens the
  Plus screen.
- [ ] Load a state from the menu while paused: the picture changes to the loaded one before Resume.
- [ ] Open States for a GBA game: its pictures are wide and not squashed, and the names line up.
- [ ] Play `TestROMs/roms/gba-light.gba`: the game menu has Sunlight, at 50%. Full Sun moves the square
  right and lowers the reading to 50, Dark moves it left and raises it to 233, and the choice is still
  there after closing and reopening the game. `gba-buttons.gba` has no Sunlight. With your own Boktai
  game, the sun gauge follows the level.
- [ ] Play `TestROMs/roms/gba-clock.gba`: it shows the phone's date and time. Press A a few times,
  close the game and open it again: Boots goes up by one and the A count is kept. Background the app
  for a minute and return: the time is right.
- [ ] Patch your own copy of Pokémon Emerald and play it: it doesn't report a dry battery or a save
  error, an in-game save survives closing the game, and an exported save opens in another emulator.
- [ ] With Plus and Model set to Super Game Boy 2 in App Settings, the game still runs as a Game Boy
  Advance game.
- [ ] Start Recording in `gba-buttons.gba`, hold L, R and A in turn, then stop. In Captures the
  recording's picture is wide, and Play and Export Video show it sharp at full speed with the tone
  on the left, the right and both. Repeat with Start Recording from Earlier, and with a busy game
  of your own: the game keeps its speed and sound while recording.
- [ ] Play `TestROMs/roms/gba-tilt.gba`: the square rolls toward whichever edge of the screen goes
  down, in portrait and both landscape orientations, and Recenter Tilt puts it back in the middle.
- [ ] Play `TestROMs/roms/gba-turn.gba`: turning the phone clockwise like a steering wheel moves the
  square right and the other way moves it left, in every orientation, and it returns to the middle
  when the phone is still. The game menu has no Recenter Tilt. Holding A rumbles the phone, B
  rumbles it more softly, and with a controller that rumbles, the controller does instead.
- [ ] Share a UPS patch from Files for a GBA ROM in the library: Open Patch preselects the Game and
  its Build, and the patched Build plays. Against another ROM, it warns with both sizes and CRC32s.
- [ ] Add a cheat to your own GBA game from the game menu, with codes for its exact version: it
  works from the next frame, stops when switched off, and a line in another format is named.
- [ ] With a controller, the left and right shoulders are L and R, and either one resumes a paused
  game without reaching it.
- [ ] A Game Boy game still shows no L or R, and its shoulders do nothing.

### Link cable between two iPhones

Both iPhones need the same build. Use copies of your saves.

- [ ] With `gbdk450-link.gbc` open on both, choose Link Cable > Nearby iPhone… on one and hold the
  tops together. iOS offers Link Cable, the other person accepts, and both capsules read Linked.
  Repeat with the other iPhone in the library: it asks for a game and links once one opens. Repeat
  with two people who aren't in each other's contacts, and with internet off on both.
- [ ] After linking by bump, the SharePlay indicator goes away on both iPhones.
- [ ] Open the sheet on both instead. iOS asks once for local network access, each lists the other's
  code, and choosing it asks the other person. Don't Link says so on the first iPhone. Refusing local
  network access says so, and Open Settings opens the app's page. After turning it on there, the
  sheet lists iPhones again.
- [ ] Leave the sheet open on one iPhone alone: after 15 seconds it says what to check. Open it on
  the other with a game of the other kind: that iPhone is listed, says why and can't be chosen.
- [ ] Repeat on one Wi-Fi network, on none with Wi-Fi on, and with a Bluetooth controller and
  headphones connected.
- [ ] Press START in `gbdk450-link.gbc` on both: the transfer count rises and errors stay at 0. Do
  the same with `gba-link.gba`, and let `gbdk450-trade.gbc` run for 10 minutes on both.
- [ ] Trade and then finish a battle between two Pokémon Emerald saves. The games keep their speed
  and sound, and both saves show the trade when each game is opened on its own. Repeat with a Game Boy
  generation.
- [ ] Play 10 minutes linked with a Game Boy Advance game on the minimum QA device: no dropped
  frames or crackling, and no more heat than playing alone.
- [ ] Open the game menu on one iPhone for a minute: the other reads Waiting… and carries on when
  that game resumes. Do the same with the first iPhone locked.
- [ ] Unplug on one iPhone: the other says so and plays on, and its logo reads Unplugged until its game menu
  has been open. Turn Wi-Fi off on one, then walk out of
  range: both say the link was lost and play on.
- [ ] Unplug in the middle of a trade: each save opens and holds either its own Pokémon or the
  other's, the same as after pulling a real cable.

- [ ] Link two copies of `ir-link.gbc` and press A on each in turn, 20 times: both screens turn green
  every time. With a game that has Mystery Gift on each iPhone, start it on both, and each receives a
  gift. Leave Mystery Gift, then trade over the cable without linking again.

### Link cable on one iPhone

- [ ] Play `TestROMs/roms/gbdk450-link.gbc` and choose Link Cable > Another Game on This iPhone…
  in the game menu. The open Save
  Profile can't be picked; New Save Profile links the game to itself and the capsule reads Game 1.
  Press START: the transfer count rises and errors stay at 0. Hold a D-pad direction and tap Switch:
  Game 2 shows what Game 1 sent. Repeat with `gba-link.gba`.
- [ ] Tap Switch many times in a row, in portrait and both landscape orientations, on both layouts
  and with a controller. The new game appears without a long black screen or a pop in the sound, and
  its buttons work at once. Neither the capsule nor its button covers the picture or a control.
- [ ] Switch and Unplug from the game menu, both with the menu's closing animation, don't crash.
- [ ] Play 10 minutes linked with `gba-link.gba` on the minimum QA device: full speed, no crackling,
  and no more heat than one Game Boy Advance game by touch. Fast Forward speeds both games up.
- [ ] While linked, States says to unplug, Capture has no recording, and there's no Game Boy Printer.
- [ ] With two of your own Pokémon games of one generation, each on a copy of its save, trade and
  battle, using Switch for each side. Save both in the game, Unplug, and open each on its own: both
  saves show the trade. Do the same with a Game Boy Advance pair.
- [ ] While linked, background the app for a minute and return: both games carry on. Background it,
  end it from the app switcher and open it: the first game opens alone with its latest in-game save.
- [ ] Close Game while linked, then open each game: each resumes where it was, with its own save.
- [ ] Turn the iPhone's free space down until saves fail, then Unplug: the message says the games
  are still linked, and play can go on.


### Printer backgrounds

These checks need Plus. The Press Any Plus device checks cover the backgrounds without it.

- [x] Choose the bundled Wood background offline and verify the photograph and credit in Settings.
- [x] With no custom image, the last tile is an empty dashed Custom tile. Tap it and choose From
  Photos… and From Files…: each opens its picker over the preview, and the imported image fills the
  Custom tile and is selected. There is no separate Add tile. Touch and hold Custom: Replace from Photos…
  and Replace from Files… open their pickers.
  Import a custom image from Photos, then Files. Cancel each picker and verify the previous
  background remains available. Export Custom and confirm the image fills the area behind paper.
- [x] Choose Custom, then close and reopen the preview, print in another game and relaunch the app:
  Custom is still selected. Choose Game Artwork, then print in Quick Play: Transparent shows, and
  Game Artwork returns in a library game with artwork. Remove Custom while selected: Transparent
  is selected.
- [x] Try an invalid image and an oversized file. The import shows an error and keeps the previous
  saved image. Check portrait/landscape images, orientation metadata and transparent PNG input.

## Gameplay presets and display filters

Run on a physical iPhone at normal brightness, in portrait and landscape, with Integer and Fill.
Record the phone, iOS version, commit and lighting.

- [ ] On a fresh install, Game Boy and Game Boy Color settings show Nostalgic, not Custom, and a
  game plays with the Pixel Grid and Blend. Without Plus, Nostalgic, Accurate and Clean can each
  be chosen and change the open game at once; Screen Colors palettes can be chosen and stay when
  a preset changes.
- [ ] With Plus, on each Model choose each preset and check Customize against the table in
  docs/product.md (Picture). Change one value: the preset reads Custom. Change it back: the preset
  returns.
- [ ] Set a Game's Model to Super Game Boy with Nostalgic inherited from the system: the Game still
  inherits (Customize shows From Game Boy settings or Default) and plays with Curved
  Scanlines. Choose Accurate on the Game, then set its Model to Game Boy Color: the Game shows
  Accurate for the Game Boy Color.
- [ ] Super Game Boy, Accurate: CRT 240p is visibly curved, with dark gaps between lines, a slot
  mask, slightly soft edges and a faint glow; one-pixel outlines stay dark, text stays readable,
  and the mask shows no shimmer or moiré. Game Boy Player, Accurate: CRT 480p curves less but
  still visibly, with rounded corners, finer lines, a fine aperture grille and crisper edges.
  Moving content on either shows no combing.
- [ ] Super Game Boy, Nostalgic: Curved Scanlines curve a little less than CRT 240p, with small
  rounded corners, no mask or glow, and pixel edges as crisp as the Pixel Grid's. Game Boy
  Player, Nostalgic: Slightly Curved Scanlines curve less again, less than CRT 480p, and still
  visibly. Under Customize, Scanlines is flat with square corners.
- [ ] Each treatment is distinguishable from Off at a glance, without side-by-side pixel
  inspection, on a physical iPhone.
- [ ] A Game Boy Advance on Nostalgic shows the backlit SP colors with the grid; on Accurate it is
  darker with SameBoy's LCD.
- [ ] A Game Boy game on Accurate with Screen Colors left at its default: the screen is BGB's
  measured green, brighter than a lit Game Boy but clearly lower in contrast than Nostalgic, with
  each pixel a square and lighter, yellower gaps between them, visible in dark areas and gone
  without shimmer when the picture is small. Set Model to Game Boy Pocket: the screen turns the
  Pocket's paler, brighter gray-green with thinner gaps. Choose Teal (Light) or Black & White:
  the palette keeps its colors with the same softened contrast. Preset menu options each show
  their description under the name, and the Preset row shows the chosen one's.
- [ ] A Game Boy Color game on Nostalgic shows bright, gentle colors with true black (Soft); in
  Customize > Color Correction, Modern Accurate is visibly more saturated, and Soft's line reads
  "Modern Accurate made softer, like a bright modern backlit screen". A screenshot, a share,
  artwork set from the frame, the library thumbnail and a save state preview made on Nostalgic
  show Soft's colors, not Modern Accurate's. On Accurate the game is paler, with lighter blacks
  (Reduce Contrast), through the Game Boy Color LCD's subpixels.
- [ ] Start a game with Button Bounce on, choose Clean in its settings, then Accurate: bounce
  changes without restarting, in library play and Quick Play.
- [ ] Play 10 minutes each with CRT 240p and with Pixel Grid on the minimum QA device: full speed,
  and no more heat than Off by touch. With Low Power Mode on, CRT glow disappears and returns when
  it's turned off.
- [ ] Look at the `device-display-*` attachments of `LCDFilterTests.testDisplayReferenceCaptures`
  from the CI run (artifact `app-test-results`) for readable text, glow and edges, and at the
  `device-display-crt240p-sharpness-comparison` attachment of
  `testCRT240pSharpnessComparisonCapture` to choose CRT 240p's sharpness. The
  `device-display-monochromeLCD-accurate-dmg` and `-mgb` attachments of
  `testMonochromeLCDReferenceCaptures` show Accurate on a Game Boy and a Pocket in their own
  palettes.
- [ ] In an open Game Boy game's Settings > Screen Colors, open **All Game Boy Color Palettes**, search 17 and
  then Mole Mania: both choose Olive & Orange, and the game behind the sheet changes at once. Choose
  Number 10: the row reads Number 10. Make a **New Palette**: it starts from those colors, the scene
  follows each color picked, and saving selects it and recolors the game. Edit it with the pencil,
  then delete it: it asks first, and the game returns to the inherited colors. VoiceOver names each color well by its
  layer and shade.
- [ ] Link two copies of `ir-link.gbc` on one iPhone and press A: both screens turn green, seen with
  Switch. Unplug and press A again: red. With two games that have Mystery Gift, start it in one,
  Switch, start it in the other, and both receive a gift.
- [ ] Open `knock.gbc`: A and B turn green, and the D-pad, START and SELECT turn indigo, under one glint of light with one
  tap. Close it and resume: the colors come back the same way. Turn on Reduce Motion: they fade in without the
  glint. In Light and Dark and in every Controller Layout, the names on and beside the buttons are easy to read.
