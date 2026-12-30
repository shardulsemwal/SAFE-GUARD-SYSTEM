# SafeGuard development plan

## 1. Delivery principle

The owner approved building the foreground detection prototype before the shared SOS engine and manual-SOS-to-email workflow. Prototype detection produces local candidate events only; it neither activates SOS nor sends messages. Every phase retains its safety/approval gate. No phase authorizes creating Firebase resources, changing billing, configuring an SMTP account, enabling providers, installing dependencies, or initializing a project without the owner's separate instruction.

The plan preserves the PRD. Where it narrows optional P0 behavior—local backend only, app-only guardian tracking, and no email tracking links—it records a proposed implementation decision awaiting owner confirmation.

## 2. Phase roadmap

**Status on 2026-12-31** — Phase 2 is partial. Phases 7–10 produced foreground and synthetic prototypes ahead of Phase 3. Phase 10 was pushed at `9755e9c`. The owner advanced Phase 14A to use the limited Mac and iPhone window. Real manual SOS, consent, delivery and guardian workflows remain open. See the [PRD history](PRD.md#27-development-progress-and-change-history) and [handover status](PROJECT_HANDOVER.md#phase-status) before scheduling work. The table describes scope and exit criteria.

| Phase | Scope | Exit evidence | Owner approval needed |
|---|---|---|---|
| 0. Documentation and decisions | Approve architecture, API, schema, team ownership and test posture | This documentation reviewed; no code/project files created | Package IDs, Firebase details, retention, SMTP, hosting, privacy decisions |
| 1. Repository foundation | Initialize approved Flutter/Node workspaces; lint, format, CI, environment templates, emulator test harness | Clean local lint/test skeleton, no real secrets/services | Explicit permission to initialize/install dependencies |
| 2. Identity and consent | Email/password auth, profiles, contacts, invitation/consent model | Auth and authorization tests, no phone OTP | Firebase Auth/provider configuration approval |
| 3. Manual SOS vertical slice | Encrypted local queue, idempotent alert API, incident state, mock outbox adapters | Emulator API tests prove one event across retries | Firestore rules/index deployment approval, if needed |
| 4. Email channel | Nodemailer adapter, Gmail SMTP configuration, templates, test-recipient allowlist, worker retry | Controlled physical iPhone-to-approved-test-email proof | Gmail sender/app-password/credential approval |
| 5. Guardian experience | In-app alert listeners, access grants, acknowledgement, timer, location freshness | Owner/guardian authorization and revocation tests | Consent wording and history/retention decisions |
| 6. Android FCM | Registration compatibility spike, Android FCM, generic notification previews | Physical Android test plus invalid-registration behavior | Existing Firebase FCM/app configuration approval |
| 7. Detection prototype (before Phase 3) | User-started foreground sensors, GPS speed when available, replay fixtures and safe simulation; no SOS | Sensor, lifecycle, synthetic replay and duplicate suppression tests; no dangerous testing | Owner approved prototype; detection accuracy remains unvalidated |
| 8. Verification prototype (before Phase 3) | Foreground full-screen verification, configurable countdown, local outcomes and best-effort sound/haptics; no SOS or notification delivery | Boundary, interruption, duplicate, routing and synthetic device tests | Owner approved prototype; deployment countdown and actual SOS integration require later approval |
| 9. Synthetic SOS engine and queue (before Phase 3) | Encrypted local journal, emulator-only authenticated API, idempotency, reconciliation and mock outbox; no real dispatch | Emulator, recovery, ownership and synthetic-device tests | Owner approved broker-based physical iPhone testing; direct iOS Auth SDK emulator compatibility remains unverified |
| 10. Manual TEST SOS and offline resilience | Isolated dashboard confirmation, durable queue, recovery, delayed resolution, retry, permission/network failure states | Flutter and emulator regressions plus combined Phase 9 guard and Phase 10 physical checks | Synthetic checkpoint approved and pushed. Real retry/reminder policy and trust changes require separate approvals. |
| 14A. Foreground location foundation | Local updates from Home, GPS ownership, freshness and lifecycle cleanup | Flutter tests and isolated iPhone walkthrough passed | Feature branch checkpoint approved. Any sharing requires separate approval. |
| 11. Hardening and MVP review | Security, privacy, performance/battery observations, documentation, demo rehearsal | PRD acceptance evidence and known limitations | Release/public-use decision |

P1 work—phone OTP, APNs/iOS remote push, automatic Android SMS, gateway SMS, supported background experiments, and ML—starts only after P0 passes review and each relevant cost/policy/permission gate is approved.

## 3. P0 workstream ownership

The four team members should agree named owners before Phase 1. Suggested workstreams:

| Workstream | Core accountability | Cross-review responsibility |
|---|---|---|
| Mobile | Flutter UI, Riverpod, GoRouter, Dio, local queue, physical iOS testing | Auth, accessibility, recovery UX |
| Backend | Express/TypeScript, APIs, idempotency, outbox, Nodemailer adapter | API security and worker tests |
| Firebase | Auth integration, Firestore schema/rules/indexes, Android FCM, emulator tests | Access-control review and configuration records |
| Sensors/reliability | Motion/location adapters, verification flow, queue recovery, device matrix | Safe simulation fixtures and battery/permission tests |

Every member reviews documentation, joins integration testing, and helps maintain the demo evidence. Authorization, Firestore-rule, notification, and secret/configuration changes require two reviewers.

## 4. Testing strategy

| Layer | Tools/approach | Required cases |
|---|---|---|
| Flutter unit/widget | Flutter test, fake repositories/adapters | state transitions, countdown, timer persistence, accessible SOS/Stop, stale/missing location |
| Flutter integration | Device/simulator where appropriate; fake sensors/transports | auth/session, manual SOS queue, restart recovery, guardian screens |
| Backend unit/API | TypeScript test runner, Supertest, fake SMTP/FCM | validation, token principal mapping, idempotency, transitions, outbox leases/retries |
| Firestore rules | Firebase Emulator Suite | cross-account denial, revoked guardian denial, client-write denial, least privilege |
| End-to-end | Existing Firebase project only when owner permits; approved test accounts/recipients | iPhone-to-email; Android FCM later; no real contacts |
| Physical device | iPhone 13 plus a physical Android for Android-specific requirements | foreground/background/locked/force-stopped limitations, GPS/permissions, connectivity/battery states |
| Detection | Replayed sensor fixtures and safe controlled movement | false-trigger cancellation, duplicate suppression; never deliberate crashes |

Record each test as `mock`, `emulator`, `local device`, or `real approved provider`. A passing mocked test must never be described as verified email/push delivery.

Phase 7 evidence: on the physical iPhone 13, the owner confirmed live accelerometer and gyroscope availability, GPS-speed availability, and that monitoring stopped after backgrounding. The owner also confirmed the separately labelled synthetic replay produced a local candidate without sending an alert. Candidate detection was tested with synthetic traces; no real accident was tested, and detection accuracy is not validated. Phase 8 results are local only; interrupted verification and process termination cannot be relied on to activate an SOS.

Phase 8 physical iPhone evidence: the owner confirmed synthetic replay displayed the TEST and no-alert notices; the audible tone and haptics stopped on countdown expiry, both response buttons, and background interruption. The owner confirmed the matching local results and interruption notice. This does not validate detection accuracy or real emergency delivery.

Phase 9 physical iPhone evidence: using a separate debug-only test app and demo Firebase emulators, the owner confirmed a synthetic queue entry survived force-closing and relaunching, a temporary synthetic API outage led to a scheduled retry and server acceptance, and resolution was reconciled after the transport returned online. Repeating an existing test event did not add another card or emulator incident. Two distinct synthetic events appeared during the walkthrough; both were resolved, and their mock outbox jobs were cancelled. Their original cause cannot be determined because the temporary emulator data was cleared and no action log was retained. Separate completed presses of the test-only creation button could generate distinct events; review found no event creation in retry or lifecycle handlers. The test-only creation control was subsequently guarded against an unintended repeat until a separate event is explicitly prepared; the guard had automated coverage only at the Phase 9 checkpoint. The later physical recheck is recorded below. No real location or notification delivery was tested. Native emulator probes covered reopening, rejected missing/wrong keys, rollback, and owner isolation after process termination; they do not establish survival of sudden power loss or interruption during a database write. Broker-based authentication does not validate direct iOS Firebase Auth SDK emulator compatibility.

**Phase 10 manual checks passed on iPhone 13, 30 December 2026.** The owner confirmed offline activation, repeated-hold suppression and force-close recovery. Early release, dragging away and locking the phone cancelled the hold. Unlocking restored offline mode. The separate debug build used a restricted HTTPS broker, demo Auth and Firestore emulators and mock jobs only.

- During a synthetic API outage, request A reached **Retry needed**. After service restoration, manual retry produced one active incident. Resolution cancelled its only mock job with zero delivery attempts.
- The owner resolved B offline. Firestore still contained only A until reconnection. B entered Firestore already resolved with no job. Each manual request had one idempotency record and one event index. Neither supplied location data.
- The combined iPhone recheck covered the Phase 9 guard after its original checkpoint. Repeating a saved event left four resolved cards. Explicitly preparing and saving a separate test added one card and disabled creation again. The earlier second incident remains unexplained.
- After resolving the extra fixture offline and reconnecting, all five cards were resolved. Two were historical. The fresh emulator had three resolved incidents, three idempotency records, three event indexes, one cancelled mock job and no location documents. The owner forgot the pairing and the temporary test stack was stopped.

The outage used working Wi-Fi and a stopped API. This run did not measure retry timing, recovery before retry exhaustion, direct iOS Auth SDK emulator compatibility or real delivery. See the [PRD history](PRD.md#27-development-progress-and-change-history).

**Phase 14A, 30–31 December 2026.** Formatting, analysis and 89 Flutter tests passed. Synthetic readings cover stale and invalid timestamps, access loss, timeout, delayed cancellation and conflicts with live monitoring. On the isolated iPhone 13 build, the owner confirmed no launch prompt, advancing capture time, estimated accuracy, approximate access, Stop and the one-time check. Denied access and disabled services showed no old reading. Leaving the app, locking the phone and simulated sign-out cleared the fix and required an explicit restart. The ten-second target is configurable. Device timing is not guaranteed. The [handover](PROJECT_HANDOVER.md#evidence-and-limitations) records the temporary native build override. No location sharing or backend contract changes.

The separate Phase 14A regression run passed 17 API tests and the Firestore rules suite on the loopback demo emulators. The iPhone location test communicated with neither emulator.

## 5. Git collaboration

- Follow the [mandatory continuity protocol](../AGENTS.md#mandatory-documentation-and-project-continuity). Include matching documentation in approved checkpoints. Each commit, push or merge requires project-owner approval.
- Protect `main`; require passing checks and peer approval before squash merge.
- Use short branches: `docs/*`, `feat/mobile-*`, `feat/backend-*`, `feat/firebase-*`, `feat/sensors-*`, `fix/*`.
- Use Conventional Commits, focused pull requests, and clear PR descriptions including PRD requirement/acceptance criterion coverage.
- Rebase or merge the current protected branch before integration; resolve conflicts with the original author where practical.
- Add CI only after initialization: format, static analysis, unit/API tests, Firestore Emulator rules tests, secret scan, dependency audit.
- Keep `main` demoable. Feature flags must default conditional capabilities to off.

## 6. Configuration plan

| Item | Phase | Status |
|---|---|---|
| Firebase project ID, Firestore region, Firebase app registrations | 1–2 | Confirmed: `safeguard-f0806`, native Firestore `(default)`, `asia-south1`; Android/iOS apps registered |
| Android package ID, iOS bundle ID, minimum OS versions | 1 | IDs confirmed: `com.shardulsemwal.safeguard`; minimum OS versions pending |
| Android release signing | Before Android release | Blocked: the release build currently uses the debug signing configuration. Owner-approved release signing must replace it before distribution; release signing remains unchanged during Google Sign-In testing. |
| Contact management | 2 | Owner approved CRUD, unique normalized emails, shared-phone warnings and international E.164 syntax; consent/verification and messaging remain disabled pending separate approval. |
| Email/password Firebase Auth availability | 2 | Owner confirmed provider availability. Authentication is implemented with prior physical iPhone evidence. Contact consent remains pending. |
| Firebase Emulator Suite | 1 | Local tooling only; no cloud change |
| Gmail SMTP sender, verified account, app password, test-recipient allowlist | 4 | Pending owner approval; never commit credentials |
| Android FCM configuration and registration compatibility | 6 | Pending owner approval and compatibility verification |
| APNs/iOS remote push | P1 | Disabled |
| Phone OTP and SMS-region policy | P1 | Disabled |
| Android automatic SMS/server SMS | P1 | Disabled |
| Public hosting, HTTPS, domain, secrets/runtime identity | After P0 | Pending owner approval |

Use committed `.env.example` templates only after Phase 1. Real backend settings stay in an approved local secret store. Mobile build settings may contain only non-secret configuration; no server credential belongs in the app.

## 7. Definition of done for P0

P0 is complete only when the PRD acceptance criteria applicable to approved scope are evidenced, including:

1. Email/password identity and session restoration work.
2. Contact consent and guardian access/revocation are enforced.
3. Manual SOS creates one event under retries and works without location.
4. Foreground simulated detection shows verification and cancellation; countdown remains configurable.
5. A confirmed online SOS from the physical iPhone sends a real email to an approved test recipient through the local backend, without APNs or a mail composer.
6. Guardian in-app view distinguishes active/resolved state, location freshness, provider outcome, and acknowledgment.
7. Offline queue/restart/reconciliation avoids duplicate incidents and stale active alerts.
8. Firebase rules/API ownership negative tests pass; no private credential is in the repository or mobile app.
9. Platform limitations, failures, and unverified claims are documented in the demo material.

## 8. Pending owner decisions

- Final cancellation countdown and UI after usability review.
- Gmail SMTP account, sender, credential custody and quota monitoring.
- Contact/email verification and invitation delivery method.
- Firestore region, retention/deletion policy, privacy language and deployment geography.
- Package IDs, minimum Android/iOS versions and test-device availability.
- Local backend network exposure for device testing, then production host/TLS/operations.
- Emergency-call locale/number policy, reminder timing and maximum retries.
- Named workstream owners and approval/release process.
