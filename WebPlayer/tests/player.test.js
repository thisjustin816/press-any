// Plays the built player in a headless browser: Chromium, or the one BROWSER names. Needs Playwright
// and a finished build.sh; README.md has the command.
const { test, before, after } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const http = require("node:http");
const path = require("node:path");
const playwright = require("playwright");

const BROWSER = process.env.BROWSER ?? "chromium";
const BUILD = path.join(__dirname, "..", "build");
const ROMS = path.join(__dirname, "..", "..", "TestROMs", "roms");
const DESKTOP = { viewport: { width: 960, height: 640 } };
const PHONE = { viewport: { width: 390, height: 760 }, deviceScaleFactor: 3, hasTouch: true, isMobile: true };
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm", ".css": "text/css", ".json": "application/json" };
const BITS = { up: 1, down: 2, left: 4, right: 8, a: 16, b: 32, start: 64, select: 128 };

/** A page that keeps its player where the tests can reach it. */
const harness = (options) => `<!DOCTYPE html><meta name="viewport" content="width=device-width">
<style>html,body,#game{height:100%;margin:0}</style><div id="game"></div>
<script type="module">
  import { PressAnyPlayer } from "/press-any/player.js";
  window.ready = PressAnyPlayer.mount(document.getElementById("game"), ${JSON.stringify(options)})
    .then((player) => {
      window.player = player;
      window.sent = [];
      const setButtons = player.core.setButtons.bind(player.core);
      player.core.setButtons = (bits) => { window.sent.push(bits); setButtons(bits); };
    }, (error) => { window.failure = error.message; });
</script>`;

/** The GB Studio template as GB Studio's exporter fills it in. */
function studioPage() {
  const page = fs.readFileSync(path.join(BUILD, "press-any-gb-studio-plugin/press-any-player/assets/web/press-any/index.html"), "utf8");
  return page
    .replaceAll("___PROJECT_NAME___", "Studio Game")
    .replace("___AUTHOR___", "Someone")
    .replace("___COLORS_HEAD___", '<style type="text/css"> body { background-color:#123456; }</style>')
    .replace("___PROJECT_HEAD___", "");
}
const STUDIO_CONFIG = {
  rom: "rom/game.gbc",
  project: { name: "Studio Game", author: "Someone" },
  colorCorrection: "default",
  customControls: { up: ["i"], down: ["k"], left: ["j"], right: ["l"], a: ["Space", " "], b: ["b"], start: ["p"], select: ["o"] },
};

/** A game that writes `message` to the address where the app listens, then does nothing. */
function gameThatSends(message) {
  const rom = fs.readFileSync(path.join(ROMS, "knock.gbc"));
  const code = 0x150;
  const text = 0x200;
  rom.set([0x00, 0xc3, code & 0xff, code >> 8], 0x100);
  // ld hl, text; ld b, length; loop: ld a, [hl+]; ldh [$64], a; dec b; jr nz, loop; jr @
  rom.set([0x21, text & 0xff, text >> 8, 0x06, message.length, 0x2a, 0xe0, 0x64, 0x05, 0x20, 0xfa, 0x18, 0xfe], code);
  rom.set(message, text);
  return rom;
}

let server, browser, origin;
before(async () => {
  server = http.createServer((request, response) => {
    const url = new URL(request.url, "http://localhost");
    const send = (type, body) => response.writeHead(200, { "content-type": type }).end(body);
    if (url.pathname === "/") return send("text/html", harness(JSON.parse(url.searchParams.get("options"))));
    if (url.pathname === "/studio/") return send("text/html", studioPage());
    if (url.pathname === "/studio/gbstudio.json") return send("application/json", JSON.stringify(STUDIO_CONFIG));
    if (url.pathname === "/studio/rom/game.gbc") return send("application/octet-stream", fs.readFileSync(path.join(ROMS, "gbstudio-gbc.gbc")));
    if (url.pathname.startsWith("/site/")) {
      const file = path.join(BUILD, "press-any-site", url.pathname.slice("/site/".length) || "index.html");
      return send(TYPES[path.extname(file)] ?? "application/octet-stream", fs.readFileSync(file));
    }
    if (url.pathname.startsWith("/sends/")) {
      return send("application/octet-stream", gameThatSends(Buffer.from(path.basename(url.pathname), "hex")));
    }
    const file = url.pathname.startsWith("/roms/")
      ? path.join(ROMS, path.basename(url.pathname))
      : path.join(BUILD, "press-any", path.basename(url.pathname));
    if (!fs.existsSync(file)) return response.writeHead(404).end();
    return send(TYPES[path.extname(file)] ?? "application/octet-stream", fs.readFileSync(file));
  });
  await new Promise((resolve) => server.listen(0, resolve));
  origin = `http://localhost:${server.address().port}`;
  browser = await playwright[BROWSER].launch();
});
after(async () => {
  await browser?.close();
  server?.close();
});

/** Opens a game, and starts it unless `start` is false. Any script error fails the test. */
async function play(t, { device = DESKTOP, rom = "mbc5-battery.gb", setUp, start = true, ...options } = {}) {
  const context = await browser.newContext({ acceptDownloads: true, ...device });
  t.after(() => context.close());
  const page = await context.newPage();
  page.setDefaultTimeout(5000);
  page.errors = [];
  page.on("pageerror", (error) => page.errors.push(error.message));
  t.after(() => assert.deepEqual(page.errors, []));
  if (setUp) await page.addInitScript(setUp);
  await page.goto(`${origin}/?options=${encodeURIComponent(JSON.stringify({ rom: rom.startsWith("/") ? rom : `/roms/${rom}`, title: "Test Game", keysFrom: "page", ...options }))}`);
  await page.evaluate(() => window.ready);
  if (start) await begin(page);
  return page;
}
async function begin(page) {
  if (page.viewportSize().width < 900) await page.touchscreen.tap(195, 180);
  else await page.keyboard.press("Enter");
  await page.waitForFunction(() => window.player.running);
  await page.waitForTimeout(300);
}

/** The counter mbc5-battery.gb keeps: "PAST", then the number of boots and A presses. */
const storedCount = (page, key = "press-any:MBC5 BATTERY") =>
  page.evaluate((name) => {
    const text = localStorage.getItem(name);
    if (!text) return null;
    const bytes = Uint8Array.from(atob(text), (letter) => letter.charCodeAt(0));
    return { magic: String.fromCharCode(...bytes.slice(0, 4)), count: bytes[4], size: bytes.length };
  }, key);
const count = (page) => page.evaluate(() => (window.player.core.updateSave(), window.player.core.save[4]));
const sentBits = (page) => page.evaluate(() => window.sent.splice(0).reduce((all, bits) => all | bits, 0));
function savedBytes(number, size = 8192) {
  const bytes = new Array(size).fill(0);
  bytes.splice(0, 9, ..."PAST".split("").map((c) => c.charCodeAt(0)), number, 0, 0, 0, 0x5a ^ number);
  return bytes;
}
const colors = (page) =>
  page.evaluate(() => {
    const canvas = window.player.root.querySelector(".picture");
    const { data } = canvas.getContext("2d").getImageData(0, 0, canvas.width, canvas.height);
    return [...new Set(new Uint32Array(data.buffer))].map((c) => (c & 0xffffff).toString(16).padStart(6, "0").match(/../g).reverse().join("")).sort();
  });

/** The colors once the game has drawn something, since a slow machine can still be on the blank screen
 *  it starts with. */
async function drawnColors(page) {
  let seen;
  for (let tries = 0; tries < 50; tries += 1) {
    seen = await colors(page);
    if (seen.length > 1) return seen;
    await page.waitForTimeout(100);
  }
  assert.fail(`The picture is still only ${seen.join()}`);
}

/** Real touches where the browser can be told to make them, and touch events elsewhere. */
async function fingers(page) {
  if (BROWSER === "chromium") {
    const session = await page.context().newCDPSession(page);
    return (type, ...points) => session.send("Input.dispatchTouchEvent", { type, touchPoints: points.map((p, id) => ({ ...p, id })) });
  }
  let down = [];
  return (type, ...points) => {
    const changed = points.length ? points : down;
    down = points;
    return page.evaluate(([name, list]) => {
      const target = window.player.stage;
      const changedTouches = list.map((p, identifier) => ({ identifier, clientX: p.x, clientY: p.y }));
      target.dispatchEvent(Object.assign(new Event(name, { bubbles: true, cancelable: true }), { changedTouches }));
    }, [type.toLowerCase(), changed]);
  };
}

/** Holds sound back until the page asks for it, as browsers do for a page nobody has touched. Headless
 *  ones differ on this. */
const holdSound = () => {
  const { resume } = AudioContext.prototype;
  const { get } = Object.getOwnPropertyDescriptor(BaseAudioContext.prototype, "state");
  window.soundAllowed = false;
  Object.defineProperty(BaseAudioContext.prototype, "state", { get() { return window.soundAllowed ? get.call(this) : "suspended"; } });
  AudioContext.prototype.resume = function () { window.soundAllowed = true; return resume.call(this); };
};

test("waits for a key, keeps that key from the game, then draws", async (t) => {
  const page = await play(t, { start: false, setUp: holdSound });
  assert.equal(await page.locator(".cover").isVisible(), true);
  assert.equal(await page.locator(".title").textContent(), "Test Game");
  await page.keyboard.down("z");
  await page.keyboard.down("z");
  await page.waitForTimeout(400);
  assert.equal(await page.locator(".cover").isVisible(), false);
  assert.equal(await count(page), 1, "one for the boot and none for A");
  for (let wait = 0; wait < 20 && (await colors(page)).length < 2; wait++) await page.waitForTimeout(100);
  assert.ok((await colors(page)).length >= 2);
});

test("starts by itself once the browser allows sound", async (t) => {
  const page = await play(t, { start: false, setUp: () => {
    window.state = "suspended";
    Object.defineProperty(BaseAudioContext.prototype, "state", { get: () => window.state });
  } });
  await page.waitForTimeout(200);
  assert.equal(await page.locator(".cover").isVisible(), true);
  await page.evaluate(() => { window.state = "running"; });
  await page.waitForFunction(() => window.player.running);
  assert.equal(await page.locator(".cover").isVisible(), false);
});

test("leaves the keys to a page it's embedded in until it's clicked", async (t) => {
  const page = await play(t, { start: false, keysFrom: "player", setUp: holdSound });
  assert.equal(await page.locator(".prompt").textContent(), "Click to start");
  await page.keyboard.press("Enter");
  assert.equal(await page.evaluate(() => window.player.running), false);
  await page.mouse.click(480, 320);
  await page.waitForFunction(() => window.player.running);
  assert.equal(await page.evaluate(() => window.player.root.activeElement === window.player.stage), true, "has the focus");
  await page.waitForFunction(() => window.sent.length > 5);
  await page.keyboard.press("z", { delay: 80 });
  assert.equal(await sentBits(page), BITS.a);
});

const refreshAt30Hz = () => { window.requestAnimationFrame = (draw) => setTimeout(() => draw(performance.now()), 33); };
for (const [display, setUp] of [["", undefined], [" on a 30 Hz display", refreshAt30Hz]]) test(`runs at the Game Boy's speed${display}`, async (t) => {
  const page = await play(t, { setUp });
  const speed = await page.evaluate(async () => {
    const run = window.player.core.runFrame.bind(window.player.core);
    let played = 0;
    window.player.core.runFrame = () => { const ms = run(); played += ms; return ms; };
    const from = performance.now();
    await new Promise((resolve) => setTimeout(resolve, 3000));
    return played / (performance.now() - from);
  });
  assert.ok(speed > 0.97 && speed < 1.03, `ran at ${speed}`);
});

test("reads every key, and frees them when the page loses focus", async (t) => {
  const page = await play(t);
  const keys = { ArrowUp: "up", s: "down", a: "left", ArrowRight: "right", z: "a", k: "b", Enter: "start", Shift: "select", Control: "b", Alt: "a" };
  for (const [key, button] of Object.entries(keys)) {
    await sentBits(page);
    await page.keyboard.down(key);
    await page.waitForTimeout(80);
    assert.equal(await sentBits(page), BITS[button], key);
    await page.keyboard.up(key);
    await page.waitForTimeout(80);
  }
  await page.keyboard.down("x");
  await page.waitForTimeout(80);
  await page.evaluate(() => { window.dispatchEvent(new Event("blur")); window.sent.length = 0; });
  await page.waitForTimeout(80);
  assert.equal(await sentBits(page), 0);
});

test("plays by touch, sliding and with two fingers", async (t) => {
  const page = await play(t, { device: PHONE });
  const at = await page.evaluate(() => {
    const { dpad, touch } = window.player.layout;
    const middle = (r) => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 });
    return {
      left: { x: dpad.x + 12, y: middle(dpad).y }, up: { x: middle(dpad).x, y: dpad.y + 12 },
      upRight: { x: dpad.x + dpad.width - 12, y: dpad.y + 12 },
      ...Object.fromEntries(["a", "b", "start", "select"].map((name) => [name, middle(touch[name])])),
    };
  });
  const touch = await fingers(page);
  const expect = async (bits, message) => {
    await page.waitForTimeout(60);
    await sentBits(page);
    await page.waitForTimeout(60);
    assert.equal(await sentBits(page), bits, message);
  };
  for (const name of ["left", "up", "a", "b", "start", "select"]) {
    await touch("touchStart", at[name]);
    await expect(BITS[name], name);
    await touch("touchEnd");
  }
  await expect(0, "all lifted");
  await touch("touchStart", at.left);
  await touch("touchMove", at.upRight);
  await expect(BITS.up | BITS.right, "slid across the D-pad");
  await touch("touchStart", at.upRight, at.a);
  await expect(BITS.up | BITS.right | BITS.a, "two fingers");
  await touch("touchEnd");
  await expect(0, "both lifted");
});

test("reads a game controller, which can also start the game", async (t) => {
  const setUp = () => {
    window.pad = { connected: true, mapping: "standard", id: "Xbox", axes: [0, 0], buttons: Array.from({ length: 17 }, () => ({ pressed: false })) };
    navigator.getGamepads = () => [window.pad];
  };
  const page = await play(t, { setUp, device: PHONE, start: false });
  const press = (index, pressed) => page.evaluate(([i, on]) => { window.pad.buttons[i].pressed = on; }, [index, pressed]);
  await press(9, true);
  await page.waitForFunction(() => window.player.running);
  await press(9, false);
  for (const [index, button] of Object.entries({ 0: "a", 1: "b", 8: "select", 9: "start", 12: "up", 13: "down", 14: "left", 15: "right" })) {
    await page.waitForTimeout(60);
    await sentBits(page);
    await press(Number(index), true);
    await page.waitForTimeout(60);
    assert.equal(await sentBits(page), BITS[button], button);
    await press(Number(index), false);
  }
  await page.evaluate(() => { window.pad.axes = [-0.7, 0.7]; });
  await page.waitForTimeout(60);
  await sentBits(page);
  await page.waitForTimeout(60);
  assert.equal(await sentBits(page), BITS.left | BITS.down, "stick held down and left");
  assert.equal(await page.evaluate(() => window.player.controls), false, "touch controls step aside");
});

test("keeps the save across visits", async (t) => {
  const page = await play(t);
  await page.keyboard.press("z", { delay: 80 });
  await page.waitForTimeout(1300);
  assert.deepEqual(await storedCount(page), { magic: "PAST", count: 2, size: 8192 });
  await page.reload();
  await page.evaluate(() => window.ready);
  await begin(page);
  assert.equal(await count(page), 3);
});

test("saves at once when the page is hidden", async (t) => {
  const page = await play(t);
  await page.keyboard.press("z", { delay: 80 });
  await page.waitForTimeout(60);
  await page.evaluate(() => {
    Object.defineProperty(document, "hidden", { value: true, configurable: true });
    document.dispatchEvent(new Event("visibilitychange"));
  });
  assert.equal((await storedCount(page)).count, 2);
  assert.equal(await page.evaluate(() => window.player.running), false);
  await page.evaluate(() => { delete document.hidden; document.dispatchEvent(new Event("visibilitychange")); });
  assert.equal(await page.evaluate(() => window.player.running), true);
});

const leaveOldSave = (list) => `localStorage.getItem("extram") ?? localStorage.setItem("extram", ${JSON.stringify(JSON.stringify(list))})`;

test("takes over a save from GB Studio's player and leaves it in place", async (t) => {
  const page = await play(t, { setUp: leaveOldSave(savedBytes(41)), importSaves: ["extram"] });
  assert.equal(await count(page), 42);
  await page.waitForTimeout(1300);
  assert.equal((await storedCount(page)).count, 42);
  assert.equal(await page.evaluate(() => JSON.parse(localStorage.getItem("extram"))[4]), 41);
  await page.reload();
  await page.evaluate(() => window.ready);
  await begin(page);
  assert.equal(await count(page), 43, "the player's own save wins from then on");
});

test("ignores another game's save", async (t) => {
  const page = await play(t, { setUp: leaveOldSave(savedBytes(41, 32768)), importSaves: ["extram"] });
  assert.equal(await count(page), 1);
});

test("only takes over saves the page names", async (t) => {
  const page = await play(t, { setUp: leaveOldSave(savedBytes(41)) });
  assert.equal(await count(page), 1);
});

test("says so when the browser won't keep saves", async (t) => {
  const setUp = () => Object.defineProperty(window, "localStorage", { get() { throw new Error("blocked"); } });
  const page = await play(t, { setUp });
  await page.waitForTimeout(1200);
  assert.match(await page.locator(".notice").textContent(), /isn't keeping your save/);
  assert.equal(await page.locator(".notice").isVisible(), true);
});

test("downloads and opens .sav files", async (t) => {
  const page = await play(t);
  await page.keyboard.press("Escape");
  const [download] = await Promise.all([page.waitForEvent("download"), page.click("text=Download Save")]);
  assert.equal(download.suggestedFilename(), "Test Game.sav");
  const bytes = fs.readFileSync(await download.path());
  assert.equal(bytes.length, 8192);
  assert.equal(bytes.subarray(0, 4).toString(), "PAST");

  await page.setInputFiles(".file", { name: "mine.sav", mimeType: "application/octet-stream", buffer: Buffer.from(savedBytes(90)) });
  await page.click("[data-action=confirm]");
  await page.waitForTimeout(400);
  assert.equal(await count(page), 91);

  await page.keyboard.press("Escape");
  await page.setInputFiles(".file", { name: "other.sav", mimeType: "application/octet-stream", buffer: Buffer.alloc(32768) });
  await page.waitForSelector("text=That file isn't a save for this game.");
  assert.equal(await count(page), 91);
});

test("pauses for the menu, and restarts from the last save", async (t) => {
  const page = await play(t);
  await page.keyboard.press("Escape");
  assert.equal(await page.evaluate(() => window.player.running), false);
  await page.keyboard.press("Escape");
  assert.equal(await page.evaluate(() => window.player.running), true);
  await page.keyboard.press("Escape");
  await page.click("text=Restart");
  await page.click("text=Cancel");
  assert.equal(await count(page), 1);
  await page.keyboard.press("Escape");
  await page.click("text=Restart");
  await page.click("[data-action=confirm]");
  await page.waitForTimeout(400);
  assert.equal(await count(page), 2);
});

test("a held Enter closes the menu without reaching the game", async (t) => {
  const page = await play(t);
  await page.keyboard.press("Escape");
  await sentBits(page);
  await page.keyboard.down("Enter");
  await page.keyboard.down("Enter");
  await page.waitForTimeout(100);
  assert.equal(await page.evaluate(() => window.player.running), true);
  assert.equal(await sentBits(page), 0);
});

test("plays sound without gaps, and turns it off", async (t) => {
  const page = await play(t, { rom: "hugedriver-dmg.gb" });
  const loudness = () => page.evaluate(async () => {
    const { context, volume } = window.player.sound;
    const meter = context.createAnalyser();
    meter.fftSize = 32768;
    volume.connect(meter);
    await new Promise((resolve) => setTimeout(resolve, 1500));
    const wave = new Float32Array(meter.fftSize);
    meter.getFloatTimeDomainData(wave);
    let quiet = 0, longest = 0;
    for (const value of wave) longest = Math.max(longest, (quiet = value === 0 ? quiet + 1 : 0));
    return { peak: wave.reduce((most, value) => Math.max(most, Math.abs(value)), 0), longestGap: longest };
  });
  const on = await loudness();
  assert.ok(on.peak > 0.02, JSON.stringify(on));
  assert.ok(on.longestGap < 480, JSON.stringify(on));
  await page.keyboard.press("Escape");
  await page.click("text=Turn Sound Off");
  await page.waitForTimeout(200);
  assert.ok((await loudness()).peak < 0.0001);
});

test("plays without sound where the browser has none", async (t) => {
  for (const setUp of [
    () => { AudioWorklet.prototype.addModule = () => Promise.reject(new Error("blocked")); },
    () => { delete window.AudioContext; },
  ]) {
    const page = await play(t, { setUp, start: false });
    await page.waitForTimeout(500);
    assert.equal(await count(page), 1);
  }
});

test("shows a Game Boy game in the chosen palette and a color game in its own colors", async (t) => {
  const standard = await drawnColors(await play(t));
  assert.ok(standard.includes("c2ce93"), standard.join());
  const grey = await drawnColors(await play(t, { palette: "grey" }));
  assert.ok(grey.every((color) => color.slice(0, 2) === color.slice(2, 4)), grey.join());
  const plain = await drawnColors(await play(t, { rom: "gbdk450-gbc.gbc" }));
  const soft = await drawnColors(await play(t, { rom: "gbdk450-gbc.gbc", colorCorrection: "soft" }));
  assert.notDeepEqual(plain, soft);
});

test("explains a missing game, a broken one and a mistyped option", async (t) => {
  for (const [options, message] of [
    [{ rom: "missing.gb" }, /Couldn't find/],
    [{ rom: "SHA256SUMS" }, /Couldn't find/],
    [{ palette: "purple" }, /"purple" isn't a palette/],
  ]) {
    const page = await play(t, { start: false, ...options });
    assert.match(await page.evaluate(() => window.failure), message);
    assert.match(await page.locator(".prompt").textContent(), message);
  }
});

test("lays out every page size with the controls clear of the picture and each other", async (t) => {
  const page = await play(t, { device: PHONE });
  const problems = await page.evaluate(async () => {
    const { makeLayout, hasRoomForControls } = await import("/press-any/layout.js");
    const apart = (p, q) => p.x + p.width <= q.x + 0.5 || q.x + q.width <= p.x + 0.5 || p.y + p.height <= q.y + 0.5 || q.y + q.height <= p.y + 0.5;
    const found = [];
    let checked = 0;
    for (let width = 300; width <= 1400; width += 10) {
      for (let height = 270; height <= 1400; height += 10) {
        if (!hasRoomForControls(width, height)) continue;
        checked++;
        const layout = makeLayout({ width, height, scale: 2 });
        const names = ["screen", "dpad", "a", "b", "start", "select", "logo"];
        for (const name of names) {
          const box = layout[name];
          if (box.x < -0.5 || box.y < -0.5 || box.x + box.width > width + 0.5 || box.y + box.height > height + 0.5) found.push(`${width}x${height} ${name} is off the page`);
          for (const other of names) {
            if (other <= name) continue;
            const round = "ab".includes(name) && "ab".includes(other);
            if (!round && !apart(box, layout[other])) found.push(`${width}x${height} ${name} overlaps ${other}`);
          }
        }
        if (layout.screen.width < 160) found.push(`${width}x${height} picture is ${layout.screen.width} wide`);
      }
    }
    return { checked, count: found.length, found: found.filter((_, i) => i % Math.ceil(found.length / 12) === 0) };
  });
  assert.ok(problems.checked > 1000);
  assert.deepEqual(problems.found, [], `${problems.count} problems`);
});

test("works as a GB Studio web template, with the project's own keys", async (t) => {
  const context = await browser.newContext(DESKTOP);
  t.after(() => context.close());
  const page = await context.newPage();
  const errors = [];
  page.on("pageerror", (error) => errors.push(error.message));
  await page.route("**/studio/press-any/player.js", async (route) => {
    const response = await route.fetch();
    await route.fulfill({ response, body: `${await response.text()}
      const { mount } = PressAnyPlayer;
      PressAnyPlayer.mount = async (...all) => (window.player = await mount(...all));` });
  });
  await page.goto(`${origin}/studio/`);
  await page.waitForFunction(() => window.player);
  assert.equal(await page.locator(".title").textContent(), "Studio Game");
  await page.keyboard.press("Enter");
  await page.waitForFunction(() => window.player.running);
  await page.evaluate(() => {
    window.sent = [];
    const { core } = window.player;
    const setButtons = core.setButtons.bind(core);
    core.setButtons = (bits) => { window.sent.push(bits); setButtons(bits); };
  });
  for (const [key, bits] of [["p", BITS.start], ["Space", BITS.a], ["z", 0]]) {
    await page.keyboard.down(key);
    await page.waitForTimeout(80);
    assert.equal(await sentBits(page), bits, key);
    await page.keyboard.up(key);
    await page.waitForTimeout(80);
    await sentBits(page);
  }
  assert.deepEqual(errors, []);
});

/** The controls' colors: the middle of A, and the foot of the D-pad. */
const controlColors = (page) =>
  page.evaluate(() => {
    const { controller, layout, size } = window.player;
    const at = (x, y) => [...controller.getContext("2d").getImageData(Math.round(x * size.scale), Math.round(y * size.scale), 1, 1).data.slice(0, 3)];
    const { a, dpad } = layout;
    return { a: at(a.x + a.width / 2, a.y + a.height / 2), dpad: at(dpad.x + dpad.width / 2, dpad.y + dpad.height * 0.92) };
  });
const isNear = (color, expected) =>
  assert.ok(color.every((channel, index) => Math.abs(channel - expected[index]) <= 12), `${color} isn't close to ${expected}`);
const OWN = { a: [161, 30, 93], dpad: [48, 48, 50] };

test("colors the controls for a game that finds the app, and keeps them after a restart", async (t) => {
  // knock.gbc sends its colors only after reading the whole of PRESS ANY.
  const page = await play(t, { device: PHONE, rom: "knock.gbc", theme: "light" });
  await page.waitForFunction(() => window.player.gameColors && window.player.colorsArrived === undefined);
  const check = async () => {
    const { a, dpad } = await controlColors(page);
    isNear(a, [40, 138, 103]);
    isNear(dpad, [75, 65, 134]);
  };
  await check();
  // Paused, the game can't send them again, and the controls are drawn afresh.
  await page.evaluate(() => (window.player.restart(null), window.player.pause()));
  await check();
});

for (const [name, message, expected] of [
  ["no message", "00", null],
  ["a message cut short", "434f4c4f520102030405", null],
  ["a wrong letter", "434f4c584f52010203040506", null],
  ["a message after a false start", "43434f4c4f52010203040506", { buttons: [1, 2, 3], pad: [4, 5, 6] }],
  ["a second message", "434f4c4f52010203040506434f4c4f52060504030201", { buttons: [6, 5, 4], pad: [3, 2, 1] }],
]) {
  test(`${expected ? "takes" : "keeps its own"} colors after ${name}`, async (t) => {
    const page = await play(t, { device: PHONE, rom: `/sends/${message}`, theme: "light" });
    assert.deepEqual(await page.evaluate(() => window.player.gameColors ?? null), expected);
    if (expected) return;
    const { a, dpad } = await controlColors(page);
    isNear(a, OWN.a);
    isNear(dpad, OWN.dpad);
  });
}

test("brings a game's colors in with a glint, unless the player asked for less motion", async (t) => {
  /** A's color as the glint would be `since` milliseconds in, past the end of the fade. */
  const drawnAt = async (page, since) => {
    await page.evaluate((elapsed) => {
      window.player.colorsArrived = performance.now() - elapsed;
      window.player.drawControls();
    }, since);
    return (await controlColors(page)).a;
  };
  for (const reducedMotion of ["no-preference", "reduce"]) {
    const page = await play(t, { device: { ...PHONE, reducedMotion }, rom: "knock.gbc", theme: "light" });
    await page.waitForFunction(() => window.player.gameColors);
    await page.evaluate(() => window.player.pause());
    const plain = await drawnAt(page, 10000);
    const reds = [];
    for (let since = 400; since < 900; since += 50) reds.push((await drawnAt(page, since))[0] - plain[0]);
    if (reducedMotion === "reduce") assert.ok(Math.max(...reds) <= 12, `A lights up by ${reds}`);
    else assert.ok(Math.max(...reds) >= 60, `A lights up by only ${reds}`);
  }
});

/** The website, which opens a ROM the visitor chooses. */
async function visitSite(t, device = DESKTOP) {
  const context = await browser.newContext({ acceptDownloads: true, ...device });
  t.after(() => context.close());
  const page = await context.newPage();
  page.setDefaultTimeout(5000);
  page.on("pageerror", (error) => assert.fail(error.message));
  await page.goto(`${origin}/site/`);
  return page;
}
async function openRom(page, name, buffer) {
  const choosing = page.waitForEvent("filechooser");
  await page.getByRole("button", { name: "Open a Game" }).click();
  await (await choosing).setFiles({ name, mimeType: "application/octet-stream", buffer });
}
const romBytes = (name) => fs.readFileSync(path.join(ROMS, name));

test("the website plays a visitor's ROM, then another, and keeps each one's save", async (t) => {
  const page = await visitSite(t);
  await openRom(page, "My Homebrew.gb", romBytes("mbc5-battery.gb"));
  // The click that opened the file can already have let the browser play sound, which starts the game.
  const start = async () => {
    await page.locator("#game .stage[data-theme]").waitFor();
    const cover = page.locator("#game .cover");
    await page.waitForFunction(() => document.querySelector("#game").shadowRoot.querySelector(".prompt").textContent !== "Loading"
      || document.querySelector("#game").shadowRoot.querySelector(".cover").hidden);
    if (await cover.isVisible()) await page.keyboard.press("Enter");
  };
  await start();
  assert.equal(await page.locator("#game .title").textContent(), "My Homebrew");
  // The game counts its boots in its save.
  await page.waitForFunction(() => Object.keys(localStorage).length === 1);
  const savesAfter = () => page.evaluate(() => Object.fromEntries(Object.entries(localStorage).map(([key, text]) => [key, atob(text).charCodeAt(4)])));
  const [[key, boots]] = Object.entries(await savesAfter());

  const leave = async () => {
    await page.keyboard.press("Escape");
    await page.getByRole("button", { name: "Open Another Game" }).click();
    await page.getByRole("button", { name: "Open a Game" }).waitFor();
  };
  await leave();
  assert.equal(await page.locator("#game").count(), 0);
  // The same game but for one byte past its code, so its header title is the same too.
  const other = Buffer.from(romBytes("mbc5-battery.gb"));
  other[other.length - 1] ^= 1;
  await openRom(page, "other.gb", other);
  await start();
  await page.waitForFunction(() => Object.keys(localStorage).length === 2);
  assert.equal((await savesAfter())[key], boots);

  await leave();
  await openRom(page, "renamed.gb", romBytes("mbc5-battery.gb"));
  await start();
  await page.waitForFunction(([name, before]) => atob(localStorage.getItem(name)).charCodeAt(4) > before, [key, boots]);
});

test("the website turns down files that aren't games, and still opens the next one", async (t) => {
  const page = await visitSite(t, PHONE);
  for (const [name, buffer, words] of [
    ["game.zip", Buffer.from("PK\u0003\u0004 and more"), "Unzip it"],
    ["photo.jpg", Buffer.alloc(40000, 0x5a), "isn't a Game Boy"],
    ["empty.gb", Buffer.alloc(0), "isn't a Game Boy"],
  ]) {
    await openRom(page, name, buffer);
    await page.getByText(words).waitFor();
    assert.equal(await page.locator("#game").count(), 0, name);
  }
  await openRom(page, "game.gb", romBytes("mbc5-battery.gb"));
  await page.locator("#game .stage[data-theme]").waitFor();
  assert.equal(await page.locator("#problem").textContent(), "");
});

test("the players made for one game have no way to open another", async (t) => {
  for (const folder of ["press-any-web-player", "press-any-gb-studio-plugin"]) {
    const files = fs.readdirSync(path.join(BUILD, folder), { recursive: true }).map(String);
    assert.ok(files.some((file) => file.endsWith("player.js")), folder);
    assert.deepEqual(files.filter((file) => /site\./.test(path.basename(file))), []);
  }
  const page = await play(t);
  await page.keyboard.press("Escape");
  await page.getByRole("button", { name: "Restart" }).waitFor();
  assert.equal(await page.getByRole("button", { name: /game$/i }).count(), 0);
});
