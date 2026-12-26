import { SAMPLE_RATE, findSpeech, shortenSilences, splitAtSilences } from "../speech/listening.js";

const WORTH_SETTLING = 8;
const NEW_SPEECH_NEEDED = 4;
const TOO_LONG = 25;
const QUIET_NOW = 0.5;
const ENDS_SENTENCE = /[.?!]["')\]]*$/;

const seconds = (samples) => samples.length / SAMPLE_RATE;
const spoken = (speech) => speech.reduce((n, span) => n + span.end - span.start, 0);

/**
 * One dictation, from the first sound to the last. Nothing in here ever decides that the person has finished.
 * While they are quiet, sentences that are already complete are written down, so little is left to do at the end.
 */
export class Dictation {
  #recognise;
  #samples = new Float32Array(SAMPLE_RATE * 60);
  #length = 0;
  #settledTo = 0;
  #words = [];
  #tried = 0;
  #settling = null;

  constructor(recognise) {
    this.#recognise = recognise;
  }

  get samples() {
    return this.#samples.subarray(0, this.#length);
  }

  add(chunk) {
    if (this.#length + chunk.length > this.#samples.length) {
      const larger = new Float32Array(this.#samples.length * 2);
      larger.set(this.samples);
      this.#samples = larger;
    }
    this.#samples.set(chunk, this.#length);
    this.#length += chunk.length;
    this.#settling ??= this.#settle().finally(() => (this.#settling = null));
  }

  /** Every word that was heard, with the time it was said. */
  async finish() {
    await this.#settling;
    const rest = this.samples.subarray(this.#settledTo);
    for (const piece of splitAtSilences(findSpeech(rest))) this.#words.push(...(await this.#listen(rest, piece)));
    return this.#words;
  }

  async #listen(samples, speech) {
    const offset = this.#settledTo / SAMPLE_RATE;
    const short = shortenSilences(samples, speech);
    const time = (at) => offset + short.timeOf(at);
    const words = await this.#recognise(short.samples);
    return words.map((w) => ({ text: w.text, start: time(w.start), end: time(w.end), pieces: w.pieces.map(time) }));
  }

  async #settle() {
    const rest = this.samples.slice(this.#settledTo);
    if (seconds(rest) < WORTH_SETTLING) return;
    const speech = findSpeech(rest);
    if (!speech.length || spoken(speech) - this.#tried < NEW_SPEECH_NEEDED) return;
    const quiet = seconds(rest) - speech.at(-1).end > QUIET_NOW;
    if (!quiet && seconds(rest) < TOO_LONG) return;

    this.#tried = spoken(speech);
    const words = await this.#listen(rest, speech);
    // The recogniser ends whatever it is given with a full stop, so the last word proves nothing.
    const last = words.slice(0, -1).findLastIndex((w) => ENDS_SENTENCE.test(w.text));
    if (last < 0) return;
    this.#words.push(...words.slice(0, last + 1));
    this.#settledTo = Math.round(((words[last].end + words[last + 1].start) / 2) * SAMPLE_RATE);
    this.#tried = 0;
  }
}
