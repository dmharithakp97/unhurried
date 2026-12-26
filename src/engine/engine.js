// Runs in its own process, so recognising speech never makes the windows or the keyboard wait.
import { analyse, write } from "../speech/disfluency.js";
import { findHeld } from "../speech/held.js";
import { findPauses, findSpeech, SAMPLE_RATE } from "../speech/listening.js";
import { mark } from "../speech/marks.js";
import { findRepeated } from "../speech/repeated.js";
import { picture } from "../speech/spectrum.js";
import { Dictation } from "./dictation.js";
import { loadRecogniser } from "./recogniser.js";

const { parentPort } = process;
const [models, model] = process.argv.slice(2);
const THREADS = 4;

const recogniser = loadRecogniser(models, model, THREADS);
recogniser.then(() => parentPort.postMessage({ type: "ready" }), fail);

let dictation = null;

const does = {
  start() {
    dictation = new Dictation(async (samples) => (await recogniser)(samples));
  },
  sound({ samples }) {
    dictation?.add(samples);
  },
  async finish({ id, takeOutRepeats, takeOutFillers }) {
    const finished = dictation;
    dictation = null;
    const words = await finished.finish();
    const heard = words.map((word) => word.text).join(" ");
    const text = takeOutRepeats ? write(analyse(heard, { fillers: takeOutFillers }).kept) : heard;
    parentPort.postMessage({ type: "written", id, text });

    const { samples } = finished;
    const sound = picture(samples);
    const said = mark(words, { pauses: findPauses(findSpeech(samples)), held: findHeld(sound), repeated: findRepeated(sound, words) });
    parentPort.postMessage({ type: "noticed", id, said, seconds: samples.length / SAMPLE_RATE });
  },
};

parentPort.on("message", async ({ data }) => {
  try {
    await does[data.type](data);
  } catch (error) {
    fail(error);
  }
});

function fail(error) {
  parentPort.postMessage({ type: "failed", message: String(error?.message ?? error) });
}
