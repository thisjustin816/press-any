// Turns keys and game controllers into Game Boy buttons.

const BUTTONS = ["up", "down", "left", "right", "a", "b", "start", "select"];

/** GB Studio's default keys, so a game that switches players keeps its controls. */
const DEFAULT_KEYS = {
  up: ["ArrowUp", "w"],
  down: ["ArrowDown", "s"],
  left: ["ArrowLeft", "a"],
  right: ["ArrowRight", "d"],
  a: ["z", "j", "Alt"],
  b: ["x", "k", "Control"],
  start: ["Enter"],
  select: ["Shift"],
};

/** Buttons as the bits web_input reads. */
export const toBits = (held) => BUTTONS.reduce((bits, name, index) => bits | (held[name] ? 1 << index : 0), 0);

export class Keyboard {
  constructor(custom = {}) {
    this.buttons = new Map();
    for (const name of BUTTONS) {
      const keys = custom[name]?.length ? custom[name] : DEFAULT_KEYS[name];
      for (const key of keys) this.buttons.set(String(key).toLowerCase(), name);
    }
    this.down = new Map();
  }

  /** The button a key event stands for, or undefined. */
  buttonFor(event) {
    if (event.metaKey) return undefined;
    const key = event.key.toLowerCase();
    // Leave Close Tab and Reload to the browser, since Control is also B.
    if (event.ctrlKey && (key === "w" || key === "r")) return undefined;
    // Alt and non-Latin layouts turn a letter key into another character.
    return this.buttons.get(key) ?? this.buttons.get(event.code.replace(/^Key/, "").toLowerCase());
  }

  press(event) {
    const button = this.buttonFor(event);
    // A key already down when play began or the menu closed doesn't count until it's pressed again.
    if (button && !event.repeat) this.down.set(event.code, button);
    return Boolean(button);
  }

  /** Released by physical key, since its character can change while it's held. */
  release(event) {
    return this.down.delete(event.code);
  }

  releaseAll() {
    this.down.clear();
  }

  get held() {
    return Object.fromEntries([...this.down.values()].map((name) => [name, true]));
  }
}

/** The buttons every connected controller holds. A and B follow the letters printed on the
 *  controller, with Circle as A and Cross as B on a PlayStation one. */
export function readGamepads() {
  const held = {};
  for (const pad of navigator.getGamepads?.() ?? []) {
    if (!pad?.connected) continue;
    const pressed = (index) => pad.buttons[index]?.pressed;
    const hold = (name, isHeld) => {
      if (isHeld) held[name] = true;
    };
    const right = /nintendo|057e|playstation|054c|dualshock|dualsense|wireless controller/i.test(pad.id);
    hold("a", pressed(right ? 1 : 0));
    hold("b", pressed(right ? 0 : 1));
    if (pad.mapping === "standard") {
      hold("select", pressed(8));
      hold("start", pressed(9));
      hold("up", pressed(12));
      hold("down", pressed(13));
      hold("left", pressed(14));
      hold("right", pressed(15));
    } else {
      hold("select", pressed(2));
      hold("start", pressed(3));
    }
    const [x = 0, y = 0] = pad.axes;
    if (Math.hypot(x, y) > 0.25) {
      // Eight directions, each 45 degrees wide.
      const sector = (Math.round(Math.atan2(y, x) / (Math.PI / 4)) + 8) % 8;
      hold("right", sector === 0 || sector === 1 || sector === 7);
      hold("down", sector >= 1 && sector <= 3);
      hold("left", sector >= 3 && sector <= 5);
      hold("up", sector >= 5 && sector <= 7);
    }
  }
  return held;
}

/** Shakes controllers that can, or the phone when nothing is connected. */
export function rumble(amplitude) {
  let shook = false;
  for (const pad of navigator.getGamepads?.() ?? []) {
    if (!pad?.connected || !pad.vibrationActuator) continue;
    shook = true;
    pad.vibrationActuator
      .playEffect("dual-rumble", { duration: 50, strongMagnitude: amplitude, weakMagnitude: amplitude })
      ?.catch(() => {});
  }
  if (!shook) navigator.vibrate?.(40);
}
