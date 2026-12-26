import { range } from "./listening.js";

const APART = 5;
const SAME = 0.94;
const LOUD_ENOUGH = 0.45;
const FORGIVEN = 2;
const LONG = 0.45;

/** One frame's colour, averaged with its neighbours, with loudness taken out so only the kind of sound is left. */
function shape(frames, f) {
  const [before, here, after] = [frames[f - 1] ?? frames[f], frames[f], frames[f + 1] ?? frames[f]];
  const colour = here.map((level, band) => (before[band] + level + after[band]) / 3);
  const mean = colour.reduce((sum, level) => sum + level, 0) / colour.length;
  const size = Math.sqrt(colour.reduce((sum, level) => sum + (level - mean) ** 2, 0)) || 1;
  return colour.map((level) => (level - mean) / size);
}

/**
 * Sounds that stayed the same for almost half a second, like the start of "sssso". The limits were chosen on LibriSpeech,
 * where they mark ordinary speech about once in 16 minutes. Real held sounds waver, so expect it to miss many.
 */
export function findHeld({ levels, frames }) {
  if (!levels.length) return [];
  const { quiet, loud } = range(levels);
  const enough = quiet + (loud - quiet) * LOUD_ENOUGH;
  const shapes = frames.map((_, f) => shape(frames, f));

  const held = [];
  let start = -1;
  let last = -1;
  const close = () => {
    const seconds = (last - start + 1) / 100;
    if (start >= 0 && seconds > LONG) held.push({ start: start / 100, end: (last + 1) / 100, seconds });
    start = -1;
  };
  for (let f = APART; f < shapes.length; f++) {
    const alike = shapes[f].reduce((sum, level, band) => sum + level * shapes[f - APART][band], 0);
    if (levels[f] >= enough && alike >= SAME) {
      if (start < 0) start = f - APART;
      last = f;
    } else if (f - last > FORGIVEN) close();
  }
  close();
  return held;
}
