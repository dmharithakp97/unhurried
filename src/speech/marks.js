import { analyse } from "./disfluency.js";

const HAS_WORD = /[\p{L}\p{N}]/u;
const NEARBY = 0.3;
const LEADS_UP_TO = 0.6;
const FIRST_SOUND = /^(sch|scr|spl|spr|squ|str|thr|shr|ch|gh|kn|ph|qu|sh|sk|sl|sm|sn|sp|st|sw|th|tr|tw|wh|wr|bl|br|cl|cr|dr|fl|fr|gl|gr|pl|pr|[\p{L}\p{N}])/iu;

/** "Bl" for "Blue," and "th" for "the". */
export const firstSound = (word) => word.replace(/^[^\p{L}\p{N}]+/u, "").match(FIRST_SOUND)?.[0] ?? "";

/**
 * What was said, word by word, with every repeat, held sound and silence marked where it happened:
 * { text }, { text, again: "sound" | "word" | "phrase" | "filler" }, { text, held: seconds } or { pause: seconds }.
 */
export function mark(words, { pauses = [], held = [], repeated = [] } = {}) {
  const said = words.filter((word) => HAS_WORD.test(word.text));
  const { kept, noticed } = analyse(said.map((word) => word.text).join(" "));
  const stays = new Map(kept.map((token) => [token.index, token]));
  const why = new Map();
  for (const { type, from, to } of noticed) {
    for (let i = from; i <= to; i++) if (!why.has(i)) why.set(i, type);
  }
  const longest = new Map();
  for (const sound of held) {
    const shared = said.map((word) => Math.min(word.end + NEARBY, sound.end) - Math.max(word.start - NEARBY, sound.start));
    const most = Math.max(...shared);
    if (most > 0) longest.set(shared.indexOf(most), sound.seconds);
  }

  // Repeats that were heard but not written: the word they led up to gets its first sound again.
  const heardAgain = new Set();
  for (const { start, end } of repeated) {
    const i = said.findIndex((word) => word.end > start && word.start < end + LEADS_UP_TO);
    if (i >= 0 && !why.has(i) && !why.has(i - 1)) heardAgain.add(i);
  }

  const waiting = [...pauses];
  return said.flatMap((word, i) => {
    const before = [];
    while (waiting.length && waiting[0].at <= word.start) before.push({ pause: round(waiting.shift().seconds) });
    const again = why.get(i);
    const longer = longest.has(i) ? { held: round(longest.get(i)) } : {};
    if (!again && heardAgain.has(i)) before.push({ text: `${firstSound(word.text)}-`, again: "sound" });
    if (!again) return [...before, { text: word.text, ...longer }];
    if (!stays.has(i)) return [...before, { text: word.text, again, ...longer }];
    // One written word such as "b-b-ball" holds both the repeat and the word itself.
    const { core, tail } = stays.get(i);
    const split = word.text.length - core.length - tail.length;
    return [...before, { text: word.text.slice(0, split), again, ...longer }, { text: word.text.slice(split) }];
  });
}

const round = (seconds) => Math.round(seconds * 10) / 10;

/** Runs of marked words count once: "pl pl pl plenty" is one repeated sound. */
export function moments(marked) {
  const found = [];
  marked.forEach((item, i) => {
    if (item.pause) found.push({ type: "pause", seconds: item.pause });
    if (item.held) found.push({ type: "held", seconds: item.held, word: item.text });
    if (!item.again) return;
    const previous = marked.slice(0, i).findLast((other) => !other.pause);
    if (previous?.again === item.again) return;
    const word = marked.slice(i).find((other) => other.text && !other.again)?.text ?? item.text;
    found.push({ type: item.again, word: item.again === "filler" ? item.text : word });
  });
  return found;
}
