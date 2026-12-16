// My Situation Room — Windows desktop client.
//
// A thin, offline-friendly native wrapper around the web apps the server already serves
// (/room, /command, /observer, /officer). On first launch it asks for the server address
// (hostname or LAN IP of the air-gapped server); it remembers it afterwards. This is the
// desktop counterpart of the Android APKs — same UI, native window, no browser chrome.
const { app, BrowserWindow, Menu, dialog, shell, session } = require("electron");
const fs = require("fs");
const path = require("path");

const CFG = path.join(app.getPath("userData"), "config.json");
const APPS = { room: "Situation Room", command: "Command Center", observer: "Informant", officer: "Officer" };

function load() { try { return JSON.parse(fs.readFileSync(CFG, "utf8")); } catch { return {}; } }
function save(c) { try { fs.mkdirSync(path.dirname(CFG), { recursive: true }); fs.writeFileSync(CFG, JSON.stringify(c)); } catch {} }

let win;
let cfg = load();

function normalizeBase(input) {
  let s = String(input || "").trim();
  if (!s) return "";
  if (!/^https?:\/\//i.test(s)) s = "https://" + s;    // default to https (Caddy serves https on the LAN)
  return s.replace(/\/+$/, "");
}

function targetUrl() {
  const which = cfg.appId && APPS[cfg.appId] ? cfg.appId : "room";
  return cfg.base ? cfg.base + "/" + which + "/" : null;
}

async function promptServer() {
  // A tiny built-in prompt page (no extra files) so the very first run can capture the address.
  const p = new BrowserWindow({
    width: 520, height: 300, resizable: false, title: "Connect to server",
    webPreferences: { preload: path.join(__dirname, "preload.js"), contextIsolation: true },
  });
  const html =
    "data:text/html;charset=utf-8," +
    encodeURIComponent(`<!doctype html><meta charset=utf-8>
    <style>body{font:15px system-ui;margin:0;background:#0a1830;color:#eaf0f8;display:flex;flex-direction:column;height:100vh}
    .b{padding:28px;flex:1}h2{margin:.2em 0 .1em;font-weight:600}p{color:#9fb0c8;margin:.2em 0 1.2em;font-size:13px}
    input{width:100%;box-sizing:border-box;padding:11px 12px;border-radius:8px;border:1px solid #2a3c5c;background:#0f2144;color:#fff;font-size:15px}
    .r{display:flex;gap:10px;padding:16px 28px;background:#081226}button{padding:10px 18px;border-radius:8px;border:0;font-size:14px;cursor:pointer}
    .k{background:#e3b24f;color:#1a1300;font-weight:600;margin-left:auto}.c{background:#24324c;color:#cfe}</style>
    <div class=b><h2>My Situation Room</h2><p>Enter the server address given by your administrator (hostname or LAN IP).</p>
    <input id=s placeholder="e.g. 10.0.0.10 or room.example.com" value="${(cfg.base || "").replace(/"/g, "")}"></div>
    <div class=r><button class=c onclick="window.api.cancel()">Quit</button>
    <button class=k onclick="window.api.ok(document.getElementById('s').value)">Connect</button></div>
    <script>document.getElementById('s').focus();addEventListener('keydown',e=>{if(e.key==='Enter')window.api.ok(document.getElementById('s').value)})</script>`);
  await p.loadURL(html);
  return new Promise((resolve) => {
    const { ipcMain } = require("electron");
    ipcMain.removeAllListeners("srv:ok");
    ipcMain.removeAllListeners("srv:cancel");
    ipcMain.on("srv:ok", (_e, v) => { const b = normalizeBase(v); if (b) { cfg.base = b; save(cfg); p.close(); resolve(true); } });
    ipcMain.on("srv:cancel", () => { p.close(); resolve(false); });
  });
}

function buildMenu() {
  const appItems = Object.entries(APPS).map(([id, name]) => ({
    label: name, type: "radio", checked: (cfg.appId || "room") === id,
    click: () => { cfg.appId = id; save(cfg); const u = targetUrl(); if (u) win.loadURL(u); },
  }));
  Menu.setApplicationMenu(Menu.buildFromTemplate([
    { label: "App", submenu: appItems },
    { label: "View", submenu: [
      { role: "reload" }, { role: "forceReload" },
      { label: "Full screen", accelerator: "F11", click: () => win.setFullScreen(!win.isFullScreen()) },
      { type: "separator" }, { role: "zoomIn" }, { role: "zoomOut" }, { role: "resetZoom" },
    ]},
    { label: "Server", submenu: [
      { label: "Change server…", click: async () => { if (await promptServer()) { const u = targetUrl(); if (u) win.loadURL(u); } } },
      { label: "Open in browser", click: () => { const u = targetUrl(); if (u) shell.openExternal(u); } },
    ]},
    { role: "quit" },
  ]));
}

async function start() {
  // Trust the server's internal (self-signed) certificate — the air-gapped Caddy uses "tls internal".
  app.commandLine.appendSwitch("ignore-certificate-errors");
  if (!cfg.base) { if (!(await promptServer())) return app.quit(); }
  buildMenu();
  win = new BrowserWindow({
    width: 1400, height: 900, backgroundColor: "#0a1830",
    webPreferences: { partition: "persist:msr" },
    title: "My Situation Room",
  });
  session.fromPartition("persist:msr").setCertificateVerifyProc((_req, cb) => cb(0)); // accept internal CA
  const u = targetUrl();
  win.loadURL(u).catch(() => {});
  win.webContents.on("did-fail-load", (_e, code, desc) => {
    if (code === -3) return; // aborted (navigation), ignore
    dialog.showMessageBox(win, {
      type: "warning", title: "Can't reach the server",
      message: "Could not load " + targetUrl(), detail: desc + "\n\nUse Server → Change server… to fix the address.",
    });
  });
}

app.whenReady().then(start);
app.on("window-all-closed", () => app.quit());
