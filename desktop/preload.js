// Minimal, safe bridge for the first-run "connect to server" prompt only.
const { contextBridge, ipcRenderer } = require("electron");
contextBridge.exposeInMainWorld("api", {
  ok: (v) => ipcRenderer.send("srv:ok", v),
  cancel: () => ipcRenderer.send("srv:cancel"),
});
