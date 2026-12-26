// The page that plays a ROM from the visitor's own files. The player itself opens only the ROM its page
// gives it, so a page for one game leaves this folder out.
import { PressAnyPlayer } from "./press-any/player.js";
import { WORDMARK } from "./press-any/wordmark.js";

const find = (selector) => document.querySelector(selector);
const chooser = find("main");
const file = find("#file");
const problem = find("#problem");

const logo = find("h1 svg");
logo.setAttribute("viewBox", `0 0 ${WORDMARK.width} ${WORDMARK.height}`);
logo.innerHTML = `<path class="ink" fill-rule="evenodd" d="${WORDMARK.ink}"/><path class="accent" fill-rule="evenodd" d="${WORDMARK.accent}"/>`;

// The picker shows every file, since iPhones can gray out ones an `accept` list of extensions names.
find("#open").addEventListener("click", () => file.click());
file.addEventListener("change", () => {
  const [chosen] = file.files;
  file.value = "";
  if (chosen) open(chosen);
});
// A file dropped during a game would otherwise take its place on the page.
addEventListener("dragover", (event) => event.preventDefault());
addEventListener("drop", (event) => {
  event.preventDefault();
  const [dropped] = event.dataTransfer.files;
  if (dropped && !chooser.hidden) open(dropped);
});

async function open(chosen) {
  problem.textContent = "";
  const game = document.createElement("div");
  game.id = "game";
  try {
    const rom = new Uint8Array(await chosen.arrayBuffer());
    checkGame(rom);
    const saveKey = await fingerprint(rom);
    chooser.hidden = true;
    document.body.append(game);
    const player = await PressAnyPlayer.mount(game, {
      rom,
      title: chosen.name.replace(/\.[^.]*$/, ""),
      // Many games share a header title, so each ROM's save goes under its own contents.
      saveKey,
      keysFrom: "page",
      leave: {
        label: "Open Another Game",
        action: () => {
          player.unmount();
          game.remove();
          chooser.hidden = false;
          find("#open").focus();
        },
      },
    });
  } catch (error) {
    game.remove();
    chooser.hidden = false;
    problem.textContent = error.message;
  }
}

/** Says what's wrong with a file the console's own startup check would refuse. */
function checkGame(rom) {
  if (rom[0] === 0x50 && rom[1] === 0x4b) throw new Error("That's a ZIP file. Unzip it, then open the game inside.");
  const sum = rom.subarray(0x134, 0x14d).reduce((total, byte) => (total - byte - 1) & 0xff, 0);
  if (rom.length < 0x150 || rom[0x14d] !== sum) throw new Error("That file isn't a Game Boy or Game Boy Color game.");
}

async function fingerprint(rom) {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", rom));
  return [...digest.subarray(0, 8)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}
