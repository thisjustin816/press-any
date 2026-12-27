# Press Any web player

Plays a Game Boy or Game Boy Color game in a web page, with the emulator and the touch controls of
[Press Any](https://apps.apple.com/app/id6819330326) for iPhone. Use it for an itch.io page, your
own site, or GB Studio's web export.

- Touch controls laid out like a Game Boy in portrait and a Game Boy Advance in landscape, in light
  and dark.
- Controls that take a game's own colors, for a game that sends them.
- Keyboard and game controllers, with rumble where the browser has it.
- Battery saves kept in the browser, with Download Save and Open Save for `.sav` files.
- A menu with full screen, sound, and restart. The Press Any button opens it, and so does Escape.
- Every file it needs is in the ZIP, and it loads nothing from other sites.

It needs Safari 16, Chrome 99, or Firefox 112, or a later version of one.

The build makes two versions. The one in the ZIPs plays the single ROM its page names, and visitors
can't open another. The [website](#the-website) plays a ROM from the visitor's own files.

## Any game

1. Unpack `press-any-web-player-<version>.zip`.
2. Put your ROM next to `index.html`.
3. In `index.html`, set `rom` to the ROM's file name and `<title>` to your game's name.

To change the game later, replace the ROM. Nothing needs building again.

Browsers don't run the player from a file on your disk, so try it through a local web server, such
as `python3 -m http.server` in that folder, then open `http://localhost:8000`.

### itch.io

ZIP the folder's contents, so that `index.html` is at the top of the ZIP. Upload it to an HTML
project with **This file will be played in the browser** checked, and turn on **Mobile friendly** so
phones get the whole screen. 640 × 576 pixels shows the picture at four times its size. Leave
itch.io's own full screen button off, since the player's menu has one.

### Your own page

The page that holds `press-any/` can put a player in any element. Give the element a size:

```html
<div id="game" style="width: 640px; height: 576px"></div>
<script type="module">
  import { PressAnyPlayer } from "./press-any/player.js";
  PressAnyPlayer.mount(document.getElementById("game"), { rom: "game.gbc", title: "My Game" });
</script>
```

Serve it over https. On other pages, browsers leave out the kind of sound output the player uses,
and the game plays silently. In an `<iframe>`, add `allow="autoplay; fullscreen; gamepad"`.

## GB Studio

GB Studio 4.3.2 or later can export with this player:

1. Unpack `press-any-gb-studio-plugin-<version>.zip` into your project's `plugins` folder.
2. In **Settings**, under **Web Export Settings**, set **Web Template** to **Press Any**.
3. Export for web as usual.

The template follows the project's name, controls, color correction, background color, and custom
HTML head.

GB Studio's player keeps every game's save under one name, `extram`. The template looks there the
first time, so players who come back to the same address keep their progress. That includes a new
upload to the same itch.io page. If you had changed that name, change it in the template's
`importSaves` too. The old save stays where it is. A GB Studio game still refuses a save made by a
different build of itself, whichever player it runs in.

GB Studio's player rewinds with Backspace, switches palettes with `[` and `]`, and can show a
Super Game Boy border. This one doesn't.

## Colors for the controls

A game can put the touch controls in its own colors, as in the app.
[App detection](https://github.com/thisjustin816/press-any/blob/main/docs/app-detection.md) has the
code to add to it. A game that sends no colors keeps the usual ones.

The player answers a game as the app version it's built from, 1.2.0. The app itself doesn't answer
in that version, so a game can tell the two apart.

## Options

`PressAnyPlayer.mount(element, options)` returns a promise that resolves to the player when the game
is ready.

| Option | Default | What it does |
|---|---|---|
| `rom` | | The ROM's address, or its bytes. The only required option |
| `title` | The page's title | Shown before the game starts, and used to name downloaded saves |
| `keysFrom` | `"player"` | `"page"` takes keys wherever the focus is, for a page that is only the game. `"player"` takes them after a click on the player |
| `look` | `"clean"` | `"clean"` shows plain colors and sharp pixels. `"nostalgic"` softens the colors, blends frames, and adds a faint pixel grid |
| `colorCorrection` | From `look` | For Game Boy Color games: `"none"`, `"accurate"`, `"balanced"`, `"boostContrast"`, `"reduceContrast"`, `"lowContrast"`, or `"soft"`. GB Studio's `"default"` is `"balanced"` |
| `palette` | `"pocket"` | For Game Boy games: `"grey"`, `"green"`, `"pocket"`, `"light"`, or one of the Game Boy Color's own, named by the buttons that choose it: `"up"`, `"upA"`, `"upB"`, and so on for `down`, `left`, and `right` |
| `theme` | `"auto"` | The controls' colors: `"light"`, `"dark"`, or `"auto"` to follow the device |
| `customControls` | The keys below | Keys for each button, such as `{ a: ["z", "Alt"] }`, by their `KeyboardEvent.key` names |
| `saveKey` | The title in the ROM's header | The name the save is kept under. Set it when two games on one site share a header title |
| `importSaves` | None | `localStorage` names where another player kept this game's save as a JSON list of bytes. Read only when this player has no save yet |
| `leave` | None | Adds a button to the menu, for a page with somewhere else to go: `{ label: "Back", action: () => {} }`. The player pauses first |
| `config` | None | The address of a JSON file with any of these options, such as GB Studio's `gbstudio.json`. The page's own options win |

`player.unmount()` stops the game, keeps its save, and takes the player off the page.

| Button | Keys |
|---|---|
| D-pad | Arrow keys, or W A S D |
| A | Z, J, or Alt |
| B | X, K, or Control |
| Start | Enter |
| Select | Shift |

## Saves

A save is kept in the browser's `localStorage`, as base64 of a plain `.sav` file, about a second
after the game writes it and whenever the page is hidden. It belongs to that browser and that site's
address, so clearing the browser's data removes it. Safari also clears it after
[seven days of use](https://webkit.org/tracking-prevention/) without a tap or key press on the site.
Download Save keeps a copy. Private windows and some embedded pages don't keep saves, and the player
says so when that happens.

## Sound

Browsers allow sound only after a click, a tap, or a key press. When it isn't allowed yet, the
player shows the title and waits for one, so the game's opening music isn't missed.

## The website

`build.sh` puts the website in `WebPlayer/build/press-any-site`: the player and a page, from
`WebPlayer/site`, that opens a `.gb` or `.gbc` file the visitor picks or drops on it. It has no games
in it, and the ROM never leaves the browser. Each ROM's save is kept apart from the others', even when
two share a header title.

The [Web player workflow](https://github.com/thisjustin816/press-any/actions/workflows/web-player.yml)
puts it on GitHub Pages, when run on `main` with **Publish the website** checked. That needs the
repository's Pages source set to **GitHub Actions** in **Settings > Pages**.

## Building

`WebPlayer/build.sh` makes both ZIPs in `WebPlayer/dist`. It needs
[Emscripten](https://emscripten.org) 7.0.5, RGBDS 0.9 or later, Python 3, and `zip`. SameBoy
and the app's bridge to it come from the app version that `APP_COMMIT` names, so the player's
emulator changes only when that file does.

The tests play the build in Chromium with the ROMs in `TestROMs/`. `BROWSER=webkit` runs them in the
engine iPhones use, once `playwright install` has it:

```bash
cd WebPlayer
npm install --no-save playwright && npx playwright install chromium
node --test tests/player.test.js
```

## Releasing

1. Set the new version in `VERSION`, and add its section to `CHANGELOG.md`. `release-notes.sh` prints
   the notes the release will have.
2. Merge that into `main`.
3. Run the [Web player workflow](https://github.com/thisjustin816/press-any/actions/workflows/web-player.yml)
   on `main` with the version in **release**.

The workflow tests the build, tags the commit `web-player-v<version>`, and publishes both ZIPs and
their SHA-256 sums. The app's release stays the latest one. A version is released only once.

## Licenses

The player is under the repository's [Apache License 2.0](https://github.com/thisjustin816/press-any/blob/main/LICENSE). `press-any/licenses.txt`, in
both ZIPs, has that and the licenses of what it includes: SameBoy, the logo's lettering, and
Emscripten's runtime. Keep that file with the player. The Press Any name and logo identify this
player, and the license doesn't cover other uses of them.
