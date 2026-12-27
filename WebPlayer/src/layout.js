// The app's Game Boy layout (TouchControlLayout.swift) in CSS pixels, which match iOS points closely
// enough that the controls come out near the hardware's size on a phone. Portrait follows the original
// Game Boy's front panel and landscape the Game Boy Advance's.
//
// Two things differ from the app. A web page can be much shorter than a phone's screen, so in
// portrait the picture gives up size to keep the controls on the page. And there is no status bar to
// clear unless the page reports a safe area.

export const PICTURE = { width: 160, height: 144 };

const MM = 6.1;
const PANEL = {
  width: 90,
  dpad: { x: 18.2, y: 84.9 },
  dpadSize: 22.9,
  a: { x: 79.7, y: 80.4 },
  b: { x: 64.4, y: 87.4 },
  buttonSize: 10.8,
  select: { x: 32.5, y: 107.7 },
  start: { x: 48.6, y: 107.7 },
  pill: { length: 10.3, width: 3.3 },
  pillTilt: (-18 * Math.PI) / 180,
};
const ADVANCE = {
  start: { x: 9.8, y: 20.1 },
  selectBelowStart: 8.2,
  dpadSize: 19.4,
  buttonSize: 5.5,
  plate: { x: -7.4, y: -2.1, length: 11, width: 3.6 },
  plateTilt: (15 * Math.PI) / 180,
};
const DEAD_ZONE = 0.16;
const DIAGONAL_RATIO = 0.67;
const EDGE = 8;
const BEZEL = 12;
const LETTERING = 26;
const MIN_PILLS_Y = 100;

export const rect = (x, y, width, height) => ({ x, y, width, height });
export const center = (r) => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 });
const centered = (c, width, height = width) => rect(c.x - width / 2, c.y - height / 2, width, height);
const contains = (r, p) => p.x >= r.x && p.x <= r.x + r.width && p.y >= r.y && p.y <= r.y + r.height;
const grow = (r, by) => rect(r.x - by, r.y - by, r.width + 2 * by, r.height + 2 * by);

function clip(r, left, top, right, bottom) {
  const x = Math.max(r.x, left);
  const y = Math.max(r.y, top);
  return rect(x, y, Math.min(r.x + r.width, right) - x, Math.min(r.y + r.height, bottom) - y);
}

/** Where the picture goes in `frame`: the largest whole number of screen pixels per Game Boy pixel, or
 *  as large as fits when `fill` is set or not even one whole multiple does. */
export function fitPicture(frame, scale, fill = false) {
  const fit = Math.min(frame.width / PICTURE.width, frame.height / PICTURE.height);
  const multiple = fill ? 0 : Math.floor(fit * scale + 1e-9);
  const size = multiple >= 1 ? multiple / scale : fit;
  const picture = centered(center(frame), PICTURE.width * size, PICTURE.height * size);
  const snap = (value) => Math.floor(value * scale) / scale;
  return { ...picture, x: snap(picture.x), y: snap(picture.y) };
}

/** Landscape puts the controls beside the picture, which takes some width. */
const isLandscape = (width, height) => width > height && width >= 500;

/** Whether a page this size has room for the picture and the controls. */
export function hasRoomForControls(width, height) {
  return isLandscape(width, height) ? height >= 280 : width >= 300 && height >= 430;
}

export function makeLayout({ width, height, safe = { top: 0, right: 0, bottom: 0, left: 0 }, scale = 1 }) {
  return isLandscape(width, height) ? landscape(width, height, safe, scale) : portrait(width, height, safe, scale);
}

function portrait(width, height, safe, scale) {
  const logo = rect(width / 2 - 90, height - Math.max(safe.bottom, 12) - 28, 180, 24);
  const dpadSize = PANEL.dpadSize * MM;
  const buttonSize = PANEL.buttonSize * MM;
  const pill = { length: PANEL.pill.length * MM, width: PANEL.pill.width * MM };

  const top = safe.top + EDGE + BEZEL;
  const least = dpadSize / 2 + MIN_PILLS_Y + LETTERING + 2 * EDGE;
  const frame = rect(EDGE, top, Math.max(width - 2 * EDGE, 1), Math.max(logo.y - least - BEZEL - top, 1));
  const fitted = fitPicture(frame, scale);
  const padding = Math.min(BEZEL, (width - fitted.width) / 2);
  const screen = { ...fitted, y: safe.top + EDGE + padding };
  const bezel = grow(screen, padding);

  // Across: the Game Boy's proportions of the width, kept clear of the edges.
  const dpadX = Math.max((width * PANEL.dpad.x) / PANEL.width, EDGE + dpadSize / 2);
  const aX = Math.min((width * PANEL.a.x) / PANEL.width, width - EDGE - buttonSize / 2);
  let aToB = { x: (PANEL.a.x - PANEL.b.x) * MM, y: (PANEL.b.y - PANEL.a.y) * MM };
  const bLimit = dpadX + dpadSize / 2 + 12 + buttonSize / 2;
  if (aX - aToB.x < bLimit) {
    const shrink = Math.max((aX - bLimit) / aToB.x, (buttonSize + 6) / Math.hypot(aToB.x, aToB.y));
    aToB = { x: aToB.x * shrink, y: aToB.y * shrink };
  }
  const pillSpacing = (PANEL.start.x - PANEL.select.x) * MM;

  // Down: from the D-pad's top to the lettering under the pills, centered between bezel and logo.
  const space = logo.y - (bezel.y + bezel.height);
  let pillsY = (PANEL.select.y - PANEL.dpad.y) * MM;
  const block = dpadSize / 2 + pillsY + LETTERING;
  if (space < block) pillsY = Math.max(MIN_PILLS_Y, pillsY - (block - space));
  const dpadY =
    bezel.y + bezel.height + Math.max(0, (space - (dpadSize / 2 + pillsY + LETTERING)) / 2) + dpadSize / 2;

  const dpad = { x: dpadX, y: dpadY };
  const a = { x: aX, y: dpadY + (PANEL.a.y - PANEL.dpad.y) * MM };
  const b = { x: aX - aToB.x, y: a.y + aToB.y };
  const select = { x: width / 2 - pillSpacing / 2, y: dpadY + pillsY };
  const start = { x: width / 2 + pillSpacing / 2, y: dpadY + pillsY };
  const onPage = (r) => clip(r, 0, 0, width, height);
  const reach = Math.min(buttonSize + 20, Math.hypot(aToB.x, aToB.y) - 2);
  const pillReach = Math.min(pill.length + 24, pillSpacing - 4);

  return {
    screen,
    bezel,
    logo,
    dpad: centered(dpad, dpadSize),
    touch: {
      dpad: onPage(centered(dpad, dpadSize + 24)),
      a: onPage(centered(a, reach)),
      b: onPage(centered(b, reach)),
      start: onPage(centered(start, pillReach, 44)),
      select: onPage(centered(select, pillReach, 44)),
    },
    a: centered(a, buttonSize),
    b: centered(b, buttonSize),
    start: centered(start, pill.length, pill.width),
    select: centered(select, pill.length, pill.width),
    pillTilt: PANEL.pillTilt,
  };
}

function landscape(width, height, safe, scale) {
  const dpadSize = PANEL.dpadSize * MM;
  const buttonSize = PANEL.buttonSize * MM;
  const bottom = height - safe.bottom;
  const side = Math.max(safe.left, safe.right) + EDGE + dpadSize + BEZEL;
  const pictureWidth = Math.max(1, width - 2 * (side + EDGE));
  const pictureTop = safe.top + 4 + BEZEL;
  const frame = rect(
    (width - pictureWidth) / 2,
    pictureTop,
    pictureWidth,
    Math.max(1, bottom - 4 - BEZEL - pictureTop),
  );
  const screen = fitPicture(frame, scale);
  const bezel = grow(screen, BEZEL);
  const leftEdge = safe.left + EDGE;
  const leftEnd = bezel.x - EDGE;
  const rightEdge = bezel.x + bezel.width + EDGE;
  const rightEnd = width - safe.right - EDGE;

  const smallButton = ADVANCE.buttonSize * MM;
  const startBelow = dpadSize / 2 + (ADVANCE.start.y - ADVANCE.dpadSize / 2) * MM;
  const selectBelow = startBelow + ADVANCE.selectBelowStart * MM;
  const dpadY = Math.min((safe.top + bottom) / 2 - 24, bottom - selectBelow - 22);
  const dpad = { x: (leftEdge + leftEnd) / 2, y: dpadY };
  const aToBX = Math.min((PANEL.a.x - PANEL.b.x) * MM, rightEnd - rightEdge - buttonSize);
  const aToBY = (aToBX * (PANEL.b.y - PANEL.a.y)) / (PANEL.a.x - PANEL.b.x);
  const a = { x: rightEnd - buttonSize / 2, y: dpadY + (PANEL.a.y - PANEL.dpad.y) * MM };
  const b = { x: a.x - aToBX, y: a.y + aToBY };
  const reach = Math.min(buttonSize + 14, aToBX - 4);
  const logoWidth = Math.min(180, rightEnd - rightEdge - 32) - 20;
  const logoX = (bezel.x + bezel.width + width - Math.min(safe.right, 12)) / 2;
  const logo = rect(logoX - logoWidth / 2, bezel.y + bezel.height - 28, logoWidth, 24);
  const smallX = Math.min(dpad.x + ADVANCE.start.x * MM, leftEnd - smallButton / 2 - 6);
  const start = { x: smallX, y: dpadY + startBelow };
  const select = { x: smallX, y: dpadY + selectBelow };
  const plate = (button) =>
    centered(
      { x: button.x + ADVANCE.plate.x * MM, y: button.y + ADVANCE.plate.y * MM },
      ADVANCE.plate.length * MM,
      ADVANCE.plate.width * MM,
    );
  // A touch on the plate counts too, so each button reaches across its name.
  const plateReach = (button) => {
    const left = plate(button).x;
    return clip(rect(left, button.y - 22, button.x + smallButton / 2 + 10 - left, 44), leftEdge, safe.top, leftEnd, bottom);
  };
  const right = width - safe.right;

  return {
    screen,
    bezel,
    logo,
    dpad: centered(dpad, dpadSize),
    touch: {
      dpad: clip(centered(dpad, dpadSize + 24), leftEdge, safe.top, leftEnd, bottom),
      a: clip(centered(a, reach), rightEdge - EDGE, safe.top, right, bottom),
      b: clip(centered(b, reach), rightEdge - EDGE, safe.top, right, bottom),
      start: plateReach(start),
      select: plateReach(select),
    },
    a: centered(a, buttonSize),
    b: centered(b, buttonSize),
    start: centered(start, smallButton),
    select: centered(select, smallButton),
    plates: { start: plate(start), select: plate(select) },
    plateTilt: ADVANCE.plateTilt,
  };
}

/** The buttons a set of touches holds down. A touch can slide between directions, or between A and B,
 *  without lifting. */
export function buttonsAt(layout, points) {
  const held = {};
  for (const point of points) {
    if (contains(layout.touch.dpad, point)) {
      const middle = center(layout.dpad);
      const x = (point.x - middle.x) / (layout.dpad.width / 2);
      const y = (point.y - middle.y) / (layout.dpad.height / 2);
      const across = Math.max(DEAD_ZONE, Math.abs(y) * DIAGONAL_RATIO);
      const down = Math.max(DEAD_ZONE, Math.abs(x) * DIAGONAL_RATIO);
      if (x < -across) held.left = true;
      if (x > across) held.right = true;
      if (y < -down) held.up = true;
      if (y > down) held.down = true;
      continue;
    }
    for (const name of ["a", "b", "start", "select"]) {
      if (contains(layout.touch[name], point)) held[name] = true;
    }
  }
  return held;
}
