# SafeGuard architecture

## 1. Purpose and approved P0 boundary

SafeGuard is an academic emergency-communication prototype. This architecture implements the P0 workflow in the PRD: email/password authentication, consented contacts, manual SOS, foreground-only sensor-assisted verification, active-event location sharing where execution permits, automatic backend email, Android FCM, authenticated in-app alerts, guardian acknowledgment, elapsed time, resolution, and durable recovery.

The owner approved implementing the foreground detection prototype before manual SOS. Its candidate events are local-only and do not activate the shared SOS engine. The first later end-to-end acceptance path remains:

```text
manual SOS on authenticated iPhone or Android
  -> encrypted local SOS record
  -> idempotent backend request
  -> Firestore incident + notification jobs
  -> Gmail SMTP test email to a consented recipient
  -> authenticated guardian in-app update
  -> acknowledgment, location update, or resolution
```

P0 does not advertise email tracking/acknowledgment links, native iOS remote push, phone OTP, automatic SMS, server-side SMS, background accident monitoring, ML classification, hospital workflows, community assistance, heatmaps, emergency dispatch, or guaranteed delivery/detection.

## 2. Architectural decisions

| Decision | Choice | Rationale |
|---|---|---|
| Delivery shape | Modular monolith | Appropriate for a four-person team; preserves clean module and transport boundaries without microservice operational cost. |
| Mobile | Flutter/Dart | One codebase for iOS and Android; physical iPhone testing is available. |
| Mobile state/navigation/network | Riverpod, GoRouter, Dio | Testable state, explicit navigation, and an interceptable HTTP client. |
| Backend | Node.js, Express.js, TypeScript | Matches the PRD and supports a small REST API plus worker process. |
| Identity | Firebase Auth email/password | Approved P0 provider; backend verifies Firebase ID tokens. |
| Operational data | Cloud Firestore | Existing owner Firebase project; supports authorized live listeners. |
| Mutation authority | Backend APIs | Prevents clients writing unauthorized incidents, grants, notification outcomes, or acknowledgments. |
| Local recovery | Encrypted SOS queue + key in OS secure storage | Persists emergency intent before network activity without storing secrets in plain text. |
| Notification processing | Firestore persistent outbox + worker leases | Survives request failures and permits independent, idempotent transport attempts. |
| Email transport | Nodemailer + Gmail SMTP, proposed only | Suitable for controlled prototype testing after the owner configures a verified sender and credentials. |
| Push | Android FCM only in P0 | iOS native push remains disabled until APNs/member setup is approved and verified. |

## 3. System context

```text
                 +-----------------------+
                 | Firebase Auth          |
                 | email/password (P0)    |
                 +-----------+-----------+
                             |
+----------------+     Firebase ID token      +------------------------+
| Flutter app    | -------------------------> | Express API             |
| Protection     |                            | auth / validation /     |
| Guardian       | <---- authorized reads --- | authorization           |
+---+------------+                            +-----+------------------+
    |                                               |
    | encrypted local queue                          | transaction
    v                                               v
+----------------+                            +------------------------+
| Secure local   |                            | Cloud Firestore         |
| SOS persistence|                            | incidents / grants /    |
+----------------+                            | locations / outbox      |
                                                +-----+------------------+
                                                      |
                                             worker lease + retry
                                                      v
                   +------------------------+---------+------------------+
                   |                        |                            |
                   v                        v                            v
             Gmail SMTP (P0)          Android FCM (P0)          iOS APNs (P1,
             consented email          eligible guardians         disabled)
```

The backend initially runs only on the owner's Mac for a controlled demonstration. It must be reachable from the device on an approved development network and use a development-only base URL. A public or remote environment requires separate owner approval for hosting, TLS, DNS, secret management, monitoring, and abuse controls.

## 4. Mobile architecture

`apps/mobile/lib` will use feature-first modules with a narrow platform boundary:

- `app/`: bootstrap, router, theme, environment and feature flags.
- `core/`: errors, time, HTTP, authentication session, secure storage, analytics-safe logging, shared widgets.
- `features/auth`, `contacts`, `sos`, `monitoring`, `guardian`, and `profile`: presentation, Riverpod providers, application services, models, and repositories.
- `platform/`: motion, location, permissions, local notifications, call/SMS composer, and push-registration adapters.

The SOS application service owns the client state machine:

```text
idle -> verificationPending -> cancelled
                         \-> queuedSOS -> submitting -> serverAccepted -> active -> resolved
```

Manual SOS skips `verificationPending`. The app writes `queuedSOS` locally before making the API request. It reuses the same idempotency key after app restart or connectivity recovery. An active event is never silently duplicated by sensor retriggers.

The monitoring adapter is foreground-only. Its local potential-event model enters the local verification prototype; monitoring stops before verification and requires explicit restart. Verification uses a configurable monotonic five-second default, produces one local result and never invokes SOS or notifications in this phase. Live and synthetic results have separate types; a future real-alert interface must accept only eligible live results and explicitly reject synthetic inputs. Interrupted verification does not silently expire on resume. Process termination can lose this in-memory state. Sensor thresholds, timing and the countdown are experimental and not validated safety performance. Synthetic replay remains isolated from live sensors.

Verification feedback uses native foreground audio and haptic APIs with an original electronically generated alert tone. Feedback is best effort, respects platform audio settings, and is stopped when verification ends or the app is interrupted. Android requests vibration permission; neither platform uses background audio or background location for this flow.

The alert asset `apps/mobile/assets/verification_alert.wav` was generated specifically for SafeGuard at the project owner's direction and is maintained by the SafeGuard project owner. It uses no third-party recording or music. The repository does not currently specify a distribution license; licensing remains the owner's decision. The complete source to reproduce the tone, run from `apps/mobile`, is:

```python
import math
import struct
import wave

rate = 22050
frames = int(rate * 0.8)
with wave.open("assets/verification_alert.wav", "wb") as sound:
    sound.setparams((1, 2, rate, frames, "NONE", "not compressed"))
    data = bytearray()
    for index in range(frames):
        time = index / rate
        envelope = max(0.0, min(1.0, time / 0.02, (0.32 - time) / 0.02)) if time < 0.32 else 0.0
        data.extend(struct.pack("<h", int(7500 * envelope * math.sin(2 * math.pi * 880 * time))))
    sound.writeframes(data)
```

## 5. Backend modules and control flow

The future `services/api` codebase will contain separate modules for:

- `auth`: Firebase ID-token verification and principal extraction.
- `alerts`: idempotent creation, authorized reads, transition validation, resolution.
- `contacts` and `invitations`: ownership, consent and guardian invitations.
- `locations`: active-event location ingestion and freshness metadata.
- `devices`: Android push registration abstraction and revocation.
- `notifications`: template construction, outbox scheduling, deduplication, retry policy, and provider outcomes.
- `workers`: lease/claim loop and transport execution; it must be independently runnable from the HTTP process.
- `transports`: `EmailTransport`, `PushTransport`, and future `SmsTransport` interfaces, with mock implementations for tests.

`POST /api/v1/alerts` performs a Firestore transaction that finds or creates an idempotency record, writes an incident, writes an initial location when supplied, creates guardian access records, and enqueues one deduplicated notification job per eligible contact/channel. The request returns a server state; it does not wait for SMTP or FCM delivery.

The worker claims an outbox job by an expiring lease. It sends one channel attempt, records provider acceptance/failure, invalidates unusable registrations where appropriate, and schedules bounded exponential backoff with jitter for retryable failures. A second worker cannot claim a valid lease. Provider acceptance, confirmed delivery evidence, and guardian acknowledgment remain distinct values.

## 6. Multi-channel communication policy

| Channel | P0 state | Content | Privacy and failure behavior |
|---|---|---|---|
| Email | Enabled after owner SMTP approval | Plain-text and HTML possible-emergency wording, incident time, location availability/age, safe next steps | Send only to consented recipients; no tracking links; independently retry eligible transient failures. |
| Android FCM | Enabled after API compatibility/configuration verification | Generic alert preview; no exact location or medical claims | Token/registration is server-only; invalid registration cannot block email. |
| In-app Firestore | Enabled while authenticated app is active | Authorized incident summary, status, latest location metadata | Not an iOS background-push substitute. |
| iOS remote push | Disabled | N/A | P1 only after approved Apple membership/APNs/Firebase configuration and physical-device tests. |
| User-confirmed SMS composer | Deferred | Minimal, user-reviewed message | May be evaluated later; never represented as automatic iOS SMS. |
| Automatic SMS/gateway SMS | Disabled | N/A | Requires separate policy, carrier, cost, registration and owner approval. |

An email-only recipient receives an email alert but cannot obtain live tracking or acknowledge until they authenticate in SafeGuard and have an active event grant. This is an intentional P0 scope decision consistent with the PRD's requirement not to advertise dead or insecure links.

## 7. Security and privacy boundaries

- Firebase Auth proves identity; it does not grant access by itself. Every API checks the authenticated principal against resource ownership or a current incident access grant.
- Firestore rules permit client reads only of the caller's own profile/contact data and incident data for which an access document exists. Clients do not directly create or mutate incidents, locations, jobs, acknowledgments, grants, or push registrations.
- Firebase Admin SDK bypasses Firestore rules. Backend modules must repeat authorization and validation checks.
- IDs are opaque. Owner IDs, roles, incident owner fields, provider outcomes, and notification destinations are never trusted from the client.
- Exact coordinates are not placed in FCM previews or operational logs. Email location disclosure requires consent; map provider choice is pending owner approval.
- The local queue stores encrypted payloads; its encryption key is held in Keychain/Keystore-backed secure storage. The queue is not a durable guarantee if OS storage is erased.
- Secrets are provided to the backend process through an approved local secret mechanism, never Dart defines, source code, Firestore, or Git.

## 8. Feature flags and configuration

### Verified Firebase development configuration

Registration stores the display name in Firebase Auth. After email verification the mobile app calls the server's idempotent profile endpoint; the server validates the Firebase ID token and derives the UID before creating `users/{uid}`. Firebase Admin uses Application Default Credentials; creating or configuring local credentials requires separate owner approval. The server binds loopback by default and mobile profile requests require HTTPS. Firestore rules remain undeployed.

Contact CRUD uses authenticated HTTPS APIs and owner-scoped Firestore subcollections. Normalized email uniqueness and create-idempotency are enforced transactionally with server-only indexes. Shared phones are permitted with a warning. Pending contact creation requests are stored in OS-backed secure storage for restart-safe retries, scoped to the signed-in UID; the client reuses the same UUID. Consent and reachability remain pending/unverified and all channels disabled until separately approved workflows. This phase sends no communications and creates no guardian access.

The owner-approved Firebase project is `safeguard-f0806`. Its `(default)` database is native Cloud Firestore in `asia-south1` (Mumbai). Email/Password Authentication is enabled. The registered mobile apps are Android and iOS `com.shardulsemwal.safeguard`.

`apps/mobile/lib/firebase_options.dart`, `android/app/google-services.json`, and `ios/Runner/GoogleService-Info.plist` are Firebase client configuration generated by FlutterFire. They are not private server credentials and may be versioned under the repository's approved client-configuration policy. Service-account JSON, SMTP credentials, APNs keys, and all server secrets remain excluded from Git and mobile builds.

P0 flags default to:

```text
ENABLE_PHONE_OTP=false
ENABLE_IOS_REMOTE_PUSH=false
ENABLE_AUTO_ANDROID_SMS=false
ENABLE_GATEWAY_SMS=false
ENABLE_BACKGROUND_MONITORING=false
ENABLE_ML_SEVERITY=false
ENABLE_GUARDIAN_WEB_LINKS=false
```

The mobile build may receive non-secret settings such as `APP_ENV`, `API_BASE_URL`, and feature flags through approved build configuration. The server needs `FIREBASE_PROJECT_ID`, an approved server credential reference or workload identity, `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASSWORD`, `SMTP_FROM`, `ALLOWED_ORIGINS`, and worker retry settings. Values and credentials are pending owner approval and must not be committed.

### Phase 9 synthetic queue isolation

The Phase 9 queue is debug-only and defaults off. The verification input accepts only eligible `SyntheticVerificationResult` values. Live results remain disconnected. A separately configured emulator-only Express process requires loopback Auth and Firestore emulators and the `demo-safeguard-phase9` project ID, uses an explicit emulator credential rather than ADC, and offers only a mock outbox. Synthetic location is unavailable by default; its optional fixed fixture cannot contain real device coordinates. The approved reconciliation endpoint preserves the immutable creation payload and idempotency key while recording later resolution.

The encrypted journal uses SQLCipher transactions with a per-owner database key held by the existing secure-storage plugin. Android pins the plugin version and uses a synchronous barrier for its dedicated key-storage preference files because the plugin's normal write uses asynchronous `apply()`; automatic reset-on-error is disabled. iOS uses a device-only unlocked Keychain item. The queue directory and key namespace are excluded from backups. These mechanisms require native recovery tests and do not guarantee survival of uninstall, key loss, OS failure or device damage. SQLCipher currently requires CocoaPods fallback on iOS because the plugin lacks Swift Package Manager support.

The separately signed, debug-only iPhone harness uses a distinct bundle identifier and keychain service; it does not initialize the production Firebase app or bundle its Firebase client plist. A private-LAN HTTPS proxy accepts only the configured test-device IP, a short-lived pairing session and the broker-issued emulator token. The broker uses a fixed synthetic account and loopback Auth emulator; the API and Firestore emulator are also loopback-only. The proxy and app fail closed and cannot activate real dispatch. Broker-based authentication does not test direct iOS Firebase Auth SDK emulator compatibility. The test bundle is not a production deployment configuration.

### Phase 10 manual TEST SOS

The isolated iOS entry point mounts the existing dashboard in synthetic mode. It replaces live cards with the paired test panel and skips the normal auth, location and sensor providers. The normal app keeps its disabled SOS control. A two-second foreground hold or explicit accessibility confirmation invokes `activateManualTest()` directly. Early release, drag or interruption cancels the hold. The duration is a test setting.

The journal stores a local `manual:` source prefix to distinguish these requests from Phase 9 replay. Inside one SQLCipher transaction it returns any unresolved manual entry for that owner or inserts a new one. Repeated activation retains the original event, key and time, including while resolution is pending. No local migration, Firestore schema or API change is required. The existing transport sends only `detectionType: test` with no manual GPS data to the demo API.

After pairing, relaunch or foreground return, the harness recovers offline. Choose **Go online** to enable the existing retry driver and reconciliation. Test server acceptance and resolution are displayed separately. Neither proves provider delivery. Phase 9 replay controls are disabled while a manual test is outstanding.

### Phase 14A foreground location

The standard Home route keeps the shared Riverpod controllers alive while cards scroll. A user may check once or explicitly start a local update session. Live monitoring blocks tracking even while it is checking GPS access. Tracking also blocks starting live monitoring. Neither action takes over another session. Monitoring retains its own optional speed checks. The separate Phase 9/10 dashboard has no live location card.

The existing geolocator gateway supplies native timestamps. The controller accepts the first valid fix and samples newer measurements against a configurable ten-second target. This is a display policy, not a promised native rate. A first-fix timeout ends tracking after ten seconds. A fix becomes stale at two minutes without a newer measurement. Permission and service checks run during tracking. Stop, interruption, backgrounding, sign-out and disposal invalidate pending work and discard the fix. A permission dialog can temporarily interrupt startup. Returning from the background requires an explicit restart.

Only a current in-memory fix is retained. The card displays time, age, precision and estimated accuracy. There is no coordinate history, network submission, location logging, guardian access or SOS attachment. The iPhone test entry point in `tool/foreground_location_device.dart` overrides the session provider only in its own debug scope, outside the normal entry point and router.

## 9. Deviations and pending approval

No PRD requirement is changed by this document. The following implementation choices narrow optional P0 scope and require owner confirmation before implementation:

1. P0 emails have no tracking/acknowledgment links; authenticated app guardians provide those functions.
2. The backend is local-Mac-only for controlled development, not a deployable public service.
3. Gmail SMTP is only a proposed prototype transport and requires owner-configured credentials/test recipients.
4. Android FCM storage/registration fields will be finalized only after current Flutter/Firebase Admin API compatibility is verified.
5. Retention/deletion, privacy wording, map provider, emergency-call locale, minimum OS versions, deployment host and production TLS remain pending owner approval.
