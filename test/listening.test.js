import test from "node:test";
import assert from "node:assert/strict";
import { SAMPLE_RATE, findPauses, findSpeech, shortenSilences, splitAtSilences } from "../src/speech/listening.js";

/** [seconds, loudness] pairs become a rough voice; loudness 0 is a quiet room. */
function sound(...parts) {
  const out = [];
  for (const [seconds, level] of parts) {
    for (let i = 0; i < seconds * SAMPLE_RATE; i++) {
      out.push(Math.sin(i * 0.06) * level + Math.sin(i * 12.9898) * 0.0005);
    }
  }
  return Float32Array.from(out);
}
const near = (a, b, by = 0.05) => assert.ok(Math.abs(a - b) <= by, `${a} is not within ${by} of ${b}`);

test("finds the voice on both sides of a block", () => {
  const samples = sound([0.5, 0], [1, 0.2], [3, 0], [1, 0.2], [0.5, 0]);
  const speech = findSpeech(samples);
  assert.equal(speech.length, 2);
  const [pause] = findPauses(speech);
  near(pause.seconds, 2.6);
});

test("one word, then a minute of silence, then another word", () => {
  const speech = findSpeech(sound([1, 0.2], [60, 0], [1, 0.2]));
  assert.equal(speech.length, 2);
  near(findPauses(speech)[0].seconds, 59.6);
});

test("a short pause after long unbroken speech, from a microphone that starts with nothing at all", () => {
  const samples = sound([0.4, 0], [12, 0.2], [0.6, 0]);
  samples.fill(0, 0, 0.3 * SAMPLE_RATE);
  const speech = findSpeech(samples);
  assert.equal(speech.length, 1);
  near(speech[0].end, 12.6);
});

test("a soft sound next to a loud one still counts as speech", () => {
  const speech = findSpeech(sound([0.5, 0], [0.4, 0.01], [1, 0.3], [0.5, 0]));
  assert.equal(speech.length, 1);
  near(speech[0].start, 0.3);
});

test("silence stays silence", () => {
  assert.deepEqual(findSpeech(new Float32Array(SAMPLE_RATE)), []);
  assert.equal(shortenSilences(new Float32Array(SAMPLE_RATE), []).samples.length, 0);
});

test("a ten second block is shortened, a short gap is left as it was", () => {
  const long = sound([1, 0.2], [10, 0], [1, 0.2]);
  const shortened = shortenSilences(long, findSpeech(long));
  near(shortened.samples.length / SAMPLE_RATE, 3, 0.1);
  near(shortened.timeOf(0.5), 0.5);
  near(shortened.timeOf(2.5), 11.5, 0.1);
  const short = sound([1, 0.2], [0.7, 0], [1, 0.2]);
  assert.deepEqual(shortenSilences(short, findSpeech(short)).samples, short);
});

test("long dictation is cut at its widest pause", () => {
  const spans = [[0, 9], [10, 14], [18, 24], [24.5, 33]].map(([start, end]) => ({ start, end }));
  assert.deepEqual(splitAtSilences(spans).map((p) => p.length), [2, 2]);
  assert.equal(splitAtSilences(spans.slice(0, 3)).length, 1);
});
