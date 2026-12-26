// Sinhala, and Sinhala mixed with English, by shanaka95's sinhala-stt (CC BY-NC 4.0), from Meta's omniASR (Apache 2.0).
// The model gives the chance of each letter 50 times a second. The letters are then read together with a list of which
// words are likely after each other, as the model's own transcribe.py and pyctcdecode (Apache 2.0) do.
import fs from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { SAMPLE_RATE } from "../speech/listening.js";
import { LikelyWords } from "./words-likely.js";

const FRAME_SECONDS = 0.02;
const READINGS_KEPT = 48;
const UNLIKELY_LETTER = -5;
const HOPELESS = -10;
const LANGUAGE_WEIGHT = 0.5 * Math.LN10;
const WORD_BONUS = 0.5;
const UNKNOWN_WORD = -10;
const LONG_FOR_A_PIECE = 6;

/** Which words the list knows, and whether anything it knows begins with these letters. */
function dictionary(words) {
  const sorted = [...new Set(words)].sort((a, b) => (a < b ? -1 : 1));
  const firstFrom = (text) => {
    let [low, high] = [0, sorted.length];
    while (low < high) {
      const middle = (low + high) >> 1;
      if (sorted[middle] < text) low = middle + 1;
      else high = middle;
    }
    return sorted[low];
  };
  return { has: (word) => firstFrom(word) === word, begins: (piece) => firstFrom(piece)?.startsWith(piece) ?? false };
}

const addChances = (a, b) => Math.max(a, b) + Math.log1p(Math.exp(-Math.abs(a - b)));

/**
 * Finds the likeliest words for a list of letter chances, one Float32Array per moment. Keeps the best readings so far,
 * and weighs each finished word by how likely it is after the ones before it.
 */
export function readLetters(moments, letters, { likely, known }) {
  const sentences = new Map([["", { score: 0, state: likely.start }]]);
  const pieces = new Map();
  const scoreWord = (text, word, isLast) => {
    const sentence = text ? `${text} ${word}` : word;
    if (!sentences.has(sentence) || isLast) {
      const before = sentences.get(text);
      const { chance, state } = likely.after(before.state, word);
      const ending = isLast ? likely.after(state, "</s>").chance : 0;
      const whole = chance + (known.has(word) && likely.find(word) ? 0 : UNKNOWN_WORD) + ending;
      sentences.set(sentence, { score: before.score + whole * LANGUAGE_WEIGHT + WORD_BONUS, state });
    }
    return sentence;
  };
  const scorePiece = (piece) => {
    if (!piece) return 0;
    if (!pieces.has(piece)) pieces.set(piece, known.begins(piece) ? 0 : (UNKNOWN_WORD * Math.max(piece.length, LONG_FOR_A_PIECE)) / LONG_FOR_A_PIECE);
    return pieces.get(piece);
  };
  /** Joins readings that say the same, scores them, and keeps the best. */
  const best = (readings, isLast = false) => {
    const same = new Map();
    for (const reading of readings) {
      const key = `${reading.text}|${reading.finished}|${reading.piece}|${reading.last}`;
      const other = same.get(key);
      if (other) other.sound = addChances(other.sound, reading.sound);
      else same.set(key, reading);
    }
    const scored = [...same.values()].map((reading) => {
      const text = reading.finished ? scoreWord(reading.text, reading.finished, isLast) : reading.text;
      return { ...reading, text, finished: "", score: reading.sound + sentences.get(text).score + scorePiece(reading.piece) };
    });
    const top = Math.max(...scored.map((reading) => reading.score));
    return scored.filter((reading) => reading.score >= top + HOPELESS).sort((a, b) => b.score - a.score).slice(0, READINGS_KEPT);
  };

  let readings = [{ text: "", finished: "", piece: "", last: null, times: [], from: -1, to: -1, sound: 0 }];
  moments.forEach((chances, frame) => {
    let likeliest = 0;
    for (let i = 1; i < chances.length; i++) if (chances[i] > chances[likeliest]) likeliest = i;
    const next = [];
    for (let i = 0; i < chances.length; i++) {
      if (chances[i] < UNLIKELY_LETTER && i !== likeliest) continue;
      const letter = letters[i];
      for (const reading of readings) {
        const sound = reading.sound + chances[i];
        if (letter === "" || letter === reading.last) next.push({ ...reading, last: letter, sound, to: letter === "" ? reading.to : frame + 1 });
        else if (letter === " ") next.push({ ...reading, finished: reading.piece, piece: "", last: letter, sound, times: reading.piece ? [...reading.times, [reading.from, reading.to]] : reading.times, from: -1, to: -1 });
        else next.push({ ...reading, piece: reading.piece + letter, last: letter, sound, from: reading.from < 0 ? frame : reading.from, to: frame + 1 });
      }
    }
    readings = best(next);
  });
  const [winner] = best(readings.map((r) => ({ ...r, finished: r.piece, piece: "", last: null, times: r.piece ? [...r.times, [r.from, r.to]] : r.times })), true);
  const words = winner.text.split(" ").filter(Boolean);
  return words.map((text, i) => ({ text, from: winner.times[i][0], to: winner.times[i][1] }));
}

const CONSONANTS = Object.fromEntries([..."bcdfghjklmnpqrstvwxyz"].map((letter, i) => [letter, [..."බකඩෆගහජකලමනපකරසටවවසයස"][i]]));
const VOWELS = { a: ["අ", ""], e: ["එ", "ෙ"], i: ["ඉ", "ි"], o: ["ඔ", "ො"], u: ["උ", "ු"] };
const isSign = (letter) => letter >= "\u0dca" && letter <= "\u0ddf";

/** The model sometimes mixes both alphabets inside one word ("ඩොක්tර"). Those are written in Sinhala. */
export function inOneAlphabet(word) {
  if (!/[a-z]/.test(word) || !/[\u0d80-\u0dff]/.test(word)) return word;
  let out = "";
  let needsVowel = false;
  [...word].forEach((letter, i, all) => {
    const after = all[i + 1];
    if (CONSONANTS[letter]) {
      out += CONSONANTS[letter] + (after && (isSign(after) || VOWELS[after]) ? "" : "\u0dca");
      needsVowel = Boolean(after && VOWELS[after]);
    } else if (VOWELS[letter]) {
      const last = out.at(-1);
      out += VOWELS[letter][needsVowel || (last >= "\u0d9a" && last <= "\u0dc6") ? 1 : 0];
      needsVowel = false;
    } else out += letter;
  });
  return out.replace(/([\u0dcf-\u0ddf])[\u0dcf-\u0ddf]+/g, "$1");
}

/** The model leaves out the invisible mark that joins ර and ය to the letter before them, as in "ශ්‍රී" and "විද්‍යාව". */
export const joinLetters = (word) => word.replace(/([ක-ඹයල-ෆ]\u0dca)(?=[රය])/g, "$1\u200d");

export const prepareSinhala = () => createRequire(import.meta.url)("onnxruntime-node");

export async function loadSinhala(folder, numThreads) {
  const ort = prepareSinhala();
  const file = (name) => path.join(folder, name);
  const session = await ort.InferenceSession.create(file("model.int8.onnx"), { intraOpNumThreads: numThreads, interOpNumThreads: 1 });
  const letters = JSON.parse(fs.readFileSync(file("chars.json"), "utf8")).map((letter, i) => (i === 0 ? "" : i === 1 ? "\u2047" : letter));
  const likely = new LikelyWords(file("lm.bin"));
  const known = dictionary(fs.readFileSync(file("lm_words.txt"), "utf8").split(/\s+/).filter(Boolean));

  /** The words in up to about 20 seconds of sound, with when each was said. */
  return async function write(samples) {
    const mean = samples.reduce((sum, s) => sum + s, 0) / samples.length;
    const spread = Math.sqrt(samples.reduce((sum, s) => sum + (s - mean) ** 2, 0) / samples.length + 1e-7);
    const audio = new ort.Tensor("float32", samples.map((s) => (s - mean) / spread), [1, 1, samples.length]);
    const [output] = Object.values(await session.run({ [session.inputNames[0]]: audio }));
    const [, frames, width] = output.dims;
    const moments = Array.from({ length: frames }, (_, f) => {
      const scores = output.data.subarray(f * width, (f + 1) * width);
      const top = Math.max(...scores);
      const total = Math.log(scores.reduce((sum, s) => sum + Math.exp(s - top), 0));
      return scores.map((s) => s - top - total);
    });
    return readLetters(moments, letters, { likely, known })
      .map(({ text, from, to }) => ({ text: joinLetters(inOneAlphabet(text.replaceAll("\u2047", ""))), start: from * FRAME_SECONDS, end: to * FRAME_SECONDS }))
      .filter((word) => word.text);
  };
}
