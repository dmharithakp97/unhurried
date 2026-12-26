import { keyNames } from "./keys.js";
import { openMicrophone } from "./microphone.js";

const pill = document.querySelector(".pill");
const title = document.querySelector(".title");
const hint = document.querySelector(".hint");
const WAITING_AFTER = 1200;
const QUIET = 0.012;

let microphone = null;
let lastVoice = 0;
let loudest = 0;

function say(state, heading, detail = "") {
  pill.dataset.state = state;
  delete pill.dataset.waiting;
  title.textContent = heading;
  hint.textContent = detail;
}

function follow(samples) {
  const level = Math.sqrt(samples.reduce((sum, s) => sum + s * s, 0) / (samples.length || 1));
  loudest = Math.max(loudest * 0.995, level, QUIET * 4);
  pill.style.setProperty("--voice", Math.min(1, level / loudest).toFixed(2));
  if (level > Math.max(QUIET, loudest * 0.12)) lastVoice = performance.now();
  const waiting = performance.now() - lastVoice > WAITING_AFTER;
  if (pill.dataset.state !== "listening" || waiting === "waiting" in pill.dataset) return;
  pill.toggleAttribute("data-waiting", waiting);
  title.textContent = waiting ? "Take your time" : "Listening";
}

const shows = {
  async listening({ shortcut, microphone: device }) {
    say("opening", "One moment", "Opening the microphone.");
    loudest = 0;
    microphone = openMicrophone(device, (samples) => {
      // Only sound that is really arriving counts as listening, or the first words would be lost.
      if (pill.dataset.state === "opening") {
        say("listening", "Listening", `${keyNames(shortcut).join("+")} when you're done. Esc to stop without typing.`);
        lastVoice = performance.now();
      }
      follow(samples);
      window.unhurried.sound(samples);
    });
    microphone.then(() => window.unhurried.microphone({ works: true }), () => window.unhurried.microphone({ works: false }));
  },
  async writing() {
    say("writing", "Writing it down");
    const close = await microphone.catch(() => null);
    await close?.();
    window.unhurried.soundEnded();
  },
  done: () => say("done", "Typed"),
  nothing: () => say("nothing", "No words that time", "Nothing was typed."),
  kept: ({ history }) => say("kept", "Not typed", history ? "It's in Unhurried if you want it." : ""),
  failed: ({ message }) => say("failed", "That didn't work", message),
};

window.unhurried.onPill(({ state, ...details }) => shows[state](details));
document.querySelector("button").addEventListener("click", () => window.unhurried.finish());
