// What a page can set on the player, checked and with defaults filled in.

/** The app's Color Correction choices, numbered as SBColorCorrection. "default" and "none" are GB
 *  Studio's two values. */
const COLOR_CORRECTIONS = {
  none: 0, original: 0, accurate: 1, balanced: 2, default: 2, boostContrast: 3, reduceContrast: 4, lowContrast: 5, soft: 6,
};

/** The app's screen palettes for Game Boy games, numbered as SBDMGPalette. */
const PALETTES = [
  "grey", "green", "pocket", "light", "up", "upA", "upB", "down", "downA", "downB", "left", "leftA", "leftB", "right",
  "rightA", "rightB",
];

/** The app's Clean and Nostalgic presets, as far as a web page can follow them. */
const LOOKS = {
  clean: { colorCorrection: "none", grid: false, blend: false },
  nostalgic: { colorCorrection: "soft", grid: true, blend: true },
};

const choose = (table, name, option) => {
  if (Object.hasOwn(table, name)) return table[name];
  throw new Error(`"${name}" isn't a ${option}. Choose one of: ${Object.keys(table).join(", ")}.`);
};

/** Combines the page's options with those in the file `config` names, such as GB Studio's gbstudio.json.
 *  The page's win. */
export async function readOptions(options) {
  let file = {};
  if (options.config) {
    const response = await fetch(options.config);
    if (!response.ok) throw new Error(`Couldn't load ${options.config}.`);
    file = await response.json();
  }
  const merged = { title: file.project?.name, ...file, ...options };
  if (!merged.rom) throw new Error("Set the rom option to the game's file.");
  const look = choose(LOOKS, merged.look ?? "clean", "look");
  return {
    rom: merged.rom,
    title: merged.title || document.title,
    saveKey: merged.saveKey,
    importSaves: merged.importSaves ?? [],
    keys: merged.customControls,
    leave: merged.leave,
    keysFrom: merged.keysFrom ?? "player",
    theme: merged.theme ?? "auto",
    grid: look.grid,
    blend: look.blend,
    colorCorrection: choose(COLOR_CORRECTIONS, merged.colorCorrection ?? look.colorCorrection, "colorCorrection"),
    palette: choose(Object.fromEntries(PALETTES.map((name, index) => [name, index])), merged.palette ?? "pocket", "palette"),
  };
}
