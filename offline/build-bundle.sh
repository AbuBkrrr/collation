#!/usr/bin/env bash
# Build the AIR-GAPPED Kano appliance bundle.
#
# RUN THIS ON A MACHINE WITH DOCKER *AND* INTERNET (your laptop / a build box) — not on the
# offline server. It produces one file, mysituationroom-kano-airgap-<date>.tar.gz, that you copy
# to the offline server (USB stick, one-way transfer, etc.) and unpack there.
#
#   cd <repo root>              # the folder that contains Dockerfile and offline/
#   ./offline/build-bundle.sh
#
set -euo pipefail

APP_TAG="mysituationroom-app:kano-airgap"
# Third-party images — keep these pinned to the exact tags docker-compose.airgap.yml references.
THIRD_PARTY=(
  "postgres:16.15-alpine"
  "redis:7.4-alpine"
  "livekit/livekit-server:v1.13.9"
  "caddy:2.11.9"
)

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/.." && pwd)"
cd "$root"
[ -f Dockerfile ] || { echo "ERROR: run from the repo root (no Dockerfile here)"; exit 1; }
command -v docker >/dev/null || { echo "ERROR: docker is required on this build machine"; exit 1; }

stamp="$(date +%Y%m%d)"
work="$(mktemp -d)"
bundle="$work/mysituationroom-kano-airgap-$stamp"
mkdir -p "$bundle"

echo "==> [0/4] Checking bundled installers (APKs / EXE) ..."
# The Android apps are served by the app at /download/app|room|officer from apks/, which COPY . .
# bakes into the image. Fail early if any are missing so the image never ships without them.
missing=""
for a in observer room officer; do
  [ -f "apks/$a.apk" ] || missing="$missing $a.apk"
done
[ -n "$missing" ] && { echo "ERROR: missing APK(s):$missing — build them (mobile/build-apk.sh) or git pull the CI-built ones first."; exit 1; }
echo "    APKs present: observer.apk room.apk officer.apk (baked into the image, served at /download/*)"
# Windows desktop client (.exe). Built from desktop/ unless SKIP_DESKTOP=1. The portable app is a
# folder (Electron runtime + My Situation Room.exe), shipped as a zip. Set SKIP_DESKTOP=1 to omit it.
DESKTOP_ZIP=""
if [ "${SKIP_DESKTOP:-0}" != "1" ] && [ -f desktop/build-exe.sh ]; then
  echo "    Building Windows desktop client (desktop/build-exe.sh) ..."
  ( cd desktop && bash build-exe.sh )
  DESKTOP_ZIP="$(ls desktop/dist/MySituationRoom-win-x64.zip 2>/dev/null | head -1)"
  [ -n "$DESKTOP_ZIP" ] && echo "    Windows desktop client: $DESKTOP_ZIP" || echo "    WARNING: desktop build produced no zip"
else
  echo "    Windows desktop client: skipped (SKIP_DESKTOP=1)"
fi

echo "==> [1/4] Building the app image ($APP_TAG) ..."
docker build -t "$APP_TAG" .

echo "==> [2/4] Pulling pinned third-party images ..."
for img in "${THIRD_PARTY[@]}"; do
  echo "    - $img"
  docker pull "$img"
done

echo "==> [3/4] Saving all images into images.tar (this is the big step) ..."
docker save -o "$bundle/images.tar" "$APP_TAG" "${THIRD_PARTY[@]}"

echo "==> [4/4] Assembling the bundle ..."
cp "$here/docker-compose.airgap.yml" "$bundle/docker-compose.airgap.yml"
cp "$here/Caddyfile"                 "$bundle/Caddyfile"
cp "$here/.env.airgap.example"       "$bundle/.env.airgap.example"
cp "$here/load-and-run.sh"           "$bundle/load-and-run.sh"
cp "$here/README.md"                 "$bundle/README.md"
chmod +x "$bundle/load-and-run.sh"

# Stage the Android apps (and any Windows installer) directly in the bundle too, so operators have
# the raw files even outside the running server. The server itself serves the in-image copies.
mkdir -p "$bundle/installers"
cp apks/observer.apk apks/room.apk apks/officer.apk "$bundle/installers/" 2>/dev/null || true
[ -n "$DESKTOP_ZIP" ] && [ -f "$DESKTOP_ZIP" ] && cp "$DESKTOP_ZIP" "$bundle/installers/"
echo "    staged installers: $(ls "$bundle/installers" 2>/dev/null | tr '\n' ' ')"

# Manifest: exact image list + checksums, so the offline operator can verify the transfer.
{
  echo "My Situation Room — Kano appliance (air-gapped)"
  echo "built: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "app image: $APP_TAG"
  printf 'third-party: %s\n' "${THIRD_PARTY[@]}"
  echo "installers:"
  ( cd "$bundle/installers" 2>/dev/null && for f in *; do [ -e "$f" ] && echo "  - $f ($(du -h "$f" | cut -f1))"; done )
} > "$bundle/MANIFEST.txt"
( cd "$bundle" && sha256sum images.tar > images.tar.sha256 )

out="$root/mysituationroom-kano-airgap-$stamp.tar.gz"
tar -C "$work" -czf "$out" "mysituationroom-kano-airgap-$stamp"
rm -rf "$work"

size="$(du -h "$out" | cut -f1)"
echo
echo "==> DONE. Bundle: $out ($size)"
echo "    Copy it to the OFFLINE server, then:"
echo "      tar xzf $(basename "$out")"
echo "      cd mysituationroom-kano-airgap-$stamp"
echo "      ./load-and-run.sh"
