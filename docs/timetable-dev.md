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
is not supported. The original nine-column format remains accepted:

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

## Extended timetable (session details)

The new template includes nine optional columns after the existing columns.
Blank optional cells are allowed; include all separators in the extended format.
The legacy format keeps working and missing details display as a dash.

```csv
sessionId,semester,courseCode,title,room,startAt,endAt,lecturerUid,studentUids,academicYear,sectionCode,classCode,groupCode,lecturerName,credits,periodStart,periodEnd,academicWeek
example-02,HK1,IT101,Flutter,B202,2026-12-28T13:00:00+07:00,2026-12-28T14:40:00+07:00,demo-api-lecturer,demo-api-student,2026-2027,DEMO-IT101-01,IT01,01,Demo Lecturer,3,6,7,19
```

- `sectionCode`: course section identifier, distinct from course code and class code.
- `academicYear` and `semester`: school-defined labels. `academicWeek`: 1–60.
- `credits`: number greater than 0 up to 60, optionally with two decimal places.
- `periodStart` and `periodEnd`: optional pair, 1–48, with end >= start.
- `lecturerName`: school-provided display name; authorization still uses the validated UID.
- Times are explicit timestamps regardless of period numbering. There is no global period-to-time
  assumption. Recurring academic-week patterns, period configuration UI, actual XLSX and
  external-school adapters are future work; use one row per actual occurrence for now.
- Student and lecturer can tap a session on the home or schedule screen. On schedule,
  select a day; use the weekly grid on wider screens. All times use the school zone.
  Attendance remains unavailable until the next branch. No student or lecturer UIDs are
  added to the schedule DTO.

For a previously started local emulator, rerun the seed command to refresh the two synthetic
sessions with the new metadata, then restart Flutter. Imported test records are not edited by
this change. Neither cloud data nor Firestore rules need migration.
