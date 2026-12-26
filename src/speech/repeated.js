import { range } from "./listening.js";

const QUIET_BEFORE = 3;
const RISES_WITHIN = 8;
const PATCH = 10;
const NUDGE = 3;
const CLOSEST = 12;
const FURTHEST = 60;
const ALIKE = 0.8;
const MOST_WORDS = 2;
const JUST_BEFORE = 0.05;
const JUST_AFTER = 0.2;

/** Moments where the voice starts up again after a dip, as frame numbers. */
function findStarts(levels, low, high) {
  const starts = [];
  for (let f = QUIET_BEFORE; f + RISES_WITHIN <= levels.length; f++) {
    if (levels[f] < low || levels.subarray(f - QUIET_BEFORE, f).some((level) => level >= low)) continue;
    if (Math.max(...levels.subarray(f, f + RISES_WITHIN)) > high) starts.push(f);
  }
  return starts;
}

/**
 * Reads a tenth of a second of sound as one long list of numbers, so two of them can be compared however loud they were.
 * The person's usual colour is taken out first: any two sounds in one voice are a little alike.
 */
function reader(frames, voiced) {
  const usual = Array.from(frames[0], (_, band) => voiced.reduce((sum, frame) => sum + frame[band], 0) / voiced.length);
  return (from) => {
    if (from < 0 || from + PATCH > frames.length) return null;
    const patch = frames.slice(from, from + PATCH).flatMap((frame) => {
      const colour = Array.from(frame, (level, band) => level - usual[band]);
      const loudness = colour.reduce((sum, level) => sum + level, 0) / colour.length;
      return colour.map((level) => level - loudness);
    });
    const size = Math.sqrt(patch.reduce((sum, level) => sum + level ** 2, 0)) || 1;
    return patch.map((level) => level / size);
  };
}

/**
 * First sounds that came round again before the word did, like "p-p-periods". The recogniser usually writes only the
 * word, so this listens for the same short sound twice where only one of them has a word written for it. The limits
 * were chosen on LibriSpeech, with repeats added to it.
 */
export function findRepeated({ levels, frames }, words) {
  if (!levels.length) return [];
  const { quiet, loud } = range(levels);
  const low = quiet + (loud - quiet) * 0.35;
  const starts = findStarts(levels, low, quiet + (loud - quiet) * 0.6);
  if (starts.length < 2) return [];
  const patchAt = reader(frames, frames.filter((_, f) => levels[f] >= low));
  const isNear = (at, start) => at > start / 100 - JUST_BEFORE && at < start / 100 + JUST_AFTER;

  const found = [];
  for (const [i, start] of starts.entries()) {
    for (const earlier of starts.slice(0, i).filter((other) => start - other >= CLOSEST && start - other <= FURTHEST)) {
      const written = words.filter((word) => word.pieces.some((at) => at > earlier / 100 - JUST_BEFORE && at < start / 100 + JUST_AFTER));
      const eachHasItsWord = written.some((word) => isNear(word.start, start) && written.some((other) => other !== word && isNear(other.start, earlier)));
      if (written.length > MOST_WORDS || eachHasItsWord) continue;
      const now = patchAt(start - 1);
      let alike = -1;
      for (let nudge = -NUDGE; now && nudge <= NUDGE; nudge++) {
        const then = patchAt(earlier - 1 + nudge);
        if (then) alike = Math.max(alike, now.reduce((sum, level, k) => sum + level * then[k], 0));
      }
      if (alike < ALIKE) continue;
      const last = found.at(-1);
      if (last && earlier / 100 <= last.end + 0.05) last.end = Math.max(last.end, start / 100);
      else found.push({ start: earlier / 100, end: start / 100 });
    }
  }
  return found;
}
