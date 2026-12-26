import test from "node:test";
import assert from "node:assert/strict";
import { inOneAlphabet, joinLetters, readLetters } from "../src/engine/sinhala.js";
import { hash } from "../src/engine/words-likely.js";

const LETTERS = ["", "\u2047", " ", "a", "b", "c", "t"];
/** Moments where one letter is likely, or two almost equally: "a", "" for nothing, "a/b" for either. */
const moments = (...heard) => heard.map((sounds) => {
  const wanted = sounds.split("/").map((letter) => LETTERS.indexOf(letter));
  return Float32Array.from(LETTERS, (_, i) => (wanted.includes(i) ? Math.log((i === wanted[0] ? 0.55 : 0.45) / (wanted.length > 1 ? 1 : 0.55)) : -20));
});
/** A word list that finds every word as likely as the numbers given, whatever came before it. */
const list = (chances) => ({
  likely: { start: null, find: (word) => (word in chances ? 1 : 0), after: (_, word) => ({ chance: chances[word] ?? -8, state: null }) },
  known: { has: (word) => word in chances, begins: (piece) => Object.keys(chances).some((word) => word.startsWith(piece)) },
});

test("letters held over several moments are written once, and a gap makes a double letter", () => {
  const words = readLetters(moments("b", "b", "a", "a", "", "a", "t"), LETTERS, list({ baat: -1 }));
  assert.deepEqual(words, [{ text: "baat", from: 0, to: 7 }]);
});

test("the likelier word wins when the sound could be either", () => {
  const heard = moments("b/c", "a", "t", " ", "a", "t");
  assert.equal(readLetters(heard, LETTERS, list({ bat: -4, cat: -1, at: -1 })).map((w) => w.text).join(" "), "cat at");
  assert.equal(readLetters(heard, LETTERS, list({ bat: -1, cat: -4, at: -1 })).map((w) => w.text).join(" "), "bat at");
});

test("each word knows when it was said", () => {
  assert.deepEqual(readLetters(moments("", "a", "t", " ", "", "c", "a", "t", ""), LETTERS, list({ cat: -1, at: -1 })), [{ text: "at", from: 1, to: 3 }, { text: "cat", from: 5, to: 8 }]);
});

test("nothing heard gives no words", () => {
  assert.deepEqual(readLetters(moments("", ""), LETTERS, list({})), []);
});

test("a word is written in one alphabet", () => {
  assert.deepEqual(["ඩොක්tර", "meeting", "ගෙදර", "pලෑන්"].map(inOneAlphabet), ["ඩොක්ට්ර", "meeting", "ගෙදර", "ප්ලෑන්"]);
});

test("ර and ය join the letter before them", () => {
  assert.equal(joinLetters("ශ්රී"), "ශ්\u200dරී");
  assert.equal(joinLetters("විද්යාව"), "විද්\u200dයාව");
  assert.equal(joinLetters("කාර්යය"), "කාර්යය");
});

test("words are looked up by the same number KenLM gives them", () => {
  assert.equal(hash("hello world").toString(16), "d3ba2368a832afce");
});
