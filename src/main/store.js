import fs from "node:fs";
import path from "node:path";

const DEFAULTS = {
  shortcut: "Control+Shift+Space",
  microphone: "default",
  model: "careful",
  sinhala: false,
  takeOutRepeats: true,
  takeOutFillers: true,
  keepHistory: true,
  showMarks: true,
};
const MOST_ENTRIES = 2000;

/** Settings and past dictations, as two readable files in the app's own folder. */
export class Store {
  constructor(folder) {
    this.settingsFile = path.join(folder, "settings.json");
    this.historyFile = path.join(folder, "history.json");
    this.settings = { ...DEFAULTS, ...read(this.settingsFile, {}) };
    this.history = read(this.historyFile, []);
  }

  change(changes) {
    for (const key of Object.keys(DEFAULTS)) if (key in changes) this.settings[key] = changes[key];
    write(this.settingsFile, this.settings);
    return this.settings;
  }

  add(entry) {
    this.history = [entry, ...this.history].slice(0, MOST_ENTRIES);
    write(this.historyFile, this.history);
  }

  update(id, changes) {
    const entry = this.history.find((e) => e.id === id);
    if (!entry) return;
    Object.assign(entry, changes);
    write(this.historyFile, this.history);
  }

  remove(id) {
    this.history = id ? this.history.filter((e) => e.id !== id) : [];
    write(this.historyFile, this.history);
  }
}

function read(file, fallback) {
  if (!fs.existsSync(file)) return fallback;
  try {
    return JSON.parse(fs.readFileSync(file, "utf8"));
  } catch {
    fs.renameSync(file, `${file}.damaged`);
    return fallback;
  }
}

function write(file, contents) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(`${file}.new`, JSON.stringify(contents, null, 1));
  fs.renameSync(`${file}.new`, file);
}
