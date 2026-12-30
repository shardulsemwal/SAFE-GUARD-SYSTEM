# SafeGuard — Product Requirements Document (PRD)
## Smart Accident Detection & Emergency Response System

| Document field | Value |
|---|---|
| Version | 1.2 — revised development baseline |
| Date | 23 December 2026 |
| Status | Proposed specification for owner approval |
| Product owner | Shardul Semwal |
| Development team | Shardul Semwal, Ayush Juyal, Payal, Rahul |
| Target platforms | Android, iOS; web guardian and hospital interfaces in planned phases |
| Product category | Road safety and emergency communication |
| Repository | SAFE-GUARD |

### Revision summary

This revision supersedes the Claude-authored v1.1 draft. It adds automatic backend email, separates free iOS development from paid APNs deployment, makes SMS conditional, clarifies platform limitations and aligns requirements, data model, APIs, tests and release milestones. All capabilities and performance figures are proposed; none are claims of completed implementation.

## 1. Executive summary

SafeGuard is a mobile emergency assistance platform that detects potential road accidents using smartphone motion and location signals, gives users an opportunity to cancel false alarms, and communicates a confirmed or manually initiated SOS to trusted contacts. Guardians can acknowledge emergencies and view authorized location updates.

The system uses Flutter, Node.js, Express and an owner-provided Firebase project. Automatic backend-generated email and Android push notifications form the first release's online communication channels. Native iOS push via APNs, optional gateway SMS, ML severity classification and institutional features are staged separately.

SafeGuard is an academic prototype, not a certified crash detector, medical device or substitute for official emergency services. Detection, background operation, notification delivery and rescue are not guaranteed.

## 2. Problem statement and vision

After a road accident, the user may be unable to manually contact family or communicate their location. Network outages, inaccurate positioning, false alarms and restricted background execution can further impair reporting.

**Vision:** Shorten the interval from a potential accident to an actionable emergency notification while respecting consent, privacy, platform policies and actual system capabilities.

## 3. Product objectives

- Enable manual SOS with minimal interaction.
- Identify potential accidents through multiple sensor signals and reduce avoidable false alarms.
- Send automatic emergency messages when a verified incident reaches the backend.
- Provide timestamped location data and secure guardian tracking.
- Preserve unsent emergencies across connectivity interruptions and retry when execution and connectivity permit.
- Show honest monitoring, communication and acknowledgment status.
- Establish a modular foundation for validated ML and authorized healthcare or community integrations.

## 4. Product opportunities and research gaps

| Challenge | Proposed approach |
|---|---|
| Dependence on manual reports | Sensor-assisted detection and manual SOS |
| Single-signal false positives | Multi-signal verification with configurable cancellation window |
| Platform-specific SMS restrictions | Automatic server-side email, Android FCM, later iOS APNs |
| Internet interruption | Persistent local SOS queue; permitted Android SMS or user-confirmed message composer |
| Static location sharing | Authorized real-time location updates |
| Limited accident context | Validated severity classification (later) |
| Fragmented coordination | Shared event state, guardian acknowledgment and follow-up |
| Unknown incident clusters | Aggregated hotspot heatmap (later) |
| Poor awareness of elapsed emergency time | Golden-hour elapsed-time indicator |

These are proposed product opportunities, not proven research novelty. A comparison with existing solutions and controlled evaluation is required before claiming improvement.

## 5. Target users

- Primary: riders, drivers, commuters, long-distance travellers, solo travellers, delivery personnel.
- Guardians: consenting family, friends or trusted contacts, including those without the app who can receive email.
- Later: authorized hospital staff, opted-in verified community responders and administrators.

Use one mobile application with Protection and Guardian views. A user can be both a protected traveller and a guardian. Hospital and administrator roles must be assigned by an authorized server-side process, never self-selected for privileged access.

## 6. Product scope and release priorities

| Priority | Scope |
|---|---|
| P0 — MVP | FR-01 email/password auth, FR-02 contacts and guardian consent, FR-03 manual SOS, FR-04 foreground multi-sensor detection, FR-05 verification, FR-07 location, FR-08 email + Android FCM + in-app alerts, FR-09 offline queue and supported manual SMS composer, FR-10 timer, FR-11 guardian tracking |
| P1 — Conditional enhancements | FR-01 phone OTP after verification and billing approval; FR-06 validated ML; FR-08 native iOS push after membership/APNs; FR-09 automatic Android device SMS only if permitted, optional server-side SMS; supported background monitoring experiments |
| P2 — Expansion | FR-12 hospital dashboard, FR-13 community assistance, FR-14 heatmap |

A minimal authenticated guardian web view is included in P0 if the email template offers a live tracking or acknowledgment link. Otherwise the email shall link only to a consented static map location or guide the recipient to the available guardian interface. Do not ship a dead tracking link.

**Out of scope:** Guaranteed detection, automatic iOS device SMS, unrestricted continuous iOS background monitoring, guaranteed delivery, ambulance dispatch, medical diagnosis, direct government service integration without authorization and vehicle control.

## 7. Development constraints and owner-provided configuration

### 7.1 Development environment

- macOS, VS Code, Codex, Git/GitHub, Flutter SDK, Dart, Xcode, Node.js, npm, Android SDK.
- Physical iPhone 13 via USB for iOS development and UI testing; physical Android device for Android-specific tests.
- Start with free Apple ID / Personal Team signing. No paid Apple membership or native iOS remote-push entitlement is a prerequisite for the P0 build.
- Free signing is temporary; rebuild/re-sign as necessary. Debug mode is for attached development and hot reload; a release build for standalone testing does not remove provisioning expiry.
- Use feature flags/platform adapters to keep unavailable channels disabled and builds functional.

### 7.2 Firebase

The product owner supplies their existing Firebase project. Codex must not create a new project, change billing, enable providers, deploy rules or modify cloud resources without explicit approval. It may generate local configuration templates and propose setup instructions.

Request only the information required by the current milestone:
- Project ID, Firestore region, enabled sign-in providers and billing/quota status.
- Android application ID, google-services.json, relevant SHA-1/SHA-256 fingerprints as needed.
- iOS bundle ID and GoogleService-Info.plist; owner configures signing in Xcode.
- Web configuration only when implementing the web view.
- APNs key configuration only when native iOS push is approved. Owner uploads the key directly to Firebase; no private key in chat or repository.
- Server credentials through an approved local secret mechanism or managed workload identity/default credentials.
- SMTP provider, verified sender email/domain and secure server credentials when email integration is approved.

Firebase client configuration is distinct from private server credentials. Never embed private service account keys, SMTP passwords, APNs private keys or gateway tokens in the mobile app or Git history. Document approved handling of client configuration separately.

### 7.3 AI-assisted development workflow

Codex must review this document and repository, identify contradictions and propose architecture, folder structure, API contracts, data model, security rules, tests, dependency choices and phased implementation before writing feature code. Ask for approval when a decision affects costs, permissions, external resources, data sharing or scope. Do not create fake production credentials, claim unsupported capabilities or silently substitute technologies.

## 8. Functional requirements

### FR-01 — Authentication and profile (P0; phone OTP conditional P1)
- Email/password registration, email verification where appropriate, login, reset password, logout and session restoration through Firebase Auth.
- Store immutable Firebase UID and user profile; validate Firebase ID tokens on protected APIs.
- Phone OTP is an optional enabled provider after owner approval, quotas/billing verification and platform app-verification testing (including iOS reCAPTCHA fallback if applicable). Do not block email/password MVP on OTP or APNs.
- Provide profile editing, account deletion request and clear error states. Never store raw passwords or OTP codes in Firestore.

### FR-02 — Emergency contacts and guardian network (P0)
- Add, edit, delete and validate contacts with name, relationship, email and optional E.164 phone number.
- Require at least one enabled, verified/consented reachable channel before declaring communication ready; manual SOS must still work and disclose if no contact is configured.
- Invite guardians, verify contact ownership as appropriate, record acceptance and explicit location-sharing consent. Either party may revoke access.
- Email recipients need not have the mobile app. Secure tracking and acknowledgment require authenticated authorized access; an email address alone does not confer guardian permissions.
- Distinguish protection/guardian views and contact channel preferences.

### FR-03 — Manual SOS (P0)
- Provide an accessible press-and-hold SOS control with clear confirmation feedback and an understandable manual help option.
- Manual activation bypasses the automatic detection countdown.
- Generate a client event identifier/idempotency key and record activation time. Use current or timestamped last-known coordinates if available; absence of location must not block SOS.
- Persist locally before attempting the backend request; create one server event and dispatch eligible channels once accepted.
- Show pending, server-accepted, notification-attempted and acknowledged states separately. Start authorized emergency location updates when supported.
- Provide a user-initiated call action for official emergency services; do not imply the app dispatches emergency services automatically.

### FR-04 — Potential accident detection (P0 foreground; background experiments P1)
- Monitor accelerometer, gyroscope and available GPS speed during a user-enabled monitoring session.
- Evaluate configurable combinations of impact, angular motion, deceleration, orientation and post-impact movement; do not treat any individual signal as proof of a crash.
- Handle missing/stale/noisy sensor inputs, timestamps, units, gravity compensation where applicable and sensor availability. Do not invent unvalidated threshold accuracy.
- Foreground monitoring is the MVP requirement. Android background testing must follow supported foreground service and permission requirements; do not request unnecessary sensitive permissions.
- iOS may suspend or terminate apps; ordinary apps cannot assume continuous motion monitoring while locked, backgrounded or force-closed. Show monitoring availability and interruptions honestly, and resume where permitted.
- Use recorded/simulation test inputs and safe controlled motion scenarios; no intentional vehicle crashes.

### FR-05 — Accident verification and resolution (P0)
- Display a prominent verification screen with sound/vibration where supported, countdown and accessible Stop action.
- Retain the original 5-second countdown as a configurable prototype test default, not a validated safety threshold. Review usability and false alarm performance before fixing a deployment value.
- Within the verification window, Stop cancels without external alert dispatch. Repeated sensor triggers shall not create simultaneous incidents.
- If the timer expires while execution is available, activate one SOS and begin the event timer. Handle interrupted verification explicitly; do not promise execution during OS suspension.
- Once activated, an I'm Safe action resolves the event, stops tracking and queues a follow-up to previously notified contacts. A dispatched message cannot be recalled.
- Show a clear TEST mode for simulated incidents and avoid notifying real contacts during automated tests.

### FR-06 — ML severity estimation (P1; gated)
- Proposed Random Forest classifier in Python/scikit-learn; output low/moderate/high or unavailable.
- Candidate inputs: peak acceleration, angular velocity, pre-impact speed, speed change, orientation change and post-impact movement.
- Require representative labelled datasets, independent evaluation, documented metrics and model version before deployment.
- Severity must never suppress or delay SOS, constitute medical diagnosis or imply measured injury severity. If data/model is unavailable, send the alert without classification.
- Decide deployment interface (on-device or service) after dataset and feasibility review.

### FR-07 — GPS and location tracking (P0)
- Record coordinates, accuracy, capturedAt and source/current-vs-last-known status.
- During an active SOS, update location periodically where permissions, execution and network conditions allow.
- Label stale, unavailable and permission-denied states; show last update time to guardians.
- Restrict location sharing to accepted, authorized guardians for the active event. Stop acquisition/sharing at resolution or consent revocation, subject to platform state and synchronization.
- Avoid continuous cloud location history outside active emergencies.

### FR-08 — Multi-channel emergency communication (P0/P1)

**P0 channels**
1. Automatic email through Node.js, Nodemailer and a configured SMTP provider. No device email composer and no Apple push capability are needed. The backend sends to approved emergency contact emails after processing SOS.
2. Android remote push through Firebase Admin SDK / FCM to valid registered device tokens with notification permission.
3. Real-time in-app alert feed through authorized Firestore listeners on both platforms while the app is active. This is not an iOS background push replacement.

**P1 channel**
4. Native iOS remote notifications via FCM/APNs after suitable Apple Developer Program membership, Xcode capabilities, APNs configuration, permission and physical-device tests. Disabled by default until verified.

Dispatch eligible email and push channels independently and without making one channel's failure block another. Use a persistent notification outbox, bounded retry with backoff, duplicate prevention and provider-specific status. Track provider acceptance separately from confirmed delivery and guardian acknowledgment. Most provider acceptance responses are not proof the recipient saw the alert.

Email requirements:
- HTML and plain-text formats, clear possible-accident/manual-SOS wording, name, event reference, incident time, location age/availability and safe next steps.
- Include a secure guardian tracking/acknowledgment link only if implemented; a static map link may disclose coordinates and requires explicit sharing consent.
- Avoid sensitive location details in notification previews by default. Do not include medical claims.
- Verified sender, server-only credentials, input escaping, rate limits, provider quota monitoring and bounce/error handling where provider supports it.
- Test addresses only in development until real contact consent exists.

Guardian acknowledgment records guardian identity and time; acknowledgment does not mean rescue has arrived. Proposed policy for no acknowledgment: bounded configurable reminders with duplicate control, then show/escalate via approved configured channels. Timing and limits require owner approval before real-user rollout.

### FR-09 — SMS, offline queue and connectivity failures (P0/P1)

| Connectivity | Android | iOS free-account MVP | iOS with APNs |
|---|---|---|---|
| Internet available | Backend email + Android FCM + in-app alerts | Backend email + in-app alerts; sending SOS to Android guardians supported | Backend email + eligible FCM/APNs + in-app alerts |
| Internet unavailable, cellular available | Persistent local queue; user-confirmed SMS; automatic device SMS only if separately enabled and permitted | Persistent local queue; offer prefilled SMS requiring user Send action | Same as free-account MVP |
| No usable network or backend unreachable | Save event locally; retry when possible | Save event locally; retry when possible | Save event locally; retry when possible |

The table describes available transport paths; push delivery depends on the recipient's platform/configuration. An iPhone can initiate an online SOS to an Android guardian without native iOS push entitlement.

- Store pending event ID, timestamps, last-known location, channel attempts and resolution state securely. Recover after restart and retry on connectivity restoration when OS execution allows.
- Use the same idempotency key across retries and reconcile event state. If resolved offline, record resolution and ensure the backend does not send a stale active emergency without clearly representing its status.
- SMS contains minimal emergency information, incident time and consented location/map link if available.
- Android automatic SMS is P1 and conditional on device permission, carrier/network support and applicable Google Play eligibility/approval; do not declare restricted SMS permissions in the default build.
- iOS automatic device SMS is out of scope. A user-confirmed composer cannot alert an unconscious user autonomously.
- Optional server-side SMS through a provider such as MSG91 or Twilio is P1 after explicit budget, sender/registration and applicable compliance approval. Requires the victim's SOS to reach the backend, although the recipient may receive SMS without mobile data.
- Offline queueing is not immediate delivery. Display unsent status, and offer accessible manual call/message options when possible. No channels are guaranteed.
- Do not use Firebase Auth OTP SMS as an emergency messaging service.

### FR-10 — Golden-hour elapsed-time indicator (P0)
- Display elapsed time from recorded detection/activation timestamp and mark the first 60 minutes.
- Calculate from persisted timestamps, not a decrementing local-only counter, so restarts do not reset it.
- Show on victim and authorized guardian views; stop on resolution. Continue elapsed time beyond 60 minutes.
- The marker is an awareness feature, not a medical deadline, treatment recommendation or predicted outcome.

### FR-11 — Guardian tracking and acknowledgment (P0)
- Provide an authorized guardian event view with latest location, accuracy, time, status, elapsed time, acknowledgment and navigation action.
- Support accepted invitations, permission revocation and event history appropriate to consent.
- Acknowledge once per guardian; maintain separate incident state and notification outcome records.
- Enforce authorization server-side and in Firestore rules. End active tracking access when resolved or consent is revoked.
- For email-only recipients, implement authenticated web access before advertising live tracking; otherwise provide a clearly labelled last-known map link only with explicit consent.

### FR-12 — Hospital dashboard (P2)
Authorized participating hospitals may view approved incident details, acknowledge alerts and update a separate hospital workflow status. Include incident history, filters and audit records. Requires formal partnership; no assumed ambulance dispatch or medical diagnosis.

### FR-13 — Community assistance (P2)
Opted-in, verified nearby responders may receive appropriately limited alerts via configurable geospatial radius. Require consent, location minimization, rate limits, abuse handling and role-based access. No public victim coordinates.

### FR-14 — Accident hotspot heatmap (P2)
Aggregate and anonymize historical incident locations, with date/frequency filters and validated severity where available. Suppress sparse clusters and avoid re-identification. Do not claim official accident statistics from prototype data.

## 9. Representative user stories

| ID | User story |
|---|---|
| US-01 | As a traveller, I can register trusted contacts and see whether emergency communication is configured. |
| US-02 | As a user, I can activate manual SOS even when GPS is unavailable. |
| US-03 | As a monitored rider, I can cancel a detected false alarm before escalation. |
| US-04 | As a guardian, I can acknowledge and securely track an active event. |
| US-05 | As an iPhone user on free signing, I can trigger automatic email without APNs. |
| US-06 | As a contact without SafeGuard, I can receive an emergency email. |
| US-07 | As an offline traveller, I can see that my alert is queued, not delivered. |
| US-08 | As a guardian, I can distinguish stale location from live updates. |
| US-09 | As an administrator, I can review authorized operational failures without exposing private location unnecessarily. |
| US-10 | As a participating hospital operator, I can view assigned incidents (P2). |

## 10. Technical architecture

| Layer | Proposed technology |
|---|---|
| Mobile | Flutter, Dart; modular screens, application state and platform adapters |
| Sensors/location | Flutter-compatible sensor and geolocation packages (versions after compatibility review) |
| Local persistence | Durable local SOS store with appropriate encryption and OS-protected key storage |
| Backend | Node.js, Express.js, REST APIs, Firebase Admin SDK |
| Auth/database | Firebase Authentication, Cloud Firestore |
| Communication | Nodemailer + SMTP, FCM for Android; APNs for iOS later; optional SMS adapters |
| Web | Minimal authenticated guardian view as required; dashboard framework to be selected |
| ML | Python, scikit-learn, Random Forest (conditional) |
| Tools | Git/GitHub, Postman, Flutter test tooling and platform development tools |

Logical flow:

```
Flutter protection view / sensors
  -> manual SOS or potential accident verification
  -> durable local event + idempotent API request
  -> Express (verify Firebase ID token, validate, authorize)
  -> Firestore event + persistent notification outbox
  -> asynchronous notification worker
       -> SMTP email
       -> FCM Android
       -> FCM/APNs iOS (disabled initially)
       -> optional gateway SMS (disabled initially)
  -> authorized guardian event feed / location / acknowledgment

If backend unreachable -> local queue -> retry when execution/network allow
```

Prefer a modular monolith for this four-member student team. Keep channel interfaces and background workers separate from critical request handling; no microservices requirement. Use mock transport adapters for testing. The backend is the authoritative writer of incident transition and notification records; clients may read only authorized records and use APIs for protected mutations.

## 11. API requirements (proposed contracts)

All protected requests require verified Firebase ID tokens, resource-level authorization and validated request bodies. IDs are opaque; never trust client-supplied owner IDs or roles. Document full payloads, error responses and examples in API documentation before coding.

| Method | Endpoint | Purpose |
|---|---|---|
| POST | /api/register-device | Register/update own FCM device token |
| DELETE | /api/devices/:id | Revoke own device token |
| POST | /api/sos | Idempotently create or reconcile emergency event |
| GET | /api/alerts | List authorized alerts |
| GET | /api/alerts/:id | Retrieve authorized incident and notification summary |
| PATCH | /api/alerts/:id/status | Apply authorized incident state transition |
| POST | /api/alerts/:id/acknowledge | Idempotent guardian acknowledgment |
| POST | /api/location | Validate and append active event location |
| POST | /api/contacts | Add contact |
| GET | /api/contacts | Get own contacts |
| PATCH | /api/contacts/:id | Edit or revoke contact |
| DELETE | /api/contacts/:id | Remove own contact and revoke access |
| POST | /api/contacts/:id/invite | Invite verified guardian |
| POST | /api/guardian-invitations/:id/respond | Accept or decline authorized invitation |
| GET | /api/nearby | Authorized nearby responders (P2) |

Use client-generated idempotency keys scoped to the authenticated user and transactional deduplication. Apply rate limits that reject abuse without silently dropping legitimate SOS requests. Return clear retryable/non-retryable error states.

## 12. Firestore data model (proposed)

| Collection | Representative fields |
|---|---|
| users | userId, name, email, phone, role, createdAt, accountStatus |
| contacts | contactId, ownerId, guardianUserId, name, email, phone, relationship, channelPreferences, consentStatus, verifiedAt |
| guardianInvitations | invitationId, ownerId, contactId, recipientId, status, expiresAt |
| sosAlerts | alertId, userId, idempotencyKey, detectionType, severity, severityModelVersion, latitude, longitude, locationAccuracy, locationCapturedAt, detectedAt, activatedAt, createdAt, emergencyStatus, resolvedAt |
| locationUpdates | locationId, alertId, latitude, longitude, accuracy, capturedAt, receivedAt |
| notifications | notificationId, alertId, contactId, channel, messageType, dedupeKey, deliveryStatus, providerMessageId, attemptCount, nextAttemptAt, lastErrorCode, createdAt, updatedAt |
| acknowledgments | alertId, guardianUserId, acknowledgedAt |
| deviceTokens | deviceId, userId, fcmToken, platform, enabled, updatedAt |

Notification collection doubles as a persistent outbox or may be split into an outbox and status records during architecture review. Restrict device tokens and notification internals to owners/authorized backend. Define composite indexes, query patterns, retention and rules before integration. Store no plain-text secret credentials in these collections.

## 13. State model

- Monitoring session: disabled, active, interrupted or unsupported.
- Local incident: verificationPending -> cancelled OR queuedSOS -> serverAccepted.
- Server incident: active -> resolved. Guardian acknowledgment is a separate record/derived view, not a prerequisite for resolution.
- Channel attempt: queued -> processing -> providerAccepted OR retryScheduled OR permanentlyFailed; delivered only when reliable evidence exists; canceled when no longer appropriate.
- Resolution follow-up has its own dedupe key. Terminal/canceled events are not reopened by delayed retries or out-of-order requests.
- Guardian acknowledgment is evidence of awareness only, not proof of medical assistance.
- Show late events and data timestamps honestly.

## 14. Non-functional requirements

Proposed targets, not measured guarantees:
- Performance: API P95 response below 2 seconds under an agreed test load; measure separately from delivery.
- Availability: aspirational 99.9% monthly backend availability, subject to deployment resources and monitoring.
- Alert processing: target first eligible notification attempt within 5 seconds of successful SOS processing on a normal network.
- Location: target 5–15-second update intervals during active tracking where supported; adjust for battery and platform.
- Reliability: durable queues, idempotency, bounded backoff, safe handling of partial transport failure.
- Accessibility: prominent SOS/Stop buttons, readable contrast, accessible labels, clear offline and monitoring states.
- Maintainability: modular code, testable adapters, documented API, reviewed dependencies.
- Compatibility: define minimum OS versions after dependency/toolchain review; test on iPhone 13 and at least one physical Android.
- Battery: profile active monitoring and adapt sampling only after safe detection evaluation.
- Observability: structured, redacted logs, provider outcomes, queue depth, event latency and operational alerts.

## 15. Security, privacy and data governance

- TLS, validated Firebase ID tokens, role/resource authorization and least-privilege Firestore rules.
- Admin SDK bypasses client rules; enforce equivalent server-side checks.
- Owner-controlled secrets, no committed credentials, secure local storage, restricted access to device tokens and provider data.
- Use explicit guardian/contact consent, revocable active-event location sharing and minimal notification payloads.
- Validate email ownership/contact invitations; prevent arbitrary email/SMS relay and notification spam. Rate-limit, audit and monitor abusive behavior.
- No exact locations in public heatmaps, unrestricted dashboard queries or sensitive logs.
- Separate test and real alert recipients; never send real emergency messages during automated tests.
- Owner must approve retention duration, deletion policy, legal/privacy notices and deployment regions before public release.
- If a link contains a token, make it short-lived, scoped and revocable; prefer authenticated guardian access and never allow URL possession alone to grant unrestricted tracking.

## 16. Edge cases and expected behavior

| Scenario | Expected behavior |
|---|---|
| No internet / backend unavailable | Local queue, unsent status, permitted manual fallback, bounded retry |
| GPS disabled or stale | Send SOS without waiting; label missing or last-known coordinates |
| Phone drop / sudden braking | Multi-signal checks, verification and cancellation |
| Duplicate requests / simultaneous triggers | One event with consistent idempotency key |
| Invalid FCM token / permission denied | Record channel unavailable, email continues independently |
| SMTP provider rejects / rate limits | Record outcome, retry appropriate failures, other channels continue |
| iOS APNs not configured | Free build works without native remote push |
| App suspended or force-closed | No guarantee of detection/retry; communicate limits before monitoring |
| Low battery / permission revoked | Show degraded monitoring/tracking; allow manual SOS |
| Guardian not responding | Bounded reminders once policy approved; no false claims of rescue |
| User cancels before escalation | No external emergency alert |
| Resolved after alert | Follow-up to notified contacts; stop tracking |
| Offline resolution before upload | Reconcile with timestamped resolved state; prevent misleading active alert |
| ML missing | No prediction; emergency workflow continues |

## 17. Success metrics

Measure detection precision, recall and false alarms per monitored hour from labelled test scenarios; activation-to-server latency; enqueue-to-first-attempt latency; provider acceptance/failure; verified delivery where evidence exists; guardian acknowledgment rate and time; location accuracy and staleness; queue recovery; duplicate prevention; battery impact; API error rate and usability feedback.

Separate metrics by platform, app state, network and communication channel. No detection accuracy or delivery SLO is claimed until measured.

## 18. MVP acceptance criteria

- AC-01: Email/password registration, login, session restoration and reset work. Phone OTP is tested separately if enabled.
- AC-02: Contacts accept email and optional phone; invitation, verification, consent and revocation are enforced.
- AC-03: Manual SOS creates one unique event even after retries; absent GPS does not prevent creation.
- AC-04: Simulated multi-sensor event opens verification with configurable countdown (initial test setting 5 seconds).
- AC-05: Stop before activation produces no external notification; timeout while app executes creates one SOS and starts timer.
- AC-06: On a free-signed physical iPhone 13, confirmed online SOS triggers a real test email via the backend, with valid event/time/location availability. No APNs capability or user Mail composer needed.
- AC-07: Android guardian with a valid token receives a test FCM alert; invalid/disabled token does not block email.
- AC-08: Both apps show authorized in-app incident updates; iOS free build does not advertise background remote push.
- AC-09: Guardian acknowledgment is persisted and distinct from provider acceptance. Unauthorized/revoked access fails.
- AC-10: Active location is timestamped, stale/missing conditions labelled, tracking ends on resolution and revocation.
- AC-11: Offline SOS remains locally after restart, is shown as pending, retries without duplicate event or dispatch job; delayed resolution is reconciled.
- AC-12: Timer survives restart, and after activation I'm Safe closes incident and schedules appropriate follow-up.
- AC-13: Default build contains no private credentials or unapproved restricted SMS entitlement/permission. Security rules and API ownership checks pass negative tests.
- AC-14: Backend/email failures, notification retry and platform execution limitations are documented and tested.
- AC-15: Email tracking/acknowledgment links function with authorization if advertised; no fabricated or broken links.

P1 acceptance gates: verify native iOS FCM/APNs on physical devices after approved membership and setup; test phone OTP app verification and quotas; verify permitted SMS routes; evaluate ML on independent labelled data; test supported background states without unsupported claims.

Public deployment is blocked until privacy, security, reliability, platform compliance and safety review are complete.

## 19. Testing strategy

- Unit: sensor calculations, input validation, event state transitions, outbox dedupe, retry policies, time calculations.
- Integration: Firebase Auth, Firestore rules, Express APIs, SMTP/FCM adapters, guardian acknowledgment and revocation.
- Functional: authentication, contacts, manual SOS, cancellation, recovery, follow-up and tracking.
- Device matrix: Android and physical iPhone 13; foreground/background/locked/force-stopped; denied permissions; airplane mode, backend downtime, stale GPS, battery constraints.
- Email: test verified sender, HTML/plain text, valid links, rejected recipient, quota limits and provider failures.
- Security: cross-account access, forged IDs, token expiry, contact abuse, role escalation and secret scanning.
- Performance: agreed load, API latency, queue recovery and notification initiation; no production guarantees inferred from test mocks.
- Detection: safe simulated/replayed sensor data; no deliberate crash or dangerous real-road experiments.
- Document pass/fail and distinguish mocked tests from verified physical-device behavior.

## 20. Team responsibility plan

| Workstream | Responsibility |
|---|---|
| Mobile | Flutter/Dart UI, navigation, state, device testing |
| Firebase | Auth, schema, rules, device tokens, FCM |
| Backend | REST APIs, authorization, outbox, SMTP integration, tests |
| Sensors | Motion/GPS, verification, local queue and platform fallback |

Assign named owners after team agreement. Everyone participates in code review, integration testing, documentation and demonstration.

## 21. Proposed development roadmap (10 weeks)

| Week | Milestone and review gate |
|---|---|
| 1 | Approve revised PRD, design architecture, UI wireframes, Git structure; verify Flutter on iPhone and Android |
| 2 | Mobile shell, email/password Auth, contacts and guardian consent |
| 3 | Node/Express, Firestore rules/schema, idempotent manual SOS with mock channels |
| 4 | GPS, automatic SMTP email, first online iPhone-to-email end-to-end test |
| 5 | Android FCM, in-app alerts and notification outbox |
| 6 | Foreground sensors, configurable verification, safe simulations |
| 7 | Guardian live tracking, acknowledgment, golden-hour timer |
| 8 | Offline queue, recovery, follow-up and conditional manual SMS composer |
| 9 | Physical-device failure and security tests; performance/battery measurements |
| 10 | Fix issues, documentation, MVP demonstration and release review |

Schedule is indicative and dependent on team availability. Native iOS APNs, OTP, SMS gateway, automatic Android SMS and Random Forest are conditional follow-on work; P2 starts only after core readiness. Do not block the MVP on unavailable paid services or ML data.

## 22. Risks and mitigations

| Risk | Mitigation |
|---|---|
| Missed or false incident detection | Controlled sensor testing and transparent limitations |
| Countdown too short | Configurable default, human-factors review |
| iOS background suspension | Foreground baseline, visible monitoring status, platform-supported experiments |
| Free iOS signing / missing push capability | Re-sign development build; email/in-app baseline; later APNs |
| Email delayed, spam-filtered, rejected | Verified sender, other channels, acknowledgment and explicit status |
| Network / backend / provider outage | Local/outbox persistence, independent channels, safe retries |
| Battery or GPS issues | Device profiling, timestamped location, manual SOS remains available |
| SMS policy / provider charges | Disabled by default; approval before activation |
| Data privacy or alert abuse | Consent, rules, scoped access, audit and rate limits |
| Insufficient ML data | Gate implementation on validation |
| Institutional integrations unavailable | P2 only; no claimed emergency service partnership |

## 23. Open decisions requiring product-owner approval

- Final cancellation duration and confirmation UX after usability tests.
- SMTP provider/sender, email verification mechanism and quota/budget.
- Guardian web link implementation and approved location disclosure.
- Reminder timing, attempt limits and escalation policy; no automatic emergency-service dispatch.
- Data retention, deletion, deployment region and privacy requirements.
- Minimum Android/iOS versions, package identifiers and actual Firebase configuration.
- Whether and when to enable phone OTP, obtain Apple Developer membership and activate SMS gateway/device SMS.
- Dataset sources, licensing and validated detection/severity metrics.
- Named team workstream owners.

## 24. Future enhancements

Validated on-device ML, wearables, vehicle IoT/Bluetooth, multilingual SOS, verified emergency-service partnerships, road hotspot analytics and fleet safety monitoring.

## 25. Implementation references

Review current official documentation at implementation time; capabilities and policies can change.
- Apple Developer membership comparison: https://developer.apple.com/support/compare-memberships/
- Firebase FCM for Flutter / APNs configuration: https://firebase.google.com/docs/cloud-messaging/flutter/get-started
- Firebase phone authentication on Apple platforms: https://firebase.google.com/docs/auth/ios/phone-auth
- Apple user-confirmed SMS composer: https://developer.apple.com/documentation/messageui/mfmessagecomposeviewcontroller
- Android sensitive permission policies: https://support.google.com/googleplay/android-developer/answer/16558241
- Google Play permissions declaration: https://support.google.com/googleplay/android-developer/answer/9214102

## 26. Final product position

SafeGuard's initial goal is a demonstrable, secure and honest emergency communication workflow: detect or manually activate, verify, persist, notify, acknowledge, track and resolve. Prioritize an end-to-end manual SOS and automatic email workflow on iOS before adding advanced detection or paid services. The product remains an academic prototype until independently validated and appropriately approved for broader use.

## 27. Development progress and change history

Sections 1–26 describe the intended product. This section records what changed and what was verified. Follow the [continuity protocol](../AGENTS.md#mandatory-documentation-and-project-continuity) and add new dated entries above earlier ones. Use the [handover](PROJECT_HANDOVER.md#start-here) for the current continuation point and the [plan](DEVELOPMENT_PLAN.md#2-phase-roadmap) for phase scope.

### 2026-12-31 — Mac-to-Windows handover · CHECKPOINT_APPROVED

- **Result** — Updated only this history and the [handover](PROJECT_HANDOVER.md#start-here). Recorded checkpoint evidence, Windows prerequisites, PowerShell clone and setup instructions, Phase 11 review scope, deferred iOS work and separate Mac, phone and account cleanup checklists. The Mac inventory below is a point-in-time observation.
- **Limits and next action** — Windows setup is unverified. No Windows command, build or test was run. No services started, credentials revoked, certificates removed or files deleted. Preserve the Mac owner's accounts and settings. The owner approved only the two-file documentation checkpoint. Verify the published hash on Windows. Cleanup, dependency installation and Phase 11 require separate approval.

### 2026-12-31 — Mac-to-Windows handover · IN_PROGRESS

- **Objective and scope** — Prepare the PRD and handover only, starting from verified Reduced Task 2 checkpoint `2406518cebd2077ce66228d1ea9a44d5e3f955f7`. First inspect known local service ports and remaining SafeGuard artifacts without reading private material. Record Windows setup, verification boundaries, Phase 11 entry conditions and owner-specific cleanup. No deletion, revocation, installation, build, test, configuration change or feature work. Windows execution remains pending.
- **Read-only Mac check, 00:51 IST** — No listeners on the nine checked development ports or matching SafeGuard API, proxy, Flutter test or emulator processes. Retained builds, logs, test files and TLS material are inventoried in the [handover](PROJECT_HANDOVER.md#mac-and-iphone-cleanup). No secrets inspected or cleanup performed. Next document the Windows transfer and review gates.

### 2026-12-31 — iOS stabilization · Reduced Task 2 · PHYSICAL_CHECKS_PASSED

- **Physical iPhone 13 evidence** — Used the documented wrapper to install and launch the verified, prebuilt Task 1 Debug output without rebuilding. The owner saw a fresh foreground permission prompt, allowed While Using, started tracking and confirmed Stop cleared capture time and accuracy. Home Screen and screen lock each stopped updates, cleared details and required manual restart. With access set to Never, Start showed denied or restricted with no old details.
- **Cleanup and limits** — Flutter exited cleanly. Removed the temporary app copy and IPA, retaining the signed build. All 17 baseline configuration paths matched. Only the PRD and handover changed. Simulated sign-in, local device location only. No backend, emulators, coordinates recorded or alerts. This incremental build does not establish a clean or Release build. Physical monitoring conflicts remain deferred. Future native checks require a Mac, the wrapper and valid signing. Stop for owner review.
- **Checkpoint approval** — The owner approved publishing these two documents on the feature branch. Monitoring conflicts retain automated coverage only. No tests were repeated for publication. Verify synchronization before handoff and await approval for further work.

### 2026-12-31 — iOS stabilization · Reduced Task 2 · IN_PROGRESS

- **Objective and first action** — Verify the existing signed iPhone location build from the Task 1 wrapper run at checkpoint `22c957df379972a73489de7909a40740813438e7`. Before launch, check compiled permissions, signature, test identity and isolation. Reuse the existing `tool/foreground_location_device.dart` build where valid.
- **Scope and pending evidence** — Check foreground permission, Start/Stop, denial, backgrounding and screen lock. The isolated screen has no accident monitoring controls. Defer the physical conflict check and retain the earlier automated evidence. No new harness, production access, location persistence, network services, signing changes or unrelated regression runs. Record only observed outcomes and stop before Git publication.
- **Preflight passed** — The arm64 response matched the repository flags. The permission object and signed debug library contained When In Use only. Checked Shardul signing, profile, USB phone, test bundle and isolated kernel. No production plist, background location mode or ATS exception. Verified the signed launch copy. The incremental build has the intended behavior in common with the previous temporary override. Runtime checks follow.

### 2026-12-31 — iOS stabilization · Task 1 · CHECKPOINT_APPROVED

- **Scope and status** — The owner approved the feature branch checkpoint for the foreground wrapper, xcconfig, PRD and handover. The incremental Debug and focused compiler checks below stand. No tests were repeated for publication.
- **Pending** — Clean builds, Release builds, end-to-end Flutter builds and physical-device verification of this configuration remain pending. All future iOS builds must use the [documented wrapper](PROJECT_HANDOVER.md#foreground-permission-build). Verify the feature branch checkpoint before handoff. Two peer reviews are required before merge. Await separate approval for Task 2.

### 2026-12-31 — iOS stabilization · Task 1 · VERIFIED_LOCALLY

- **Result** — One incremental Xcode 26.6 arm64 Debug build of the isolated Phase 14A target succeeded through the updated wrapper. Xcode read the repository xcconfig. The geolocator response contained the cached zero followed by the target-specific undefine and definition of one. None of the 58 other inspected response files had that macro. Two fresh Clang builds of the real permission handler with initial values zero and one both retained only When In Use. The Xcode object and final debug library also passed this check.
- **Isolation** — Strict signature verification passed for the Shardul test identity and existing profile. The signed app used the test bundle and location entry point with no production Firebase plist, background location, Always permission or ATS exception. All 17 normal project, Firebase and dependency paths matched the baseline. No device installation or new runtime test.
- **Limits and next action** — Xcode reused incremental products. The fresh checks compiled the plugin handler only. Clean full builds, Release, direct Xcode GUI builds and Flutter CLI end-to-end builds were not tested. Prior iPhone evidence remains separate. No application logic changed. Unrelated Flutter, API and emulator suites were deferred. See the [reproduction steps](PROJECT_HANDOVER.md#foreground-permission-build). Stop for owner review before Task 2 or any Git action.

### 2026-12-31 — iOS stabilization · Task 1 · IN_PROGRESS

- **Baseline and objective** — Phase 14A was pushed and verified at `e04973882c6c89722225d6c49d3182de14e83847`. Make the foreground-only geolocator setting repeatable after Swift Package Manager supplied a cached zero despite the wrapper environment flag.
- **Plan before code** — First add a target-specific setting in `apps/mobile/ios/Flutter/ForegroundLocation.xcconfig` and load it from `apps/mobile/tool/ios_foreground.sh`. Preserve inherited flags, existing app targets, signing, Firebase configuration and the isolated test entry point.
- **Pending checks and limits** — Check wrapper behavior, native compilation, effective flags, permission selectors, signed app contents and configuration parity. Use cached dependencies only. No installation on the phone, production access, certificate work or unrelated regressions. Stop after Task 1. Integrated device testing needs separate approval. Direct emulator authentication and later phases are deferred.
- **Wrapper checkpoint** — Added a repository xcconfig with inherited compiler flags and a target-specific undefine/define for `geolocator_apple`. The wrapper now passes the config to Flutter or native xcodebuild and rejects conflicting overrides. Shell syntax and 12 isolated command tests passed. Next check the actual signed Debug build and compiled permissions.

### 2026-12-31 — Phase 14A · Feature branch checkpoint · OWNER_APPROVED

- **Scope and approval** — The owner approved the eight Dart files and four documents for `feat: add foreground location tracking foundation` on `feat/safeguard-foundation`. Verified the GitHub identity and matching local and remote Phase 10 base `9755e9c57130eefd30c3b70fdad134cd24657e83`. Phase 10 passed the synthetic iPhone walkthrough, including offline resolution before first upload. Its recorded limits still apply.
- **Evidence and limits** — The results below apply to the unchanged Phase 14A code. The isolated iPhone used real location and simulated sign-in. The automated and emulator checks were separate. This checkpoint review required no new build. The temporary compiler override is documented in the [handover](PROJECT_HANDOVER.md#evidence-and-limitations) and excluded from the build configuration. Recheck the compiled permission handler and signed binary on the next iOS build.
- **Next action** — Verify the checkpoint against GitHub before the Windows handoff. Peer approval remains required before merging. No merge, production sharing or subsequent phase is authorized.

### 2026-12-31 — Phase 14A · Foreground location verified · AWAITING_REVIEW

- **Objective and evidence** — Finish the physical checks on the signed iPhone 13 location build. The owner turned off Precise Location for the test entry, started tracking and confirmed the card identified approximate access. No new build or application changes. The test uses the real location gateway and a local simulated session. No coordinates were recorded.
- **Physical results and cleanup** — The owner confirmed that denied access and disabled Location Services each showed the correct status without old capture time or accuracy. The owner restored Location Services. The Flutter session ended cleanly. Removed only the temporary test app copy, IPA and Xcode override. Kept the signed build. No changes to trust, signing, Firebase, dependencies or normal bundle settings. The normal configuration snapshot matched across all 17 checked paths.
- **Regression checks** — Formatting, Flutter analysis and 89 Flutter tests passed for the location, monitoring and Home changes. Backend typecheck, scoped lint and formatting passed. The sandboxed CLI account listing returned a nonzero status. A local recheck confirmed the approved Shardul account. All 17 API tests and the Firestore rules script passed with loopback Auth and Firestore emulators under `demo-safeguard-phase9`, synthetic fixtures and mock notifications. This independent suite had no connection to the phone. Emulators shut down, all four local ports closed and temporary test files were removed.
- **Limits and next action** — Stale readings, timeouts, delayed cancellation and conflicts with live monitoring have automated coverage only for Phase 14A. The isolated build did not test real Firebase sign-out or the normal dashboard on the phone. No Android device run. The temporary Always bypass must be checked again on future builds. Review the eight Dart files and four documents. Obtain owner approval before committing or pushing to `feat/safeguard-foundation`. Do not start another phase.

### 2026-12-30 — Phase 14A · Foreground location foundation · IN_PROGRESS

- **Baseline and objective** — The owner approved prioritizing local foreground updates while the Mac and iPhone are available. Phase 10 was committed and pushed at `9755e9c57130eefd30c3b70fdad134cd24657e83` on `feat/safeguard-foundation`. This work covers the local portion of FR-07. It does not complete AC-10 or authorize a new sharing workflow.
- **Plan before code changes** — First extend the existing Riverpod location controller and gateway with exclusive, user-started updates. Keep the one-shot check and monitoring GPS intact. Add Home card controls, tests and an isolated debug entry point with simulated authentication. Use the existing signed test identity and verify the normal configuration against the preflight snapshot.
- **Constraints and pending checks** — Keep only the latest real fix in memory. No coordinates in UI, logs, storage, network, SOS or emulator data. No new packages, background access, guardian access or notifications. Preflight found a connected iPhone 13, matching Shardul identity and existing test profile, and about 13 GiB free. Implementation, automated checks, native build and physical results are pending.
- **Local implementation** — Extended the location controller and card with Start/Stop, native timestamps, accuracy, stale status and a configurable ten-second sampling target. The monitoring controller reserves access before its asynchronous permission checks. The two cards explain conflicts instead of switching modes. The separate `tool/foreground_location_device.dart` entry point uses a local simulated session and the real location card. No changes to application authentication or Firebase setup. Next exercise the controller, lifecycle, isolation and monitoring interactions with fakes before the device build.
- **Automated checks passed** — Tied controller lifetime to the normal Home route so scrolling preserves the session. Tests in `location_test.dart` and `monitoring_test.dart` cover cancellation, timing, lifecycle, access changes, sign-out and ownership. Corrected initial fake gateway setup and lint issues, stopped a stalled fake-clock run and let cancellation callbacks finish, then fixed a dashboard test that tapped outside the visible area. Final formatting, Flutter analysis and all 89 Flutter tests passed with cached dependencies. The owner confirmed USB readiness. Next build the isolated debug target once and inspect its signature and privacy settings before installation.
- **Native preflight finding** — Xcode signed the isolated target correctly and the bundle had When In Use access only, no background location mode and no production Firebase plist. Despite the wrapper environment flag, the cached geolocator object and debug dylib still contained the Always request path. The cached compiler response had the bypass set to zero. Held installation to apply a temporary plugin-only compiler override for this test and recheck the binary. No project signing or production settings changed.
- **Native verification** — The targeted incremental build succeeded. For the test invocation only, geolocator's C flags undefine the cached zero and set the bypass to one. Checked the arm64 compiler response, permission object and final debug library. The When In Use selector remained and the Always selector was absent. The signed, profile-matched test bundle excluded the production plist and Phase 9 entry point. The sandbox could not check the copied signature against the Mac trust store. Strict verification passed with local trust-store access. The preflight snapshot matched all checked project, identity configuration, Firebase and dependency files. The temporary build override does not fix other builds. Launching this verified IPA for the first device walkthrough.
- **Device start passed** — The owner confirmed the separate test screen appeared on the iPhone 13 without a permission prompt at launch. After Start, tracking showed estimated accuracy and the capture time advanced. This verifies successive real device fixes, with no claim of a fixed cadence. Next check Stop and the existing single check, then lifecycle and permissions.
- **Device cleanup passed** — Stop removed the displayed details. The one-time check still worked. Leaving for the Home Screen and locking the phone each stopped updates and cleared details. Both required explicit restart. The owner simulated sign-out during active tracking and restarted the local session. It returned idle with no old details. These observations cover the isolated UI. Tests with fake streams checked listener cancellation and delayed cleanup. Next check access states without changing the normal app's permissions.

### 2026-12-30 — Phase 10 · Synthetic iPhone verification passed · AWAITING_REVIEW

- **Objective and scope** — Finish the combined walkthrough on the existing signed iPhone 13 build. This verification pass changed only the history, [plan](DEVELOPMENT_PLAN.md#4-testing-strategy) and [handover](PROJECT_HANDOVER.md#evidence-and-limitations). No application changes, rebuild, installation of dependencies, certificate changes or production Firebase access were needed.
- **Result** — Both manual requests and one explicitly prepared replay fixture reconciled. The owner saw five resolved cards including two historical records. The initially empty demo Firestore ended with three distinct resolved test incidents, three idempotency records, three event indexes and no location documents. Two incidents were created resolved without jobs. The only mock job was cancelled with zero attempts.
- **Cleanup** — The owner forgot the pairing and closed the app. Stopped the debug session, restricted HTTPS broker, synthetic API and both demo emulators. Verified the four service ports closed and removed the temporary pairing file, copied app, IPA and launch override. The signed build and encrypted phone history were preserved. About 11 GiB remained free.
- **Limits and next action** — This exercise covered a service outage with manual retry, explicit reconnection and committed journal recovery. Direct iOS Auth SDK emulator use, power loss during writes, background delivery and real dispatch remain unverified. The original Phase 9 extra incident remains unexplained. Review the ten-file checkpoint and obtain owner approval before committing or pushing on `feat/safeguard-foundation`. Keep production SOS disabled and Phase 11 on hold.

### 2026-12-30 — Phase 10 · Physical verification resumed · IN_PROGRESS

- **Objective and plan** — Continue the approved isolated iPhone walkthrough using the existing pending synthetic manual request. Verify cancellation gestures, recovery, outage/retry, acceptance, resolution, and resolution before first upload. No application code, production Firebase, real notifications or real GPS data are in scope.
- **Preflight observed** — The approved iPhone is connected and the owner confirmed its previously approved Wi-Fi address. The approved Shardul signing identity matches; approximately 15 GiB was free. The existing combined debug bundle is signed, has the separate test identity, contains no production Firebase plist or ATS exceptions, and is installed. The previously trusted CA and server certificate validate for the current Mac address and remain valid until 31 December 2026; no certificate or trust changes were made. A loopback Firestore listener was identified as the approved demo emulator.
- **Synthetic baseline** — The existing demo Firestore listener reports zero incidents, mock notification jobs, idempotency records and event-index records. Bundle inspection confirms unique app/framework identifiers and the expected test controls. No production service was accessed. Next reopen the installed test app without deleting its journal.
- **Relaunch** — Relaunched the existing signed test bundle without rebuilding. Started the loopback demo Auth emulator and the iPhone-restricted HTTPS broker with the synthetic API offline. A certificate-validated request from the Mac was rejected with HTTP 403 as intended. The next step was to confirm the restored queue and refresh the pairing privately.
- **Recovery and pairing** — The owner saw the existing manual request with offline transport after relaunch. The demo Auth emulator recorded a fresh sign-in for the synthetic owner after broker startup. A second Firestore check found zero incidents, jobs, keys or event indexes with the synthetic API offline. This confirms the visible queue and a new session. The earlier force-close run compared the client ID. No identifiers were collected in this resumed run. Next observe the retry state before starting the loopback API. The unresolved manual request keeps the hold control disabled, so test cancellation after resolving it.
- **Outage reproduced** — The iPhone showed the connected transport and **Retry needed** on the existing manual card while the synthetic API was stopped. Demo Firestore still had zero incidents, jobs and mappings. This was a controlled service outage with Wi-Fi available. The exact attempt count was not observed. Restored the synthetic Express API on loopback and verified its service identity and health. Next retry A once from the phone and compare acceptance with the mock outbox.
- **Request A accepted and resolved** — After the owner tapped **Retry test incident**, the phone showed acceptance. Demo Firestore had one active test incident with unavailable location, one idempotency record, one event index and one queued mock job with zero attempts. The owner resolved A online and saw **Resolved on test server**. The same counts remained, with one resolved incident and its only job cancelled. This demonstrates recovery by manual retry after exhaustion. Automatic recovery before exhaustion was not observed in this run. Next check cancellation on the now-enabled manual control.
- **Cancellation passed on iPhone 13** — The owner confirmed that releasing early, dragging away and locking the screen mid-hold each produced no new pending request. After unlock the harness showed offline transport. Firestore still had one resolved incident and one cancelled mock job. Next create B offline, request resolution locally, check the emulator baseline and reconnect explicitly.
- **Request B resolved before first upload** — The owner saw **Saved locally** and then **Resolution pending** while offline. A read before reconnection still found only A and its cancelled job. After **Go online** the owner saw both manual requests resolved. The emulator showed two distinct resolved incidents, each with one idempotency record and event index. B had equal creation and resolution timestamps and no job. A's cancelled mock job was still the only job. Both had unavailable location and the emulator had no location documents. The manual iPhone cases passed. Next finish the combined Phase 9 creation guard check, then remove the temporary session and stop the demo services.
- **Phase 9 guard physically rechecked** — Offline replay of the first event left four resolved cards, including the two historical entries, with creation disabled. The owner explicitly prepared one separate Phase 9 event and saved it once. Only one new card appeared and creation became disabled again. This verifies the current guard on the phone. The cause of the earlier Phase 9 second incident remains unknown. Next reconcile the deliberately created fixture, compare counts and end the session.

### 2026-12-30 — Phases 9 and 10 · Combined iPhone walkthrough · IN_PROGRESS

- **Scope and preflight** — Owner approved installation of the signed combined debug build, isolated test services, pairing and guided physical tests. No app code changes. Confirmed the provisioned USB iPhone 13, Shardul signing, strict signature, test endpoint and pinned TLS chain, separate bundle without production plist or arbitrary ATS loads, both controls in the kernel, available ports and 9.1 GiB free. Awaiting private phone address confirmation. All behavioral results pending. Next restrict pairing to the verified device address, install the test build and establish queue and emulator baselines.

- **Installed and paired** — The combined app launched on the USB iPhone. The owner confirmed TEST ONLY and offline mode. The one-device proxy returned success for pairing and emulator authentication, confirming the permitted source address. Removed the temporary one-time code file. Read-only Flutter debug inspection showed two historical resolved Phase 9 records. Fresh demo Firestore had zero incidents, notification jobs, idempotency records and event indexes. No new activation yet. Next check cancellation gestures.

- **Interrupted before the first confirmed gesture** — Repeated read-only snapshots showed the same two resolved entries and no new jobs or incidents. The debug connection was subsequently lost while USB still appeared connected. There is no operator confirmation of early release, drag or a completed hold. Do not count the disconnection as a force-close test. Next recheck the device, pairing window and queue before any activation.

- **Session cleanup** — The 30-minute pairing expired. The last emulator query still showed zero incidents, jobs, idempotency records and event indexes. The synthetic API was left off for the intended outage test. Stopped the restricted broker, observer and emulators, terminated a remaining verified demo Firestore listener, checked closed ports and deleted the private temporary directory. The expired phone pairing may remain in secure storage until **Forget test pairing** is used. No incident was confirmed in this run. Next obtain operator readiness, relaunch the same signed bundle and check for any offline work before a fresh pairing.

- **Resume** — Owner confirmed closing the app before the earlier interruption. Rechecked signing, USB, HTTPS validity and device subnet. Relaunched the same signed bundle and started fresh isolated emulators. Both prior resolved client and server ID pairs were unchanged and there were zero emulator records. This confirms recovery of existing history only. Next test gestures offline before renewing the time-limited test pairing.

- **Manual activation passed** — Owner reported a full two-second press instead of an early release. The reloaded queue grew from two resolved entries to three total. New manual event A was queued offline with zero attempts, no server ID and no resolution flag. Demo backend counts remained zero. Early release is still untested. Next try a second activation while A is pending, then force-close and check identity after relaunch.

- **Duplicate guard passed** — Owner confirmed a second completed hold still showed one pending request. Read-only comparison found the same event A client ID, queued state, zero attempts and no backend rows. Owner then confirmed force-closing the app. Debug connection ended and relaunch is underway.

- **Force-close recovery passed** — The signed test app reopened the owner-scoped SQLCipher journal after confirmed termination. Read-only inspection again showed the same client ID for event A, queued offline with zero attempts and no server ID. Both historical ID pairs remained resolved. Demo counts were still zero. This checks committed storage recovery, not power loss during writes or independent cryptographic validation. Next refresh the expired pairing while preserving the journal.

### 2026-12-30 — Phase 10 · Manual SOS integration · IN_PROGRESS

- **Before implementation** — Owner approved synthetic dashboard activation, resilience tests and a combined iPhone test build. Documentation checkpoint `22b9420` matched GitHub. Phase 10 commit and push need separate approval.
- **Plan** — Start with the Phase 9 journal and engine. Add a distinct manual test activation with one persistent event across repeated holds and restarts. Wire a confirmation control and status into the existing Flutter dashboard in the isolated harness. Reuse retry, offline resolution, demo API, mock outbox and Phase 9 creation guard. Keep normal SOS disabled and exclude real GPS, production Firebase, credentials and recipients.
- **Planned verification at start** — Flutter analysis, unit/widget tests for cancellation, duplication, recovery and resolution, backend and emulator regressions, signing, certificate and device checks, combined debug build and physical checks. Stop before new trust or sensitive configuration changes.

- **Queue checkpoint** — Added a manual test entry point to `synthetic_queue_engine.dart` and an atomic open-manual lookup and insert in `synthetic_journal.dart`. The local source marker distinguishes manual requests without changing the test-only wire contract or schema. Updated the memory journal in `synthetic_queue_engine_test.dart`. Tests pending. Signing, existing TLS chain and address, provisioned USB iPhone and 11 GiB free space checked. Next connect dashboard confirmation and recovery.

- **Dashboard checkpoint** — `DashboardHome.synthetic` now hosts the paired debug panel in `tool/phase9_device.dart`. `manual_test_sos.dart` provides a two-second test hold, accessibility confirmation, status and cancellation. The harness restores the offline journal, refreshes online status and keeps explicit reconnection and Phase 9 controls. The two-second gesture is a prototype choice. Automated and physical validation pending. Next exercise lifecycle and retry behavior.

- **Regression checkpoint** — Backend type, lint and formatting checks passed. Vitest passed 12 with 5 emulator cases skipped in that run. Separate demo Auth/Firestore run passed all 7 synthetic API tests and the rules script despite transient lock timeouts. Added manual engine and widget tests. Initial Flutter analysis flagged a missing brace. The sandboxed formatter wrote the changes but failed on SDK telemetry cleanup, so Flutter checks are being rerun with SDK cache access. Next verify mobile results and build with existing debug signing.

- **Mobile checkpoint** — First 80 Flutter tests passed. Two further brace lints were corrected and analysis then passed. The added accessibility test failed because its foreground action was disabled in the test binding. Both widget tests now explicitly resume the app and assert active behavior. The in-memory SQLite lookup matched all seven statuses. Xcode succeeded, but the initial artifact check inspected the older `iphoneos` copy. Verify the new `Debug-iphoneos` bundle and rerun tests before any device step.

- **Result · Physical verification pending** — Formatting and analysis passed, then all 81 Flutter tests passed with explicit foreground setup. The new signed `Debug-iphoneos` build passed strict signature and profile checks. Its kernel includes both test controls and the app omits the production Firebase plist. See [architecture](ARCHITECTURE.md#phase-10-manual-test-sos) for the isolated activation path. This build has not been installed, paired or physically exercised. No real SOS or communication channel was enabled.
- **Next** — Obtain device and pairing approval and follow the [combined walkthrough](PROJECT_HANDOVER.md#phase-10-and-near-term-priorities) before the development certificate expires. Record the actual result before claiming physical verification. Phase 10 remains uncommitted and requires separate approval to commit or push.

### 2026-12-30 — After Phase 9 · Repository continuity

- **Objective and changes** — Make work resumable across sessions. Added the mandatory workflow to `AGENTS.md`, this history to `docs/PRD.md`, a roadmap status note to `docs/DEVELOPMENT_PLAN.md` and current checkpoint and restart guidance to `docs/PROJECT_HANDOVER.md`.
- **Decision** — Keep requirements stable, preserve dated evidence here and maintain one current handover. This separates intended behavior from verified results and avoids copying test logs. Handover commands now require an explicitly selected local account to keep personal addresses out of examples.
- **Verification** — Git history and working tree checks, `git diff --check`, local Markdown links, checkpoint dates and zsh example syntax passed. The original PRD and contributor instructions were preserved byte for byte. PowerShell examples remain unverified. Application, emulator and device tests were skipped for this documentation-only task. No native builds ran.
- **Status and limitations** — Owner approved the documentation checkpoint and synthetic Phase 10 implementation. The protocol now requires a written plan before code changes. The latest synthetic creation guard still needs a physical recheck. No new application behavior has been verified.
- **Next** — Verify the documentation push, then record the [isolated Phase 10 plan](PROJECT_HANDOVER.md#phase-10-and-near-term-priorities) as `IN_PROGRESS` before editing application code.

### 2026-12-24 to 2026-12-30 — Historical baseline through Phase 9

This retrospective uses commit dates and the [recorded test evidence](PROJECT_HANDOVER.md#evidence-and-limitations). Commits establish changes. Test results below apply only to the recorded runs.

| Date | Git evidence | Implemented scope and remaining limits |
|---|---|---|
| 2026-12-24 | `7b5a3bb`, `0f919ea` | Phases 1–2 established the mobile and API projects, Firebase authentication and protected profiles, then improved profile save feedback and navigation. |
| 2026-12-29 | `faf4644`, `b3c2211`, `5edeab9` | Added Google sign-in and linking, dashboard navigation and contact management. Guardian invitations, verification and consent remain pending. |
| 2026-12-30 | `fad03af`, `f15db92`, `c40b9a5` | Added foreground location status and the Phase 7–8 monitoring and verification prototypes. The countdown produces local results. Detection accuracy remains unvalidated. |
| 2026-12-30 | `feaa6f9`, `a22d1ea` | Phase 9 added the encrypted synthetic queue, emulator API, reconciliation and mock outbox, followed by the handover. Isolation allowed recovery testing without notifying real recipients. |

**Recorded evidence** — The handover reports 77 passing Flutter tests, 12 ordinary backend passes and 5 emulator cases skipped in that run. A separate emulator run passed 7 synthetic API tests and the Firestore rules suite. The physical iPhone walkthrough covered synthetic restart, retry and resolution. Two distinct events appeared for an unknown reason. The subsequent creation guard had automated coverage only. Real manual SOS and provider delivery remained pending.

**Continuation at handover** — Obtain approval for offline resilience work and the targeted physical recheck. See the [phase evidence](DEVELOPMENT_PLAN.md#4-testing-strategy) for the test conditions.
