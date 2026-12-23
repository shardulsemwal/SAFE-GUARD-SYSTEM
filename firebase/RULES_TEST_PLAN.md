# Firestore rules emulator test plan

Before deploying `firestore.rules`, run automated tests with the Firebase Emulator Suite and `@firebase/rules-unit-testing` against an isolated demo project. Seed fixtures with rules disabled; never use real accounts or production data. No deployment is authorized by this plan.

| Scenario | Expected |
|---|---|
| Unauthenticated read/write of `users/{uid}` | Denied |
| Owner reads own profile | Allowed |
| Another authenticated user reads that profile | Denied |
| Owner attempts to create, update, or delete own profile directly | Denied |
| Client attempts to write role, phone verification status, incident access, or notification jobs | Denied |
| Guardian reads incident with an active grant | Allowed |
| Guardian reads after grant revocation or resolution | Denied |
| User reads backend-only notification and idempotency records | Denied |

The current incident rules should be reviewed and tested against the exact permission fields and resolution semantics before deployment; an active grant alone is not sufficient to demonstrate the approved location-sharing policy. Admin SDK bypasses these rules, so profile API authorization tests are also required.
