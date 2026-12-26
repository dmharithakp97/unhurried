const { contextBridge, ipcRenderer } = require("electron");

const listen = (channel) => (heard) => void ipcRenderer.on(channel, (_, details) => heard(details));

contextBridge.exposeInMainWorld("unhurried", {
  onPill: listen("pill"),
  onChange: listen("changed"),
  hello: () => ipcRenderer.send("hello"),
  sound: (samples) => ipcRenderer.send("sound", samples),
  soundEnded: () => ipcRenderer.send("sound-ended"),
  microphone: (details) => ipcRenderer.send("microphone", details),
  finish: () => ipcRenderer.send("finish"),
  copy: (text) => ipcRenderer.send("copy", text),
  remove: (id) => ipcRenderer.send("delete", id),
  change: (changes) => ipcRenderer.send("change", changes),
  useShortcut: (shortcut) => ipcRenderer.invoke("shortcut", shortcut),
});
