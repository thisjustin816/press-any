// The compiled emulator behind plain JavaScript values.
import createModule from "./emulator.js";

export class EmulatorCore {
  static async create() {
    // SameBoy logs what a game does wrong, which means nothing to whoever is playing it.
    const quiet = () => {};
    return new EmulatorCore(await createModule({ print: quiet, printErr: quiet }));
  }

  constructor(module) {
    this.module = module;
  }

  /** Loads a game and returns whether it could be read. Call `start` next. */
  load(rom, { colorCorrection, palette, blend }) {
    this.hasClock = rom[0x147] === 0x0f || rom[0x147] === 0x10;
    return Boolean(this.copyIn(rom, (at) => this.module._web_load(at, rom.length, colorCorrection, palette, blend)));
  }

  /** Starts the loaded game with `save`, if there is one. */
  start(save) {
    const bytes = save ?? new Uint8Array();
    this.copyIn(bytes, (at) => this.module._web_start(at, bytes.length));
  }

  copyIn(bytes, use) {
    const at = this.module._malloc(bytes.length || 1);
    this.module.HEAPU8.set(bytes, at);
    const result = use(at);
    this.module._free(at);
    return result;
  }

  setButtons(bits) {
    this.module._web_input(bits);
  }

  /** Runs one frame and returns how many milliseconds of the game it covered. */
  runFrame() {
    return this.module._web_run_frame();
  }

  /** The last frame as RGBA bytes, valid until the next one runs. */
  get pixels() {
    const at = this.module._web_pixels();
    return this.module.HEAPU8.subarray(at, at + 160 * 144 * 4);
  }

  /** A copy of the last frame's sound: signed 16-bit left and right samples at 48 kHz. */
  takeSound() {
    const at = this.module._web_audio() / 2;
    return this.module.HEAP16.slice(at, at + this.module._web_audio_count() * 2);
  }

  takeRumble() {
    return this.module._web_rumble();
  }

  /** The colors the game has given the controls since the last call, or null. */
  takeColors() {
    const at = this.module._web_new_colors();
    return at ? { buttons: [...this.module.HEAPU8.subarray(at, at + 3)], pad: [...this.module.HEAPU8.subarray(at + 3, at + 6)] } : null;
  }

  get saveSize() {
    return this.module._web_battery_size();
  }

  /** The cartridge RAM's part of a save, without the clock some cartridges add. */
  get saveMemorySize() {
    return this.saveSize - (this.hasClock ? 48 : 0);
  }

  /** Reads the save out of the game, and sets `saveChanged` if its memory changed since the last
   *  read. Whoever stores the save clears that. */
  updateSave() {
    if (this.module._web_read_battery()) this.saveChanged = true;
  }

  /** The save as of the last `updateSave`. */
  get save() {
    const at = this.module._web_battery();
    return this.module.HEAPU8.slice(at, at + this.saveSize);
  }
}
