import test from "node:test";
import assert from "node:assert/strict";
import { mark } from "../src/speech/marks.js";
import { summarise } from "../src/speech/summary.js";

const said = (text, more) => ({ said: mark(text.split(" ").map((word, i) => ({ text: word, start: i / 2, end: i / 2 + 0.3 })), more) });

test("adds up what was noticed", () => {
  const summary = summarise([
    said("The the b b ball went to D D David.", { pauses: [{ at: 0.9, seconds: 2.5 }] }),
    said("um the the st st stairs", { pauses: [{ at: 0.4, seconds: 4 }] }),
    { text: "from before marks were kept" },
  ]);
  assert.equal(summary.dictations, 2);
  assert.equal(summary.words, 7);
  assert.equal(summary.repeats, 5);
  assert.deepEqual(summary.sounds, [{ name: "b", times: 1 }, { name: "d", times: 1 }, { name: "st", times: 1 }]);
  assert.deepEqual(summary.repeatedWords, [{ name: "the", times: 2 }, { name: "ball", times: 1 }, { name: "David", times: 1 }, { name: "stairs", times: 1 }]);
  assert.deepEqual(summary.fillers, [{ name: "um", times: 1 }]);
  assert.equal(summary.pauses, 2);
  assert.equal(summary.longestPause, 4);
});

test("an empty history adds up to nothing", () => {
  const summary = summarise([]);
  assert.equal(summary.words, 0);
  assert.equal(summary.longestPause, 0);
});
