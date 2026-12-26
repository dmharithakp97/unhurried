const CHUNK = 1600;

/** Passes the microphone on in tenths of a second. */
class Microphone extends AudioWorkletProcessor {
  chunk = new Float32Array(CHUNK);
  filled = 0;
  running = true;

  constructor() {
    super();
    this.port.onmessage = () => {
      this.port.postMessage({ last: this.chunk.slice(0, this.filled) });
      this.running = false;
    };
  }

  process([[channel]]) {
    if (!this.running) return false;
    if (!channel) return true;
    for (const sample of channel) {
      this.chunk[this.filled++] = sample;
      if (this.filled === CHUNK) {
        this.port.postMessage({ samples: this.chunk.slice() });
        this.filled = 0;
      }
    }
    return true;
  }
}

registerProcessor("microphone", Microphone);
