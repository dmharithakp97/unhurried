// How likely one word is after the last three. Reads the file KenLM makes ("quantised array trie", version 5) as it is on
// disk: words sorted by their hash, then for each length of phrase a sorted, bit-packed list of the words that go before.
import fs from "node:fs";

const WHOLE = 0xffffffffffffffffn;
const PRIME = 0xc6a4a7935bd1e995n;
const HEADER = 88;
const NO_LONGER_PHRASE = 0x80000000;

/** MurmurHash64A of a word, which is what the file sorts words by. */
export function hash(word) {
  const bytes = Buffer.from(word, "utf8");
  const mixed = (h) => (h ^ (h >> 47n)) & WHOLE;
  let h = (BigInt(bytes.length) * PRIME) & WHOLE;
  const whole = bytes.length - (bytes.length % 8);
  for (let i = 0; i < whole; i += 8) h = ((h ^ ((mixed((bytes.readBigUInt64LE(i) * PRIME) & WHOLE) * PRIME) & WHOLE)) * PRIME) & WHOLE;
  if (whole < bytes.length) {
    for (let i = whole; i < bytes.length; i++) h ^= BigInt(bytes[i]) << BigInt(8 * (i - whole));
    h = (h * PRIME) & WHOLE;
  }
  return mixed((mixed(h) * PRIME) & WHOLE);
}

const bitsFor = (largest) => (largest ? Math.floor(Math.log2(largest)) + 1 : 0);

export class LikelyWords {
  #file;
  #words;
  #known = new Map();

  constructor(path) {
    const file = fs.readFileSync(path);
    this.#file = file;
    const order = file[HEADER];
    if (!file.toString("latin1", 0, 50).includes("format version 5") || file.readUInt32LE(HEADER + 8) !== 5) throw new Error("The Sinhala word list isn't in the expected format.");
    const counts = Array.from({ length: order }, (_, i) => Number(file.readBigUInt64LE(HEADER + 20 + 8 * i)));
    const vocabulary = Math.ceil((HEADER + 20 + 8 * order) / 8) * 8;
    this.#words = { at: vocabulary + 8, count: Number(file.readBigUInt64LE(vocabulary)) };

    let at = vocabulary + 8 + 8 * counts[0];
    const [, chanceBits, penaltyBits] = file.subarray(at, at + 3);
    const table = (bits) => {
      const values = Float32Array.from({ length: 2 ** bits }, (_, i) => file.readFloatLE(at + 4 * i));
      at += 4 * values.length;
      return values;
    };
    at += 8;
    const tables = Array.from({ length: order - 2 }, () => ({ chances: table(chanceBits), penalties: table(penaltyBits) }));
    const lastTable = table(chanceBits);
    this.single = at;
    at += 16 * (counts[0] + 2);

    const wordBits = bitsFor(counts[0]);
    const mostCut = file[at + 1];
    this.middles = tables.map((values, i) => {
      const [entries, following] = [counts[i + 1], counts[i + 2]];
      const needed = bitsFor(following);
      const cost = (cut) => Math.floor(following / 2 ** (needed - cut)) * 64 - (entries + 1) * cut;
      let cut = 0;
      for (let c = 1; c <= Math.min(needed, mostCut); c++) if (cost(c) < cost(cut)) cut = c;
      const nextBits = needed - cut;
      const steps = Math.floor(following / 2 ** nextBits) + 1;
      const middle = { ...values, chanceBits, penaltyBits, nextBits, steps, stepsAt: Math.ceil(at / 8) * 8 + 8, at: at + 8 * (1 + steps) + 7, wordBits, size: wordBits + chanceBits + penaltyBits + nextBits };
      at = middle.at + Math.floor(((1 + entries) * middle.size + 7) / 8) + 8;
      return middle;
    });
    this.last = { chances: lastTable, chanceBits, wordBits, size: wordBits + chanceBits, at };
    at += Math.floor(((1 + counts[order - 1]) * this.last.size + 7) / 8) + 8;
    if (file.toString("utf8", at, at + 5) !== "<unk>") throw new Error("The Sinhala word list isn't laid out as expected.");
    this.start = { words: [this.find("<s>")], penalties: [file.readFloatLE(this.single + 16 * this.find("<s>") + 4)] };
  }

  /** A word's number, or 0 if the file doesn't have it. */
  find(word) {
    const seen = this.#known.get(word);
    if (seen !== undefined) return seen;
    const wanted = hash(word);
    let [low, high] = [0, this.#words.count - 1];
    let found = 0;
    while (low <= high) {
      const middle = (low + high) >> 1;
      const here = this.#file.readBigUInt64LE(this.#words.at + 8 * middle);
      if (here === wanted) {
        found = middle + 1;
        break;
      }
      if (here < wanted) low = middle + 1;
      else high = middle - 1;
    }
    this.#known.set(word, found);
    return found;
  }

  #bits(at, bit, length) {
    const byte = at + Math.floor(bit / 8);
    const shift = bit % 8;
    const low = this.#file.readUInt32LE(byte) >>> shift;
    const all = shift + length > 32 ? low + this.#file[byte + 4] * 2 ** (32 - shift) : low;
    return all % 2 ** length;
  }

  #findIn({ at, size, wordBits }, word, [from, to]) {
    let [low, high] = [from, to - 1];
    while (low <= high) {
      const middle = Math.floor((low + high) / 2);
      const here = this.#bits(at, middle * size, wordBits);
      if (here === word) return middle;
      if (here < word) low = middle + 1;
      else high = middle - 1;
    }
    return -1;
  }

  /** Where the longer phrases that end in this one are listed. */
  #longer(middle, index) {
    const step = (i) => Number(this.#file.readBigUInt64LE(middle.stepsAt + 8 * i));
    const stepBefore = (value) => {
      let [low, high] = [0, middle.steps];
      while (low < high) {
        const half = (low + high) >> 1;
        if (step(half) <= value) low = half + 1;
        else high = half;
      }
      return low - 1;
    };
    const next = (i) => stepBefore(i) * 2 ** middle.nextBits + this.#bits(middle.at, i * middle.size + middle.size - middle.nextBits, middle.nextBits);
    return [next(index), next(index + 1)];
  }

  /** The chance (as a power of ten) of a word after what came before, and what to remember for the word after it. */
  after(before, word) {
    const file = this.#file;
    const number = this.find(word);
    const at = this.single + 16 * number;
    let chance = file.readFloatLE(at);
    let length = 1;
    const penalties = [file.readFloatLE(at + 4)];
    let remember = file.readUInt32LE(at + 4) === NO_LONGER_PHRASE ? 0 : 1;
    let longer = [Number(file.readBigUInt64LE(at + 8)), Number(file.readBigUInt64LE(at + 24))];

    for (let i = 0; i < before.words.length && longer[0] < longer[1]; i++) {
      const middle = this.middles[i];
      const list = middle ?? this.last;
      const index = this.#findIn(list, before.words[i], longer);
      if (index < 0) break;
      length = i + 2;
      const bit = index * list.size + list.wordBits;
      if (!middle) {
        chance = list.chances[this.#bits(list.at, bit, list.chanceBits)];
        break;
      }
      chance = middle.chances[this.#bits(middle.at, bit + middle.penaltyBits, middle.chanceBits)];
      const penalty = middle.penalties[this.#bits(middle.at, bit, middle.penaltyBits)];
      penalties.push(penalty);
      if (!Object.is(penalty, -0)) remember = length;
      longer = this.#longer(middle, index);
    }
    for (const penalty of before.penalties.slice(length - 1)) chance += penalty;
    return { chance, state: { words: [number, ...before.words].slice(0, remember), penalties: penalties.slice(0, remember) } };
  }
}
