// What the sound itself tells us: where someone was silent, and how to shorten that before recognition.

export const SAMPLE_RATE = 16000;
const FRAME = 160;
const PAD_FRAMES = 20;
const THIRD_OF_A_SECOND = 33;
const MICROPHONE_OFF = -90;
const LONGEST_SILENCE_KEPT = 0.6;
const LONG_PAUSE = 1;

/** Loudness of each 10 ms frame, in decibels. */
export function loudness(samples) {
  const frames = new Float32Array(Math.floor(samples.length / FRAME));
  for (let f = 0; f < frames.length; f++) {
    let sum = 0;
    for (let i = f * FRAME; i < (f + 1) * FRAME; i++) sum += samples[i] * samples[i];
    frames[f] = 10 * Math.log10(sum / FRAME + 1e-10);
  }
  return frames;
}

/** How loud the room and the voice are, each taken from a third of a second, so one word in a long silence still counts. */
export function range(frames) {
  const sorted = Float32Array.from(frames).sort();
  const firstReal = Math.max(0, sorted.findIndex((level) => level > MICROPHONE_OFF));
  const heard = sorted.subarray(firstReal);
  return {
    quiet: heard[Math.min(THIRD_OF_A_SECOND, Math.floor(0.1 * heard.length))],
    loud: heard[Math.max(0, heard.length - THIRD_OF_A_SECOND)],
  };
}

/** Stretches with a voice in them, in seconds. The threshold follows the room: a third of the way up from the background noise to the voice. */
export function findSpeech(samples) {
  const frames = loudness(samples);
  if (!frames.length) return [];
  const { quiet, loud } = range(frames);
  if (loud < -65) return [];
  const threshold = loud - quiet < 12 ? -Infinity : quiet + (loud - quiet) / 3;

  const spans = [];
  for (let f = 0; f < frames.length; f++) {
    if (frames[f] < threshold) continue;
    const from = Math.max(0, f - PAD_FRAMES);
    const to = Math.min(frames.length, f + 1 + PAD_FRAMES);
    const last = spans.at(-1);
    if (last && from <= last.to) last.to = to;
    else spans.push({ from, to });
  }
  return spans.map((s) => ({ start: (s.from * FRAME) / SAMPLE_RATE, end: (s.to * FRAME) / SAMPLE_RATE }));
}

/** Silences between words that lasted a second or more. */
export function findPauses(speech) {
  const pauses = [];
  for (let i = 1; i < speech.length; i++) {
    const seconds = speech[i].start - speech[i - 1].end;
    if (seconds >= LONG_PAUSE) pauses.push({ at: speech[i - 1].end, seconds });
  }
  return pauses;
}

/**
 * The same speech with long silences shortened, so a block costs no accuracy and no waiting.
 * `timeOf` turns a time in the shortened sound back into a time in the original.
 */
export function shortenSilences(samples, speech) {
  const margin = LONGEST_SILENCE_KEPT / 2;
  const keep = speech.map((span, i) => {
    const before = speech[i - 1];
    const after = speech[i + 1];
    const start = Math.max(span.start - margin, before ? (before.end + span.start) / 2 : 0);
    const end = Math.min(span.end + margin, after ? (span.end + after.start) / 2 : samples.length / SAMPLE_RATE);
    return { from: Math.round(start * SAMPLE_RATE), to: Math.round(end * SAMPLE_RATE) };
  });
  const short = new Float32Array(keep.reduce((n, part) => n + part.to - part.from, 0));
  let offset = 0;
  for (const part of keep) {
    short.set(samples.subarray(part.from, part.to), offset);
    part.offset = offset;
    offset += part.to - part.from;
  }
  const timeOf = (seconds) => {
    const part = keep.findLast((p) => p.offset <= seconds * SAMPLE_RATE);
    return part ? seconds + (part.from - part.offset) / SAMPLE_RATE : seconds;
  };
  return { samples: short, timeOf };
}

/** Cuts long dictation at its longest silences, so no piece is longer than the recogniser handles well. */
export function splitAtSilences(speech, longest = 25) {
  const pieces = [];
  let current = [];
  const length = (spans) => (spans.length ? spans.at(-1).end - spans[0].start : 0);
  for (const span of speech) {
    if (current.length && span.end - current[0].start > longest) {
      let cut = current.length;
      let widest = span.start - current.at(-1).end;
      for (let i = 1; i < current.length; i++) {
        const gap = current[i].start - current[i - 1].end;
        if (gap > widest && length(current.slice(0, i)) > longest / 3) [widest, cut] = [gap, i];
      }
      pieces.push(current.slice(0, cut));
      current = current.slice(cut);
    }
    current.push(span);
  }
  if (current.length) pieces.push(current);
  return pieces;
}
