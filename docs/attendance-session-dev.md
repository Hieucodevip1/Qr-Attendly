# Attendance session MVP (local only)

Branch `feature/attendance-session`, based on the tested timetable branch.
No Firebase DEV deploy. Existing Firestore deny-by-default rules cover server-owned
attendance subcollections; client access is via the REST API.

## Tests (fresh emulator recommended)

```powershell
cd "D:\Dự án\QrAttendly-main"
flutter test --no-pub
npm --prefix functions test
# Stop a running emulator first (Ctrl+C). Use JDK 25 in this PowerShell.
firebase emulators:exec --project demo-qr-attendly --config firebase.api-dev.json --only auth,firestore,functions "node functions/test/emulator-smoke.cjs"
firebase emulators:start --project demo-qr-attendly --config firebase.api-dev.json --only auth,firestore,functions
```

In another PowerShell:

```powershell
cd "D:\Dự án\QrAttendly-main"
$env:FIRESTORE_EMULATOR_HOST="127.0.0.1:8188"
$env:FIREBASE_AUTH_EMULATOR_HOST="127.0.0.1:9099"
node functions/scripts/seed-demo.cjs
flutter run -d chrome --web-port=8080 --dart-define=QR_ACCOUNT_V2=true --dart-define=QR_LOCAL_API_DEMO=true --no-pub
```

The synthetic Software Engineering lesson (demo-01) starts near seed time
and ends 55 minutes later. Re-seed if it is no longer current; local seed
does not modify cloud data. Use two browser instances/profiles or independent
web origins (e.g. a second Flutter run with `--web-port=8081`) to avoid a shared
Auth state. Password for both demo accounts: `DemoOnly123!`.

1. Lecturer: lecturer.demo@example.test → Demo School → schedule → Software
   Engineering → Open attendance directly on the lesson card. Select the explicit synthetic-location checkbox
   if you lack accurate GPS on the desktop. Open a 5-minute round, default radius 50m.
2. Student: student.demo@example.test → same school → central QR button → camera opens directly. The demo-only
   paste field can receive the copied lecturer QR value when a camera is not available.
   Select the same synthetic location for emulator testing; paste and submit before the
   20-second QR expires. Otherwise use real camera and real GPS with both devices nearby.
3. Confirm on-time receipt, scan again to confirm idempotency, then close the round.
   Open another round and test late after the configured threshold.

## Rules and API

- POST `/v1/schools/:school/attendance/open`, `status`, `close`, `check-in`.
  All authenticated and email-verified. The school and assigned role are checked again
  in a Firestore transaction. Opening is restricted to the assigned lecturer, from
  15 minutes before the scheduled start until the scheduled end. After the scheduled end,
  a supplemental round can be opened for up to 30 minutes by default, with a required reason
  (3–200 characters). The trusted school document `schools/{schoolId}/api_config/attendance`
  may set `postLessonGraceMinutes` to an integer from 0 to 60 (0 disables it).
- QR tokens are HMAC-signed with a cryptographically random per-round secret,
  valid only in the current 20-second server time bucket and while the round is open.
  The first displayed QR may expire in less than 20 seconds as buckets are wall-clock aligned.
- Radius 20–150m (default 50); duration 1–10 minutes (default 5) capped at lesson end for regular rounds or the extension boundary for supplemental rounds;
  late threshold 0–duration minutes (default 2 from opening). One active round per lesson,
  additional rounds can be opened after close or expiry. Supplemental rounds store their kind and
  reason separately and never overwrite previous round records. Final lesson-level aggregation remains future work.
- QR students must belong to the actual canonical roster. Server calculates Haversine distance;
  reported accuracy cannot exceed 50m or the chosen radius. Location is requested only
  at the event, no background tracking. The lecturer's event center is stored on the
  protected round; student records store rounded distance and accuracy, not exact student coordinates.
- A per-installation random identifier is keyed-hashed per round on the server.
  One installation and one check-in per account per round. This is a deterrent, not a hardware ID:
  clearing storage, different browser profiles, GPS spoofing, or real-time QR sharing may defeat
  client-reported checks. No production fraud-proof claim. App/device integrity and abuse/rate
  controls, retention policies, manual corrections, absence/excused statuses and aggregation
  across rounds require further work before public release.
- No real school data, push notification or production Firebase deployment in this branch.
  The synthetic position and clipboard QR are strictly visible only in local demo mode.

## Navigation

Lecturer lesson cards expose Open attendance / Show QR / Supplemental attendance based on server-provided bounds. The lecturer attendance tab lists today's teaching sessions; leave requests and attendance history are explicitly pending future modules. Student scanning starts immediately; GPS is requested during check-in. If the code expires during permission or GPS acquisition, retry with the latest QR. The local demo retains its explicit synthetic-location and paste controls.

Lecturer lesson details place the same attendance action in the blue heading (right side on wide screens, below the title on narrow screens). Its label follows the opening window and refreshes after returning from the session screen. The student detail scan action remains available as before.

Future notification module: a school policy and a lecturer preference can enable or disable the reminder at scheduled class start. A reminder never automatically opens attendance or obtains location. The notification scheduler and preference UI are not yet implemented.
