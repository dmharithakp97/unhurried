import { firstSound, moments } from "./marks.js";

const bare = (word) => word.replace(/^[^\p{L}\p{N}]+|[^\p{L}\p{M}\p{N}]+$/gu, "");

/** Counts words whatever their capitals, and names each the way it is written inside a sentence. */
const most = (items) => {
  const counts = new Map();
  for (const item of items) {
    const key = item.toLowerCase();
    const { name = item, times = 0 } = counts.get(key) ?? {};
    counts.set(key, { name: item === key ? item : name, times: times + 1 });
  }
  return [...counts.values()].sort((a, b) => b.times - a.times || a.name.localeCompare(b.name));
};

/** Adds up what was noticed across dictations. */
export function summarise(entries) {
  const marked = entries.filter((entry) => entry.said);
  const found = marked.flatMap((entry) => moments(entry.said));
  const of = (...types) => found.filter((moment) => types.includes(moment.type));
  const repeats = of("sound", "word", "phrase");
  const held = of("held");
  const pauses = of("pause").map((moment) => moment.seconds);
  const fillers = of("filler");
  return {
    dictations: marked.length,
    words: marked.reduce((n, entry) => n + entry.said.filter((item) => item.text && !item.again).length, 0),
    repeats: repeats.length,
    sounds: most(of("sound").map((moment) => firstSound(moment.word).toLowerCase()).filter(Boolean)),
    repeatedWords: most(repeats.map((moment) => bare(moment.word))),
    held: held.length,
    heldWords: most(held.map((moment) => bare(moment.word))),
    pauses: pauses.length,
    longestPause: Math.max(0, ...pauses),
    fillers: most(fillers.map((moment) => bare(moment.word))),
  };
}
