# Timetable MVP — local emulator

Branch `feature/timetable` builds on `feature/rest-api-foundation`.
No cloud rule, index or Functions deployment is required for this test.
Use a fresh emulator (without imported data). Node 22 recommended.

## Terminal 1 — automated tests and emulator

```powershell
cd "D:\Dự án\QrAttendly-main"
npm --prefix functions ci
npm --prefix functions test
flutter test
firebase emulators:exec --project demo-qr-attendly --config firebase.api-dev.json --only auth,firestore,functions "node functions/test/emulator-smoke.cjs"
firebase emulators:start --project demo-qr-attendly --config firebase.api-dev.json --only auth,firestore,functions
```

## Terminal 2 — seed and app

```powershell
cd "D:\Dự án\QrAttendly-main"
$env:FIRESTORE_EMULATOR_HOST="127.0.0.1:8188"
$env:FIREBASE_AUTH_EMULATOR_HOST="127.0.0.1:9099"
node functions/scripts/seed-demo.cjs
flutter run -d chrome --dart-define=QR_ACCOUNT_V2=true --dart-define=QR_LOCAL_API_DEMO=true
```

All emulator accounts use `DemoOnly123!` (never use these in production):
- admin.demo@example.test — approved school administrator
- lecturer.demo@example.test — lecturer
- student.demo@example.test — student
- outsider.demo@example.test — no membership

Sign in as administrator → Your schools → Manage timetable. Load member UIDs,
choose CSV/TSV or Fill demo example, validate and preview, then publish.
Sign out and sign in as the lecturer/student; choose QR Attendly Demo School and
open Schedule. The example is two days in the future, so use Next week if needed.
An outsider cannot import or see another school's schedule.

## Import specification

Excel: Save As CSV UTF-8 (comma delimited) or copy TSV from a sheet. Native XLSX
is not supported. First line must be exactly:

```csv
sessionId,semester,courseCode,title,room,startAt,endAt,lecturerUid,studentUids
example-01,2026-2027,IT101,Flutter,B202,2026-12-28T09:00:00+07:00,2026-12-28T10:00:00+07:00,demo-api-lecturer,demo-api-student
```

Use unique IDs, explicit ISO 8601 offsets, approved Firebase UIDs and pipe-separated
student UIDs. Set a valid IANA school time zone. 1–20 sessions per batch, max 120
students per row and 400 projected writes total. The backend validates permissions,
membership, room and participant collisions and duplicate IDs in a transaction.
Preview is read-only; publish revalidates. Week starts Monday in the school time zone.

REST endpoints: GET `/v1/schools/:id/timetable/roster`, POST
`/v1/schools/:id/timetable/preview` and `/v1/schools/:id/timetable/import`
(body `{csv,timeZone}`), GET `/v1/schools/:id/schedule?role=student&weekOffset=0`.
No client writes to timetable storage. Demo remains marked demo; a school-entered
schedule is manual, not synced with a school API. Roster capped at 200, week at 50
sessions. Editing/deleting sessions, importing actual XLSX, external API integration
and attendance are later work. The index file is for local testing; review existing
cloud indexes before any future deployment.
