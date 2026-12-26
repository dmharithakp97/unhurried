import {
  CLAUSE_EDGES, DOUBLED_ON_PURPOSE, FILLERS, HYPHENATED_ON_PURPOSE, NEVER_LAST, NUMBERS,
  PHRASES_DOUBLED_ON_PURPOSE, PREFIXES, SHORT_WORDS, SINHALA_SAID_ONCE,
  SUBORDINATORS, TITLES,
} from "./words.js";

// Sinhala vowel signs are marks, not letters, and belong to the word.
const PARTS = /^([^\p{L}\p{N}]*)(.*?)([^\p{L}\p{M}\p{N}]*)$/u;
const SINHALA = /\p{Script=Sinhala}/u;
const ENDS_SENTENCE = /[.?!]["')\]]*$/;
const CUT_OFF = /^(-|–|—|…|\.\.\.)/;
const LONGEST_REPEATED_PHRASE = 6;
// "buh", "wha" and "mo": the start of a word that never got its end.
const UNFINISHED_SYLLABLE = /^[b-df-hj-np-tv-z]{1,3}[aeiou]h?$/;
const ALTERNATIVE_LETTERS = [
  [/^on(e|ce)/, "w"], [/^(u|eu)/, "y"], [/^ph/, "f"], [/^[ckq]/, "ckq"], [/^(s|z|c[eiy])/, "scz"], [/^(j|g)/, "jg"],
];

const isUpper = (s) => s !== s.toLowerCase();
const isAcronym = (s) => s.length > 1 && s === s.toUpperCase() && s !== s.toLowerCase();
const isNumber = (key) => NUMBERS.has(key) || /\d/.test(key);
const capitalise = (s) => s.charAt(0).toUpperCase() + s.slice(1);
const endsSentence = (token) => ENDS_SENTENCE.test(token.tail);

/** The letters a recogniser might write for the start of a word: "n" for "known", "w" for "one", "r" in "bravo". */
function startingLetters(word) {
  const spelled = /^[aeiou]/.test(word) ? "aeiou" : word.match(/^[^aeiou]*/)[0];
  return spelled + ALTERNATIVE_LETTERS.filter(([start]) => start.test(word)).map(([, letters]) => letters).join("");
}

export function parse(text) {
  const tokens = [];
  for (const raw of text.trim().split(/\s+/).filter(Boolean)) {
    const [, lead, core, tail] = raw.match(PARTS);
    if (!core) {
      if (tokens.length) tokens.at(-1).tail += ` ${raw}`;
      continue;
    }
    tokens.push({ lead, core, tail, key: core.toLowerCase().replaceAll("’", "'"), index: tokens.length });
  }
  return tokens;
}

/** "b-b-ball" and "I-I-I": pieces of one word joined by hyphens. */
function joinedRepeat(core) {
  const key = core.toLowerCase();
  if (HYPHENATED_ON_PURPOSE.has(key)) return null;
  const parts = core.split(/[-–—]+/);
  if (parts.length < 2) return null;
  const last = parts.at(-1);
  const pieces = parts.slice(0, -1).map((p) => p.toLowerCase());
  const isPiece = (p) => p && last.toLowerCase().startsWith(p) && (p.length <= 4 || p === last.toLowerCase());
  const isSameSound = pieces.length > 1 && pieces[0].length > 0 && pieces[0].length <= 3 && pieces.every((p) => p === pieces[0]);
  if (!last || (!pieces.every(isPiece) && !isSameSound)) return null;
  if (pieces.length === 1 && PREFIXES.has(pieces[0])) return null;
  return { kept: last, whole: pieces.every((p) => p === last.toLowerCase()) };
}

/** Sinhala comes without full stops, so a capital after it starts an English sentence: "ලැයිස්තුවට Well, I don't". */
function startsSentence(live, at) {
  return at === 0 || endsSentence(live[at - 1]) || (isUpper(live[at].core) && SINHALA.test(live[at - 1].key));
}

/** "st- stop", "co covert", "b ball", "n known", "buh ball": a piece of the word that follows it. */
function isPieceOfNext(live, at) {
  const token = live[at];
  const next = live[at + 1];
  if (!next || isNumber(token.key)) return false;
  const leadsIn = next.key.length > token.key.length && next.key.startsWith(token.key);
  const isWord = SHORT_WORDS.has(token.key) || token.key.length > 4;
  if (CUT_OFF.test(token.tail)) return leadsIn || (!isWord && next.key[0] === token.key[0]);
  // Many short Sinhala words begin longer ones: "මේ" and "මේක" are both words.
  if (SINHALA.test(token.key)) return false;
  const isSound = /^[b-hj-np-z]$/.test(token.key) || UNFINISHED_SYLLABLE.test(token.key);
  const soundsLikeIt = isSound && startingLetters(next.key).includes(token.key[0]);
  const isTitle = TITLES.has(token.key) && isUpper(token.core) && isUpper(next.core);
  if (isWord || isTitle || isAcronym(token.core) || !(leadsIn || soundsLikeIt)) return false;
  if (isUpper(token.core) && !startsSentence(live, at)) return isUpper(next.core);
  return true;
}

/** "the d the driver": a word broken off, then started again from the word before it. */
function isBrokenOff(live, at) {
  const [before, token, again, whole] = live.slice(at - 1, at + 3);
  if (at === 0 || !whole || before.key !== again.key || isNumber(token.key)) return false;
  const isWord = SHORT_WORDS.has(token.key) || token.key.length > 4 || SINHALA.test(token.key);
  return !isWord && !isAcronym(token.core) && whole.key.length > token.key.length && whole.key.startsWith(token.key);
}

function sameWords(live, a, b, size) {
  for (let k = 0; k < size; k++) if (live[a + k].key !== live[b + k].key) return false;
  return true;
}

function clauseHasSubordinator(live, at) {
  for (let i = at - 1; i >= 0; i--) {
    if (endsSentence(live[i]) || live[i].tail.includes(",")) return false;
    if (SUBORDINATORS.has(live[i].key)) return true;
  }
  return false;
}

/** Whether saying these words again was deliberate, or where one sentence stops and the next begins. */
function isDeliberate(live, at, size, copies) {
  const phrase = live.slice(at, at + size);
  const key = phrase.map((t) => t.key).join(" ");
  if (phrase.every((t) => isNumber(t.key))) return true;
  const last = phrase.at(-1);
  if (endsSentence(last) && !startsSentence(live, at) && !NEVER_LAST.has(last.key)) return true;
  if (copies > 2) return false;
  if (size === 1 && (DOUBLED_ON_PURPOSE.has(key) || (SINHALA.test(key) && !SINHALA_SAID_ONCE.has(key)))) return true;
  if (size > 1 && PHRASES_DOUBLED_ON_PURPOSE.has(key)) return true;
  return CLAUSE_EDGES.has(last.key) && clauseHasSubordinator(live, at + size - 1);
}

function findRepeat(live) {
  for (let size = Math.min(LONGEST_REPEATED_PHRASE, live.length >> 1); size >= 1; size--) {
    for (let at = 0; at + 2 * size <= live.length; at++) {
      let copies = 1;
      while (at + (copies + 1) * size <= live.length && sameWords(live, at, at + copies * size, size)) copies++;
      if (copies > 1 && !isDeliberate(live, at, size, copies)) return { at, size, copies };
    }
  }
  return null;
}

/**
 * Finds the parts of a sentence that were stuttered or filled a gap.
 * Returns the words worth keeping, and what was noticed along the way.
 */
export function analyse(text, { fillers = true } = {}) {
  const tokens = parse(text);
  const noticed = [];
  const note = (type, group, word) => noticed.push({ type, word, from: group[0].index, to: group.at(-1).index });

  let live = tokens;
  for (const token of tokens) {
    const joined = joinedRepeat(token.core);
    if (!joined) continue;
    note(joined.whole ? "word" : "sound", [token], joined.kept);
    if (startsSentence(tokens, token.index)) joined.kept = capitalise(joined.kept);
    token.core = joined.kept;
    token.key = joined.kept.toLowerCase();
  }

  if (fillers) {
    live = live.filter((token, at) => {
      if (!FILLERS.has(token.key) || isAcronym(token.core)) return true;
      note("filler", [token], token.key);
      passOnPunctuation(live, at);
      return false;
    });
  }

  for (;;) {
    const piece = live.findIndex((_, at) => isPieceOfNext(live, at) || isBrokenOff(live, at));
    if (piece >= 0) {
      const token = live[piece];
      const next = live[isPieceOfNext(live, piece) ? piece + 1 : piece + 2];
      note("sound", [token], next.key);
      if (startsSentence(live, piece)) next.core = capitalise(next.core);
      live = live.toSpliced(piece, 1);
      continue;
    }
    const repeat = findRepeat(live);
    if (!repeat) break;
    const { at, size, copies } = repeat;
    const dropped = live.slice(at, at + size * (copies - 1));
    const kept = live[at + size * (copies - 1)];
    note(size === 1 ? "word" : "phrase", dropped, live.slice(at, at + size).map((t) => t.key).join(" "));
    noticed.at(-1).times = copies;
    if (startsSentence(live, at)) kept.core = capitalise(kept.core);
    else if (endsSentence(dropped.at(-1)) && !isUpper(dropped.at(-size).core)) kept.core = kept.core.toLowerCase();
    live = live.toSpliced(at, dropped.length);
  }

  return { kept: live, noticed };
}

/** Dropping "um" from "I want, um, to go" should also drop the comma that only made room for it. */
function passOnPunctuation(live, at) {
  const token = live[at];
  const before = live[at - 1];
  const after = live[at + 1];
  if (after && startsSentence(live, at)) after.core = capitalise(after.core);
  if (!before || endsSentence(before)) return;
  if (endsSentence(token)) before.tail = token.tail;
  else if (before.tail === "," && token.tail === "," && !startsSentence(live, at - 1)) before.tail = "";
}

export function write(tokens) {
  return tokens.map((t) => t.lead + t.core + t.tail).join(" ");
}

/** What the person meant to say, from what a recogniser heard. */
export function smooth(text, options) {
  return write(analyse(text, options).kept);
}
