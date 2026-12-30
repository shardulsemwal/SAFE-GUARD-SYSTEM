# SafeGuard API documentation

## 1. API conventions

This document specifies the proposed P0 REST interface for the future Express/TypeScript backend. It does not create a server or call Firebase.

- Base path: `/api/v1`.
- Authentication: `Authorization: Bearer <Firebase ID token>` on every endpoint except health checks.
- Identity: the backend derives the caller UID from the verified token. Requests never supply a trusted `ownerUid`, role, or guardian identity.
- Content type: `application/json`.
- Request correlation: clients send `X-Request-Id`; the server returns it in responses/logs after validation.
- Idempotency: state-creating requests require `Idempotency-Key`, a UUID generated once and persisted locally. It is scoped to the authenticated user.
- Timestamps: ISO-8601 UTC strings in API payloads. Server timestamps are authoritative.
- IDs: opaque strings. IDs do not reveal a user, recipient, timestamp, or sequence.

All payloads are schema-validated. The server uses `401` for invalid/expired identity, `403` for valid identity without resource permission, `404` when an authorized resource is absent, `409` for invalid state/key reuse, `422` for semantically invalid data, `429` for rate limiting, and `503` for retryable service unavailability.

## 2. Shared objects

```json
{
  "location": {
    "latitude": 30.3165,
    "longitude": 78.0322,
    "accuracyMeters": 18,
    "capturedAt": "2026-12-24T10:00:00Z",
    "source": "current"
  }
}
```

`location` is optional on SOS creation. `source` is `current`, `lastKnown`, or `unavailable`. Coordinates are required only for `current`/`lastKnown`. Missing location must not block manual SOS.

```json
{
  "error": {
    "code": "RATE_LIMITED",
    "message": "Please retry after the indicated interval.",
    "retryable": true,
    "requestId": "01J..."
  }
}
```

Error messages must not disclose recipients, event access grants, SMTP details, internal provider errors, or secrets.

## 3. Device registration

### Profile API (server-authenticated)

`GET /api/v1/profile/me` retrieves the verified caller's profile, `POST` with `{}` creates it if absent (replays return the same profile), and `PATCH` accepts only `displayName` and optional `phoneE164` (India, `+91` plus ten digits, or null). The server derives UID and verified email from a Firebase ID token; supplied IDs, roles and verification flags are rejected. A changed phone is always marked `unverified`. No OTP is sent. Missing/invalid/expired tokens return 401; an unverified email returns 403; missing profiles return 404; invalid fields return 422; dependency failures return 503. Admin SDK access bypasses Firestore rules, so server authorization remains mandatory.

The profile POST is naturally idempotent per UID rather than using the general client-generated `Idempotency-Key` convention. The first call creates the document; subsequent calls return it without overwriting it. This is a proposed endpoint-specific exception for review.

### `POST /devices`

Registers or refreshes the caller's eligible Android push registration.

Headers: `Authorization`, `Idempotency-Key`, `X-Request-Id`.

```json
{
  "platform": "android",
  "provider": "fcm",
  "providerRegistration": "opaque-provider-registration-value",
  "permissionStatus": "granted"
}
```

Response `201` returns a server-generated `deviceId`, platform, enabled status, and timestamps. The server never returns another user's registration. iOS registration returns `409 FEATURE_DISABLED` until owner-approved APNs work is complete.

**Compatibility hold:** exact `providerRegistration` acquisition and FCM send semantics must be verified against current Flutter FCM and Firebase Admin SDK documentation before this endpoint is implemented.

### `DELETE /devices/{deviceId}`

Revokes the caller's own push registration. Response: `204`.

## 4. Alerts and locations

### `POST /alerts`

Creates or reconciles an incident. Manual SOS bypasses sensor verification. The client writes its local queue record before this call.

```json
{
  "clientEventId": "b074bcd2-2e49-46f9-941a-a1df2e5bc904",
  "detectionType": "manual",
  "detectedAt": "2026-12-24T10:00:00Z",
  "activatedAt": "2026-12-24T10:00:00Z",
  "location": {
    "latitude": 30.3165,
    "longitude": 78.0322,
    "accuracyMeters": 18,
    "capturedAt": "2026-12-24T10:00:00Z",
    "source": "current"
  },
  "testMode": false
}
```

Response `202`:

```json
{
  "alert": {
    "id": "alert_opaque",
    "status": "active",
    "serverAcceptedAt": "2026-12-24T10:00:01Z",
    "notificationState": "queued",
    "locationState": "available"
  },
  "idempotentReplay": false,
  "requestId": "01J..."
}
```

The server transaction creates at most one incident/outbox set for a user/key pair. Repeating the same key and equivalent payload returns the canonical incident with `idempotentReplay=true`; reusing it for a different payload returns `409 IDEMPOTENCY_KEY_REUSED`.

`testMode=true` is only permitted for approved test identities/environments and must route to mock/allowlisted transports. It must not notify real recipients.

#### Phase 9 synthetic emulator implementation

The separate Phase 9 synthetic API is available only with `SAFEGUARD_SYNTHETIC_ONLY=true`, the `demo-safeguard-phase9` project ID, and loopback Auth and Firestore emulator hosts. It uses no production Firebase credentials or notification transport. Its `POST /alerts` accepts exactly `clientEventId` (UUID v4), `detectionType: "test"`, `activatedAt` (UTC ISO-8601 milliseconds), and `location`. Location is either null or the fixed synthetic fixture with latitude 1, longitude 2, accuracy 25 m, a synthetic capture timestamp, source and precision. Arbitrary coordinates, manual and live detection types, and unknown fields are rejected. Missing location never blocks creation. This test-only contract does not enable the future real `/alerts` implementation.

For controlled iPhone tests only, a separate private-LAN HTTPS proxy exposes `POST /pair` for a one-time code and `POST /session` for a fixed synthetic Auth Emulator identity. Pairing expires after five minutes or five failed attempts; the resulting test session expires after 30 minutes. The proxy restricts the source to the configured iPhone address, requires the test-session header on all subsequent routes, and accepts only the broker-issued emulator token for synthetic alert routes. Auth, Firestore and the synthetic API remain on loopback. These broker endpoints are test infrastructure, not production API contracts. They do not verify direct iOS Firebase Auth SDK emulator compatibility.

### `POST /alerts/reconcile` — synthetic emulator only

With the original `Idempotency-Key`, send `{ "creation": <the immutable original creation object>, "resolve": true }`. If the original request never reached the server, the transaction creates a resolved synthetic incident without an initial mock outbox job. If it already exists and belongs to the caller, the transaction resolves it and cancels a queued mock job. The same key and creation payload return the canonical record; changed content or reuse of the client event ID with another key returns `409`. The endpoint neither sends nor claims delivery of notifications.

The synthetic `GET /alerts/{id}` is owner-only and reports location availability and accuracy, capture time, source, precision and computed freshness without returning coordinates. The synthetic `PATCH /alerts/{id}/status` accepts exactly `{ "status": "resolved" }` and is idempotent. These restricted emulator endpoints do not grant guardian access or enable production dispatch.

### `GET /alerts`

Returns a cursor-paginated list of incidents the caller owns or is authorized to view. Query options: `status=active|resolved`, `pageSize` (maximum 50), `pageToken`.

### `GET /alerts/{alertId}`

Returns the authorized incident summary, latest-location metadata, the caller's own acknowledgment state, and redacted notification summary. It does not expose raw recipient addresses, SMTP/provider diagnostics, or other guardians' personal data.

### `PATCH /alerts/{alertId}/status`

P0 supports only resolution:

```json
{
  "status": "resolved",
  "resolvedAt": "2026-12-24T10:10:00Z",
  "source": "user"
}
```

Only the incident owner may resolve in P0. Response `200` includes the final state. The server cancels only jobs that have not been sent/accepted and queues a deduplicated resolution follow-up only for previously notified contacts when policy permits. It cannot recall dispatched email or push.

### `POST /alerts/{alertId}/locations`

Appends a location to the caller's active incident.

```json
{
  "latitude": 30.3166,
  "longitude": 78.0323,
  "accuracyMeters": 14,
  "capturedAt": "2026-12-24T10:01:00Z",
  "source": "current"
}
```

Response `202` returns accepted location metadata. `409 ALERT_NOT_ACTIVE` is returned after resolution. Rate limits, maximum timestamp skew, coordinate ranges, and update intervals are validated server-side.

### `POST /alerts/{alertId}/acknowledgments`

An authorized guardian records awareness of one incident. Response `200` is idempotent:

```json
{
  "acknowledgedAt": "2026-12-24T10:02:00Z",
  "alreadyAcknowledged": false
}
```

Acknowledgment is not evidence of delivery, arrival, rescue, or medical care.

## 5. Contacts and invitations

### `POST /contacts`, `GET /contacts`, `GET /contacts/{contactId}`, `PATCH /contacts/{contactId}`, `DELETE /contacts/{contactId}`

These endpoints manage only the caller's contact list. `POST` accepts `name`, `relationship`, `email`, and optional `phoneE164`; `PATCH` accepts a non-empty subset. Unknown, owner, channel, consent, verification, and guardian fields are rejected. Email is trimmed and lowercased; duplicate normalized emails in an owner's list return `409 DUPLICATE_EMAIL`. International phone numbers must have E.164 structure; duplicates are allowed and create/update responses expose `sharedPhone: true` as a warning. This validates syntax only, not reachability. `GET /contacts` supports `pageSize` (1–50; default 30) and a returned `nextPageToken`.

`POST` requires an `Idempotency-Key` UUID v4. The client stores the pending key and payload in OS-backed secure storage before sending and reuses it after interruption. A replay of the same normalized request returns `200` and `replay: true`; a different payload or a deleted target returns `409 IDEMPOTENCY_KEY_REUSED`. New contacts return `201`. Missing/invalid identity returns `401`, unverified callers return `403`, missing or other-owner contacts return `404`, invalid input returns `422`, and service failures return `503`.

Contact endpoints validate and echo an optional `X-Request-Id` response header; if omitted, the backend generates one. The current mobile contact client relies on that fallback rather than sending a request ID.

Contacts start with pending consent, unverified email, disabled channels, no guardian and no location sharing. No verification, invitations or notifications are performed in this phase. Changing email resets these fields. Since access revocation is not implemented yet, contacts with active consent, a guardian or location sharing cannot be deleted or have their email changed (`409 CONTACT_REVOKE_REQUIRED`).

Deleting or revoking a contact removes future notification eligibility and revokes active access. It does not recall already accepted provider messages.

### `POST /contacts/{contactId}/invitations`

Creates an expiring guardian invitation for a consented contact. The exact invitation transport and contact-email verification flow remain pending owner approval. A redeemable token is hashed at rest, and an authenticated account with the intended verified email is required to accept.

### `POST /guardian-invitations/{invitationId}/respond`

```json
{ "decision": "accept", "redeemToken": "one-time-secret" }
```

The backend checks token validity, intended authenticated email, expiry, and contact status. It then writes `guardianUid` and future event access eligibility. It returns no unrelated owner/contact data.

## 6. HTTP behavior and notification semantics

The API's acceptance response means the backend has persisted incident/outbox intent; it does not mean a guardian saw an alert. Jobs expose only summarized states to authorized incident viewers:

| State | Meaning |
|---|---|
| `queued` | Durable job exists but a provider call has not been accepted. |
| `attempting` | Worker holds a short lease. |
| `providerAccepted` | Provider accepted the request; not proof of recipient delivery. |
| `retryScheduled` | Retryable failure is waiting for bounded backoff. |
| `permanentlyFailed` | No further attempt under the configured policy. |
| `cancelled` | Not appropriate to send, usually because resolution preceded dispatch. |

P0 email messages are sent only to consented recipients and contain no live tracking/acknowledgment URL. Android FCM previews remain generic and omit exact coordinates. iOS remote push and SMS routes are disabled.

## 7. Deferred endpoints

The PRD's `/nearby` is P2 and is intentionally absent. Phone OTP, hospital, community, web guardian, ML, automated SMS, and iOS push endpoints are also absent until separately approved.
