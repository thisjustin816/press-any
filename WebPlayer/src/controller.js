// Draws the app's on-screen controller (TouchControllerView.swift) on a canvas.
import { center } from "./layout.js";

const rgb = (r, g, b, a = 1) => `rgba(${r}, ${g}, ${b}, ${a})`;
const WHITE = [255, 255, 255];
const BLACK = [0, 0, 0];
const mix = (color, target, amount) =>
  color.map((channel, index) => Math.round(channel + (target[index] - channel) * amount));
const lighter = (color, amount = 0.12) => rgb(...mix(color, WHITE, amount));
const darker = (color, amount) => rgb(...mix(color, BLACK, amount));

const SHARED = {
  button: { top: [176, 33, 101], bottom: [145, 27, 84], pressed: [123, 23, 71] },
};

/** ControllerPalette.swift's two themes. */
export const THEMES = {
  light: {
    ...SHARED,
    body: [rgb(208, 206, 200), rgb(189, 187, 181)],
    bezel: [rgb(128, 126, 132), rgb(112, 110, 116)],
    dpad: [48, 48, 50],
    dpadDimple: [38, 38, 40],
    edgeLight: rgb(255, 255, 255, 0.3),
    edgeShade: rgb(0, 0, 0, 0.35),
    groove: rgb(170, 168, 165),
    pill: [124, 120, 124],
    pillPressed: [100, 96, 100],
    lettering: rgb(40, 42, 99),
    rim: rgb(40, 42, 99, 0.35),
  },
  dark: {
    ...SHARED,
    body: [rgb(36, 39, 47), rgb(23, 25, 31)],
    bezel: [rgb(56, 56, 60), rgb(48, 48, 52)],
    dpad: [70, 70, 75],
    dpadDimple: [58, 58, 62],
    edgeLight: rgb(255, 255, 255, 0.16),
    edgeShade: rgb(0, 0, 0, 0.45),
    groove: rgb(46, 46, 50),
    pill: [78, 78, 83],
    pillPressed: [104, 104, 110],
    lettering: rgb(188, 192, 232),
    rim: rgb(188, 192, 232, 0.35),
  },
};

const FONT = 'system-ui, -apple-system, "Segoe UI", Roboto, sans-serif';
const PRESS_DEPTH = 1;
/** How much smaller a tilted D-pad's held end is drawn, and how much bigger its far end is. */
const TILT = 0.06;

/** ControllerPalette.swift's `wearing`, `amount` of the way from the theme's colors to the game's. */
function wearing(theme, { buttons, pad }, amount) {
  const toward = (color, target, shade = 0) => mix(color, mix(target, BLACK, shade), amount);
  return {
    ...theme,
    button: {
      top: toward(theme.button.top, buttons),
      bottom: toward(theme.button.bottom, buttons, 0.28),
      pressed: toward(theme.button.pressed, buttons, 0.38),
    },
    dpad: toward(theme.dpad, pad),
    dpadDimple: toward(theme.dpadDimple, pad, 0.2),
    pill: toward(theme.pill, pad),
    pillPressed: toward(theme.pillPressed, pad, 0.2),
  };
}

/**
 * Draws the body, bezel and controls in CSS pixels on a context already scaled by `scale`.
 * `gameColors` are the ones the game gave, faded in by `fade`. `glint`, from 0 to 1, is how far a
 * band of light has swept across the controls.
 */
export function drawController(context, { layout, held, theme, gameColors, fade = 1, glint, width, height, scale }) {
  const colors = gameColors ? wearing(THEMES[theme], gameColors, fade) : THEMES[theme];
  const draw = { context, colors, scale };
  context.clearRect(0, 0, width, height);
  verticalGradient(context, 0, height, colors.body);
  context.fillRect(0, 0, width, height);
  drawBezel(draw, layout);
  drawDPad(draw, layout.dpad, held);
  drawGroove(draw, layout);
  const tilt = Math.atan2(layout.a.y - layout.b.y, layout.a.x - layout.b.x);
  drawRoundButton(draw, layout.a, "A", held.a, tilt);
  drawRoundButton(draw, layout.b, "B", held.b, tilt);
  for (const [name, label] of [["select", "SELECT"], ["start", "START"]]) {
    if (layout.plates) drawPlatedButton(draw, layout, name, label, held[name]);
    else drawTiltedPill(draw, layout, name, label, held[name]);
  }
  if (glint !== undefined) drawGlint(context, layout, width, height, glint);
}

/** A band of light across the controls, and nowhere else. */
function drawGlint(context, layout, width, height, progress) {
  const controls = new Path2D(crossPath(layout.dpad));
  const round = layout.plates ? ["a", "b", "start", "select"] : ["a", "b"];
  for (const name of round) {
    const { x, y } = center(layout[name]);
    controls.addPath(circlePath(x, y, layout[name].width / 2));
  }
  if (!layout.plates) {
    for (const box of [layout.start, layout.select]) {
      const { x, y } = center(box);
      const pill = new Path2D();
      pill.roundRect(-box.width / 2, -box.height / 2, box.width, box.height, box.height / 2);
      controls.addPath(pill, new DOMMatrix().translate(x, y).rotate((layout.pillTilt * 180) / Math.PI));
    }
  }
  const band = width * 0.35;
  const left = (width + band) * progress - band;
  const light = context.createLinearGradient(left, height * 0.45, left + band, height * 0.55);
  light.addColorStop(0, rgb(255, 255, 255, 0));
  light.addColorStop(0.5, rgb(255, 255, 255, 0.65));
  light.addColorStop(1, rgb(255, 255, 255, 0));
  context.save();
  context.clip(controls);
  context.fillStyle = light;
  context.fillRect(0, 0, width, height);
  context.restore();
}

function verticalGradient(context, top, bottom, [from, to]) {
  const gradient = context.createLinearGradient(0, top, 0, bottom);
  gradient.addColorStop(0, from);
  gradient.addColorStop(1, to);
  context.fillStyle = gradient;
}

/** The glass around the picture, rounded more at the bottom right, as on a Game Boy. */
function drawBezel({ context, colors }, { bezel, screen }) {
  const border = screen.y - bezel.y;
  if (border < 1) return;
  const corner = ((Math.SQRT2 - 0.5) * border) / (Math.SQRT2 - 1);
  const small = border * 0.8;
  context.beginPath();
  context.roundRect(bezel.x, bezel.y, bezel.width, bezel.height, [small, small, corner, small]);
  verticalGradient(context, bezel.y, bezel.y + bezel.height, colors.bezel);
  context.fill();
  context.fillStyle = "#000";
  context.fillRect(screen.x, screen.y, screen.width, screen.height);
}

/** Held, the whole pad tilts toward the held side: that end sinks away from the well around it and
 *  darkens, and the far end comes up and catches the light. */
function drawDPad(draw, pad, held) {
  const { context, colors } = draw;
  const middle = center(pad);
  const tilt = tiltToward(held, pad);
  const level = crossPath(pad);
  const path = tilt ? crossPath(pad, tilt.place) : level;
  if (tilt) {
    context.fillStyle = rgb(0, 0, 0, 0.42);
    context.fill(level);
    drawEdges(draw, level, pad, colors.edgeShade, null);
    drawRim(draw, level);
  }
  drawRaised(draw, path, pad, lighter(colors.dpad), rgb(...colors.dpad), null, false);

  const sides = [
    [middle.x, pad.y, -Math.PI / 2],
    [middle.x, pad.y + pad.height, Math.PI / 2],
    [pad.x, middle.y, Math.PI],
    [pad.x + pad.width, middle.y, 0],
  ];
  for (const [x, y, angle] of sides) {
    const point = [(x * 2 + middle.x) / 3, (y * 2 + middle.y) / 3];
    drawArrow(draw, ...(tilt ? tilt.place(...point) : point), angle, pad.width / 7);
  }

  if (tilt) {
    const light = context.createLinearGradient(...tilt.lowEnd, ...tilt.highEnd);
    light.addColorStop(0, rgb(0, 0, 0, 0.3));
    light.addColorStop(0.32, rgb(0, 0, 0, 0.22));
    light.addColorStop(0.5, rgb(0, 0, 0, 0));
    light.addColorStop(0.5, rgb(255, 255, 255, 0));
    light.addColorStop(1, rgb(255, 255, 255, 0.12));
    context.fillStyle = light;
    context.fill(path);
  }

  const dimple = (pad.width / 3) * 0.31;
  const dip = circlePath(middle.x, middle.y, dimple);
  context.fillStyle = rgb(...colors.dpadDimple);
  context.fill(dip);
  const dipBox = { x: middle.x - dimple, y: middle.y - dimple, width: dimple * 2, height: dimple * 2 };
  drawEdges(draw, dip, dipBox, colors.edgeShade, colors.edgeLight);
}

/** The pad tilted about its center toward the held side, seen from above, so the held end is
 *  farther away and smaller. Undefined when nothing is held or opposite directions cancel out. */
function tiltToward(held, pad) {
  const across = (held.right ? 1 : 0) - (held.left ? 1 : 0);
  const along = (held.down ? 1 : 0) - (held.up ? 1 : 0);
  const length = Math.hypot(across, along);
  if (!length) return undefined;
  const middle = center(pad);
  const radius = pad.width / 2;
  const [dx, dy] = [across / length, along / length];
  return {
    lowEnd: [middle.x + dx * radius, middle.y + dy * radius],
    highEnd: [middle.x - dx * radius, middle.y - dy * radius],
    place(px, py) {
      const [x, y] = [px - middle.x, py - middle.y];
      // 1 at the held end, 0 across the center, -1 at the far end.
      const lowness = (x * dx + y * dy) / radius;
      const scale = 1 - TILT * lowness;
      return [middle.x + x * scale, middle.y + y * scale + PRESS_DEPTH * Math.max(lowness, 0)];
    },
  };
}

/** One outline, so the rim follows the cross and not the two bars inside it. `place` moves each of
 *  its points. */
function crossPath({ x, y, width }, place = (px, py) => [px, py]) {
  const arm = width / 3;
  const corner = arm * 0.18;
  // How far a curve's control points sit from a round corner's ends, toward the corner.
  const pull = 0.5523;
  const path = new Path2D();
  const points = [
    [arm, 0], [2 * arm, 0], [2 * arm, arm, true], [3 * arm, arm], [3 * arm, 2 * arm], [2 * arm, 2 * arm, true],
    [2 * arm, 3 * arm], [arm, 3 * arm], [arm, 2 * arm, true], [0, 2 * arm], [0, arm], [arm, arm, true],
  ];
  points.forEach(([px, py, inner], index) => {
    if (inner) {
      path.lineTo(...place(x + px, y + py));
      return;
    }
    // A point `distance` from the corner, toward the one before or after it.
    const toward = ([nx, ny], distance) =>
      place(x + px + Math.sign(nx - px) * distance, y + py + Math.sign(ny - py) * distance);
    const before = points[(index + points.length - 1) % points.length];
    const after = points[(index + 1) % points.length];
    const start = toward(before, corner);
    if (index === 0) path.moveTo(...start);
    else path.lineTo(...start);
    path.bezierCurveTo(...toward(before, corner * (1 - pull)), ...toward(after, corner * (1 - pull)), ...toward(after, corner));
  });
  path.closePath();
  return path;
}

function drawArrow({ context, colors }, x, y, angle, size) {
  const triangle = () => {
    context.rotate(angle);
    context.beginPath();
    context.moveTo(size / 2, 0);
    context.lineTo(-size / 2, -size * 0.55);
    context.lineTo(-size / 2, size * 0.55);
    context.closePath();
    context.fill();
  };
  for (const [offset, color] of [[1, colors.edgeLight], [0, rgb(...colors.dpadDimple)]]) {
    context.save();
    context.translate(x, y + offset);
    context.fillStyle = color;
    triangle();
    context.restore();
  }
}

/** The recessed channel A and B sit in. */
function drawGroove({ context, colors }, { a, b }) {
  const from = center(b);
  const to = center(a);
  context.save();
  context.strokeStyle = colors.groove;
  context.lineWidth = a.width + 10;
  context.lineCap = "round";
  context.beginPath();
  context.moveTo(from.x, from.y);
  context.lineTo(to.x, to.y);
  context.stroke();
  context.restore();
}

function circlePath(x, y, radius) {
  const path = new Path2D();
  path.arc(x, y, radius, 0, Math.PI * 2);
  return path;
}

function drawRoundButton(draw, box, label, pressed, tilt) {
  const { colors } = draw;
  const { x, y } = center(box);
  const face = { ...box, y: box.y + (pressed ? PRESS_DEPTH : 0) };
  const path = circlePath(x, face.y + box.height / 2, box.width / 2);
  const { top, bottom, pressed: down } = colors.button;
  drawRaised(draw, path, face, rgb(...top), rgb(...bottom), rgb(...down), pressed);
  drawLettering(draw, label, 15, x, y, box.height / 2 + 5, tilt);
}

function drawTiltedPill(draw, layout, name, label, pressed) {
  const { context, colors } = draw;
  const box = layout[name];
  const { x, y } = center(box);
  const local = { x: -box.width / 2, y: -box.height / 2 + (pressed ? PRESS_DEPTH : 0), width: box.width, height: box.height };
  const path = new Path2D();
  path.roundRect(local.x, local.y, local.width, local.height, local.height / 2);
  context.save();
  context.translate(x, y);
  context.rotate(layout.pillTilt);
  drawRaised(draw, path, local, lighter(colors.pill, 0.45), darker(colors.pill, 0.2), rgb(...colors.pillPressed), pressed);
  context.restore();
  const drop = (Math.abs(Math.sin(layout.pillTilt)) * box.width + Math.cos(layout.pillTilt) * box.height) / 2;
  drawLettering(draw, label, 11, x, y, drop + 4, 0);
}

/** START or SELECT as the Game Boy Advance has them, with its name on a slanted plate beside it. */
function drawPlatedButton(draw, layout, name, label, pressed) {
  const { context, colors } = draw;
  const plate = layout.plates[name];
  const middle = center(plate);
  context.save();
  context.translate(middle.x, middle.y);
  context.rotate(layout.plateTilt);
  context.fillStyle = colors.groove;
  context.beginPath();
  context.roundRect(-plate.width / 2, -plate.height / 2, plate.width, plate.height, plate.height / 2);
  context.fill();
  const size = plate.height * 0.62;
  drawSpacedText(context, label, size, plate.height * 0.08, 0, 0, "middle", colors.lettering);
  context.restore();

  const box = layout[name];
  const face = { ...box, y: box.y + (pressed ? PRESS_DEPTH : 0) };
  const path = circlePath(box.x + box.width / 2, face.y + box.height / 2, box.width / 2);
  drawRaised(draw, path, face, lighter(colors.pill, 0.45), darker(colors.pill, 0.2), rgb(...colors.pillPressed), pressed);
}

function drawLettering({ context, colors }, label, size, x, y, distance, tilt) {
  context.save();
  context.translate(x, y);
  context.rotate(tilt);
  drawSpacedText(context, label, size, size * 0.12, 0, distance, "top", colors.lettering);
  context.restore();
}

function drawSpacedText(context, label, size, spacing, x, y, baseline, color) {
  context.font = `800 ${size}px ${FONT}`;
  context.textBaseline = baseline;
  context.fillStyle = color;
  const widths = [...label].map((letter) => context.measureText(letter).width);
  let left = x - (widths.reduce((sum, width) => sum + width, 0) + spacing * (label.length - 1)) / 2;
  [...label].forEach((letter, index) => {
    context.fillText(letter, left, y);
    left += widths[index] + spacing;
  });
}

/** A control raised from the body, lit from above. Pressed, the face goes flat and the shadow
 *  shrinks. Canvas shadows ignore the transform, so they fall straight down even on a tilted pill. */
function drawRaised(draw, path, box, top, bottom, pressedFace, pressed) {
  const { context, colors, scale } = draw;
  context.save();
  context.shadowColor = rgb(0, 0, 0, pressed ? 0.15 : 0.4);
  context.shadowOffsetY = (pressed ? 1 : 3) * scale;
  context.shadowBlur = 4 * scale;
  context.fillStyle = pressed ? pressedFace : bottom;
  context.fill(path);
  context.restore();
  if (!pressed) {
    verticalGradient(context, box.y, box.y + box.height, [top, bottom]);
    context.fill(path);
  }
  drawEdges(draw, path, box, pressed ? colors.edgeShade : colors.edgeLight, pressed ? null : colors.edgeShade);
  drawRim(draw, path);
}

function drawRim({ context, colors }, path) {
  context.strokeStyle = colors.rim;
  context.lineWidth = 1;
  context.stroke(path);
}

/** Light or shade just inside a shape's top and bottom edges: the shadow cast into the shape by
 *  what's outside it, so it follows any outline. */
function drawEdges({ context, scale }, path, box, top, bottom) {
  const depth = Math.min(Math.max(box.height * 0.15, 1.5), 3);
  const outside = new Path2D();
  outside.rect(box.x - 8, box.y - 8, box.width + 16, box.height + 16);
  outside.addPath(path);
  for (const [color, offset] of [[top, depth], [bottom, -depth]]) {
    if (!color) continue;
    context.save();
    context.clip(path);
    context.shadowColor = color;
    context.shadowOffsetY = offset * scale;
    context.shadowBlur = (depth + 0.5) * scale;
    context.fillStyle = "#000";
    context.fill(outside, "evenodd");
    context.restore();
  }
}
