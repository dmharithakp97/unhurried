import { createRequire } from "node:module";
import path from "node:path";
import { SAMPLE_RATE } from "../speech/listening.js";
import { FILES, MODELS } from "./models.js";

const TOKEN_SECONDS = 0.08;

/** Pieces of words become words; a piece that starts with a space starts a word. */
export function toWords({ tokens, timestamps, ys_log_probs: odds = [] }) {
  const words = [];
  tokens.forEach((token, i) => {
    if (token.startsWith(" ") || !words.length) words.push({ text: "", start: timestamps[i], end: 0, pieces: [], odds: [] });
    const word = words.at(-1);
    word.text += token.trim();
    word.end = timestamps[i] + TOKEN_SECONDS;
    word.pieces.push(timestamps[i]);
    word.odds.push(odds[i] ?? 0);
  });
  return words.filter((word) => word.text);
}

/**
 * Whether the English model was sure of what it heard. It writes something for any language, but guesses far more when
 * it isn't English: in 40 Sinhala and 36 English recordings, each model's limit separated the two without a mistake.
 */
export function isSure(words, limit) {
  const odds = words.flatMap((word) => word.odds);
  return odds.length > 0 && odds.reduce((sum, odd) => sum + odd, 0) / odds.length > limit;
}

/** Loads an English model and returns a function from sound to words, with how sure it must be of them to be right. */
export async function loadRecogniser(models, name, numThreads) {
  const sherpa = createRequire(import.meta.url)("sherpa-onnx-node");
  const { folder, sure: limit } = MODELS[name];
  const file = (part) => path.join(models, folder, FILES[part]);
  const recogniser = await sherpa.OfflineRecognizer.createAsync({
    featConfig: { sampleRate: SAMPLE_RATE, featureDim: 80 },
    modelConfig: {
      transducer: { encoder: file("encoder"), decoder: file("decoder"), joiner: file("joiner") },
      tokens: file("tokens"),
      modelType: "nemo_transducer",
      numThreads,
      provider: "cpu",
      debug: 0,
    },
  });
  return async (samples) => {
    const stream = recogniser.createStream();
    stream.acceptWaveform({ samples, sampleRate: SAMPLE_RATE });
    return { words: toWords(await recogniser.decodeAsync(stream)), limit };
  };
}
