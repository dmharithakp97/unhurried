# Third-party notices

Unhurried is free, and includes the work below. **It may not be sold as it is:** the Sinhala model is licensed for non-commercial use only. Everything else may also be used in a paid product, on the terms of its own licence.

## Speech models

**Parakeet TDT 0.6B v2** and **Parakeet TDT-CTC 110M**, by NVIDIA.
Licensed under [Creative Commons Attribution 4.0](https://creativecommons.org/licenses/by/4.0/).
Sources: [parakeet-tdt-0.6b-v2](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2), [parakeet-tdt_ctc-110m](https://huggingface.co/nvidia/parakeet-tdt_ctc-110m).
Changes: converted to ONNX and reduced to 8-bit numbers by the [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) project.

**sinhala-stt**, by shanaka95, with its Sinhala word model.
Licensed under [Creative Commons Attribution-NonCommercial 4.0](https://creativecommons.org/licenses/by-nc/4.0/).
Source: [shanaka95/sinhala-stt](https://huggingface.co/shanaka95/sinhala-stt). It was taught from Meta's omniASR-CTC-300M, which is under the Apache License 2.0.
Changes: none to the files. Unhurried reads them with its own code, which follows the model's `transcribe.py` (MIT, in `licences/sinhala-stt.txt`) and [pyctcdecode](https://github.com/kensho-technologies/pyctcdecode) (Apache 2.0, in `licences/apache-2.0.txt`).

## Software

| Name | Licence |
| --- | --- |
| [Electron](https://github.com/electron/electron) | MIT. It includes Chromium and FFmpeg; their notices are in `LICENSES.chromium.html`, next to the app. |
| [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) | Apache 2.0, in `licences/apache-2.0.txt` |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) | MIT, in `licences/onnxruntime.txt` |
| [Koffi](https://github.com/Koromix/koffi) | MIT, in `licences/koffi.txt` |
| [ios-keyboard-dictation](https://github.com/stephancill/ios-keyboard-dictation), which the iPhone keyboard's recorder follows | MIT, in `licences/ios-keyboard-dictation.txt` |
