# Account V2 security and migration validation

This is a **development release candidate**, not a production deployment.
The existing legacy-compatible `firestore.rules` and `firebase.api-dev.json`
remain unchanged; their public legacy lookup and broad legacy attendance
permissions are **not acceptable for a production Account V2 release**.
Switch an isolated emulator/staging environment explicitly to
`firebase.account-v2-dev.json`, which selects `firestore.account-v2.rules`.
Do not use an actual school project, service-account file, private bundle,
contact, OAuth credential or real OTP in automated tests.

## Access policy

- Public catalogue documents (schools, faculties, classes and departments)
  must contain public metadata only. Catalogue client writes are denied,
  except a verified platform administrator creating a validated school
  record; school updates and other catalogue writes are trusted backend
  operations.
- Legacy student/lecturer documents permit only an authenticated,
  unrestricted owner's point read for migration. No anonymous ID/email
  lookup, collection scan, direct write or delete.
- Both legacy and current operational timetable, attendance, QR, roster,
  inbox, push device, private profile, integration, audit and job records
  are denied for all direct client accesses. The authenticated REST API is
  the operational boundary; it rechecks membership, roles and account status.
- Membership/submission and school registration remain functional with verified
  email and scoped review. An active school administrator may approve
  requests only for their active school. Grant and approval must commit
  atomically, with the correct school, role, reviewer and server time.
- The platform role comes from a trusted override; no client can assign itself
  such a role. Legacy school-admin UI entry points are disabled in strict
  mode until an active school-admin grant is provisioned. Existing trusted
  legacy backend overrides are not removed by this change.
- `QR_STRICT_ACCOUNT_V2=true` enables Account V2 and hides legacy login and
  workspace entry. This flag is **not** a security boundary: the matching
  Firestore policy is mandatory, and REST authorization remains authoritative.
  Legacy users can request a new verified membership; existing data is not
  deleted or automatically reassigned.

## Automated tests

Use Node 22, Java 21, the CI-pinned Firebase CLI and Flutter 3.47.0.
Run the emulator commands separately (each starts a fresh synthetic emulator):

```sh
npm --prefix functions ci
npm --prefix functions test
firebase emulators:exec --project demo-qr-attendly --config firebase.account-v2-dev.json --only auth,firestore,functions "npm --prefix functions run test:emulator"
firebase emulators:exec --project demo-qr-attendly --config firebase.account-v2-dev.json --only auth,firestore,functions "npm --prefix functions run test:profile-emulator"
firebase emulators:exec --project demo-qr-attendly --config firebase.account-v2-dev.json --only auth,firestore,functions "node functions/test/security-emulator-smoke.cjs"
flutter test --dart-define=QR_STRICT_ACCOUNT_V2=true test/strict_account_mode_test.dart
```

The negative tests intentionally check Firestore REST access with real emulator
ID tokens (not Admin SDK), including legacy access, cross-tenant permissions,
blocked accounts and attempted role elevation. Admin SDK is used only for
synthetic fixture creation and simulated administrative state changes. Positive
tests cover scoped REST access, password gating and atomic membership/school
approvals. The previous compatibility emulator suites continue to run in CI.

## Device acceptance (separate from automated security)

With a fresh strict emulator, seed a synthetic demo first and run Flutter Web
with `--dart-define=QR_ACCOUNT_V2=true --dart-define=QR_STRICT_ACCOUNT_V2=true
--dart-define=QR_LOCAL_API_DEMO=true`. Use the existing development configuration
setup documented in `integration-demo-dev.md`; do not copy a real service key.
Check sign-in, workspace, profile, schedule, sign-out, role switching and
cross-school access. For the private K46 schedule, follow the existing local-only
seed procedure using the strict emulator config.

A real Android/iOS test requires an isolated staging Firebase configuration,
REST endpoint and test accounts. The current local-demo flag is Web only.
Verify camera permission on first scan, denial/back navigation, QR expiry,
location permission, notification permission, sound and background delivery.
No real SMS/email delivery, actual push notification delivery or physical
camera behavior is proved by CI or the browser build.

## Before production

1. Inventory all legacy users and verify identity-to-membership migration with
   school operators; do not infer official membership from old client profiles.
2. Reconcile historical attendance and timetables, retain an authorized backup,
   and verify migrated projections while preserving existing IDs.
3. Audit every public catalogue document for sensitive fields. Migrate private
   metadata to server-only storage. Review old trusted role overrides.
4. Test strict browser/device workflows using a separate staging project and
   plan rollback of any migration before switching production to Account V2.
5. Continue dependency review, rate limiting/abuse testing, load and resilience
   testing, secure deployment/IAM configuration and external security review.

The strict emulator passing is not a claim that production is secured or that
every possible attack has been tested. Neither `firebase.json` nor the legacy
compatibility rules have been changed or deployed.
