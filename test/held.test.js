import test from "node:test";
import assert from "node:assert/strict";
import { findHeld } from "../src/speech/held.js";
import { SAMPLE_RATE } from "../src/speech/listening.js";
import { picture } from "../src/speech/spectrum.js";

/** A buzz shaped by three resonances, close enough to a vowel. */
function vowel(seconds, [first, second, third]) {
  return Array.from({ length: seconds * SAMPLE_RATE }, (_, i) => {
    let sample = 0;
    for (let h = 1; h * 120 < 4000; h++) {
      const hz = h * 120;
      const gain = Math.exp(-(((hz - first) / 150) ** 2)) + 0.5 * Math.exp(-(((hz - second) / 200) ** 2)) + 0.25 * Math.exp(-(((hz - third) / 250) ** 2)) + 0.002;
      sample += gain * Math.sin((2 * Math.PI * hz * i) / SAMPLE_RATE);
    }
    return sample * 0.08;
  });
}
const hush = (seconds) => Array.from({ length: seconds * SAMPLE_RATE }, (_, i) => Math.sin(i * 12.9898) * 0.0005);
const sound = (samples) => picture(Float32Array.from(samples));
const AH = [730, 1090, 2440];
const EE = [270, 2290, 3010];
const OO = [300, 870, 2240];

test("a vowel held for a second is found", () => {
  const [held, ...others] = findHeld(sound([...hush(0.5), ...vowel(0.15, EE), ...vowel(1, AH), ...vowel(0.15, OO), ...hush(0.5)]));
  assert.equal(others.length, 0);
  assert.ok(Math.abs(held.start - 0.65) < 0.1 && Math.abs(held.seconds - 1) < 0.15, JSON.stringify(held));
});

test("ordinary syllables are not", () => {
  const syllables = [AH, EE, OO, AH, OO, EE, AH].flatMap((sound) => vowel(0.18, sound));
  assert.deepEqual(findHeld(sound([...hush(0.5), ...syllables, ...hush(0.5)])), []);
});

test("neither is silence", () => {
  assert.deepEqual(findHeld(picture(new Float32Array(SAMPLE_RATE * 2))), []);
  assert.deepEqual(findHeld(picture(new Float32Array(0))), []);
});
