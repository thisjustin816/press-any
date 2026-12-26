// Press Any's web player. README.md lists the options.
import { drawController } from "./controller.js";
import { EmulatorCore } from "./emulator-core.js";
import { Keyboard, readGamepads, rumble, toBits } from "./input.js";
import { buttonsAt, fitPicture, hasRoomForControls, makeLayout } from "./layout.js";
import { readOptions } from "./options.js";
import { Saves } from "./saves.js";
import { Screen } from "./screen.js";
import { Sound } from "./sound.js";
import { STYLES } from "./styles.js";
import { WORDMARK } from "./wordmark.js";

const APP_URL = "https://apps.apple.com/app/id6819330326";
const SAVE_CHECK_MS = 1000;
const LOGO_SHOWN_MS = 2500;
/** After a stall longer than this many frames, the game carries on instead of racing to catch up. */
const MAXIMUM_LAG_FRAMES = 4;
/** A game's colors fade in under a glint of light, as in the app. */
const FADE_MS = 350;
const GLINT_MS = 900;

const LOGO = `
  <svg viewBox="0 0 ${WORDMARK.width} ${WORDMARK.height + 1}" aria-hidden="true">
    <defs>
      <clipPath id="letters"><path d="${WORDMARK.ink}${WORDMARK.accent}" clip-rule="evenodd"/></clipPath>
      <g id="ink"><path d="${WORDMARK.ink}" fill-rule="evenodd"/></g>
      <g id="accent"><path d="${WORDMARK.accent}" fill-rule="evenodd"/></g>
    </defs>
    <g class="lit" transform="translate(0 1.4)"><use href="#ink"/><use href="#accent"/></g>
    <g class="recess"><use href="#ink"/><use class="recess-accent" href="#accent"/></g>
    <g clip-path="url(#letters)"><g transform="translate(0 1.4)"><use class="ink" href="#ink"/><use class="accent" href="#accent"/></g></g>
  </svg>`;

const PAGE = `
  <style>${STYLES}</style>
  <div class="stage" part="stage">
    <canvas class="controller"></canvas>
    <canvas class="picture"></canvas>
    <button class="logo" type="button" aria-label="Game Menu" aria-haspopup="dialog">${LOGO}</button>
    <div class="cover"><p class="title"></p><p class="prompt">Loading</p></div>
    <p class="notice" role="status" hidden></p>
    <div class="menu" role="dialog" aria-label="Game Menu" hidden>
      <div class="sheet">
        <button type="button" data-action="resume">Resume</button>
        <button type="button" data-action="fullScreen">Full Screen</button>
        <button type="button" data-action="sound">Turn Sound Off</button>
        <button type="button" data-action="download">Download Save</button>
        <button type="button" data-action="open">Open Save</button>
        <button type="button" data-action="restart">Restart</button>
        <p class="about"><a href="${APP_URL}" target="_blank" rel="noopener">Press Any for iPhone</a>
          <a class="licenses" target="_blank" rel="noopener">Licenses</a></p>
      </div>
      <div class="sheet confirm" hidden>
        <p></p>
        <button type="button" data-action="confirm"></button>
        <button type="button" data-action="cancel">Cancel</button>
      </div>
    </div>
    <input class="file" type="file" hidden>
    <div class="safe-area"></div>
  </div>`;

export class PressAnyPlayer {
  /** Fills `host` with a player. Resolves once the game is ready, or rejects after showing the player
   *  what went wrong. */
  static async mount(host, options) {
    const player = new PressAnyPlayer(host);
    try {
      await player.load(await readOptions(options));
    } catch (error) {
      player.showProblem(error);
      throw error;
    }
    return player;
  }

  constructor(host) {
    this.host = host;
    this.root = host.shadowRoot ?? host.attachShadow({ mode: "open" });
    this.root.innerHTML = PAGE;
    this.find = (selector) => this.root.querySelector(selector);
    this.stage = this.find(".stage");
    this.controller = this.find(".controller");
    this.logo = this.find(".logo");
    this.cover = this.find(".cover");
    this.menu = this.find(".menu");
    this.confirm = this.find(".confirm");
    this.notice = this.find(".notice");
    this.file = this.find(".file");
    this.find(".licenses").href = new URL("licenses.txt", import.meta.url);
    this.touches = new Map();
    this.held = {};
    this.usesTouch = matchMedia("(pointer: coarse)").matches;
    this.darkMode = matchMedia("(prefers-color-scheme: dark)");
    this.reducedMotion = matchMedia("(prefers-reduced-motion: reduce)");
    this.theme = "auto";
    this.owed = 0;
    this.running = false;
  }

  async load(options) {
    this.options = options;
    this.theme = options.theme;
    this.find(".title").textContent = options.title;
    this.sound = new Sound();
    this.keyboard = new Keyboard(options.keys);
    this.screen = new Screen(this.find(".picture"), options);
    this.observer = new ResizeObserver(() => this.arrange());
    this.observer.observe(this.stage);
    this.arrange();

    const [rom, core] = await Promise.all([fetchGame(options.rom), EmulatorCore.create(), this.sound.load()]);
    this.rom = rom;
    this.core = core;
    if (!core.load(rom, options)) throw new Error("This file isn't a Game Boy game.");
    this.saves = new Saves(options.saveKey ?? gameTitle(rom) ?? options.title, options.importSaves);
    core.start(core.saveSize ? this.saves.read(core.saveSize) : null);
    const noSave = !core.saveSize;
    this.find("[data-action=download]").hidden = noSave;
    this.find("[data-action=open]").hidden = noSave;
    this.find("[data-action=fullScreen]").hidden = !canFillScreen(this.host);
    if (options.leave) this.addLeaveButton(options.leave.label);

    this.listen();
    if (this.sound.isAllowed) this.begin();
    else {
      const anyKey = options.keysFrom === "page" ? "Press any key" : "Click to start";
      this.find(".prompt").textContent = this.usesTouch ? "Tap to start" : anyKey;
      this.watchForStart();
    }
  }

  /** Controllers have no press event to listen for, and a browser can take a moment to allow sound. */
  watchForStart() {
    if (this.started || this.listeners.signal.aborted) return;
    if (this.sound.isAllowed || Object.keys(readGamepads()).length) this.begin();
    else requestAnimationFrame(() => this.watchForStart());
  }

  /** Starts play, from an input event where the browser needs one to allow sound. */
  begin() {
    if (this.started || !this.core) return;
    this.started = true;
    this.cover.hidden = true;
    this.resume();
  }

  resume() {
    if (this.running || !this.started || !this.menu.hidden || document.hidden) return;
    this.running = true;
    this.lastRefresh = undefined;
    this.sound.resume();
    this.refreshes = requestAnimationFrame((now) => this.refresh(now));
    this.saveChecks = setInterval(() => this.keepSave(), SAVE_CHECK_MS);
  }

  pause() {
    if (!this.running) return;
    this.running = false;
    cancelAnimationFrame(this.refreshes);
    clearInterval(this.saveChecks);
    this.colorsArrived = undefined;
    this.drawnButtons = undefined;
    this.releaseButtons();
    this.sound.suspend();
    this.keepSave();
  }

  /** Stops the game and takes the player off the page. */
  unmount() {
    if (fullScreenElement() === this.host) toggleFullScreen(this.host);
    this.pause();
    this.listeners.abort();
    this.observer.disconnect();
    this.sound.close();
    this.root.replaceChildren();
  }

  /** Runs the frames due since the last display refresh, then shows the newest. */
  refresh(now) {
    this.refreshes = requestAnimationFrame((next) => this.refresh(next));
    const elapsed = this.lastRefresh === undefined ? 0 : now - this.lastRefresh;
    this.lastRefresh = now;
    const frame = this.frameLength ?? 0;
    this.owed += elapsed > frame * MAXIMUM_LAG_FRAMES ? frame : elapsed;
    if (this.owed < frame) return;
    const pads = readGamepads();
    if (this.controls && Object.keys(pads).length) this.setUsesTouch(false);
    this.held = { ...buttonsAt(this.layout, this.touches.values()), ...this.keyboard.held, ...pads };
    this.core.setButtons(toBits(this.held));
    do {
      this.frameLength = this.core.runFrame();
      this.owed = Math.max(0, this.owed - this.frameLength);
      this.sound.play(this.core.takeSound());
      const shake = this.core.takeRumble();
      if (shake > 0) rumble(Math.min(shake, 1));
    } while (this.owed >= this.frameLength);
    const colors = this.core.takeColors();
    if (colors) this.wear(colors);
    this.screen.show(this.core.pixels);
    this.drawControls();
  }

  // Saves

  keepSave() {
    if (!this.core.saveSize) return;
    this.core.updateSave();
    if (!this.core.saveChanged) return;
    this.core.saveChanged = false;
    if (this.saves.write(this.core.save) || this.warnedAboutSaves) return;
    this.warnedAboutSaves = true;
    this.showNotice("This browser isn't keeping your save. Download it from the menu before you leave.");
  }

  downloadSave() {
    this.core.updateSave();
    const link = document.createElement("a");
    link.href = URL.createObjectURL(new Blob([this.core.save], { type: "application/octet-stream" }));
    link.download = `${this.options.title.replace(/[\\/:*?"<>|]+/g, " ").trim() || "game"}.sav`;
    link.click();
    setTimeout(() => URL.revokeObjectURL(link.href), 10000);
  }

  async openSave() {
    const [file] = this.file.files;
    this.file.value = "";
    if (!file) return;
    const save = new Uint8Array(await file.arrayBuffer());
    // Other emulators add a clock of up to 64 bytes, or leave it out.
    const extra = save.length - this.core.saveMemorySize;
    if (extra < 0 || extra > 64) {
      this.closeMenu();
      this.showNotice("That file isn't a save for this game.");
      return;
    }
    this.ask("Open this save? It replaces the one in this browser, and the game restarts.", "Open Save", () => {
      this.restart(save);
      this.core.updateSave();
      this.saves.write(this.core.save);
    });
  }

  restart(save) {
    this.core.load(this.rom, this.options);
    this.core.start(save);
    this.owed = 0;
  }

  // Menu

  addLeaveButton(label) {
    const button = document.createElement("button");
    Object.assign(button, { type: "button", textContent: label });
    button.dataset.action = "leave";
    this.find("[data-action=restart]").after(button);
  }

  openMenu() {
    if (!this.started) return;
    this.pause();
    this.find("[data-action=sound]").textContent = this.sound.muted ? "Turn Sound On" : "Turn Sound Off";
    this.find("[data-action=fullScreen]").textContent = fullScreenElement() ? "Exit Full Screen" : "Full Screen";
    this.find(".sheet").hidden = false;
    this.confirm.hidden = true;
    this.menu.hidden = false;
    this.find("[data-action=resume]").focus({ preventScroll: true });
  }

  closeMenu() {
    this.menu.hidden = true;
    this.stage.focus({ preventScroll: true });
    this.resume();
  }

  ask(question, action, onConfirm) {
    this.confirm.querySelector("p").textContent = question;
    this.confirm.querySelector("[data-action=confirm]").textContent = action;
    this.onConfirm = onConfirm;
    this.find(".sheet").hidden = true;
    this.confirm.hidden = false;
    this.confirm.querySelector("[data-action=cancel]").focus({ preventScroll: true });
  }

  act(action) {
    switch (action) {
      case "download":
        this.downloadSave();
        return;
      case "open":
        this.file.click();
        return;
      case "restart":
        this.ask("Restart the game? You go back to your last save.", "Restart", () => {
          this.core.updateSave();
          this.restart(this.core.save);
        });
        return;
      case "leave":
        this.options.leave.action();
        return;
      case "sound":
        this.sound.setMuted(!this.sound.muted);
        break;
      case "fullScreen":
        toggleFullScreen(this.host);
        break;
      case "confirm":
        this.onConfirm();
        break;
    }
    this.closeMenu();
  }

  // Input

  listen() {
    this.listeners = new AbortController();
    const { signal } = this.listeners;
    const on = (target, names, handler, options = {}) => {
      for (const name of names.split(" ")) target.addEventListener(name, handler, { signal, ...options });
    };
    const keys = this.options.keysFrom === "page" ? window : this.stage;
    this.stage.tabIndex = 0;
    if (keys === window) window.focus();

    on(keys, "keydown", (event) => this.keyDown(event));
    on(keys, "keyup", (event) => {
      if (!this.menu.hidden) return;
      if (this.keyboard.release(event)) event.preventDefault();
    });
    on(this.stage, "touchstart touchmove touchend touchcancel", (event) => this.touch(event), { passive: false });
    // A click or a lifted finger lets a browser start sound; a finger going down doesn't on iOS.
    on(this.stage, "click touchend", () => {
      this.begin();
      if (this.running) this.sound.resume();
    });
    on(this.stage, "pointerdown", () => this.stage.focus({ preventScroll: true }));
    on(this.stage, "pointermove pointerdown", (event) => {
      if (event.pointerType === "mouse") this.revealLogo();
    });
    on(this.stage, "contextmenu", (event) => event.preventDefault());
    on(this.logo, "click", () => this.openMenu());
    on(this.menu, "click", (event) => {
      if (event.target === this.menu) this.closeMenu();
      const button = event.target.closest("[data-action]");
      if (button) this.act(button.dataset.action);
    });
    on(this.file, "change", () => this.openSave());
    on(window, "blur", () => this.releaseButtons());
    on(document, "visibilitychange", () => (document.hidden ? this.pause() : this.resume()));
    on(window, "pagehide", () => this.pause());
    on(window, "pageshow", () => this.resume());
    on(this.darkMode, "change", () => this.arrange());
  }

  keyDown(event) {
    if (event.key === "Escape" && !this.keyboard.buttonFor(event)) {
      if (this.menu.hidden) this.openMenu();
      else this.closeMenu();
      return;
    }
    if (!this.menu.hidden) return;
    if (!this.started) {
      // The key that starts the game doesn't reach it.
      if (["Shift", "Control", "Alt", "Meta", "Tab"].includes(event.key)) return;
      event.preventDefault();
      this.begin();
      return;
    }
    // The logo is a button, which Enter should press while it has the focus.
    if (event.composedPath()[0] === this.logo) return;
    if (!this.keyboard.press(event)) return;
    event.preventDefault();
    this.setUsesTouch(false);
    this.sound.resume();
  }

  touch(event) {
    if (event.target.closest(".logo, .menu")) return;
    event.preventDefault();
    if (!this.started) return;
    this.setUsesTouch(true);
    if (!this.controls) this.revealLogo();
    const box = this.stage.getBoundingClientRect();
    if (event.type === "touchstart" || event.type === "touchmove") {
      for (const { identifier, clientX, clientY } of event.changedTouches) {
        this.touches.set(identifier, { x: clientX - box.left, y: clientY - box.top });
      }
    } else {
      for (const { identifier } of event.changedTouches) this.touches.delete(identifier);
    }
  }

  releaseButtons() {
    this.touches.clear();
    this.keyboard.releaseAll();
    this.held = {};
    if (this.core) this.core.setButtons(0);
    this.drawControls();
  }

  setUsesTouch(usesTouch) {
    if (usesTouch === this.usesTouch) return;
    this.usesTouch = usesTouch;
    this.arrange();
  }

  // Appearance

  /** Lays the player out for the space it has, with the controls for touch where they fit. */
  arrange() {
    const { clientWidth: width, clientHeight: height } = this.stage;
    if (!width || !height) return;
    const scale = window.devicePixelRatio || 1;
    this.controls = this.usesTouch && hasRoomForControls(width, height);
    this.layout = makeLayout({ width, height, safe: this.safeArea(), scale });
    this.stage.classList.toggle("has-controls", this.controls);
    this.stage.dataset.theme = this.theme === "auto" ? (this.darkMode.matches ? "dark" : "light") : this.theme;

    const picture = this.controls ? this.layout.screen : fitPicture({ x: 0, y: 0, width, height }, scale, true);
    this.screen.place(picture, scale);
    Object.assign(this.cover.style, {
      left: `${picture.x}px`, top: `${picture.y}px`, width: `${picture.width}px`, height: `${picture.height}px`,
    });
    if (this.controls) {
      const { logo } = this.layout;
      Object.assign(this.logo.style, {
        left: `${logo.x - 10}px`, top: `${logo.y - 16}px`, width: `${logo.width + 20}px`, height: `${logo.height + 20}px`,
      });
      this.controller.width = Math.round(width * scale);
      this.controller.height = Math.round(height * scale);
      this.controller.getContext("2d").setTransform(scale, 0, 0, scale, 0, 0);
      this.size = { width, height, scale };
    } else {
      this.logo.removeAttribute("style");
      this.touches.clear();
    }
    this.drawnButtons = undefined;
    this.drawControls();
  }

  /** Puts the controls in the colors the game gave. The first time, they fade in with a glint and a tap. */
  wear(colors) {
    if (!this.gameColors && this.controls) {
      this.colorsArrived = performance.now();
      rumble(0.5);
    }
    this.gameColors = colors;
    this.drawnButtons = undefined;
  }

  drawControls() {
    if (!this.controls) return;
    const bits = toBits(this.held);
    if (bits === this.drawnButtons && this.colorsArrived === undefined) return;
    this.drawnButtons = bits;
    const since = performance.now() - (this.colorsArrived ?? -Infinity);
    if (since >= GLINT_MS) this.colorsArrived = undefined;
    drawController(this.controller.getContext("2d"), {
      layout: this.layout,
      held: this.held,
      theme: this.stage.dataset.theme,
      gameColors: this.gameColors,
      fade: Math.min(since / FADE_MS, 1),
      glint: since < GLINT_MS && !this.reducedMotion.matches ? easeInOut(since / GLINT_MS) : undefined,
      ...this.size,
    });
  }

  safeArea() {
    const style = getComputedStyle(this.find(".safe-area"));
    const side = (name) => parseFloat(style.getPropertyValue(`padding-${name}`)) || 0;
    return { top: side("top"), right: side("right"), bottom: side("bottom"), left: side("left") };
  }

  /** Without the controls, the logo comes up over the picture while the pointer moves. */
  revealLogo() {
    this.stage.classList.add("shows-logo");
    clearTimeout(this.logoTimer);
    this.logoTimer = setTimeout(() => this.stage.classList.remove("shows-logo"), LOGO_SHOWN_MS);
  }

  showNotice(text) {
    this.notice.textContent = text;
    this.notice.hidden = false;
    clearTimeout(this.noticeTimer);
    this.noticeTimer = setTimeout(() => (this.notice.hidden = true), 8000);
  }

  showProblem(error) {
    this.cover.hidden = false;
    this.find(".prompt").textContent =
      location.protocol === "file:" ? "Browsers only run this player from a web server." : `The game didn't load. ${error.message}`;
  }
}

const easeInOut = (progress) => (1 - Math.cos(progress * Math.PI)) / 2;

async function fetchGame(rom) {
  if (rom instanceof ArrayBuffer) return new Uint8Array(rom);
  if (ArrayBuffer.isView(rom)) return new Uint8Array(rom.buffer, rom.byteOffset, rom.byteLength);
  const response = await fetch(rom);
  if (!response.ok) throw new Error(`Couldn't find ${rom}.`);
  return new Uint8Array(await response.arrayBuffer());
}

/** The title in the cartridge header, which stays the same from one version of a game to the next. */
function gameTitle(rom) {
  const end = rom[0x143] & 0x80 ? 0x13f : 0x144;
  const letters = String.fromCharCode(...rom.subarray(0x134, end)).replace(/\0.*$/s, "").trim();
  return letters || null;
}

const fullScreenElement = () => document.fullscreenElement ?? document.webkitFullscreenElement;

function canFillScreen(host) {
  return Boolean(
    (document.fullscreenEnabled && host.requestFullscreen) || (document.webkitFullscreenEnabled && host.webkitRequestFullscreen),
  );
}

function toggleFullScreen(host) {
  if (fullScreenElement()) (document.exitFullscreen ?? document.webkitExitFullscreen).call(document);
  else (host.requestFullscreen ?? host.webkitRequestFullscreen).call(host)?.catch?.(() => {});
}
