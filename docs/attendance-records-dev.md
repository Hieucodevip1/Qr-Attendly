# Attendance records (local development)

Branch `feature/attendance-records`, based on `feature/attendance-session`. No Firebase deploy.

- Student: home shows the current week's actual attendance rate; Attendance tab supports week navigation and per-lesson statuses.
- Lecturer: Attendance tab lists teaching sessions. Lesson details and QR screen link to the roster, which can be filtered by status and refreshed manually.
- An assigned lecturer can manually set on-time, late, absent or excused after the lesson's scheduled start. A reason (3–200 characters) is required. Only the assigned roster can be changed. The current correction overrides the inferred QR result, not the original QR evidence. A transaction writes the new revision and immutable audit event. Concurrent manual edits with a stale revision are rejected; the UI reloads.
- One lesson counts as one result irrespective of the number of QR rounds. A regular on-time check-in takes priority over late records. A supplemental-only check-in counts as late, not on-time. Before the attendance window closes a missing result is pending; after closure it is absent only if at least one round was opened. If there was no round, it is unrecorded (not absent).
- Weekly rate = (present + late) / (present + late + absent). Excused, pending and unrecorded are excluded. A zero denominator displays no rate. This is **not** an official academic grade or school-specific policy yet.
- The current implementation reads existing protected rounds so earlier QR records are included without migration. One lesson supports at most 120 pupils and up to 50 rounds; excessive data fails explicitly rather than assigning incorrect absence. A week is limited to 50 lessons, with a truncation notice. The MVP may have significant server reads for dense timetables; materialized result indexes and pagination are future scalability work.
- Current overrides and audit entries are server-owned at `schools/{schoolId}/attendance_corrections/{lessonId}/students/{uid}` and its `history/{revision}` subcollection. Existing Firestore default deny covers these paths. No exact locations or QR secrets sent to records screens. Lecturer roster resolves display names when available, falling back to UID (never email). Student only sees their own results.
- Manual excused status is not yet a leave request workflow. Leave application/approval, push notifications, administrator review, semester analytics and official school-specific attendance policies are separate future modules.

## Local test
Run `flutter test --no-pub` and `npm --prefix functions test`. Restart the local emulators using `firebase.api-dev.json`, seed demo data with both emulator environment variables set, then run the Flutter demo as before.

1. Open a regular QR round as the demo lecturer and check in as the demo student.
2. Navigate to lecturer Attendance → lesson → roster. Confirm on-time/late, and verify repeated rounds do not inflate the totals.
3. Correct a student's status with a reason, view correction history, and refresh the student Attendance tab.
4. Check a lesson with no round: before closure it is pending, after it is unrecorded, not absent.
5. Confirm the student cannot access the lecturer roster or correction endpoints.

Because the emulator seed may reuse IDs, use a fresh emulator for clean attendance results rather than repeatedly reseeding existing records.
