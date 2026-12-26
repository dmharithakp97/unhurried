import test from "node:test";
import assert from "node:assert/strict";
import { Dictation } from "../src/engine/dictation.js";
import { SAMPLE_RATE } from "../src/speech/listening.js";

const CHUNK = SAMPLE_RATE / 10;
const FRAME = SAMPLE_RATE / 100;
const sound = (seconds, level) => Float32Array.from({ length: seconds * SAMPLE_RATE }, (_, i) => Math.sin(i * 0.06) * level + Math.sin(i * 12.9898) * 0.0005);
const silence = (seconds) => sound(seconds, 0);
/** One word a second. */
const speak = (words) => Array.from({ length: words }, () => [sound(0.7, 0.2), silence(0.3)]).flat();

/** Hears one word per burst of voice, and ends a sentence at every fourth, as well as at the end of whatever it is given. */
function pretend() {
  const calls = [];
  const recognise = async (samples) => {
    calls.push(samples.length / SAMPLE_RATE);
    const words = [];
    let quiet = 1;
    for (let at = 0; at + FRAME <= samples.length; at += FRAME) {
      if (samples.subarray(at, at + FRAME).some((s) => Math.abs(s) > 0.1)) {
        const start = at / SAMPLE_RATE;
        if (quiet > 0.15) words.push({ text: (words.length + 1) % 4 ? "word" : "end.", start, end: start + 0.7, pieces: [start] });
        quiet = 0;
      } else quiet += 0.01;
    }
    if (words.length) words.at(-1).text = "end.";
    return words;
  };
  return { recognise, calls };
}

async function dictate(recognise, ...sounds) {
  const dictation = new Dictation(recognise);
  for (const samples of sounds) {
    for (let at = 0; at < samples.length; at += CHUNK) {
      dictation.add(samples.subarray(at, at + CHUNK));
      await new Promise(setImmediate);
    }
  }
  return dictation.finish();
}

test("a short dictation is recognised once, at the end", async () => {
  const { recognise, calls } = pretend();
  assert.equal((await dictate(recognise, ...speak(3))).length, 3);
  assert.equal(calls.length, 1);
});

test("a long silence ends nothing and loses nothing", async () => {
  const { recognise } = pretend();
  const words = await dictate(recognise, ...speak(2), silence(30), ...speak(2));
  assert.equal(words.length, 4);
  assert.ok(Math.abs(words[2].start - 32) < 0.1, `the third word was at ${words[2].start}`);
});

test("finished sentences are written down during a pause, and never twice", async () => {
  const { recognise, calls } = pretend();
  const words = await dictate(recognise, ...speak(10), silence(1), ...speak(3));
  assert.equal(calls.length, 2);
  assert.ok(calls[1] < 7, `the last piece was ${calls[1]} s`);
  assert.deepEqual(words.map((w) => Math.round(w.start)), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13]);
});

test("minutes of speech come through whole", async () => {
  const { recognise, calls } = pretend();
  const words = await dictate(recognise, ...Array.from({ length: 12 }, () => [...speak(9), silence(2)]).flat());
  assert.equal(words.length, 108);
  assert.ok(calls.at(-1) < 20, `the last piece was ${calls.at(-1)} s`);
});

test("nothing said gives no words", async () => {
  const { recognise, calls } = pretend();
  assert.deepEqual(await dictate(recognise, silence(2)), []);
  assert.equal(calls.length, 0);
});
