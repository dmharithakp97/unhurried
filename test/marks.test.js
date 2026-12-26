import test from "node:test";
import assert from "node:assert/strict";
import { mark, moments } from "../src/speech/marks.js";

/** One word every half second. */
const say = (text) => text.split(" ").map((word, i) => ({ text: word, start: i / 2, end: i / 2 + 0.3 }));

test("repeated sounds and words are marked, the word itself is not", () => {
  assert.deepEqual(mark(say("the the b b boy was here")), [
    { text: "the", again: "word" }, { text: "the" },
    { text: "b", again: "sound" }, { text: "b", again: "sound" }, { text: "boy" }, { text: "was" }, { text: "here" },
  ]);
});

test("a repeat written as one word is split into the repeat and the word", () => {
  assert.deepEqual(mark(say("a b-b-ball, please")), [
    { text: "a" }, { text: "b-b-", again: "sound" }, { text: "ball," }, { text: "please" },
  ]);
});

test("a silence goes between the words it separated", () => {
  const marked = mark(say("I went home"), { pauses: [{ at: 0.8, seconds: 2.44 }] });
  assert.deepEqual(marked, [{ text: "I" }, { text: "went" }, { pause: 2.4 }, { text: "home" }]);
});

test("a held sound belongs to the word being said", () => {
  const words = [{ text: "so", start: 1, end: 1.1 }, { text: "we", start: 2, end: 2.1 }, { text: "went", start: 3.1, end: 3.2 }];
  const vowel = { start: 1.1, end: 1.8, seconds: 0.7 };
  const firstSound = { start: 2.3, end: 3.05, seconds: 0.75 };
  assert.deepEqual(mark(words, { held: [vowel, firstSound] }), [{ text: "so", held: 0.7 }, { text: "we" }, { text: "went", held: 0.8 }]);
});

test("a repeat that was heard but not written is shown before its word", () => {
  const marked = mark(say("three periods of time"), { repeated: [{ start: 0.45, end: 0.7 }] });
  assert.deepEqual(marked, [{ text: "three" }, { text: "p-", again: "sound" }, { text: "periods" }, { text: "of" }, { text: "time" }]);
  assert.deepEqual(moments(marked), [{ type: "sound", word: "periods" }]);
});

test("a repeat that was written is not marked twice", () => {
  const marked = mark(say("a b ball"), { repeated: [{ start: 0.45, end: 0.9 }] });
  assert.deepEqual(marked, [{ text: "a" }, { text: "b", again: "sound" }, { text: "ball" }]);
});

test("a run of repeats is one moment, even with a silence inside it", () => {
  const marked = mark(say("they pl pl pl plenty um yes"), { pauses: [{ at: 0.9, seconds: 1.5 }] });
  assert.deepEqual(moments(marked), [
    { type: "sound", word: "plenty" }, { type: "pause", seconds: 1.5 }, { type: "filler", word: "um" },
  ]);
});
