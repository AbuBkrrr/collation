#!/usr/bin/env bash
# Build the Windows desktop client (portable .exe) for My Situation Room.
#
# Runs on Linux or Windows with Node installed (no wine needed): @electron/packager downloads the
# Windows Electron runtime and lays out a portable app folder containing My Situation Room.exe.
# Output: dist/My Situation Room-win32-x64/  (+ a zip beside it).
set -euo pipefail
cd "$(dirname "$0")"
command -v node >/dev/null || { echo "ERROR: Node.js is required."; exit 1; }

echo "==> Installing desktop build deps ..."
npm install --no-audit --no-fund

echo "==> Packaging Windows x64 portable app ..."
rm -rf dist
npx --yes @electron/packager . "My Situation Room" \
  --platform=win32 --arch=x64 --out=dist --overwrite \
  --app-version="2.0.0" --win32metadata.CompanyName="My Situation Room" \
  --win32metadata.FileDescription="My Situation Room desktop client"

APPDIR="$(ls -d dist/*win32-x64 2>/dev/null | head -1)"
[ -n "$APPDIR" ] || { echo "ERROR: packaging produced no app folder"; exit 1; }
echo "==> Built: $APPDIR"
ls "$APPDIR"/*.exe

echo "==> Zipping portable app ..."
( cd dist && zip -qr "MySituationRoom-win-x64.zip" "$(basename "$APPDIR")" )
echo "==> DONE: dist/MySituationRoom-win-x64.zip"
echo "    The .exe is $APPDIR/My Situation Room.exe — run the whole folder (portable), or wrap it"
echo "    with an installer (e.g. NSIS/Inno Setup) if you want a single setup.exe."
