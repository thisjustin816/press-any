// The app's sound buffer (AdaptiveAudioBuffer.swift) on the browser's audio thread. It waits for a small
// amount of sound before playing, grows that amount when playback runs dry, fades around every gap,
// and plays up to half a percent faster or slower to stay near it.
const SOURCE_RATE = 48000;
const frames = (seconds) => Math.round(seconds * SOURCE_RATE);
const MINIMUM_TARGET = frames(0.04);
const MAXIMUM_TARGET = frames(0.16);
const TARGET_STEP = frames(0.02);
const SETTLE = frames(30);
const CAPACITY = frames(0.5);
const MAXIMUM_ADJUSTMENT = 0.005;
const RAMP_STEP = 1 / frames(0.004);

class GameSound extends AudioWorkletProcessor {
  constructor() {
    super();
    this.storage = new Int16Array(CAPACITY * 2);
    this.target = MINIMUM_TARGET;
    this.sinceShortfall = 0;
    this.gain = 0;
    this.left = 0;
    this.right = 0;
    this.empty();
    this.port.onmessage = ({ data }) => (data === "clear" ? this.empty() : this.write(data));
  }

  empty() {
    this.head = 0;
    this.buffered = 0;
    this.phase = 0;
    this.playing = false;
    this.skipping = false;
  }

  write(samples) {
    for (let i = 0; i < samples.length; i += 2) {
      if (this.buffered === CAPACITY) this.advance(1);
      const at = ((this.head + this.buffered) % CAPACITY) * 2;
      this.storage[at] = samples[i];
      this.storage[at + 1] = samples[i + 1];
      this.buffered++;
    }
    // After a stall the backlog would only make the sound late, so skip to the newest.
    if (this.buffered > this.target * 3) {
      if (this.playing) this.skipping = true;
      else this.skipToTarget();
    }
  }

  process(_, [[left, right = left]]) {
    if (!this.playing && this.buffered >= this.target) this.playing = true;
    const error = (this.buffered - this.target) / this.target;
    const adjustment = Math.min(MAXIMUM_ADJUSTMENT, Math.max(-MAXIMUM_ADJUSTMENT, 2 * error * MAXIMUM_ADJUSTMENT));
    const rate = ((1 + adjustment) * SOURCE_RATE) / sampleRate;
    for (let i = 0; i < left.length; i++) {
      if (this.playing && this.buffered < 3) this.runDry();
      if (this.playing) this.step(rate);
      else this.gain = Math.max(0, this.gain - RAMP_STEP);
      left[i] = this.left * this.gain;
      right[i] = this.right * this.gain;
    }
    if (this.playing) {
      this.sinceShortfall += left.length;
      if (this.sinceShortfall >= SETTLE && this.target > MINIMUM_TARGET) {
        this.target = Math.max(MINIMUM_TARGET, this.target - TARGET_STEP);
        this.sinceShortfall = 0;
      }
    }
    return true;
  }

  step(rate) {
    const at = this.head * 2;
    const next = ((this.head + 1) % CAPACITY) * 2;
    const { storage, phase } = this;
    this.left = (storage[at] + (storage[next] - storage[at]) * phase) / 32767;
    this.right = (storage[at + 1] + (storage[next + 1] - storage[at + 1]) * phase) / 32767;
    this.phase += rate;
    const whole = Math.floor(this.phase);
    this.advance(whole);
    this.phase -= whole;
    if (!this.skipping) {
      this.gain = Math.min(1, this.gain + RAMP_STEP);
      return;
    }
    this.gain = Math.max(0, this.gain - RAMP_STEP);
    if (this.gain === 0) {
      this.skipToTarget();
      this.skipping = false;
    }
  }

  runDry() {
    this.playing = false;
    this.sinceShortfall = 0;
    this.target = Math.min(MAXIMUM_TARGET, this.target + TARGET_STEP);
  }

  skipToTarget() {
    this.advance(this.buffered - this.target);
    this.phase = 0;
  }

  advance(count) {
    const step = Math.min(count, this.buffered);
    this.head = (this.head + step) % CAPACITY;
    this.buffered -= step;
  }
}

registerProcessor("game-sound", GameSound);
