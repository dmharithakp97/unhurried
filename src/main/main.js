import { randomUUID } from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { app, BrowserWindow, clipboard, globalShortcut, ipcMain, Menu, nativeImage, nativeTheme, screen, session, Tray, utilityProcess } from "electron";
import { FILES, MODELS, SINHALA, SINHALA_FILES } from "../engine/models.js";
import { Store } from "./store.js";
import { typeText } from "./typing.js";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "../..");
const ui = (file) => path.join(root, "src/ui", file);
const models = app.isPackaged ? path.join(process.resourcesPath, "models") : path.join(root, "models");

const PILL = { width: 372, height: 100 };
const PILL_FROM_BOTTOM = 28;
const PILL_STAYS = 1600;
const PAPER = { light: "#fbfbfa", dark: "#15171b" };
const INK = { light: "#15171b", dark: "#e9eaed" };

let store, home, pill, tray, engine;
let phase = "idle";
let current = null;
const status = { engine: "loading", shortcut: true, microphone: true, problem: "", installed: app.isPackaged, sinhala: Object.keys(SINHALA_FILES).every((file) => fs.existsSync(path.join(models, SINHALA, file))) };

if (!app.requestSingleInstanceLock()) app.quit();
app.setAppUserModelId("com.unhurried.desktop");
app.on("second-instance", showHome);
app.on("window-all-closed", () => {});
app.on("before-quit", () => (engine = null));
app.on("will-quit", () => globalShortcut.unregisterAll());

app.whenReady().then(() => {
  store = new Store(app.getPath("userData"));
  Menu.setApplicationMenu(null);
  keepEverythingLocal();
  makePill();
  makeTray();
  startEngine();
  status.shortcut = useShortcut(store.settings.shortcut);
  if (!process.argv.includes("--quiet")) showHome();
});

/** Pages may use the microphone and their own files, and nothing on the network. */
function keepEverythingLocal() {
  const allowed = (permission) => permission === "media";
  session.defaultSession.setPermissionRequestHandler((_, permission, answer) => answer(allowed(permission)));
  session.defaultSession.setPermissionCheckHandler((_, permission) => allowed(permission));
  session.defaultSession.webRequest.onBeforeRequest((request, answer) => answer({ cancel: !/^(file|devtools|blob|data):/.test(request.url) }));
}

// Windows

function page(file, options) {
  const window = new BrowserWindow({
    show: false,
    icon: ui("icon.png"),
    ...options,
    webPreferences: { preload: ui("preload.cjs"), backgroundThrottling: false, spellcheck: false },
  });
  window.loadFile(ui(file));
  window.webContents.setWindowOpenHandler(() => ({ action: "deny" }));
  window.webContents.on("will-navigate", (event) => event.preventDefault());
  return window;
}

function showHome() {
  if (!home) {
    const shade = nativeTheme.shouldUseDarkColors ? "dark" : "light";
    home = page("home.html", {
      width: 960,
      height: 720,
      minWidth: 560,
      minHeight: 480,
      title: "Unhurried",
      backgroundColor: PAPER[shade],
      titleBarStyle: "hidden",
      titleBarOverlay: { color: PAPER[shade], symbolColor: INK[shade], height: 44 },
    });
    home.once("ready-to-show", () => home.show());
    home.on("closed", () => (home = null));
    return;
  }
  if (home.isMinimized()) home.restore();
  home.show();
  home.focus();
}

nativeTheme.on("updated", () => {
  const shade = nativeTheme.shouldUseDarkColors ? "dark" : "light";
  home?.setBackgroundColor(PAPER[shade]);
  home?.setTitleBarOverlay({ color: PAPER[shade], symbolColor: INK[shade] });
});

/** Never takes the focus, so the cursor stays in the program being typed into. */
function makePill() {
  pill = page("pill.html", {
    ...PILL,
    frame: false,
    transparent: true,
    hasShadow: false,
    resizable: false,
    focusable: false,
    skipTaskbar: true,
    alwaysOnTop: true,
    title: "Unhurried",
  });
  pill.setAlwaysOnTop(true, "screen-saver");
  pill.webContents.once("did-finish-load", () => goFirst(pill.webContents.getOSProcessId()));
}

let hiding = null;
function tellPill(state, details = {}) {
  clearTimeout(hiding);
  pill.webContents.send("pill", { state, ...details });
  if (state === "listening") {
    const { x, y, width, height } = screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).workArea;
    pill.setBounds({ ...PILL, x: Math.round(x + (width - PILL.width) / 2), y: y + height - PILL.height - PILL_FROM_BOTTOM });
    pill.showInactive();
  } else if (state !== "writing") {
    hiding = setTimeout(() => pill.hide(), details.stays ?? PILL_STAYS);
  }
}

function makeTray() {
  tray = new Tray(nativeImage.createFromPath(ui("tray.png")));
  tray.setToolTip("Unhurried");
  tray.on("click", showHome);
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: "Open Unhurried", click: showHome },
    { label: "Start or finish dictation", click: toggle },
    { type: "separator" },
    { label: "Quit", click: () => app.quit() },
  ]));
}

function tellHome() {
  home?.webContents.send("changed", { status, settings: { ...store.settings, openAtLogin: opensAtLogin() }, history: store.history });
}

// Dictation

function toggle() {
  if (phase === "idle") start();
  else if (phase === "listening") finish(true);
}

function start() {
  if (status.engine === "missing" || status.engine === "stopped") return showHome();
  phase = "listening";
  current = { id: randomUUID(), sound: [], ended: false, typeIt: true, retried: false };
  engine.postMessage({ type: "start" });
  globalShortcut.register("Escape", () => finish(false));
  tellPill("listening", { shortcut: store.settings.shortcut, microphone: store.settings.microphone });
}

function finish(typeIt) {
  if (phase !== "listening") return;
  phase = "writing";
  current.typeIt = typeIt;
  globalShortcut.unregister("Escape");
  tellPill("writing");
}

function askForText() {
  const { takeOutRepeats, takeOutFillers } = store.settings;
  engine.postMessage({ type: "finish", id: current.id, takeOutRepeats, takeOutFillers });
}

async function written({ id, text }) {
  if (id !== current?.id) return;
  const { typeIt } = current;
  if (text && store.settings.keepHistory) store.add({ id, at: new Date().toISOString(), text });
  if (!text) tellPill("nothing");
  else if (!typeIt) tellPill("kept", { history: store.settings.keepHistory });
  else if (await typeText(`${text} `, pill.getNativeWindowHandle()).catch(() => false)) tellPill("done");
  else {
    clipboard.writeText(text);
    tellPill("failed", { message: "Windows blocked the typing. Press Ctrl+V to paste it yourself.", stays: 6000 });
  }
  current = null;
  phase = "idle";
  tellHome();
}

function giveUp(message) {
  globalShortcut.unregister("Escape");
  tellPill("failed", { message, stays: 5000 });
  current = null;
  phase = "idle";
}

// The engine

/** Someone is waiting while the microphone opens and the words are written, so background programs give way. */
function goFirst(pid) {
  try {
    os.setPriority(pid, os.constants.priority.PRIORITY_ABOVE_NORMAL);
  } catch {
    // Some managed PCs don't allow it; the app still works, only slower when the PC is busy.
  }
}

const isInstalled = (model) => Object.values(FILES).every((file) => fs.existsSync(path.join(models, MODELS[model].folder, file)));

function startEngine() {
  const model = store.settings.model;
  if (!isInstalled(model)) {
    status.engine = "missing";
    return;
  }
  status.engine = "loading";
  status.problem = "";
  const withSinhala = status.sinhala && store.settings.sinhala;
  engine = utilityProcess.fork(path.join(root, "src/engine/engine.js"), [models, model, ...(withSinhala ? ["sinhala"] : [])], { serviceName: "Unhurried speech" });
  const started = engine;
  engine.once("spawn", () => goFirst(started.pid));
  engine.on("message", (message) => {
    if (message.type === "ready") status.engine = "ready";
    if (message.type === "written") return written(message);
    if (message.type === "noticed") store.update(message.id, { said: message.said, seconds: message.seconds });
    if (message.type === "failed") {
      status.problem = message.message;
      if (current) giveUp("Something went wrong while writing that down.");
    }
    tellHome();
  });
  engine.on("exit", () => {
    if (engine !== started) return;
    if (status.engine !== "ready" || current?.retried) {
      status.engine = "stopped";
      if (current) giveUp("The speech engine stopped working.");
      return tellHome();
    }
    if (current) current.retried = true;
    startEngine();
    catchUp();
  });
}

/** Nobody should have to say it again: a new engine gets everything said so far. */
function catchUp() {
  if (!current) return;
  engine.postMessage({ type: "start" });
  for (const samples of current.sound) engine.postMessage({ type: "sound", samples });
  if (current.ended) askForText();
}

function changeModel() {
  const old = engine;
  startEngine();
  if (status.engine === "loading") catchUp();
  old?.kill();
}

// Messages from the windows

ipcMain.on("sound", (_, samples) => {
  if (!current) return;
  current.sound.push(samples);
  engine.postMessage({ type: "sound", samples });
});
ipcMain.on("sound-ended", () => {
  if (!current) return;
  current.ended = true;
  askForText();
});
ipcMain.on("microphone", (_, { works }) => {
  status.microphone = works;
  if (!works) giveUp("Unhurried can't reach the microphone.");
  tellHome();
});
ipcMain.on("finish", () => finish(true));
ipcMain.on("hello", tellHome);
ipcMain.on("copy", (_, text) => clipboard.writeText(text));
ipcMain.on("delete", (_, id) => {
  store.remove(id);
  tellHome();
});
ipcMain.on("change", (_, changes) => {
  if ("openAtLogin" in changes) app.setLoginItemSettings({ ...startup(), name: app.name, openAtLogin: Boolean(changes.openAtLogin) });
  const { model, sinhala } = store.settings;
  store.change(changes);
  if (store.settings.model !== model || store.settings.sinhala !== sinhala) changeModel();
  tellHome();
});
ipcMain.handle("shortcut", (_, shortcut) => {
  const worked = useShortcut(shortcut);
  if (worked) {
    store.change({ shortcut });
    status.shortcut = true;
  } else useShortcut(store.settings.shortcut);
  tellHome();
  return worked;
});

const startup = () => ({ path: process.execPath, args: app.isPackaged ? ["--quiet"] : [root, "--quiet"] });
const opensAtLogin = () => app.getLoginItemSettings(startup()).openAtLogin;

function useShortcut(shortcut) {
  globalShortcut.unregisterAll();
  try {
    return globalShortcut.register(shortcut, toggle);
  } catch {
    return false;
  }
}
