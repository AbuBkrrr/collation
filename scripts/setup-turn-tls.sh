#!/usr/bin/env bash
# One-shot: enable the last-resort TLS relay (turns:5349) on this host.
# - copies Caddy's PRODUCTION cert for the domain into ./turn-certs
# - patches docker-compose.yml additively (keeps all existing hardening)
# - flips TURN_TLS=1, opens the firewall, rebuilds app + recreates coturn
# Safe to re-run. Aborts (without changing the running stack) if the cert
# is missing or is a Let's Encrypt STAGING cert that browsers would reject.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
DOMAIN="${DOMAIN_OVERRIDE:-mysituationroom.com.ng}"

echo "== 1/5 copy Caddy production cert for ${DOMAIN} =="
mkdir -p turn-certs
FOUND=""
for C in edge-caddy collation-caddy-1 caddy; do
  docker ps --format '{{.Names}}' | grep -qx "$C" || continue
  CRT=$(docker exec "$C" sh -c "find /data/caddy/certificates -path '*acme-v02*/${DOMAIN}/${DOMAIN}.crt' 2>/dev/null | head -1")
  if [ -n "$CRT" ]; then
    docker cp "$C:$CRT" turn-certs/tls.crt && docker cp "$C:${CRT%.crt}.key" turn-certs/tls.key
    chmod 600 turn-certs/tls.key
    FOUND="$C -> $CRT"
    break
  fi
done
if [ -z "$FOUND" ]; then
  echo "!! No PRODUCTION cert for ${DOMAIN} found in any caddy container. Aborting."
  exit 1
fi
echo "   cert: $FOUND"
openssl x509 -in turn-certs/tls.crt -noout -issuer -enddate
if openssl x509 -in turn-certs/tls.crt -noout -issuer | grep -qi STAGING; then
  echo "!! Cert is Let's Encrypt STAGING -- browsers would reject TURNS. Aborting."
  exit 1
fi

echo "== 2/5 patch docker-compose.yml (additive; hardening preserved) =="
python3 scripts/apply-turn-tls.py || exit 1
if ! docker compose config -q; then
  echo "!! compose invalid after patch -- restoring backup"
  [ -f docker-compose.yml.bak-turntls ] && cp docker-compose.yml.bak-turntls docker-compose.yml
  exit 1
fi

echo "== 3/5 enable TURN_TLS=1 in .env =="
if grep -q '^TURN_TLS=' .env; then
  sed -i 's/^TURN_TLS=.*/TURN_TLS=1/' .env
else
  echo 'TURN_TLS=1' >> .env
fi
grep '^TURN_TLS=' .env

echo "== 4/5 firewall: TLS relay port + widened UDP relay range =="
ufw allow 5349/tcp || true
ufw allow 5349/udp || true
ufw allow 49152:49300/udp || true

echo "== 5/5 rebuild app + recreate coturn =="
docker compose up -d --build app
COMPOSE_PROFILES=turn docker compose up -d coturn
sleep 4
# coturn runs non-root (nobody); make the cert/key readable by its own user, then
# restart so the TLS listener can load them (keeps the key out of world-read).
CUID=$(docker exec collation-coturn-1 id -u 2>/dev/null || echo 65534)
chown "$CUID":"$CUID" turn-certs/tls.crt turn-certs/tls.key 2>/dev/null || true
chmod 644 turn-certs/tls.crt; chmod 640 turn-certs/tls.key
docker restart collation-coturn-1 >/dev/null 2>&1 || true
sleep 3
echo "---- coturn status ----"
docker ps --filter name=coturn --format '{{.Names}} {{.Status}}'
echo "---- coturn log (tls / 5349 / errors) ----"
docker compose logs --tail 80 coturn 2>&1 | grep -iE '5349|tls|relay|cert|error|denied' | tail -20
echo "---- host 5349 listener (expect tcp, maybe udp) ----"
ss -tulnp | grep 5349 || echo "NO 5349 LISTENER YET"
echo "DONE"
