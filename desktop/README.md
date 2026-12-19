# My Situation Room — Windows desktop client

A native Windows app (Electron) that wraps the web apps the server already serves
(`/room`, `/command`, `/observer`, `/officer`) — the desktop counterpart of the Android APKs.
On first launch it asks for the server address (hostname or LAN IP) and remembers it; the
**App** menu switches between Situation Room / Command / Informant / Officer. It trusts the
air-gapped server's internal (self-signed) TLS certificate.

## Build the .exe

Runs on Linux or Windows with Node installed — **no wine needed** (`@electron/packager` downloads
the Windows Electron runtime and lays out a portable app):

```bash
cd desktop
./build-exe.sh
```

Output:
- `dist/My Situation Room-win32-x64/My Situation Room.exe` — the portable app (run the whole folder).
- `dist/MySituationRoom-win-x64.zip` — the same, zipped for distribution.

The offline bundler (`offline/build-bundle.sh`) builds this automatically and stages the zip into
the bundle's `installers/` folder (set `SKIP_DESKTOP=1` to omit it).

## Notes

- Portable app: unzip anywhere on the Windows PC and run `My Situation Room.exe` — no install.
- To produce a single `setup.exe`, wrap the folder with NSIS or Inno Setup (not required).
- `node_modules/` and `dist/` are git-ignored; only the small source (main.js, preload.js,
  package.json, build-exe.sh) is committed.
