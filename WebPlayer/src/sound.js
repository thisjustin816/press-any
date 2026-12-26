// The browser's audio output. Browsers start it only after the player has clicked, tapped or typed.
export class Sound {
  constructor() {
    this.muted = false;
    const Context = window.AudioContext ?? window.webkitAudioContext;
    if (!Context) return;
    try {
      this.context = new Context({ latencyHint: "interactive", sampleRate: 48000 });
    } catch {
      this.context = new Context();
    }
    this.volume = this.context.createGain();
    this.volume.connect(this.context.destination);
  }

  async load() {
    // Browsers leave out audio worklets on plain http pages other than localhost.
    if (!this.context?.audioWorklet) {
      console.warn("Press Any: this page has no sound because it isn't served over https.");
      this.context = null;
      return;
    }
    try {
      await this.context.audioWorklet.addModule(new URL("audio-worklet.js", import.meta.url));
      this.node = new AudioWorkletNode(this.context, "game-sound", { numberOfInputs: 0, outputChannelCount: [2] });
      this.node.connect(this.volume);
    } catch (error) {
      console.warn("Press Any: this page has no sound.", error);
      this.context = null;
    }
  }

  /** Whether sound would play right away, without the player doing anything first. */
  get isAllowed() {
    return !this.context || this.context.state === "running";
  }

  /** Call from an input event. Also restarts output the system interrupted, such as for a call. */
  resume() {
    if (this.context && this.context.state !== "running") this.context.resume().catch(() => {});
  }

  suspend() {
    this.node?.port.postMessage("clear");
    this.context?.suspend().catch(() => {});
  }

  play(samples) {
    if (this.node && this.context.state === "running") this.node.port.postMessage(samples, [samples.buffer]);
  }

  setMuted(muted) {
    this.muted = muted;
    this.volume?.gain.setTargetAtTime(muted ? 0 : 1, this.context?.currentTime ?? 0, 0.01);
  }

  close() {
    this.context?.close().catch(() => {});
  }
}
