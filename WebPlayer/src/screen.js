// Shows the 160x144 picture on a canvas of any size. The picture is enlarged a whole number of times
// with sharp edges, and the browser then shrinks that to fit, so pixels stay crisp and look even at
// scales that aren't whole numbers.
import { PICTURE } from "./layout.js";

const smoothstep = (from, to, value) => {
  const t = Math.min(Math.max((value - from) / (to - from), 0), 1);
  return t * t * (3 - 2 * t);
};

export class Screen {
  constructor(canvas, { grid }) {
    this.canvas = canvas;
    this.context = canvas.getContext("2d", { alpha: false });
    this.grid = grid;
    this.source = document.createElement("canvas");
    this.source.width = PICTURE.width;
    this.source.height = PICTURE.height;
    this.sourceContext = this.source.getContext("2d", { alpha: false });
    this.image = this.sourceContext.createImageData(PICTURE.width, PICTURE.height);
  }

  /** Places the picture at `box`, in CSS pixels, on a display with `scale` pixels to each. */
  place(box, scale) {
    Object.assign(this.canvas.style, {
      left: `${box.x}px`,
      top: `${box.y}px`,
      width: `${box.width}px`,
      height: `${box.height}px`,
    });
    const multiple = Math.max(1, Math.ceil((box.width * scale) / PICTURE.width - 0.01));
    if (multiple !== this.multiple) {
      this.multiple = multiple;
      this.canvas.width = PICTURE.width * multiple;
      this.canvas.height = PICTURE.height * multiple;
      this.context.imageSmoothingEnabled = false;
      this.gridPattern = this.grid ? this.makeGrid(multiple) : null;
    }
    this.draw();
  }

  show(pixels) {
    this.image.data.set(pixels);
    this.sourceContext.putImageData(this.image, 0, 0);
    this.draw();
  }

  draw() {
    const { width, height } = this.canvas;
    this.context.drawImage(this.source, 0, 0, width, height);
    if (!this.gridPattern) return;
    this.context.fillStyle = this.gridPattern;
    this.context.fillRect(0, 0, width, height);
  }

  /** The app's Pixel Grid (gridColor in Shaders.metal) as shade over one Game Boy pixel. */
  makeGrid(multiple) {
    const footprint = 1 / multiple;
    const detail = smoothstep(1, 3, multiple);
    const aperture = (index) => {
      const cell = (index + 0.5) / multiple;
      return smoothstep(0.02, 0.1 + footprint * 0.35, Math.min(cell, 1 - cell));
    };
    const cell = document.createElement("canvas");
    cell.width = cell.height = multiple;
    const context = cell.getContext("2d");
    const image = context.createImageData(multiple, multiple);
    for (let y = 0; y < multiple; y++) {
      for (let x = 0; x < multiple; x++) {
        const shade = 0.2 * (1 - aperture(x) * aperture(y)) * detail;
        image.data[(y * multiple + x) * 4 + 3] = Math.round(shade * 255);
      }
    }
    context.putImageData(image, 0, 0);
    return this.context.createPattern(cell, "repeat");
  }
}
