# My Situation Room — Joint-Coordination Integration Schema

This is the data-exchange scheme for **joint coordination** between My Situation Room and a partner
organisation's command/coordination system. It lets both sides share incidents (and, outbound,
tallies / live video / map events) in real time, each over its own authenticated channel. Share this
folder with the partner's engineering team.

Files:
- `openapi.yaml` — machine-readable API contract (OpenAPI 3.1).
- `incident.schema.json` — JSON Schema for the incident envelope exchanged both ways.
- this README — the human explanation.

## 1. Directions

Coordination is configured **per partner** by a Command Center admin. A partner can be:

| Direction | Meaning |
|---|---|
| `in`   | Partner → My Situation Room only (partner pushes incidents to us). |
| `out`  | My Situation Room → Partner only (we push to the partner's coordination endpoint). |
| `both` | Full joint coordination — both of the above. |

**Scopes** control what an outbound partner receives: any of `incidents`, `tally`, `video`, `map`,
or `all`. Inbound coordination carries incidents.

## 2. Setup & credentials

At setup, My Situation Room issues the partner (shown once):

- **Inbound URL** — `https://<host>/api/integrations/in/<token>/incident`
- **API key** — `sk_…`, sent by the partner on every inbound call (`X-Api-Key`).
- **Shared HMAC secret** — used to sign request bodies (both directions).

For outbound, the partner provides My Situation Room:
- their **HTTPS endpoint** (must be public HTTPS — private/loopback/metadata addresses are rejected),
- their **auth**: an API key (header name of their choice, default `X-Api-Key`) **or** a bearer token.

Keys can be rotated at any time; rotation invalidates the previous key immediately.

## 3. Incident envelope

See `incident.schema.json`. Native fields: `type` (required), `note`, `lga`, `pu`, `lat`, `lng`,
`room_id`, and — inbound only — `ext_id` (your id, used for de-duplication). Outbound messages add
`source` (`mysituationroom`), `kind`, `event`, `id`, `status`, `code`, `ts`.

On a Kano deployment, `lga` values are Kano LGAs.

### Field mapping (inbound)

If the partner cannot send native names, My Situation Room stores a `field_map` of
`{ ourField: "yourKey" }` and translates incoming payloads. Otherwise native names are accepted as-is.

## 4. Inbound — partner → My Situation Room

```
POST https://<host>/api/integrations/in/<token>/incident
X-Api-Key: sk_...                     # required
X-Signature: sha256=<hex>             # optional, HMAC-SHA256 of the raw body with the shared secret
Content-Type: application/json

{ "type": "Armed robbery", "note": "…", "lga": "Nassarawa", "pu": "012",
  "lat": 12.01, "lng": 8.52, "ext_id": "AGENCY-2026-000481" }
```

Responses:
- `200 { "ok": 1, "incident_id": 1234 }` — created.
- `200 { "ok": 1, "incident_id": 1234, "dedupe": 1 }` — same `ext_id` already seen; nothing duplicated.
- `401` — bad API key or bad signature.
- `404` — unknown token / partner disabled / partner is outbound-only.
- `409` — no active Situation Room to attach to (ask the operator to activate a room).

**Idempotency:** always send `ext_id`. Safe to retry — repeats return the existing incident.

## 5. Outbound — My Situation Room → partner (partner implements this)

My Situation Room POSTs the incident envelope to the partner's endpoint:

```
POST <partner endpoint>
Content-Type: application/json
User-Agent: mysituationroom-connector/1
X-Signature: sha256=<hex>             # always present — verify this over the RAW body
<partner auth header>                 # X-Api-Key: <key>  OR  Authorization: Bearer <token>

{ "source":"mysituationroom", "kind":"incidents", "event":"created", "id":123,
  "type":"Incident Report", "note":"…", "status":"new", "lga":"Dala", "pu":"012",
  "lat":12.01, "lng":8.52, "code":"OBS-ABCD", "room_id":"SR-KN-AB3",
  "ts":"2026-12-16T10:00:00.000Z" }
```

The partner MUST:
1. Verify `X-Signature` = `sha256=` + hex `HMAC_SHA256(rawBody, sharedSecret)` (constant-time compare).
2. Respond **2xx** to acknowledge.

Retry/backoff on our side:
- `2xx` → delivered.
- `408`, `429`, `5xx` → retried with backoff: **0, 30s, 2m, 10m, 30m, 1h, 2h, 6h**.
- other `4xx` → permanent failure, not retried.

`event` is one of `created`, `dispatched`, `resolved` (and `test` for connectivity checks).
`tally`, `video` and `map` events use the same envelope and signing, with `kind` set accordingly.

## 6. Verifying the HMAC signature (reference)

```js
const crypto = require("crypto");
function verify(rawBody, header, secret) {
  const want = "sha256=" + crypto.createHmac("sha256", secret).update(rawBody).digest("hex");
  const a = Buffer.from(header || ""), b = Buffer.from(want);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}
```

Sign over the **exact bytes** received/sent (do not re-serialise the JSON before hashing).

## 7. Connectivity test

A Command Center admin can fire a signed `event:"test"` payload (`id:0`,
`type:"Connectivity test"`) at the partner endpoint without creating an incident, to confirm the
partner's receiver accepts and verifies it.
