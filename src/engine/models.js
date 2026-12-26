const RELEASES = "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/";

/** NVIDIA Parakeet speech models (CC BY 4.0), converted for this engine by the sherpa-onnx project. */
export const MODELS = {
  careful: { folder: "sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8", megabytes: 482 },
  quick: { folder: "sherpa-onnx-nemo-parakeet_tdt_transducer_110m-en-36000-int8", megabytes: 108 },
};

export const FILES = { encoder: "encoder.int8.onnx", decoder: "decoder.int8.onnx", joiner: "joiner.int8.onnx", tokens: "tokens.txt" };

export const downloadFrom = (folder) => `${RELEASES}${folder}.tar.bz2`;
