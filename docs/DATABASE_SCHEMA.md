# SafeGuard database schema

## 1. Scope and rules

This is the proposed P0 Cloud Firestore schema for the owner-provided Firebase project, `safeguard-f0806`. The verified `(default)` database is `FIRESTORE_NATIVE` in `asia-south1` (Mumbai). The repository includes proposed rules locally, but no collections, indexes, or deployed cloud security rules are created by this documentation or schema work.

The backend is the authoritative writer for incidents, event access, locations, acknowledgments, notification jobs, idempotency records, and push registrations. Mobile clients read authorized data through Firestore listeners and use the REST API for protected mutations.

All timestamps are Firestore timestamps in UTC. Client-originated timestamps are retained separately where relevant and validated for reasonable skew. Fields named `*Hash` are one-way digests, never plaintext secrets.

## 2. Collections

### `users/{uid}`

| Field | Type | Notes |
|---|---|---|
| `uid` | string | Immutable Firebase UID; document ID must match. |
| `displayName` | string | User-editable, validated length. |
| `email` | string | Auth-derived canonical email; minimize duplication where feasible. |
| `accountStatus` | enum | `active`, `deletionRequested`, `disabled`. |
| `consentVersion` | string | Version of accepted privacy/feature disclosure. |
| `phoneE164` | string/null | Optional Indian mobile number in E.164 format. |
| `phoneVerificationStatus` | enum | `unverified`; only a future approved OTP integration may verify it. |
| `createdAt`, `updatedAt` | timestamp | Server-written. |

The user may read their own profile. Privileged roles are not self-selected and are not needed in P0.

### `users/{ownerUid}/contacts/{contactId}`

| Field | Type | Notes |
|---|---|---|
| `ownerUid` | string | Immutable owner UID. |
| `name`, `relationship` | string | Owner-provided contact metadata. |
| `email` | string | Validated email; only the owner/backend may read it. |
| `phoneE164` | string/null | Optional; P0 does not use automatic SMS. |
| `channelPreferences` | map | `email`, `androidPush`, future channel flags. |
| `consentStatus` | enum | `pending`, `consented`, `revoked`. |
| `emailReachabilityStatus` | enum | `unverified`, `verified`, `unknown`, `bounced`. Verification method is pending approval. |
| `guardianUid` | string/null | Set only after authenticated invitation acceptance. |
| `locationSharingConsent` | boolean | Required for any location disclosure to this contact. |
| `createdAt`, `updatedAt`, `revokedAt` | timestamp | Server-written. |

An eligible P0 email recipient must have `consentStatus=consented`, an enabled email preference, and a usable email state. `guardianUid` is required for in-app tracking/acknowledgment, not for email receipt.

The contact-management phase accepts name, relationship, email and an optional structurally valid international E.164 phone number. Email is trimmed and lowercased; normalized email is unique per owner. Shared phone numbers are allowed and reported as a warning. New records have pending consent, unverified email, disabled channels and no guardian/location grant. Only trusted server workflows may change those states; verification and invitations remain disabled. Editing an email resets those states, and editing or deleting a contact with an existing grant requires a future revocation workflow.

#### Server-only contact indexes

`users/{ownerUid}/contactEmailIndex/{emailHash}` maps a SHA-256 digest of the normalized email to a contact ID. It enforces owner-scoped uniqueness in the same transaction as the contact write. `users/{ownerUid}/contactCreateRequests/{keyHash}` stores the contact ID, request hash and server creation timestamp for owner-scoped idempotent creation. These indexes are denied to all clients. Hashing low-entropy contact values does not make them anonymous. Request records are not automatically expired; their retention policy is pending owner approval. Replaying a deleted contact's key returns a conflict and does not recreate it.

### `guardianInvitations/{invitationId}`

| Field | Type | Notes |
|---|---|---|
| `ownerUid`, `contactId` | string | Authoritative relationship reference. |
| `recipientEmailHash` | string | Hash of canonical invitation email; do not expose it broadly. |
| `redeemTokenHash` | string | Hash only; plaintext token is never stored. |
| `status` | enum | `pending`, `accepted`, `declined`, `revoked`, `expired`. |
| `expiresAt`, `createdAt`, `respondedAt` | timestamp | Server-written. |
| `recipientUid` | string/null | Written after authenticated acceptance. |

Invitation redemption requires an authenticated user whose verified email matches the intended recipient. A token alone never grants incident access.

### `incidents/{incidentId}`

| Field | Type | Notes |
|---|---|---|
| `ownerUid` | string | Immutable incident owner. |
| `idempotencyKeyHash` | string | Hash of owner-scoped client key. |
| `clientEventId` | string | Opaque local event reference. |
| `detectionType` | enum | `manual`, `sensorVerified`, `test`. |
| `status` | enum | `active`, `resolved`; server incidents are never reopened. |
| `detectedAt`, `activatedAt`, `resolvedAt` | timestamp/null | Persisted event times. |
| `createdAt`, `updatedAt` | timestamp | Server-written. |
| `latestLocationMeta` | map/null | Accuracy, captured time, received time, source and staleness state; exact coordinates are stored in location documents. |
| `severity` | enum/null | `unavailable` in P0; ML is deferred. |
| `resolutionSource` | enum/null | `user`, `reconciledOffline`, `authorizedServer`. |

The incident summary is the live-read document for the owner and authorized guardians. A guardian must have a current access record. Retention duration is pending owner approval.

### `incidents/{incidentId}/access/{uid}`

| Field | Type | Notes |
|---|---|---|
| `uid` | string | Guardian document ID and UID. |
| `contactId` | string | Originating owner contact. |
| `status` | enum | `active`, `revoked`, `expired`. |
| `grantedAt`, `revokedAt` | timestamp | Server-written. |
| `permissions` | map | P0: `readIncident`, `readLocation`, `acknowledge`. |

This collection is the authorization anchor for guardian reads. Event access ends on resolution or revocation, subject to the approved history policy.

### `incidents/{incidentId}/locations/{locationId}`

| Field | Type | Notes |
|---|---|---|
| `latitude`, `longitude` | number | Validated geographic range. |
| `accuracyMeters` | number/null | Reported device accuracy. |
| `capturedAt`, `receivedAt` | timestamp | Device capture and server receive time. |
| `source` | enum | `current`, `lastKnown`, `manualUnavailable`. |
| `isStale` | boolean | Computed from policy at write/read time. |

Only active incidents may accept locations. No background location history is collected outside emergencies.

### `incidents/{incidentId}/acknowledgments/{guardianUid}`

| Field | Type | Notes |
|---|---|---|
| `guardianUid` | string | Document ID; exactly one per guardian/event. |
| `acknowledgedAt` | timestamp | First successful idempotent acknowledgment. |
| `source` | enum | `mobile`. |

Acknowledgment means awareness, not confirmed delivery, rescue, or treatment.

### `notificationJobs/{jobId}`

| Field | Type | Notes |
|---|---|---|
| `incidentId`, `contactId` | string | Incident and destination relationship. |
| `channel`, `messageType` | enum | `email`/`androidPush`; `initial`/`resolvedFollowUp`. |
| `dedupeKey` | string | Unique per incident, destination, channel, message type. |
| `state` | enum | `queued`, `leased`, `providerAccepted`, `retryScheduled`, `permanentlyFailed`, `cancelled`. |
| `attemptCount`, `nextAttemptAt` | number/timestamp | Bounded retry control. |
| `leaseOwner`, `leaseExpiresAt` | string/timestamp | Worker claim; no secrets. |
| `providerMessageId` | string/null | Provider acceptance reference, if returned. |
| `lastErrorCode` | string/null | Sanitized classification only. |
| `createdAt`, `updatedAt` | timestamp | Server-written. |

This collection is backend-only. It may not store plaintext SMTP credentials or unnecessarily duplicated exact location.

### `pushRegistrations/{registrationId}`

| Field | Type | Notes |
|---|---|---|
| `userUid` | string | Registration owner. |
| `platform` | enum | P0: `android`; iOS disabled. |
| `provider` | enum | `fcm`. |
| `providerRegistration` | string | Opaque, server-only registration value. Field semantics remain pending current API verification. |
| `enabled`, `permissionStatus` | boolean/enum | Delivery eligibility. |
| `lastSeenAt`, `createdAt`, `updatedAt` | timestamp | Server-written. |

The PRD's `deviceTokens` proposal is represented by this more provider-neutral collection. Before implementation, verify current Flutter FCM and Firebase Admin registration/send APIs and update this documentation with the approved identifier model.

### `idempotency/{ownerUid_keyHash}`

| Field | Type | Notes |
|---|---|---|
| `ownerUid`, `keyHash` | string | Owner-scoped uniqueness. |
| `requestHash` | string | Detects key reuse with a different payload. |
| `incidentId` | string | Canonical created/reconciled incident. |
| `createdAt`, `expiresAt` | timestamp | Retention pending approval. |

#### Phase 9 emulator-only additions

For synthetic tests only, the isolated demo-project Firestore emulator stores incident, idempotency and mock outbox documents using the same broad collections. A server-only `syntheticEventIndex/{ownerAndEventHash}` binds an owner and client event ID to one incident and key hash. Synthetic incidents carry `testOnly: true`, `detectionType: test`, and available/unavailable location metadata. When requested, the only accepted coordinates are a fixed fixture stored in `incidents/{incidentId}/locations/synthetic-initial`; no physical-device coordinates are accepted. Mock outbox jobs use `adapter: mock` and cannot reach real recipients. The creation transaction writes the incident, key/event mappings and any mock job atomically; resolved-before-acceptance reconciliation writes no initial job. Emulator data is cleaned after tests and no rules are deployed.

## 3. Queries and indexes

Proposed queries requiring review before Firestore index deployment:

| Query | Index direction |
|---|---|
| Owner incident list: `ownerUid`, `updatedAt desc` | Composite `ownerUid ASC, updatedAt DESC` |
| Guardian access list: collection group `access`, `uid`, `status`, `grantedAt desc` | Composite `uid ASC, status ASC, grantedAt DESC` |
| Worker jobs: `state`, `nextAttemptAt asc` | Composite `state ASC, nextAttemptAt ASC` |
| Lease recovery: `state`, `leaseExpiresAt asc` | Composite `state ASC, leaseExpiresAt ASC` |

No index is created until owner approval. Pagination must use document cursors and bounded page sizes.

## 4. Firestore rules matrix

| Resource | Owner | Authorized guardian | Other authenticated user | Backend/Admin |
|---|---|---|---|---|
| Own user/profile | Read; narrowly allowed own profile edits | No | No | Full validated access |
| Own contacts | Read only; mutations via API | No | No | Full validated access |
| Incident | Read | Read only with active access grant | No | Full validated access |
| Incident locations | Read while active/history policy permits | Read with active `readLocation` grant | No | Full validated access |
| Access/acknowledgment documents | Read incident view | Read own relevant state only | No | Full validated access |
| Notification jobs/registrations/idempotency | No direct client access | No | No | Full validated access |

Client writes should be denied for all P0 operational collections. Rules must use document-path checks for event access and must be covered by Firebase Emulator negative tests. Server-side checks are still mandatory because Admin SDK bypasses rules.

## 5. Retention, deletion, and pending approval

The PRD intentionally leaves retention, deletion, region and privacy notice requirements for the owner. Before real-user use, approve:

- incident, location, acknowledgment, audit and notification-job retention periods;
- account deletion workflow and legal hold exceptions;
- whether resolved incident history stays available to guardians and for how long;
- logging/monitoring destinations and backup policy;
- consent text and contact/email verification mechanism.

Until then, use only test data in the existing project or Firebase Emulator Suite. No automatic TTL or deletion job is configured by this design document.
