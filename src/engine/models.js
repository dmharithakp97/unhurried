const RELEASES = "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/";
const SHANAKA = "https://huggingface.co/shanaka95/sinhala-stt/resolve/main/";

/** NVIDIA Parakeet speech models (CC BY 4.0), converted for this engine by the sherpa-onnx project. */
export const MODELS = {
  careful: { folder: "sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8", megabytes: 482, sure: -0.18 },
  quick: { folder: "sherpa-onnx-nemo-parakeet_tdt_transducer_110m-en-36000-int8", megabytes: 108, sure: -0.23 },
};

export const FILES = { encoder: "encoder.int8.onnx", decoder: "decoder.int8.onnx", joiner: "joiner.int8.onnx", tokens: "tokens.txt" };

export const downloadFrom = (folder) => `${RELEASES}${folder}.tar.bz2`;

/** shanaka95's sinhala-stt (CC BY-NC 4.0, so not for a paid app): the model, its letters, and which words follow which. */
export const SINHALA = "sinhala-stt";
export const SINHALA_FILES = {
  "chars.json": `${SHANAKA}latest/chars.json`,
  "lm_words.txt": `${SHANAKA}lm_words.txt`,
  "lm.bin": `${SHANAKA}lm.bin`,
  "model.int8.onnx": `${SHANAKA}latest/model.int8.onnx`,
};
