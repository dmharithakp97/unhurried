// Runs in its own process, so recognising speech never makes the windows or the keyboard wait.
import path from "node:path";
import { analyse, write } from "../speech/disfluency.js";
import { findHeld } from "../speech/held.js";
import { findPauses, findSpeech, SAMPLE_RATE } from "../speech/listening.js";
import { mark } from "../speech/marks.js";
import { findRepeated } from "../speech/repeated.js";
import { picture } from "../speech/spectrum.js";
import { Dictation } from "./dictation.js";
import { SINHALA } from "./models.js";
import { loadRecogniser } from "./recogniser.js";
import { loadSinhala, prepareSinhala } from "./sinhala.js";

const { parentPort } = process;
const [models, model, withSinhala] = process.argv.slice(2);
const THREADS = 4;

// Both languages run on onnxruntime.dll, and Windows gives everyone the first copy it loads. The Sinhala one is newer and
// serves both, so it has to come first.
if (withSinhala) prepareSinhala();
const english = loadRecogniser(models, model, THREADS);
const sinhala = withSinhala ? english.then(() => loadSinhala(path.join(models, SINHALA), THREADS)) : null;
english.then(() => parentPort.postMessage({ type: "ready" }), fail);
sinhala?.catch(fail);

let dictation = null;

const does = {
  start() {
    dictation = new Dictation(async (samples) => (await english)(samples), sinhala && (async (samples) => (await sinhala)(samples)));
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
