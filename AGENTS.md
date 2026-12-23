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
