#!/usr/bin/env bash
# Refresh the TLS-relay cert from Caddy and restart coturn.
# Run monthly from cron: Caddy auto-renews ~30 days before expiry, and coturn
# only re-reads the cert on restart. Also fixes ownership so coturn's non-root
# user (nobody/65534) can read the freshly-copied files.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
DOMAIN="${DOMAIN_OVERRIDE:-mysituationroom.com.ng}"
DEST="$PWD/turn-certs"
mkdir -p "$DEST"

FOUND=""
for C in edge-caddy collation-caddy-1 caddy; do
  docker ps --format '{{.Names}}' | grep -qx "$C" || continue
  CRT=$(docker exec "$C" sh -c "find /data/caddy/certificates -path '*acme-v02*/${DOMAIN}/${DOMAIN}.crt' 2>/dev/null | head -1")
  if [ -n "$CRT" ]; then
    docker cp "$C:$CRT" "$DEST/tls.crt" && docker cp "$C:${CRT%.crt}.key" "$DEST/tls.key" || exit 1
    FOUND="$C"
    break
  fi
done
[ -n "$FOUND" ] || { echo "$(date -Is) refresh-turn-cert: no cert for ${DOMAIN}"; exit 1; }

# Make the copies readable by coturn's own (non-root) user; keep the key private.
CUID=$(docker exec collation-coturn-1 id -u 2>/dev/null || echo 65534)
chown "$CUID":"$CUID" "$DEST/tls.crt" "$DEST/tls.key" 2>/dev/null || true
chmod 644 "$DEST/tls.crt"; chmod 640 "$DEST/tls.key"

docker restart collation-coturn-1 >/dev/null 2>&1 || true
echo "$(date -Is) refresh-turn-cert: cert from ${FOUND}, coturn restarted"
