#!/usr/bin/env python3
"""Add the TLS relay (turns:5349) to a LIVE docker-compose.yml in place,
WITHOUT disturbing any host-specific hardening already present
(redis password, coturn --denied-peer-ip / --listening-ip / --relay-ip
lists, external networks, extra mounts).

Pure string edits (no YAML reparse, so comments/formatting/hardening are
preserved verbatim). Idempotent: safe to run repeatedly. Writes a backup
to docker-compose.yml.bak-turntls before changing anything.
"""
import sys
import pathlib

p = pathlib.Path("docker-compose.yml")
if not p.exists():
    print("!! docker-compose.yml not found (run from repo root)")
    sys.exit(1)

s = orig = p.read_text()
changed = []

# 1. Widen coturn relay UDP range (more concurrent streams). Only rewrites
#    the default range this repo ships; a hand-tuned range is left alone.
if '"--min-port=49160","--max-port=49200"' in s:
    s = s.replace('"--min-port=49160","--max-port=49200"',
                  '"--min-port=49152","--max-port=49300"')
    changed.append("relay range -> 49152-49300")

# 2. Append the TLS listener args to the coturn command, right after
#    --no-cli, keeping every existing (hardening) arg in place.
if "--tls-listening-port=5349" not in s and '"--no-cli",' in s:
    s = s.replace(
        '"--no-cli",',
        '"--no-cli","--tls-listening-port=5349",'
        '"--cert=/certs/tls.crt","--pkey=/certs/tls.key",'
        '"--no-tlsv1","--no-tlsv1_1",',
        1,
    )
    changed.append("TLS listener :5349")

# 3. Mount the cert dir into coturn (the only service in host network mode).
if "./turn-certs:/certs:ro" not in s:
    if "    network_mode: host\n" not in s:
        print("!! could not find coturn 'network_mode: host' to attach cert mount")
        sys.exit(1)
    s = s.replace(
        "    network_mode: host\n",
        "    network_mode: host\n"
        "    volumes:\n"
        "      - ./turn-certs:/certs:ro\n",
        1,
    )
    changed.append("cert mount -> coturn")

# 4. Pass TURN_TLS through to the app container so auth.js advertises turns:.
if "TURN_TLS:" not in s:
    if "      TURN_SECRET: ${TURN_SECRET}\n" not in s:
        print("!! could not find app TURN_SECRET env line")
        sys.exit(1)
    s = s.replace(
        "      TURN_SECRET: ${TURN_SECRET}\n",
        "      TURN_SECRET: ${TURN_SECRET}\n"
        "      TURN_TLS: ${TURN_TLS:-}\n",
        1,
    )
    changed.append("app TURN_TLS env")

if s == orig:
    print("Already applied - no changes needed.")
    sys.exit(0)

pathlib.Path("docker-compose.yml.bak-turntls").write_text(orig)
p.write_text(s)
print("Applied:", "; ".join(changed))
print("Backup written: docker-compose.yml.bak-turntls")
