# QR Attendly 1.0.0 — release preparation (not a publication)

Version is already `1.0.0+1`. This branch is for review into `dev` only.
Do not tag a release, merge into `main`, publish an AAB, or deploy Firebase
until the gates below are approved. School demo fixtures, emulators and closed
staging remain separate. No real school credentials, signing keys, or student
passwords belong in this repository.

## Production Android configuration

Choose a unique organization-owned application ID and a dedicated production
Firebase project. Generate the FlutterFire configuration for that Firebase
project and Android package; keep `android/app/google-services.json` and
`lib/firebase_options.dart` out of Git. Provide through secure local/CI
environment configuration:

- `QR_ANDROID_APPLICATION_ID`, `QR_PRODUCTION_PROJECT_ID`
- `QR_API_BASE_URL` (the matching HTTPS asia-southeast1 qrApi function)
- `QR_ANDROID_RELEASE_STORE_FILE` (absolute path outside the repository),
  `QR_ANDROID_RELEASE_STORE_PASSWORD`, `QR_ANDROID_RELEASE_KEY_ALIAS`,
  `QR_ANDROID_RELEASE_KEY_PASSWORD`

Never copy real values into a committed script, PR or CI logs. Run:

```bash
node tools/release-check.cjs
flutter build appbundle --release \
  --dart-define=QR_PRODUCTION_RELEASE=true \
  --dart-define=QR_STRICT_ACCOUNT_V2=true \
  --dart-define=QR_PRODUCTION_PROJECT_ID="$QR_PRODUCTION_PROJECT_ID" \
  --dart-define=QR_API_BASE_URL="$QR_API_BASE_URL"
```

A missing/inconsistent production configuration is a blocker, not a reason
to substitute a demo project or debug signing. Native release tasks require
matching flags and a signing configuration. Flutter also refuses to start
production against the wrong project or non-production modes. This check is
not an authorization boundary; it does not replace server rules, verification
of actual key ownership, or verification of the final signed AAB. CI uses
synthetic data and debug Android compilation, not a store-signed AAB.

## Release gates (not yet accepted)

- [ ] Review and merge the feature PRs sequentially into dev after green checks.
- [ ] Verify on real Android devices: four roles, permissions (including deny,
  retry and grant), QR scan, cancellation/rescheduling, notifications,
  password change/deferral and verified recovery; validate OCR on representative
  Vietnamese PDF/images and manual correction. Check iOS/web supported flows.
- [ ] Verify the responsive screens, dark mode, accessibility and translations.
- [ ] Review actual production Auth providers, role/tenant boundaries, Firestore
  strict rules/indexes, HTTPS API, CORS, secrets, school authorized connectors,
  and outbox idempotency/cache freshness. Use synthetic staging accounts first.
- [ ] Review privacy copy, data retention/deletion, support contact, data
  disclosure and platform permission requirements. Minimize legacy media/storage
  permissions after verifying file import/export and review camera/location usage.
  Do not copy unnecessary sensitive student records into production.
- [ ] Confirm actual school integration consent, secure initial credentials,
  and recovery only by verified ownership, not by knowledge of a student ID.
- [ ] Risk worker opt-in after checking costs and behavior. Announcements are
  in-app; don't promise mass push. Confirm quota limits and cost budgets.
- [ ] Resume high-load testing (5k/10k/20k/50k concurrent-user scenarios)
  separately; measure latency, errors, outbox reconciliation and failure isolation.
  Current emulator tests do not certify production capacity.
- [ ] Validate backup/restore, rollback, alerts, data isolation, and incident runbook.
- [ ] Verify final production AAB signature, package, version and device
  installation with actual production configuration; complete store review.

Any deployment, signing with real keys, or publication is a separate authorized
action. No main changes are part of this preparation.
