# QR Attendly REST API foundation (development preview)

Branch `feature/rest-api-foundation` is stacked on school-management (including the
review-result fix). Do not merge or deploy the previous untested features to production.

## REST contract v1

Firebase Functions v2, Node.js 22, region asia-southeast1. Flutter uses the existing
locked HTTP package (`http 1.3.0`) directly, rather than adding Dio at this stage.
Both are REST clients; the transport can be replaced later without changing DTOs.

| Method | Route | Authentication |
| --- | --- | --- |
| GET | /v1/health | none |
| GET | /v1/me | verified Firebase ID token |
| GET | /v1/schools/:schoolId/workspace?role=student | active matching membership |
| GET | /v1/schools/:schoolId/schedule?role=student | active matching membership |

Role is student or lecturer, verified on the server. Use Authorization: Bearer <Firebase ID token>.
No password or service-account key is sent to the REST API. Revoked tokens are checked. Requests
return 401 for invalid identity, 403 for unverified identity or wrong membership, 400 for invalid
role, 404 for missing endpoint/unavailable authorized school, 405 for unsupported method, 500
for unexpected errors. Responses use Cache-Control: no-store.

Schedule response:
```json
{"schoolId":"demo-api-school","role":"student","source":"demo","items":[{"id":"demo-01","title":"Demo lesson","room":"DEMO-A101","startAt":"2026-12-26T02:00:00.000Z","endAt":"2026-12-26T04:00:00.000Z"}]}
```

Source is `unconfigured` (empty items) unless a trusted server config enables demo data.
Demo is marked explicitly on web/mobile. No official integration exists yet. A server-only provider
reads the selected tenant's per-user/per-role projection at:
`schools/{schoolId}/schedule_views/{uid}/roles/{role}/sessions/{sessionId}`.
The provider selection is in `schools/{schoolId}/api_config/schedule`, not a client parameter.
These nested paths are denied to direct clients by the existing deny-by-default rules. The REST
server uses Admin SDK, so it independently verifies identity and membership every time. It returns
only normalized fields, at most 50 starts from the preceding 24 hours to the next 30 days.
The UI currently formats time in the device time zone; school timezone and timetable ingestion
belong to the next feature. No attendance, enrollment import or push is implemented by this branch.

## Local tests (no real Firebase project, no billing)

Use Node.js 22, Java, the existing Firebase CLI and Flutter SDK. From project root:

```powershell
npm --prefix functions ci
npm --prefix functions test
flutter pub get
flutter test
firebase emulators:exec --project demo-qr-attendly --only auth,firestore,functions --config firebase.api-dev.json "node functions/test/emulator-smoke.cjs"
```

The smoke script seeds dummy verified users and projections in the emulators only, obtains real
emulated ID tokens, checks success and cross-school/role denial. The seed refuses non-loopback hosts
or non-demo project settings.

To test the app UI, keep emulators running in terminal 1:

```powershell
firebase emulators:start --project demo-qr-attendly --only auth,firestore,functions --config firebase.api-dev.json
```

Terminal 2:
```powershell
$env:FIRESTORE_EMULATOR_HOST="127.0.0.1:8188"
$env:FIREBASE_AUTH_EMULATOR_HOST="127.0.0.1:9099"
node functions/scripts/seed-demo.cjs
flutter run -d chrome --dart-define=QR_ACCOUNT_V2=true --dart-define=QR_LOCAL_API_DEMO=true
```

Local demo accounts (emulator only; do NOT use in cloud):
- student.demo@example.test / DemoOnly123!
- lecturer.demo@example.test / DemoOnly123!
- outsider.demo@example.test / DemoOnly123! (no membership)

Open QR Attendly Demo School, Home and Schedule. The first two accounts can view their role's
two demonstration classes; the outsider cannot open that workspace. Local demo mode only runs
on Flutter Web, uses the demo project and explicitly directs Auth and Firestore to loopback;
it never falls back to your cloud project. Firebase Push is not initialized in this mode.
Stop emulators to discard the ephemeral data (no export by default).

## Real DEV integration later

No Firebase deployment, billing plan change, cloud seed, or rules change is required by this branch.
Cloud Functions deployment requires the correct project configuration and billing approval.
After testing, deploy only to the DEV project if desired, and configure Flutter with
`--dart-define=QR_API_BASE_URL=<HTTPS-function-base-URL>`; without it, the app retains its
unconnected state. CORS allows loopback dev origins only; add the actual web origin before
hosting the web app. Never commit a service-account key. The real provider adapter, App Check,
rate limits, data retention and legacy rule migration are outstanding before release.
