# SafeGuard project handover

## Start here

**2026-12-31 · Mac-to-Windows handover · Checkpoint approved.** The verified transfer baseline is Reduced Task 2 at `2406518cebd2077ce66228d1ea9a44d5e3f955f7`. The physical iPhone checks used Task 1 build `22c957df379972a73489de7909a40740813438e7`, following Phase 14A at `e04973882c6c89722225d6c49d3182de14e83847`. See the [PRD history](PRD.md#27-development-progress-and-change-history). No sharing, dispatch or background updates are enabled.

1. Read [AGENTS.md](../AGENTS.md), the full [PRD](PRD.md) including its [development history](PRD.md#27-development-progress-and-change-history), and this handover. Review the [plan](DEVELOPMENT_PLAN.md), [architecture](ARCHITECTURE.md), [schema](DATABASE_SCHEMA.md) and [API](API_DOCUMENTATION.md) for the task. The PRD governs product requirements.
2. Run `git status --short --branch --untracked-files=all` and `git log -2 --format='%H %s'`. Inspect relevant diffs and preserve local work. Verify the remote separately before claiming synchronization.
3. **Next action** — Follow the [Windows steps](#windows--powershell) to verify the receiving checkout against the published handover hash. Use GitHub for transfer. Keep all local credentials and the live-profile helper on the Mac. [Cleanup](#mac-and-iphone-cleanup) and [Phase 11](#resume-phase-11-only-after-approval) each require separate approval. Two peer reviews remain required before merging configuration.

**Device state** — The installed test app now runs the Phase 14A location screen in the separate Phase 9/10 test bundle. It uses simulated sign-in and has no API or queue controls. It did not read or verify the earlier encrypted history. Phase 10 ended with five resolved cards and the owner forgot the pairing. See [the final counts](#phase-10-and-near-term-priorities) before interpreting that history in a fresh emulator.

### Checkpoint and local work

- Repository `shardulsemwal/SAFE-GUARD-SYSTEM`, branch `feat/safeguard-foundation`. Phase 10 was pushed and verified at `9755e9c57130eefd30c3b70fdad134cd24657e83` following the continuity checkpoint `22b9420`. Recheck the actual HEAD each session.
- At the start of Phase 10 tracked files were clean. The untracked helper `services/api/scripts/live-profile-check.ts` is intentionally local. Preserve it on the Mac and exclude it from commits and transfers pending owner-approved sensitivity review.
- **Phase 14A scope** — The 12 files cover the location and monitoring controllers and cards, dashboard shell, location and monitoring tests, `apps/mobile/tool/foreground_location_device.dart`, PRD, plan, architecture and handover. No dependency, API, cloud or rule changes.
- **Identities** — The Git defaults did not match Shardul. The approved documentation commit used verified GitHub no-reply attribution for that process only. Repeat verification before future commits. Select the approved secondary Firebase CLI account explicitly. The combined build used the existing Shardul signing profile. Recheck the [time-sensitive prerequisites](#iphone-and-mac-handoff) before device work.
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
| 10 — Manual TEST SOS | Pushed. Automated checks and the iPhone manual walkthrough passed, including resolution before first upload. The normal app still has SOS disabled. |
| 14A — Local foreground location | Flutter tests and isolated iPhone 13 walkthrough passed. Feature branch checkpoint approved. |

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
  tool/ios_foreground.sh         # applies foreground configuration to Flutter or xcodebuild
  ios/Flutter/ForegroundLocation.xcconfig # geolocator-only compiler flags
  tool/phase9_device.dart        # combined Phase 9/10 isolated dashboard
  tool/foreground_location_device.dart # iOS location test with local simulated auth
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

**Windows setup is unverified.** These commands have not been run on Windows. Use a dedicated Shardul-owned Windows x64 session. Run each block separately and stop on errors. Get approval before installing tools, restoring packages, accepting licenses, authenticating, running tests or starting services. Do not bring over the Mac checkout, credentials, private URLs, pairing files, build caches or signing material.

**1. Prepare tools.** Skip installed tools that already match. Use [Git for Windows](https://git-scm.com/download/win), [GitHub CLI](https://cli.github.com/), JDK 21, [Android Studio](https://developer.android.com/studio) with SDK Command-line Tools (latest), and optionally VS Code with Flutter and Dart. On an approved new machine with WinGet:

```powershell
winget install --exact --id Git.Git
winget install --exact --id GitHub.cli
winget install --exact --id EclipseAdoptium.Temurin.21.JDK
winget install --exact --id Google.AndroidStudio
```

Use the matching official [Flutter SDK archive](https://docs.flutter.dev/install/archive) and [Node.js archive](https://nodejs.org/dist/v24.15.0/). The Mac had Flutter 3.50.3, Dart 3.14.3, Node 24.15.0 and npm 11.12.1. Verify downloads and save the Windows x64 ZIPs in Downloads under the names below. If an exact SDK is unavailable, stop for compatibility review. The mobile lock requires Flutter 3.47.0 or later and Dart 3.14.3 through Dart 3.x. No Node engine is pinned.

Open a fresh PowerShell window. Use an empty, writable, short SDK path. Extract once. Do not overwrite existing installations.

```powershell
$ErrorActionPreference = 'Stop'
$dev = Join-Path $HOME 'dev'
New-Item -ItemType Directory -Force -Path $dev | Out-Null
Expand-Archive -LiteralPath "$HOME\Downloads\flutter_windows_3.50.3-stable.zip" -DestinationPath $dev
Expand-Archive -LiteralPath "$HOME\Downloads\node-v24.15.0-win-x64.zip" -DestinationPath $dev
```

Set these variables **per session**. Adjust the SDK or JDK path to the actual installation. If multiple JDKs match, select the intended JDK 21 explicitly.

```powershell
$dev = Join-Path $HOME 'dev'
$jdk = @(Get-ChildItem 'C:\Program Files\Eclipse Adoptium' -Directory -Filter 'jdk-21*')
if ($jdk.Count -ne 1) { throw 'Confirm JDK 21 path' }
$env:JAVA_HOME = $jdk[0].FullName
$env:ANDROID_HOME = "$env:LOCALAPPDATA\Android\Sdk"
$env:PATH = "$dev\flutter\bin;$dev\node-v24.15.0-win-x64;$env:JAVA_HOME\bin;$env:ANDROID_HOME\platform-tools;$env:ANDROID_HOME\cmdline-tools\latest\bin;$env:PATH"
git --version
gh --version
flutter --version
dart --version
node --version
npm.cmd --version
java -version
```

**2. Clone the approved branch.** On a fresh machine without a GitHub session, use `gh auth login --hostname github.com --git-protocol https --web` with Shardul only. Do not change another user's credentials or global helper. Existing sessions must match before use.

```powershell
if ((gh config get user --host github.com) -cne 'shardulsemwal') { throw 'Check active GitHub account' }
if ((gh api --hostname github.com user --jq .login) -cne 'shardulsemwal') { throw 'Wrong GitHub identity' }
$branch = 'feat/safeguard-foundation'
$repo = Join-Path $dev 'SAFE-GUARD-SYSTEM'
if (Test-Path $repo) { throw 'Existing checkout: inspect it without overwriting' }
git -c credential.helper= -c 'credential.helper=!gh auth git-credential' clone --single-branch --branch $branch https://github.com/shardulsemwal/SAFE-GUARD-SYSTEM.git $repo
if ($LASTEXITCODE -ne 0) { throw 'Clone failed' }
Set-Location $repo
git merge-base --is-ancestor 2406518cebd2077ce66228d1ea9a44d5e3f955f7 HEAD
if ($LASTEXITCODE -ne 0) { throw 'Missing verified iOS baseline' }
if ((git branch --show-current) -ne $branch) { throw 'Wrong branch' }
if ((git rev-parse HEAD) -ne (git rev-parse "origin/$branch")) { throw 'Check remote branch' }
git log -2 --format='%H %s'
git status --short --branch --untracked-files=all
```

Compare HEAD to the owner's final handover hash. If later commits exist, confirm the handover is an ancestor before proceeding. Preserve any local changes. Verify approved attribution again before a separately authorized commit.

**3. Restore the locked environment after approval.** Use Android Studio's SDK Manager or the [sdkmanager](https://developer.android.com/tools/sdkmanager) command below. The Mac build used platforms 34, 35 and 36 plus CMake 3.22.1. Flutter selects compile SDK 36 and NDK 28.2.13676358. Java/Kotlin target 17. Review licenses interactively. Follow [Flutter Android setup](https://docs.flutter.dev/platform-integration/android/setup) if doctor reports missing tools or Windows symlink support.

```powershell
Set-Location $repo
sdkmanager.bat 'platform-tools' 'platforms;android-34' 'platforms;android-35' 'platforms;android-36' 'build-tools;36.0.0' 'ndk;28.2.13676358' 'cmake;3.22.1'
flutter doctor --android-licenses
flutter doctor -v
Set-Location apps/mobile
flutter pub get --enforce-lockfile
if ($LASTEXITCODE -ne 0) { throw 'Review locked Flutter dependencies' }
Set-Location ..\..\services\api
npm.cmd ci
if ($LASTEXITCODE -ne 0) { throw 'Review locked API dependencies' }
Set-Location $repo
git status --short --branch
```

Stop on unexplained lockfile changes. Do not run `flutter create`, `firebase init` or `flutterfire configure`. The tracked Firebase client files belong to the existing project. Keep all normal cloud access off for synthetic work. No real `API_BASE_URL`, ADC, service-account JSON or private environment file is needed for baseline tests. The normal app initializes production Firebase, so do not launch it for synthetic verification.

**4. After approval, establish a Windows baseline from the repository root.** Record any failures, skipped cases and tool versions separately from the Mac evidence.

```powershell
Set-Location "$repo\apps\mobile"
flutter analyze --no-pub
flutter test --no-pub
Set-Location "$repo\services\api"
npm.cmd run typecheck
npm.cmd run lint
npm.cmd run format:check
npm.cmd test
Set-Location $repo
```

For the existing [Firebase Emulator Suite](https://firebase.google.com/docs/emulator-suite/install_and_configure) only, the Mac used Firebase CLI 14.4.0. If approved and missing, install once with `npm.cmd install --global firebase-tools@14.4.0`. In a dedicated PowerShell session with the above paths and repository root, use `firebase.cmd login` only for the approved Shardul account if needed. Confirm it privately with `firebase.cmd login:list`. Use the demo ID and loopback only. `NUL` is an unverified Windows substitute for the invalid ADC path. Stop on any credential lookup or non-demo target. Never substitute a working credential.

```powershell
$env:SAFEGUARD_FIREBASE_ACCOUNT = Read-Host 'Verified Shardul Firebase CLI account'
if ([string]::IsNullOrWhiteSpace($env:SAFEGUARD_FIREBASE_ACCOUNT)) { throw 'Missing CLI account' }
$env:SAFEGUARD_SYNTHETIC_ONLY = 'true'
$env:GCLOUD_PROJECT = 'demo-safeguard-phase9'
$env:GOOGLE_CLOUD_PROJECT = 'demo-safeguard-phase9'
$env:FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099'
$env:FIRESTORE_EMULATOR_HOST = '127.0.0.1:8089'
$env:GOOGLE_APPLICATION_CREDENTIALS = 'NUL'
firebase.cmd --account "$env:SAFEGUARD_FIREBASE_ACCOUNT" --project demo-safeguard-phase9 emulators:exec --only auth,firestore 'npm.cmd --prefix services/api test -- test/synthetic_alerts.test.ts && cd services/api && node rules/firestore.rules.mjs'
```

Close the dedicated shell afterward. The iPhone broker requires the Unix `/dev/null` guard and is not Windows-compatible as written. Preserve that guard. Do not use `npm run dev` for synthetic work.

### Resume Phase 11 only after approval

1. Confirm owner approval for [Phase 11 hardening and MVP review](DEVELOPMENT_PLAN.md#2-phase-roadmap). Read the continuity protocol, current history and handover. Check status and HEAD. Record the approved objective, first action and pending tests in PRD §27 before implementation.
2. Start with an evidence matrix for AC-01 through AC-15 in PRD §18. Separate physical, mock, emulator and pending results. Identify gaps in access control, consent, local recovery, privacy, delivery and platform coverage. Phase 11 does not authorize completing deferred product features.
3. On Windows, verify toolchain and locked dependencies, then run only approved baseline checks above. Plan Android device testing, security review, performance and battery observations and a synthetic demo rehearsal. Keep production SOS and delivery disabled. Track the Android release-signing blocker.
4. Keep iOS builds, Apple signing, physical integrated dashboard and monitoring conflicts, and direct iOS Auth emulator compatibility for a future Mac session. Document results and open issues before requesting review. Do not mark the MVP ready or publish without approval.

## iPhone and Mac handoff

1. Prioritize preserving access to the approved Shardul Apple Personal Team and confirming Xcode signing on the physical iPhone 13. The normal app requires Mac/Xcode, a connected trusted device, Developer Mode where required, and periodic re-signing. Do not put Apple credentials or device identifiers in Git.
2. For owner-approved live profile/contact testing, keep Express on loopback and use a separately approved private-LAN HTTPS proxy with a certificate trusted by the iPhone. The profile client requires an HTTPS `API_BASE_URL`; never disable TLS validation or App Transport Security. After the proxy is safely configured, an illustrative launch from `apps/mobile` is:

   ```sh
   sh tool/ios_foreground.sh run --no-pub -d 'YOUR_IPHONE_DEVICE_ID' \
     --dart-define='API_BASE_URL=https://YOUR_PRIVATE_IP:YOUR_TLS_PORT'
   ```

   Replace placeholders locally; do not commit private URLs or device identifiers. Stop the proxy and remove device trust when no longer needed, following the owner's approved procedure.
3. The previously trusted development CA fingerprint begins `01:73:76:7A`; its recorded expiry is **31 December 2026 08:33:43 UTC**. The latest recorded server certificate expires **31 December 2026 08:32:43 UTC** and was issued for the Mac's then-current private IP. Both may be expired or mismatched by the next session. Verify the live chain, fingerprint, dates and current IP before use. The owner requires **separate approval before any certificate renewal, replacement, installation or new trust configuration**. Never generate a replacement CA silently.
4. The Phase 9/10 test pairing was forgotten and its proxy and emulators stopped. The broker-based token test does **not** establish direct iOS Firebase Auth SDK emulator compatibility. The current location test uses the same separate app ID. The test provisioning profile checked for Phase 14A expires on 6 January 2027. Recheck signing before another run. A new device test, pairing, certificate action or change to the isolated harness needs the relevant owner approval.

### Foreground permission build

**Task 1, 31 December 2026.** Start in `apps/mobile` on the approved Mac with the existing signed test profile, resolved packages and matching Pods already available. Use the wrapper for both Flutter and native builds. It exports the SwiftPM flag and sets `XCODE_XCCONFIG_FILE` to the repository file. A conflicting override stops execution. Opening Xcode directly does not apply the wrapper.

The isolated build below replaces the previous generated test target and Dart defines for this invocation only. It does not install or launch the app.

```sh
flag="$(printf %s SAFEGUARD_LOCATION_DEVICE_TEST=true | base64)"
sh tool/ios_foreground.sh xcodebuild \
  -workspace ios/Runner.xcworkspace -scheme Runner -configuration Debug \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -disableAutomaticPackageResolution -skipPackageUpdates \
  "BUILD_DIR=$PWD/build/ios" FLUTTER_TARGET=tool/foreground_location_device.dart \
  "DART_DEFINES=$flag" EXCLUDED_SOURCE_FILE_NAMES=GoogleService-Info.plist \
  SAFEGUARD_IOS_BUNDLE_IDENTIFIER=com.shardulsemwal.safeguard.phase9test build
```

Shell syntax and 12 wrapper checks passed. One incremental Xcode Debug build succeeded. Fresh arm64 permission-handler compilations with both initial macro values passed. Verified the geolocator flags, When In Use selector, absence of Always selectors and signed test app isolation. All 17 baseline paths matched.

**All future iOS builds must use `sh tool/ios_foreground.sh` from `apps/mobile`.** Clean builds, Release builds and end-to-end Flutter builds remain pending. Use a Mac with Xcode and recheck Shardul signing, profile expiry and compiled permissions before future device work. Windows cannot repeat these native checks.

## Evidence and limitations

**Reduced Task 2, 31 December 2026.** Verified the Task 1 compiler flags, permission object, signed library, test profile and isolated entry point before installing the existing incremental Debug output through the wrapper. No rebuild. On iPhone 13 the owner confirmed a fresh While Using request, working Start/Stop, clearance after Stop and denial without old readings. Backgrounding and screen lock each cleared details and required explicit restart. The Flutter session ended and the temporary launch package was removed. No HTTPS services or emulators were used.

This standalone test used simulated sign-in. It has no accident monitoring controls. Monitoring conflicts retain automated coverage only. Testing them with the signed-in dashboard would require separately approved integration and future Mac and iPhone access.

**Phase 14A, 30–31 December 2026.** Formatting, analysis and all 89 Flutter tests passed. The isolated iPhone 13 app launched with no automatic permission prompt. The owner confirmed advancing capture time, estimated accuracy, approximate access, Stop and the one-time check. Denied access and disabled Location Services showed no prior reading. The Home Screen, screen lock and simulated sign-out cleared the visible fix without automatic restart. Staleness, timeout, delayed stream cleanup and conflicts with live monitoring were tested with fakes. This run did not exercise real authentication, the normal signed-in dashboard or Android hardware. The ten-second target is configurable and depends on available fixes.

**Independent regression checks.** Backend typecheck, scoped lint and formatting passed. All 17 API tests and the Firestore rules script passed against the local demo emulators. The test used synthetic fixtures and mock notifications. No phone, real GPS data or production credentials were involved. Both emulators stopped and the four local ports closed.

**Native build.** The first Xcode build reused a cached geolocator object with the Always bypass set to zero. A targeted incremental build corrected that before the single device installation. The test configuration matched the approved Shardul identity, provisioning profile and device. The signed binary had the When In Use selector, no Always selector, no background location mode, no production plist and no ATS exception. The normal app entry point, project signing and bundle settings, Firebase files and lockfiles matched the preflight snapshot. The debug session ended and the temporary test copy, IPA and override were removed. The signed build was retained.

For a future approved device run use `tool/foreground_location_device.dart` in Debug only, with `SAFEGUARD_LOCATION_DEVICE_TEST=true`, the separately provisioned test ID and production Firebase plist excluded. No backend, pairing, ADC or real sign-in is needed. Keep this outside the normal target. Generated Flutter settings on this Mac still reference an older Phase 9 target. Select the intended entry point explicitly and inspect the signed bundle before installing any build.

**Before the next iOS installation** — The temporary Phase 14A configuration supplied `-UBYPASS_PERMISSION_LOCATION_ALWAYS -DBYPASS_PERMISSION_LOCATION_ALWAYS=1` to `geolocator_apple` for one invocation. Task 1 now applies those flags through the [repository wrapper](#foreground-permission-build). Inspect the effective compiler arguments, permission handler object and final app binary again. Confirm that the When In Use request is present, the Always request is absent and the app declares no background location mode. Verify the intended bundle ID, signing profile and Firebase file inclusion for that target. Stop if any check fails.

**Phase 10, 2026-12-30.** Final formatter and analysis clean, 81 Flutter tests passed after correcting the accessibility test lifecycle. The mobile restart test uses a memory journal and a new engine instance. A separate in-memory SQLite check exercised the manual query. Neither verifies SQLCipher on the physical phone. Backend typecheck, scoped lint and formatting passed, 12 tests passed and 5 emulator cases were skipped in the ordinary run. The separate demo run passed 7 API tests and the rules script. See [PRD history](PRD.md#27-development-progress-and-change-history) for intermediate failures and corrections.

**Physical iPhone 13, 30 December 2026.** A committed offline request survived repeated activation and force-close/relaunch. During a controlled API outage it reached **Retry needed**. After manual retry the emulator accepted one incident. Resolution cancelled its only mock job with zero attempts. Early release, dragging away and a screen lock cancelled the hold. The app returned offline. The second manual request showed **Resolution pending** before reconnection. Firestore still contained only the first incident until reconnection, then showed two resolved incidents. The second was created resolved without a job. No location documents were written. These checks used the separate debug build and a broker. They do not establish direct iOS Auth SDK emulator behavior, automatic recovery before retry exhaustion, power-loss durability or real alert delivery.

The following results were recorded through Phase 9. Keep later runs dated and separate, including failed, skipped and pending checks.

- Latest recorded automated run: Flutter analysis and **77 tests passed**; backend typecheck, lint and formatting passed, with **12 ordinary tests passed and 5 emulator tests skipped** in that ordinary run. A separate demo-emulator run passed **7 synthetic API tests** and the Firestore rules tests. Re-run appropriate checks after changes; these are recorded results, not a guarantee of the current environment.
- Physical iPhone: real Firebase email/password and Google sign-in/linking, profile persistence, dashboard/contact synthetic CRUD, foreground location permissions, sensor availability and synthetic verification were previously confirmed. Phase 9 used a separate debug app and emulators: offline queue, force-close/relaunch, retry after an API outage, repeat-event check and resolution worked. No real SOS, email, SMS or push delivery was tested.
- Two distinct synthetic incidents appeared during the original Phase 9 walkthrough. Their origin remains unknown because temporary emulator data and action history were cleared. Separate presses of the original control could have produced them. Code review found no event creation in retry or lifecycle handlers. The guard had automated coverage only at the Phase 9 checkpoint. During the combined Phase 10 iPhone recheck, repeating the first event left four resolved cards. Preparing and saving a separate test added exactly one card and disabled creation again.
- Native iOS/Android emulator probes covered encrypted reopening, wrong/missing-key rejection, rollback and owner isolation after process termination. They do not prove survival of sudden power loss or termination during an in-progress write. Do not claim real incident readiness from synthetic tests. Queue retries occur only while the OS permits execution; force-stop/background behavior and offline resolution need continued testing.
- The original Phase 9 run reported about 14 GiB free after cleanup. Recheck space before building. Preserve unrelated files, SDKs, virtual devices and credentials.

## Mac and iPhone cleanup

**Read-only snapshot, 31 December 2026 at 00:51 IST.** No TCP listeners on 3000, 3001, 4000, 4400, 4500, 8089, 8443, 8444 or 9099. No matching SafeGuard API, proxy, Flutter test or emulator processes. This describes the Mac at inspection time. Phone state below is from the last walkthrough. No files, accounts, credentials, certificates or settings were changed.

**Inventory for owner review only.** No cleanup is authorized. Never copy these artifacts to Windows or Git.

| Location | Remaining items |
|---|---|
| Working copy | Untracked `services/api/scripts/live-profile-check.ts`. Preserve it. Five ignored diagnostic logs spanning the root, `services/api` and `apps/mobile` (`firebase-debug.log` and/or `firestore-debug.log`). |
| Local build outputs | Both `Debug-iphoneos` and `iphoneos` Runner bundles under `apps/mobile/build/ios`, Flutter build cache, generated Xcode settings, Pods, Android local settings, API dependencies and one SafeGuard Xcode DerivedData folder. Do not assume older outputs match HEAD. |
| Mac temporary storage | One `/private/tmp/safeguard-walkthrough.*` folder with two emulator logs, a check script and two metadata files. Treat all as sensitive. The separate Task 2 launch copy was already removed. |
| Local development TLS | Existing SafeGuard CA and three server certificates outside Git. Two leaves were already expired at preflight. See [expiry and trust requirements](#iphone-and-mac-handoff). Keep any private material on the originating machine pending owner review. |
| iPhone 13 | Separate test app last ran the location screen. Phase 10 pairing was forgotten. Earlier synthetic queue data may remain. The location build did not verify or erase it. |

### Personal accounts and credentials

Use this checklist **only after separate owner approval for each cleanup action**. Identify Shardul's exact session or item privately first. If ownership is uncertain, stop. Preserve Kunal's files, accounts, credentials, Git defaults, browser profiles, SDKs, virtual devices and system settings.

- [ ] Confirm the approved handover commit is accessible on Windows before retiring anything. Do not delete the Mac checkout, helper or shared caches. Review only the listed SafeGuard artifacts individually.
- [ ] Review Shardul's GitHub CLI, Git credential helper, VS Code, Codex and browser sessions. Sign out only the approved identity where requested. Avoid global logout, clearing browser data or resetting Keychain.
- [ ] Treat Firebase CLI, gcloud CLI and Application Default Credentials as separate sessions. Confirm ownership before any targeted sign-out or ADC revocation. Review Shardul's downloaded Desktop OAuth client and any copies separately. Never print credentials or transfer them. No cloud client deletion, IAM change or project removal.
- [ ] Review only Shardul's Xcode Apple account, Personal Team profiles and development signing identity. Removing an account, deleting a local key and revoking a certificate are separate decisions. Preserve all other teams and identities.
- [ ] On the iPhone, distinguish the test bundle from normal SafeGuard before any action. Confirm test history can be discarded before removing the test app. App removal alone does not establish Keychain cleanup. Review any normal-app sign-out separately.
- [ ] If private HTTPS is retired, match the exact approved CA fingerprint privately. Obtain approval before disabling its iPhone trust, removing the profile or removing any Mac certificate or key. Leave unrelated trust entries and device settings untouched.

## Phase 10 and near-term priorities

**Historical Phase 10 build** — The combined test used `tool/phase9_device.dart`, the separate bundle, Phase 9 flag, approved private HTTPS endpoint and exclusion of `GoogleService-Info.plist`. Phase 14A reused the generated Debug output path. Check the signed kernel and entry point before reusing any artifact. No provisioning or trust changes were made.

**Combined walkthrough completed, 30 December 2026.** The existing signed build relaunched without a rebuild. The approved Shardul signing identity, iPhone, private network and pinned TLS chain matched. Normal certificate validation was enabled and the restricted broker returned HTTP 403 to the Mac. The test used only `demo-safeguard-phase9` and no ADC.

| Record | Final result in the initially empty emulator |
|---|---|
| Manual A, recovered after force-close | Accepted after manual retry, then resolved. Its single mock job was cancelled with zero delivery attempts. |
| Manual B, resolved offline | Created resolved on reconnection, without a job. |
| Deliberately prepared Phase 9 replay fixture | Resolved offline and created resolved on reconnection, without a job. |

The three records had one idempotency record and one event index each. No location documents were present. Two older resolved cards existed only in the local history, accounting for the five cards on the phone. All four service ports closed after shutdown. The temporary pairing file, app copy, IPA and launch override were removed. Approximately 11 GiB was free. For a future approved run, check the installed build, signing, disk, phone address, CA, server certificate and journal baseline before starting the isolated stack.

The Phase 9 retry policy remains one initial attempt plus up to eight automatic retries with jitter, a 60-second backoff cap and longer server retry delays honored. Exhaustion leaves **Retry Needed**. Real alerts, real retry policy, clock and key-loss resilience beyond automated coverage and unrestricted OS execution remain outside this verification.

Mac access ends 31 December 2026. Preserve the evidence and verify the transferred branch before any separately approved cleanup. Real P0 manual SOS, consent, email, guardian access and Android FCM remain separately gated. Public deployment, costs, provider configuration and real-recipient tests require separate decisions.

For a four-person team, assign mobile, backend, Firebase/security, and sensors/reliability owners; use small branches and focused pull requests. Require passing applicable checks and **two peer reviewers** for authorization, Firestore rules, secrets/configuration and notification semantics. Never merge to `main`, deploy rules, activate real dispatch, or start a later phase without owner approval.
