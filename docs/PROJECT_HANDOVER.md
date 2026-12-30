# SafeGuard project handover

## Start here

**2026-12-30 · After Phase 9 · Continuity protocol approved.** Phase 10 has not started. The owner reported Mac access through 31 December 2026 with no confirmed handoff time. Recheck access and dates before scheduling device work.

1. Read [AGENTS.md](../AGENTS.md), the full [PRD](PRD.md) including its [development history](PRD.md#27-development-progress-and-change-history), and this handover. Review the [plan](DEVELOPMENT_PLAN.md), [architecture](ARCHITECTURE.md), [schema](DATABASE_SCHEMA.md) and [API](API_DOCUMENTATION.md) for the task. The PRD governs product requirements.
2. Run `git status --short --branch --untracked-files=all` and `git log -2 --format='%H %s'`. Inspect relevant diffs and preserve local work. Verify the remote separately before claiming synchronization.
3. **Next action** — Verify the owner-approved documentation checkpoint on GitHub, then write the [Phase 10 plan](#phase-10-and-near-term-priorities) in the PRD before implementation. Approval covers the documentation commit and push, synthetic Phase 10 development and combined iPhone test build. Any Phase 10 commit or push requires separate approval.

### Checkpoint and local work

- Repository `shardulsemwal/SAFE-GUARD-SYSTEM`, branch `feat/safeguard-foundation`. The last verified GitHub tip and local base for this documentation task were `a22d1ea41802ab6733fbb7a8e7a65c3e3115ef66` (handover), directly after `feaa6f9e48b7365579f899951070fb500b76e9f1` (Phase 9 queue). Recheck the actual HEAD each session.
- At the start of this task tracked files were clean. The untracked helper `services/api/scripts/live-profile-check.ts` is intentionally local. Preserve it on the Mac and exclude it from commits and transfers pending owner-approved sensitivity review.
- The [continuity entry](PRD.md#27-development-progress-and-change-history) lists the four documentation changes included in this checkpoint. No application code or dependency changes were made. No application tests or device checks were rerun for this entry.
- **Environment blockers** — Prior local checks found that Git author and committer did not match Shardul, and the approved Firebase CLI account was secondary. Verify the approved identities before use. Do not rely on defaults or change global settings. The prior debug bundle showed a Shardul profile, but signing availability for another build is unconfirmed. Recheck disk space and [certificate validity](#iphone-and-mac-handoff).
- At each meaningful checkpoint refresh this opening summary with the current state, remaining tests, blockers and next safe action. Keep dated changes in the PRD and preserve evidence below.

## Architecture and boundaries

SafeGuard is a modular-monolith emergency-communication prototype, not an emergency-dispatch service or a guarantee of detection, delivery, rescue, or medical outcome.

| Area | Current architecture |
|---|---|
| Mobile | Flutter/Dart, Riverpod state, GoRouter routes, Dio HTTPS clients. Email/password and Google sign-in use Firebase Authentication; profile and contact mutations go through the backend. |
| Backend | Node.js, Express and TypeScript. Firebase Admin validates ID tokens; backend modules enforce ownership, verified claims, field validation and privileged writes. The normal local server binds `127.0.0.1:3000`. |
| Data | Existing Firebase project `safeguard-f0806`, Firestore `(default)`, native mode, region `asia-south1`. Backend/Admin is authoritative for protected writes; local rules are not an authorization substitute for Admin. |
| Location and sensing | `geolocator` 14.2.0 and `sensors_plus` 7.1.1. User-initiated, foreground-only monitoring; experimental filtering/thresholds, requested 50 Hz, and synthetic replay. No accuracy claim or background monitoring. |
| Verification | Configurable monotonic five-second prototype countdown; sound/haptics and local results. Five seconds is **not** a validated deployment setting. Interruption and process termination cannot be relied upon to send an alert. |
| Synthetic queue | Debug-only SQLCipher journal (`sqflite_sqlcipher` 3.4.1) with owner-scoped keys in `flutter_secure_storage` 11.2.0, durable-before-send intent, stable event/idempotency keys, retry and resolution reconciliation. An emulator-only Express API writes incident, idempotency/event-index and mock-outbox records transactionally. |
| Future channels | Consented email via proposed Nodemailer/Gmail SMTP, Android FCM after current API compatibility verification, and authorized in-app alerts. These are planned, not implemented delivery channels. Native iOS push/APNs and automatic SMS are disabled; the PRD's supported, user-confirmed SMS composer is still planned and not implemented. |

**Isolation:** Phase 9 uses only `demo-safeguard-phase9`, loopback Auth and Firestore emulators, the separate synthetic backend, mock notification adapters, and synthetic users/incidents. It must not fall back to production Firebase or ADC. The approved physical-iPhone test used a separate debug-only bundle and an IP-restricted HTTPS proxy with a short-lived pairing session and emulator-auth broker. Production builds cannot activate the synthetic controls. Never substitute real accounts, recipient data or GPS coordinates in that harness.

## Phase status

The numbered table follows the documented roadmap, not the order in which prototypes were built. A later prototype does **not** mean earlier P0 phases are complete.

| Phase | Status at checkpoint |
|---|---|
| 1 — Foundation | Flutter Android/iOS and Node/TypeScript projects, lint, formatting, tests and health endpoint initialized. Firebase Core uses the existing project. Do not assume CI is configured; no tracked GitHub workflow was found at this snapshot. |
| 2 — Identity and consent | Email/password, email verification/reset, persistent sessions, protected routing, Google sign-in/linking, backend-owned profiles and contact CRUD work. Contact consent/verification, invitation delivery and guardian access are **not implemented**; phone is unverified. |
| 3 — Manual SOS vertical slice | **Not implemented for real incidents.** Phase 9 supplies a synthetic-only shared-queue/API prototype, not an enabled manual SOS or production incident endpoint. |
| 4 — Email | **Not implemented or configured.** Gmail SMTP is a proposed prototype transport; sender, credentials and approved recipients remain owner decisions. |
| 5 — Guardian experience | **Not implemented.** Authenticated access grants, live tracking, acknowledgment, revocation and history remain P0 work. |
| 6 — Android FCM | **Not implemented/configured.** Verify current Flutter and Admin registration APIs and obtain configuration approval before work. |
| 7 — Automatic detection prototype | Implemented foreground-only, user-started sensor monitoring and synthetic replay; physical sensor availability and stop-on-background were confirmed. Candidate accuracy is unvalidated; no real crash or dispatch test. |
| 8 — Verification prototype | Implemented local full-screen countdown, cancellation/help actions and feedback. Physical synthetic expiry, both actions and interruption were confirmed; no SOS or notification is sent. |
| 9 — Common SOS / offline prototype | Implemented and pushed **synthetic/emulator-only** queue, API, reconciliation and mock outbox. Physical iPhone test covered offline persistence, restart, outage/retry, repeat-event check and resolution. Real activation and dispatch remain disabled. |

Additional completed work includes a dashboard with disabled SOS, four navigation areas, contact UI, and a foreground location card. The iPhone confirmed fresh/approximate/denied/services-off location states; last-known fallback was automated-test verified but not physically observed.

## Important files

```text
AGENTS.md                        # contributor and approval rules
docs/                            # PRD, architecture, plan, schema, API
firebase.json                    # LOCAL emulator hosts; not a deployment
firebase/firestore.rules         # local rules; do not deploy without approval
apps/mobile/
  lib/main.dart                  # normal app entry
  lib/app/safeguard_app.dart     # routes and application shell
  lib/core/firebase/             # Firebase initialization
  lib/features/auth/             # email/password and Google auth
  lib/features/profile/          # authenticated backend profile client
  lib/features/contacts/         # contact CRUD UI and repository
  lib/features/shell/            # dashboard/navigation
  lib/features/location/         # foreground location state/card
  lib/features/monitoring/       # foreground sensor detection/replay
  lib/features/verification/     # countdown, feedback, result types
  lib/features/sos/              # synthetic journal, queue, UI bindings
  tool/ios_foreground.sh         # sets iOS Always-permission bypass flag
  tool/phase9_device.dart        # separate, debug-only synthetic test app
  tool/synthetic_journal_probe.dart # synthetic native-storage probe
  test/                          # Flutter unit/widget tests
services/api/
  src/server.ts, src/app.ts      # normal local backend and route mounting
  src/modules/profiles/          # Firebase Admin identity/profile
  src/modules/contacts/          # owner-scoped contact CRUD
  src/modules/alerts/            # synthetic API/store and mock outbox
  src/synthetic_server.ts        # demo-emulator-only API
  src/synthetic_device_proxy.ts  # restricted debug test broker/proxy
  rules/firestore.rules.mjs      # emulator rules tests
  test/                          # backend unit/API/emulator tests
```

The approved mobile package and normal iOS bundle identifier are `com.shardulsemwal.safeguard`. Firebase client configuration files are tracked and are not Admin credentials; do not replace, regenerate, or connect them to another project without approval. No server credentials belong in the repository or app.

## Identities, configuration and approvals

- Use only the previously owner-approved Shardul Google/Firebase account and Shardul Apple Personal Team. Confirm the exact account privately with the owner if uncertain. The approved GitHub account is `shardulsemwal`. **Never use Kunal-owned accounts or credentials**, even if the Mac username or other saved accounts suggest otherwise. Verify the active identity before authenticated work; do not remove another account's credentials or change global Git settings without approval.
- Existing project only: `safeguard-f0806`. Email/password and Google provider were reported enabled; Android/iOS Firebase app registrations exist. Android debug fingerprints were approved; **release signing remains a blocker** because the current release configuration uses debug signing. Do not register release fingerprints or distribute a release until separately approved.
- Temporary local project-owner ADC was approved only for controlled profile testing. Its current state must be verified without printing tokens. Do not use owner ADC for emulator tests, create service-account keys, or change IAM; revoke temporary authorization when no longer needed. Any new private credentials or permission changes need separate approval.
- Keep phone OTP, Apple Sign-In, APNs/iOS remote push, automatic SMS, real alerts, background monitoring and paid services disabled unless specifically approved. Do not change billing, create Firebase resources, or deploy rules/indexes without approval.
- Retention/deletion, privacy language, minimum OS versions, production hosting/TLS, Gmail sender/credentials, recipient consent, emergency-call locale, reminders and final countdown policy remain pending. Guardian tracking and acknowledgment stay within the authenticated app initially; do not advertise unavailable links.

## Local commands

Run these from the repository root unless stated otherwise. Commands assume the relevant tools and existing dependencies are already installed. Dependency installation on a fresh machine requires owner approval; never copy secrets into the repository. Flutter's project requires Dart compatible with the constraint in `apps/mobile/pubspec.yaml`; the backend does not currently declare a Node engine version, so verify compatibility before adopting or pinning one.

### macOS / zsh

```sh
git status --short --branch
git log -1 --format='%H %s'
flutter --version
node --version
firebase --version

cd apps/mobile
flutter analyze --no-pub
flutter test --no-pub
cd ../..

cd services/api
npm run typecheck
npm run lint
npm run format:check
npm test
cd ../..
```

After separate approval on a fresh checkout, install the locked backend dependencies with `npm ci` in `services/api` and resolve Flutter dependencies with `flutter pub get` in `apps/mobile`. Do not run these merely to read the handover.

For both shells, set `SAFEGUARD_FIREBASE_ACCOUNT` locally to the verified, owner-approved Shardul Firebase CLI account. Stop if it cannot be verified. Keep the value out of Git and shared output.

For **synthetic tests only**, with the approved Firebase CLI account selected, the following starts and stops local emulators and runs API and rules tests. It uses a demo ID, explicit loopback hosts and a deliberately unusable ADC path; do not substitute the real project ID:

```sh
env SAFEGUARD_SYNTHETIC_ONLY=true GCLOUD_PROJECT=demo-safeguard-phase9 \
  GOOGLE_CLOUD_PROJECT=demo-safeguard-phase9 \
  FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
  FIRESTORE_EMULATOR_HOST=127.0.0.1:8089 \
  GOOGLE_APPLICATION_CREDENTIALS=/dev/null \
  firebase --account "${SAFEGUARD_FIREBASE_ACCOUNT:?Verify the approved Firebase CLI account first}" --project demo-safeguard-phase9 \
  emulators:exec --only auth,firestore \
  'npm --prefix services/api test -- test/synthetic_alerts.test.ts && cd services/api && node rules/firestore.rules.mjs'
```

The ordinary backend `npm test` skips emulator-dependent cases unless their explicit environment is set. The normal `npm run dev` in `services/api` is **production-project-connected**, uses local ADC and serves profile/contact APIs on loopback; run it only for an owner-approved controlled live test. Its health endpoint can then be checked locally with `curl http://127.0.0.1:3000/health`. `.env.example` is a template and is not automatically loaded by the mobile app.

### Windows / PowerShell

Windows supports the Flutter/Dart, Node, Android and emulator work, subject to installing the relevant tools **after approval**. It cannot build, sign or run the iOS app; those steps require a Mac with Xcode. Windows setup and native SQLCipher recovery have not been verified for this project.

```powershell
git status --short --branch
git log -1 --format='%H %s'
flutter --version
node --version
firebase --version

Set-Location apps/mobile
flutter analyze --no-pub
flutter test --no-pub
Set-Location ../..

Set-Location services/api
npm run typecheck
npm run lint
npm run format:check
npm test
Set-Location ../..
```

The synthetic backend is separate from the normal production-connected backend. The following is a **proposed, not yet Windows-verified** emulator command. Run it in a dedicated PowerShell session after confirming the CLI and Java setup; the environment changes apply to that session. `NUL` is deliberately not a credential file: if a component unexpectedly tries to use ADC, it must fail rather than fall back to a real identity. Stop and investigate any failure rather than substituting real credentials.

```powershell
if ([string]::IsNullOrWhiteSpace($env:SAFEGUARD_FIREBASE_ACCOUNT)) {
  throw 'Verify the approved Firebase CLI account first'
}
$env:SAFEGUARD_SYNTHETIC_ONLY = 'true'
$env:GCLOUD_PROJECT = 'demo-safeguard-phase9'
$env:GOOGLE_CLOUD_PROJECT = 'demo-safeguard-phase9'
$env:FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099'
$env:FIRESTORE_EMULATOR_HOST = '127.0.0.1:8089'
$env:GOOGLE_APPLICATION_CREDENTIALS = 'NUL'
firebase --account "$env:SAFEGUARD_FIREBASE_ACCOUNT" --project demo-safeguard-phase9 `
  emulators:exec --only auth,firestore `
  'npm --prefix services/api test -- test/synthetic_alerts.test.ts && cd services/api && node rules/firestore.rules.mjs'
```

Close that dedicated PowerShell session after testing. The current iPhone test proxy explicitly expects the Unix `/dev/null` guard and is **not Windows-compatible as written**; do not weaken that guard to make it run. The normal `npm run dev` uses the real project and requires an owner-approved live-test identity.

## iPhone and Mac handoff

1. Prioritize preserving access to the approved Shardul Apple Personal Team and confirming Xcode signing on the physical iPhone 13. The normal app requires Mac/Xcode, a connected trusted device, Developer Mode where required, and periodic re-signing. Do not put Apple credentials or device identifiers in Git.
2. For owner-approved live profile/contact testing, keep Express on loopback and use a separately approved private-LAN HTTPS proxy with a certificate trusted by the iPhone. The profile client requires an HTTPS `API_BASE_URL`; never disable TLS validation or App Transport Security. After the proxy is safely configured, an illustrative launch from `apps/mobile` is:

   ```sh
   sh tool/ios_foreground.sh run --no-pub -d 'YOUR_IPHONE_DEVICE_ID' \
     --dart-define='API_BASE_URL=https://YOUR_PRIVATE_IP:YOUR_TLS_PORT'
   ```

   Replace placeholders locally; do not commit private URLs or device identifiers. Stop the proxy and remove device trust when no longer needed, following the owner's approved procedure.
3. The previously trusted development CA fingerprint begins `01:73:76:7A`; its recorded expiry is **31 December 2026 08:33:43 UTC**. The latest recorded server certificate expires **31 December 2026 08:32:43 UTC** and was issued for the Mac's then-current private IP. Both may be expired or mismatched by the next session. Verify the live chain, fingerprint, dates and current IP before use. The owner requires **separate approval before any certificate renewal, replacement, installation or new trust configuration**. Never generate a replacement CA silently.
4. The Phase 9 test app is separate from the normal app. The test pairing was forgotten and its temporary proxy/emulators stopped; the test app and encrypted synthetic queue were left on the iPhone. Its broker-based token test does **not** establish direct iOS Firebase Auth SDK emulator compatibility. A new device test, pairing, certificate action or change to the isolated harness needs the relevant owner approval.

## Evidence and limitations

The following results were recorded through Phase 9. Keep later runs dated and separate, including failed, skipped and pending checks.

- Latest recorded automated run: Flutter analysis and **77 tests passed**; backend typecheck, lint and formatting passed, with **12 ordinary tests passed and 5 emulator tests skipped** in that ordinary run. A separate demo-emulator run passed **7 synthetic API tests** and the Firestore rules tests. Re-run appropriate checks after changes; these are recorded results, not a guarantee of the current environment.
- Physical iPhone: real Firebase email/password and Google sign-in/linking, profile persistence, dashboard/contact synthetic CRUD, foreground location permissions, sensor availability and synthetic verification were previously confirmed. Phase 9 used a separate debug app and emulators: offline queue, force-close/relaunch, retry after an API outage, repeat-event check and resolution worked. No real SOS, email, SMS or push delivery was tested.
- Two distinct synthetic incidents appeared during the Phase 9 walkthrough; their origin is unknown because temporary emulator data/action history was cleared. Separate completed presses of the original test-only creation button could have produced them. Retry and lifecycle handlers did not create new events in code review; a later repeat-event test added no third incident. The creation control was subsequently guarded and covered by automated unit/widget tests, **but that latest control change was not physically retested**.
- Native iOS/Android emulator probes covered encrypted reopening, wrong/missing-key rejection, rollback and owner isolation after process termination. They do not prove survival of sudden power loss or termination during an in-progress write. Do not claim real incident readiness from synthetic tests. Queue retries occur only while the OS permits execution; force-stop/background behavior and offline resolution need continued testing.
- Free storage was approximately 14 GiB after the last build and cleanup; check again before builds. Temporary emulator processes and pairing files were stopped/removed. Do not remove unrelated files, SDKs, virtual devices or credentials without approval.

## Phase 10 and near-term priorities

**Approved scope, implementation pending.** Start by reviewing the creation guard in `apps/mobile/tool/phase9_device.dart` and its tests in `apps/mobile/test/synthetic_queue_engine_test.dart`. Add a press-and-hold manual **TEST SOS** to the existing dashboard in the isolated debug harness. Bypass sensor verification, reuse the existing owner-scoped encrypted journal and demo API, and preserve replay controls. Keep the normal app's SOS disabled. Real manual SOS remains Phase 3 work.

**Pending checks** — Cover early release, interruption, one record per completed activation, repeat attempts, restart, outage and retry, and resolution before upload. With explicit device approval and confirmed signing and HTTPS trust, prioritize the physical iPhone recheck of the guard and recovery. Record the device and emulator results separately. If blocked, document the failed prerequisite and continue approved automated checks without changing trust or using production services.

Phase 10 in `DEVELOPMENT_PLAN.md` is **offline and resilience**, not permission to enable production SOS. On explicit approval, define and test owner-isolated, restart-safe persistence; immutable event IDs/payloads and idempotency; offline resolution/reconciliation; network and permission failure UX; retry exhaustion and user retry; and lifecycle, clock, storage, key-loss and OS-execution limits. The approved Phase 9 synthetic policy uses an initial attempt plus up to eight automatic retries, exponential backoff with jitter, a 60-second scheduled-backoff cap while honoring a longer server `Retry-After`, and preserves exhausted entries as `Retry Needed`. Revalidate these decisions before applying them to real alerts. Use demo emulators and mock adapters; no real GPS or notification recipients.

Before Mac access ends, in priority order:

1. Preserve access to the pushed checkpoint and this handover; confirm the approved GitHub identity, team access, and a safe handoff path. Do not copy private credentials, certificates or signing material into Git or another account.
2. While Xcode and the iPhone are still available, ask the owner whether to approve a **targeted physical recheck of the latest test-only creation guard** and any essential iOS signing/device evidence. The cause of the earlier second event cannot be reconstructed from cleared test data. Do not imply the guard was physically retested without evidence.
3. Confirm the exact Mac-access cutoff and certificate expiry. If a test needs a renewed leaf or a replacement CA/device trust, request the specific approval first. Windows cannot replace Xcode/iPhone signing or native iOS verification.
4. Prepare a Windows/Android and emulator continuation plan, check SDK/tool availability, and arrange an Android physical device for FCM and platform-specific tests. Do not install dependencies or enable FCM without approval.
5. After Phase 10 approval, continue offline resilience and then the remaining P0 manual SOS, consent, email, guardian and Android FCM work. Secure public deployment, costs, provider configuration and real-recipient tests are separate gates.

For a four-person team, assign mobile, backend, Firebase/security, and sensors/reliability owners; use small branches and focused pull requests. Require passing applicable checks and **two peer reviewers** for authorization, Firestore rules, secrets/configuration and notification semantics. Never merge to `main`, deploy rules, activate real dispatch, or start a later phase without owner approval.
