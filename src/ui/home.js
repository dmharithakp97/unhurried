import { summarise } from "../speech/summary.js";
import { keyNames } from "./keys.js";

const $ = (selector, within = document) => within.querySelector(selector);
const $$ = (selector) => [...document.querySelectorAll(selector)];
const PER_PAGE = 60;
const THIRTY_DAYS = 30 * 24 * 60 * 60 * 1000;
const FERMATA = '<svg viewBox="0 0 48 48" aria-hidden="true"><path d="M7 33a17 17 0 0 1 34 0" /><circle cx="24" cy="31" r="4.5" /></svg>';

let state = null;
let shown = PER_PAGE;
let choosing = false;

function element(tag, attributes = {}, ...children) {
  const node = Object.assign(document.createElement(tag), attributes);
  node.append(...children);
  return node;
}

const keys = (shortcut) => keyNames(shortcut).map((name) => element("kbd", { textContent: name }));
const day = new Intl.DateTimeFormat(undefined, { weekday: "long", day: "numeric", month: "long" });
const clock = new Intl.DateTimeFormat(undefined, { hour: "numeric", minute: "2-digit" });
const number = new Intl.NumberFormat();
const count = (n, one) => `${number.format(n)} ${n === 1 ? one : `${one}s`}`;
const times = (n) => ["once", "twice"][n - 1] ?? `${number.format(n)} times`;

// Pages

function open(page) {
  for (const section of $$("main > section")) section.hidden = section.id !== page;
  for (const tab of $$("nav button")) {
    if (tab.dataset.page === page) tab.setAttribute("aria-current", "page");
    else tab.removeAttribute("aria-current");
  }
  $("main").scrollTop = 0;
}

for (const tab of $$("nav button")) tab.addEventListener("click", () => open(tab.dataset.page));

// Dictations

/** One line of what was said: ties over repeats, a line over held sounds, a fermata for each silence. */
function said(items) {
  const line = element("p", { className: "said" });
  let run = [];
  const close = (word) => {
    const pieces = word ? [...run, word] : run;
    const tied = run.some((node) => node.dataset.again && node.dataset.again !== "filler");
    if (tied) line.append(element("span", { className: "tie", title: "Repeated" }, ...pieces.flatMap((node) => [node, " "]).slice(0, -1)), " ");
    else line.append(...pieces.flatMap((node) => [node, " "]));
    run = [];
  };
  for (const item of items) {
    if (item.pause) {
      const pause = element("span", { className: "pause", title: "Silence", innerHTML: FERMATA });
      pause.append(`${item.pause} s`);
      if (run.length) run.push(pause);
      else line.append(pause, " ");
      continue;
    }
    const word = element("span", { textContent: item.text });
    if (item.held) {
      word.classList.add("held");
      word.title = `Held for ${item.held} seconds`;
    }
    if (!item.again) {
      close(word);
      continue;
    }
    word.classList.add("again");
    word.dataset.again = item.again;
    run.push(word);
  }
  if (run.length) close();
  return line;
}

function dictation(entry, showMarks) {
  const copy = element("button", { type: "button", textContent: "Copy" });
  copy.addEventListener("click", () => {
    window.unhurried.copy(entry.text);
    copy.textContent = "Copied";
    setTimeout(() => (copy.textContent = "Copy"), 1500);
  });
  const remove = element("button", { type: "button", textContent: "Delete" });
  remove.addEventListener("click", () => window.unhurried.remove(entry.id));

  const marked = showMarks && entry.said?.some((item) => item.pause || item.again || item.held);
  return element(
    "article",
    {},
    element("time", { dateTime: entry.at, textContent: clock.format(new Date(entry.at)) }),
    element(
      "div",
      {},
      element("p", { className: "typed", textContent: entry.text }),
      ...(marked ? [said(entry.said)] : []),
      element("div", { className: "actions" }, copy, remove),
    ),
  );
}

function showDictations({ history, settings }) {
  $(".welcome").hidden = history.length > 0;
  $(".list-head").hidden = history.length === 0;
  const nodes = [];
  let heading = "";
  for (const entry of history.slice(0, shown)) {
    const date = day.format(new Date(entry.at));
    if (date !== heading) nodes.push(element("h2", { textContent: (heading = date) }));
    nodes.push(dictation(entry, settings.showMarks));
  }
  $(".list").replaceChildren(...nodes);
  $(".older").hidden = history.length <= shown;
}

$(".older").addEventListener("click", () => {
  shown += PER_PAGE;
  showDictations(state);
});

// Your speech

const named = (items, limit = 6) => items.slice(0, limit).map(({ name, times }) => (times > 1 ? `${name} (${times})` : name)).join(", ");

function showSpeech({ history }) {
  const since = Date.now() - THIRTY_DAYS;
  const s = summarise(history.filter((entry) => Date.parse(entry.at) > since));
  const rows = [
    s.words && { sign: "", what: count(s.words, "word"), more: [`In ${count(s.dictations, "dictation")}.`] },
    s.repeats && {
      sign: '<span class="tie">b b ball</span>',
      what: `Repeated ${times(s.repeats)}`,
      more: [
        `About ${Math.max(1, Math.round((100 * s.repeats) / s.words))} for every 100 words.`,
        s.sounds.length && `Sounds you repeated: ${named(s.sounds)}.`,
        `Words it happened on: ${named(s.repeatedWords)}.`,
      ],
    },
    s.held && { sign: '<span class="held">so</span>', what: `Held a sound ${times(s.held)}`, more: [`On: ${named(s.heldWords)}.`] },
    s.pauses && {
      sign: FERMATA,
      what: `Went quiet ${times(s.pauses)}`,
      more: [`The longest lasted ${s.longestPause} seconds, and it kept listening.`],
    },
    s.fillers.length && { sign: "um", what: `Said ${named(s.fillers, 3)}`, more: [] },
  ].filter(Boolean);
  $(".noticed").replaceChildren(
    ...rows.map(({ sign, what, more }) =>
      element(
        "div",
        {},
        element("span", { className: "sign", innerHTML: sign, ariaHidden: "true" }),
        element("dt", { textContent: what }),
        ...more.filter(Boolean).map((text) => element("dd", { textContent: text })),
      ),
    ),
  );
  $(".empty").hidden = rows.length > 0;
}

// Settings

function showSettings({ settings, status }) {
  $(".for-sinhala").hidden = !status.sinhala;
  for (const box of $$('input[type="checkbox"][data-setting]')) box.checked = settings[box.dataset.setting];
  $('[data-setting="model"]').value = settings.model;
  $('[data-setting="takeOutFillers"]').disabled = !settings.takeOutRepeats;
  if (!choosing) for (const place of $$(".keys")) place.replaceChildren(...keys(settings.shortcut));
}

async function showMicrophones() {
  const devices = (await navigator.mediaDevices.enumerateDevices()).filter((d) => d.kind === "audioinput" && !["default", "communications"].includes(d.deviceId));
  const chosen = state?.settings.microphone ?? "default";
  const options = [{ deviceId: "default", label: "The one Windows uses" }, ...devices];
  $('[data-setting="microphone"]').replaceChildren(...options.map((d) => element("option", { value: d.deviceId, textContent: d.label || "Microphone", selected: d.deviceId === chosen })));
}

for (const control of $$("[data-setting]")) {
  control.addEventListener("change", () => window.unhurried.change({ [control.dataset.setting]: control.type === "checkbox" ? control.checked : control.value }));
}
navigator.mediaDevices.addEventListener("devicechange", showMicrophones);

const NAMED_KEYS = { " ": "Space", ArrowUp: "Up", ArrowDown: "Down", ArrowLeft: "Left", ArrowRight: "Right" };
const help = $(".shortcut-help");
const helpText = help.textContent;

function stopChoosing(message = helpText) {
  choosing = false;
  help.textContent = message;
  showSettings(state);
}

$(".shortcut").addEventListener("click", () => {
  choosing = true;
  $(".shortcut .keys").textContent = "Press the new keys";
  help.textContent = "Hold Ctrl, Alt or Shift and press another key. Esc keeps the old one.";
});
$(".shortcut").addEventListener("blur", () => choosing && stopChoosing());
$(".shortcut").addEventListener("keydown", async (event) => {
  if (!choosing) return;
  event.preventDefault();
  if (event.key === "Escape") return stopChoosing();
  if (["Control", "Shift", "Alt", "Meta"].includes(event.key)) return;
  const held = [event.ctrlKey && "Control", event.altKey && "Alt", event.shiftKey && "Shift", event.metaKey && "Super"].filter(Boolean);
  const isFunctionKey = /^F\d+$/.test(event.key);
  if (!isFunctionKey && !held.some((key) => key !== "Shift")) return void (help.textContent = "Add Ctrl or Alt, so ordinary typing doesn't start a dictation.");
  const key = NAMED_KEYS[event.key] ?? (/^(Key|Digit)/.test(event.code) ? event.code.replace(/^(Key|Digit)/, "") : event.key);
  const worked = await window.unhurried.useShortcut([...held, key].join("+"));
  stopChoosing(worked ? helpText : "Another program already uses that one, so nothing changed.");
});

$(".delete-all").addEventListener("click", (event) => {
  const button = event.currentTarget;
  if (button.dataset.sure) {
    window.unhurried.remove(null);
    delete button.dataset.sure;
    button.textContent = "Delete all";
    return;
  }
  button.dataset.sure = "yes";
  button.textContent = "Delete all, for good";
});
$(".delete-all").addEventListener("blur", (event) => {
  delete event.currentTarget.dataset.sure;
  event.currentTarget.textContent = "Delete all";
});

// Notices

function showNotices({ status, settings }) {
  const notices = [];
  const change = () => {
    const button = element("button", { type: "button", textContent: "Choose another" });
    button.addEventListener("click", () => {
      open("settings");
      $(".shortcut").focus();
    });
    return button;
  };
  if (status.engine === "missing" && status.installed) notices.push(["Part of Unhurried is missing. Install it again and your dictations will still be here."]);
  if (status.engine === "missing" && !status.installed) notices.push(["The speech models aren't here yet. Run ", element("kbd", { textContent: "npm run setup" }), " in the Unhurried folder, then open the app again."]);
  if (status.engine === "stopped") notices.push(["The speech engine stopped working. Close Unhurried from its icon by the clock, then open it again."]);
  if (status.engine === "loading") notices.push(["Getting ready. You can already start talking, and the words will arrive in a few seconds."]);
  if (!status.shortcut) notices.push(["Another program is using ", element("span", { className: "keys" }, ...keys(settings.shortcut)), ". ", change(), "."]);
  if (!status.microphone) notices.push(["Unhurried can't reach the microphone. Check that it's plugged in, and that Windows lets desktop apps use it under Settings, Privacy & security, Microphone."]);
  if (status.problem) notices.push([`The speech engine reported a problem: ${status.problem}`]);
  $(".notices").replaceChildren(...notices.map((parts) => element("p", {}, ...parts)));
}

window.unhurried.onChange((next) => {
  const first = !state;
  state = next;
  showNotices(state);
  showDictations(state);
  showSpeech(state);
  showSettings(state);
  if (first) showMicrophones();
});
window.unhurried.hello();
