# SafeGuard contributor instructions

## Source of truth and scope

- Treat [docs/PRD.md](docs/PRD.md) as the primary product specification. Preserve it; do not revise its requirements without product-owner approval.
- The approved technical baseline is documented in `docs/ARCHITECTURE.md`, `docs/DEVELOPMENT_PLAN.md`, `docs/DATABASE_SCHEMA.md`, and `docs/API_DOCUMENTATION.md`.
- P0 is an honest, foreground-only emergency communication prototype: authenticated manual SOS, local persistence, idempotent backend acceptance, consented email, Android FCM where available, in-app alerts, authenticated guardian tracking, acknowledgment, and resolution.
- Do not present SafeGuard as a crash detector guarantee, medical device, emergency-dispatch system, or proof of rescue.

## Current constraints

- Use only the owner-provided Firebase project, `safeguard-f0806`, with its native Firestore database in `asia-south1`. Never create Firebase projects/databases or change cloud resources, Auth providers, Firestore rules, indexes, billing, APNs, or FCM configuration without explicit owner approval.
- Do not initialize Flutter or Node.js, install packages, configure external services, or implement features until the owner explicitly approves that next phase.
- Phone OTP, native iOS remote push, automatic device SMS, server-side SMS, background monitoring, ML, hospitals, community response, and heatmaps are disabled by default.
- The backend initially runs locally on the owner's Mac for controlled development/testing only. It is not a public deployment plan.
- Keep guardian live tracking and acknowledgment in the authenticated SafeGuard application. Emergency emails must not advertise unavailable tracking or acknowledgment links.

## Secrets, privacy, and safety

- Never commit credentials, `.env` files, service-account JSON, Gmail App Passwords, APNs `.p8` files, SMS tokens, private URLs, real contact data, or device identifiers.
- Keep server credentials outside the repository and mobile application. Firebase client configuration is not a server credential, but its handling remains subject to owner policy.
- Use only explicitly consented test recipients. Automated tests must use fake transports or a test-recipient allowlist; they must never send real emergency alerts.
- Do not log exact locations, Firebase ID tokens, email addresses, device registrations, raw provider responses, or secrets. Redact identifiers in diagnostics.
- A static map link or location in email requires explicit, current location-sharing consent. Stop location sharing on incident resolution or consent revocation.

## Architecture rules

- Flutter/Dart mobile stack: Riverpod for state, GoRouter for navigation, Dio for REST communication.
- Node.js/Express/TypeScript backend: validate Firebase ID tokens, enforce resource authorization, validate all input, and own every protected mutation.
- Persist a local SOS before attempting the network. Reuse its idempotency key on retries.
- Create incident state and notification jobs transactionally. Use a persistent Firestore outbox with leases, bounded backoff, deduplication, and separate channel outcomes.
- Email, Android FCM, and in-app updates are independent channels. Provider acceptance is not delivery; delivery is not guardian acknowledgment.
- Firestore clients are read/listen-only for incident data. Server-side code is the authoritative writer for incidents, location updates, grants, acknowledgments, and notifications.
- Keep detection foreground-only. The five-second verification countdown is a configurable prototype default, not a validated safety interval.
- Before implementing Android FCM, verify the current Flutter and Firebase Admin registration APIs; do not hard-code a deprecated token model.

## Engineering practice

- Work in small, focused branches (`docs/*`, `feat/mobile-*`, `feat/backend-*`, `feat/firebase-*`, `feat/sensors-*`). Do not push directly to `main`.
- Use Conventional Commits. Require a peer review for normal changes and two reviewers for authorization, Firestore rules, secrets/configuration, or notification semantics.
- Run formatters, static analysis, unit tests, API tests, and Firestore Emulator rules tests before requesting review once the project exists.
- Prefer fakes/mocks and Firebase Emulator Suite for automation. Record physical-device evidence separately and state whether results are mocked, emulator-based, or real-device.
- Do not use deliberate crashes or dangerous road tests. Sensor tests use replayed/simulated data and safe controlled motion only.
- When requirements, platform policy, cost, permissions, privacy, data sharing, or external services are unclear, stop and request owner approval rather than guessing.

## Pending owner approvals

SMTP sender and credentials, Gmail App Password handling, backend hosting/HTTPS, retention and deletion policy, privacy notices, minimum OS versions, emergency-call locale, real test recipients, and final countdown/reminder policies remain pending. Record approved decisions in the relevant documentation before implementing them.

## Mandatory Documentation and Project Continuity

These rules apply to every development session. Keep the project record in the repository so another contributor can resume without prior chats.

### 1. Verify before starting

- Read this file, [the full PRD](docs/PRD.md) including its development history, and [the handover](docs/PROJECT_HANDOVER.md) before each task. Consult the plan and relevant technical documents. Identify the current phase, approved scope, completed work, outstanding work and known limitations.
- Run `git status --short --branch --untracked-files=all` and `git log -1 --format='%H %s'`. Inspect relevant staged and unstaged changes. Reconcile discrepancies with the handover before relying on it. Preserve unfinished and untracked work. Reuse existing functionality.

### 2. Keep a development record in the PRD

**Write-ahead documentation** — Before modifying application code, record the date, phase, `IN_PROGRESS` status, objective, plan, affected modules, constraints, pending tests and first action in the PRD history. Keep plans separate from results.

After every meaningful implementation, bug fix, configuration change or technical decision, add a concise dated entry to [Development progress and change history](docs/PRD.md#27-development-progress-and-change-history). Update it incrementally at meaningful checkpoints. Preserve prior history and the original product requirements. Recording progress never authorizes a requirements change.

Each entry must include the date and phase, objective, actual changes, affected files or modules, important decisions and reasons, test results (including failures, skips and pending checks), known limitations and unresolved issues, current status and the exact next step. Distinguish proposals, implementation and verified behavior. Identify the test environment and the evidence for historical claims.

### 3. Keep supporting documents current

Update each affected document alongside the work. Link to details instead of duplicating logs.

- [Development plan](docs/DEVELOPMENT_PLAN.md) tracks phase completion and remaining roadmap.
- [Architecture](docs/ARCHITECTURE.md) records design changes and rationale.
- [API documentation](docs/API_DOCUMENTATION.md) records changed contracts and availability.
- [Database schema](docs/DATABASE_SCHEMA.md) records data, index and security-rule changes.
- [Project handover](docs/PROJECT_HANDOVER.md) gives the latest state, verified checkpoints, blockers, environment requirements and exact safe continuation instructions.

### 4. Record interruptions

If work is incomplete, a test fails, session capacity is running low or work must stop, update the PRD and handover before stopping. Identify modified files, partial results, unfinished functionality, blockers, remaining tests and the first safe action to resume. Preserve evidence of failures and later fixes. Never mark unverified functionality complete.

### 5. Synchronize approved Git checkpoints

Include relevant documentation with the corresponding implementation in each approved checkpoint. Verify the approved Shardul identities before authenticated work and Git attribution before committing. Do not commit, push or merge without explicit project-owner approval for the action. Keep credentials, tokens, private keys, pairing secrets, sensitive device details and real user data out of documentation, examples and logs.

### 6. Definition of done

A task is complete only when the approved work is implemented, relevant tests have run or are explicitly marked pending, the PRD accurately reflects the result, affected supporting documents are current and the exact next development step is recorded. Pending tests do not establish verification or waive the existing review and release requirements.
