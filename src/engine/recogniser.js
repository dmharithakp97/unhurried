import { createRequire } from "node:module";
import path from "node:path";
import { SAMPLE_RATE } from "../speech/listening.js";
import { FILES, MODELS } from "./models.js";

const TOKEN_SECONDS = 0.08;

/** Pieces of words become words; a piece that starts with a space starts a word. */
export function toWords({ tokens, timestamps }) {
  const words = [];
  tokens.forEach((token, i) => {
    if (token.startsWith(" ") || !words.length) words.push({ text: "", start: timestamps[i], end: 0, pieces: [] });
    const word = words.at(-1);
    word.text += token.trim();
    word.end = timestamps[i] + TOKEN_SECONDS;
    word.pieces.push(timestamps[i]);
  });
  return words.filter((word) => word.text);
}

/** Loads a speech model and returns a function from sound to words. */
export async function loadRecogniser(models, name, numThreads) {
  const sherpa = createRequire(import.meta.url)("sherpa-onnx-node");
  const file = (part) => path.join(models, MODELS[name].folder, FILES[part]);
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
    return toWords(await recogniser.decodeAsync(stream));
  };
}
