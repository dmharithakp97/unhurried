import test from "node:test";
import assert from "node:assert/strict";
import { SAMPLE_RATE } from "../src/speech/listening.js";
import { findRepeated } from "../src/speech/repeated.js";
import { picture } from "../src/speech/spectrum.js";

const hush = (seconds) => Array.from({ length: Math.round(seconds * SAMPLE_RATE) }, (_, i) => Math.sin(i * 12.9898) * 0.0005);
/** A buzz that glides between two resonances, after a puff of noise if there is one: enough like the start of a syllable. */
function syllable(seconds, from, to, puff) {
  const length = Math.round(seconds * SAMPLE_RATE);
  return Array.from({ length }, (_, i) => {
    const t = i / SAMPLE_RATE;
    if (puff && t < 0.03) return Math.sin(i * 0.9) * Math.cos(i * i * 0.37) * 0.1;
    const centre = from + (to - from) * Math.min(1, t / 0.15);
    let sample = 0;
    for (let h = 1; h * 120 < 4000; h++) sample += (Math.exp(-(((h * 120 - centre) / 220) ** 2)) + 0.003) * Math.sin(2 * Math.PI * h * 120 * t);
    return sample * 0.1;
  });
}
const pe = (seconds) => syllable(seconds, 400, 900, true);
const ee = (seconds) => syllable(seconds, 2600, 2200, false);
const word = (text, ...pieces) => ({ text, start: pieces[0], end: pieces.at(-1) + 0.08, pieces });

test("a first sound that comes round again before one written word is found", () => {
  const sound = picture(Float32Array.from([...hush(0.4), ...pe(0.12), ...hush(0.12), ...pe(0.12), ...hush(0.12), ...pe(0.4), ...hush(0.4)]));
  const [found, ...others] = findRepeated(sound, [word("periods", 0.95, 1.1)]);
  assert.equal(others.length, 0);
  assert.ok(Math.abs(found.start - 0.4) < 0.05 && Math.abs(found.end - 0.88) < 0.05, JSON.stringify(found));
});

test("two written words that start alike are not a repeat", () => {
  const sound = picture(Float32Array.from([...hush(0.4), ...pe(0.25), ...hush(0.1), ...pe(0.4), ...hush(0.4)]));
  assert.deepEqual(findRepeated(sound, [word("Pete", 0.45), word("peeled", 0.8, 0.95)]), []);
});

test("a word said twice on purpose is not a repeated sound", () => {
  const sound = picture(Float32Array.from([...hush(0.4), ...pe(0.3), ...hush(0.05), ...pe(0.3), ...hush(0.4)]));
  assert.deepEqual(findRepeated(sound, [word("very", 0.5), word("very", 0.85)]), []);
});

test("different sounds are not a repeat", () => {
  const sound = picture(Float32Array.from([...hush(0.4), ...ee(0.12), ...hush(0.12), ...pe(0.4), ...hush(0.4)]));
  assert.deepEqual(findRepeated(sound, [word("periods", 0.7, 0.85)]), []);
});

test("silence is not a repeat", () => {
  assert.deepEqual(findRepeated(picture(new Float32Array(SAMPLE_RATE)), []), []);
  assert.deepEqual(findRepeated(picture(new Float32Array(0)), []), []);
});
