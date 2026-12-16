# My Situation Room — Kano joint-coordination appliance (air-gapped install)

A single, self-contained image bundle of the **entire** My Situation Room stack, built to run on a
server with **no internet access** — for a joint-coordination deployment limited to one state.

It is deliberately constrained:

- **No platform superadmin.** The hosted product has a platform administrator with control of *all*
  states. This image has none at all — the superadmin surface (tenant management, cross-tenant
  archive/delete/vault, platform analytics) is disabled in code (`APPLIANCE=1`).
- **Kano State only.** Every state dropdown, every validation, and the bundled locations dataset are
  limited to Kano (`LOCK_STATE=Kano`). One state-scoped Command Center, nothing else.
- **Offline TLS.** Caddy serves HTTPS with a self-signed internal certificate (no Let's Encrypt).

Partner agencies coordinate through the connector documented in `../docs/integration/`.

## What's in the bundle

| File | Purpose |
|---|---|
| `images.tar` | All Docker images (app + Postgres 16 + Redis + LiveKit + Caddy) |
| `images.tar.sha256` | Checksum to verify the transfer |
| `docker-compose.airgap.yml` | Runtime stack (load-only, no build, no pull) |
| `Caddyfile` | Reverse proxy, internal TLS |
| `.env.airgap.example` | Settings template |
| `load-and-run.sh` | Loads images, writes `.env`, starts everything |
| `installers/` | The Android apps (`observer.apk`, `room.apk`, `officer.apk`) + any Windows installer, as raw files |
| `MANIFEST.txt` | Build metadata + exact image tags |

## Apps (APK / EXE)

The three Android apps are **baked into the image** and served on the LAN from the landing page and at:

- `/download/app` → Informant (observer.apk)
- `/download/room` → Situation Room (room.apk)
- `/download/officer` → Officer (officer.apk)

They are also copied into `installers/` in the bundle so you can sideload them directly (USB, MDM).
`build-bundle.sh` fails if any APK is missing, so the image never ships without them.

> **Windows (.exe):** the Situation Room / Command desktop client is built from `desktop/` (Electron)
> and staged into `installers/` as `MySituationRoom-win-x64.zip` — unzip on the PC and run
> `My Situation Room.exe` (portable, no install). `build-bundle.sh` builds it automatically
> (set `SKIP_DESKTOP=1` to omit). `mobile/setup-windows.ps1` remains the installer for running the
> *server* on a Windows host (not needed for this Linux/Docker air-gapped server).

## Build it (on a machine WITH Docker + internet)

```bash
cd <repo root>            # folder containing Dockerfile and offline/
./offline/build-bundle.sh
```

Produces `mysituationroom-kano-airgap-<date>.tar.gz`. Copy that one file to the offline server.

## Install it (on the AIR-GAPPED server, Docker + Compose v2 installed)

```bash
tar xzf mysituationroom-kano-airgap-<date>.tar.gz
cd mysituationroom-kano-airgap-<date>
./load-and-run.sh
```

It prints the Command Center URL (`https://<ip>/command/`) and the one-time passcode.

## Requirements on the offline server

- Linux with Docker Engine + Docker Compose v2 (install these from your own offline Docker packages).
- 8 vCPU / 16 GB RAM / 160 GB SSD recommended (4/8 for a small pilot).
- Open LAN ports: 80, 443 (web), 7881/tcp + 7882/udp (intra-site video).

## Offline notes

- **Maps** need map tiles, which normally come from the internet. On a pure air-gap the map panels
  stay blank unless you run a LAN tile server and set its URL. Everything else (incidents, tally,
  reports, video, multi-screen, audit) works fully offline.
- **Cloud backup** (Google Drive / OneDrive / Dropbox) is off — backups are written to
  `./data/app/backups` on the server. Copy that folder out on your own schedule.
- **Updates**: rebuild the bundle on your online machine and re-run `load-and-run.sh`; the Postgres
  data volume (`pgdata`) and `./data` persist across updates.
