import { SAMPLE_RATE, findSpeech, shortenSilences, splitAtSilences } from "../speech/listening.js";
import { isSure } from "./recogniser.js";

// Seconds of sound, and of new speech, before a pause is used to write something down. Sinhala is slow, so it starts sooner.
const WORTH_SETTLING = { english: 8, sinhala: 4 };
const NEW_SPEECH_NEEDED = { english: 4, sinhala: 2.5 };
const TOO_LONG = 25;
const QUIET_NOW = 0.5;
const TOO_SHORT_TO_JUDGE = 1;
const SINHALA = /\p{Script=Sinhala}/u;
const ENDS_SENTENCE = /[.?!]["')\]]*$/;

const seconds = (samples) => samples.length / SAMPLE_RATE;
const spoken = (speech) => speech.reduce((n, span) => n + span.end - span.start, 0);

/**
 * One dictation, from the first sound to the last. Nothing in here ever decides that the person has finished.
 * While they are quiet, what is already complete is written down, so little is left to do at the end.
 *
 * `english` turns sound into timed words, and says how sure it has to be of them. Wherever it wasn't, `sinhala` listens to
 * that part: it writes Sinhala, and Sinhala mixed with English, but takes longer.
 */
export class Dictation {
  #english;
  #sinhala;
  #samples = new Float32Array(SAMPLE_RATE * 60);
  #length = 0;
  #settledTo = 0;
  #words = [];
  #tried = 0;
  #settling = null;

  constructor(english, sinhala = null) {
    this.#english = english;
    this.#sinhala = sinhala;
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
    for (const piece of splitAtSilences(findSpeech(rest))) {
      for (const part of await this.#listen(rest, piece)) this.#words.push(...(await this.#understand(rest, part)));
    }
    return this.#words;
  }

  /** A piece of the sound without its long silences, and the way back from its times to the dictation's. */
  #shorten(samples, speech) {
    const offset = this.#settledTo / SAMPLE_RATE;
    const short = shortenSilences(samples, speech);
    return { sound: short.samples, time: (at) => offset + short.timeOf(at) };
  }

  /** What the English model heard, cut into the parts it was sure of and the parts it wasn't. */
  async #listen(samples, speech) {
    const { sound, time } = this.#shorten(samples, speech);
    const { words, limit } = await this.#english(sound);
    const heard = words.map((w) => ({ ...w, start: time(w.start), end: time(w.end), pieces: w.pieces.map(time) }));
    if (!this.#sinhala) return [{ sure: true, speech, words: heard }];

    const offset = this.#settledTo / SAMPLE_RATE;
    const parts = [];
    speech.forEach((span, i) => {
      const until = i === speech.length - 1 ? Infinity : offset + (span.end + speech[i + 1].start) / 2;
      const said = heard.filter((w) => w.start < until && !parts.some((part) => part.words.includes(w)));
      const last = parts.at(-1);
      const sure = last && span.end - span.start < TOO_SHORT_TO_JUDGE ? last.sure : isSure(said, limit);
      if (last?.sure === sure) {
        last.speech.push(span);
        last.words.push(...said);
      } else parts.push({ sure, speech: [span], words: said });
    });
    return parts;
  }

  /** The English words of a part, or the Sinhala ones if that is what it was. */
  async #understand(samples, { sure, speech, words }) {
    if (sure) return words;
    const { sound, time } = this.#shorten(samples, speech);
    const heard = await this.#sinhala(sound);
    if (!heard.some((word) => SINHALA.test(word.text))) return words;
    return heard.map((w) => ({ text: w.text, start: time(w.start), end: time(w.end), pieces: [time(w.start)] }));
  }

  async #settle() {
    const from = this.#settledTo;
    const rest = this.samples.slice(from);
    const language = this.#sinhala ? "sinhala" : "english";
    if (seconds(rest) < WORTH_SETTLING[language]) return;
    const speech = findSpeech(rest);
    if (!speech.length || spoken(speech) - this.#tried < NEW_SPEECH_NEEDED[language]) return;
    const quiet = seconds(rest) - speech.at(-1).end > QUIET_NOW;
    if (!quiet && seconds(rest) < TOO_LONG) return;

    this.#tried = spoken(speech);
    const parts = await this.#listen(rest, speech);
    if (parts.every((part) => part.sure)) return this.#settleSentences(parts.flatMap((part) => part.words));

    // Sinhala comes without full stops to cut at, so it is cut where the person was quiet.
    const done = quiet ? parts : parts.slice(0, -1);
    if (!done.length) {
      const [first] = splitAtSilences(speech, TOO_LONG / 2);
      done.push({ sure: false, speech: first, words: parts[0].words.filter((w) => w.start < from / SAMPLE_RATE + first.at(-1).end) });
    }
    const words = [];
    for (const part of done) words.push(...(await this.#understand(rest, part)));
    this.#words.push(...words);
    this.#settledTo = from + (quiet ? rest.length : Math.round(done.at(-1).speech.at(-1).end * SAMPLE_RATE));
    this.#tried = 0;
  }

  #settleSentences(words) {
    // The recogniser ends whatever it is given with a full stop, so the last word proves nothing.
    const last = words.slice(0, -1).findLastIndex((w) => ENDS_SENTENCE.test(w.text));
    if (last < 0) return;
    this.#words.push(...words.slice(0, last + 1));
    this.#settledTo = Math.round(((words[last].end + words[last + 1].start) / 2) * SAMPLE_RATE);
    this.#tried = 0;
  }
}
