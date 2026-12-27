# Attendance analytics (Account V2, development)
 
Branch `feature/attendance-analytics` builds on `feature/lesson-changes`. No Firebase deployment is included.
 
## Access and functionality
 
* Student → Attendance → Attendance analytics: select a term and view totals and rates per course. All rows are derived from the signed-in student's own canonical assignments.
* Lecturer → Attendance → Attendance analytics: select a term, search course/section, open a class for per-student counts/rates and export that class or the entire term to Excel (.xlsx).
* School representative → school management → Attendance analytics: view school-level and per-section aggregate counts, export an aggregate workbook (no named student rows), and change the advisory warning threshold (50–100%; default 80%). Changes are server-authorized and append an audit document in `schools/{schoolId}/analytics_policy_audit`.
* Platform admin → platform management → Platform activity: counts of school catalogue entries, schools explicitly marked active, and timetable occurrences (including cancellations), QR rounds, and schedule-change audit events in the trailing 30 days. Aggregate Firestore count queries; no student details, no access to an individual school's report without a separate school grant.
 
## Definitions
 
The existing `readLessonResults` is the only source for attendance outcomes. Present and late count as attended; absent counts in the denominator. Excused, pending and unrecorded do not contribute. Multiple QR rounds on one lesson produce one outcome. Manual corrections and approved leave use the existing precedence. The advisory percentage uses the same rounded whole-number rate as the rest of the app; warning starts with at least three counted results and a rate below the school threshold. Warnings appear automatically in the report after its full selection is loaded, **not scheduled push notifications** and not official academic grades.
 
Cancelled sessions (including cancelled former makeup sessions) appear as cancellation counts only and never in attendance denominators. An active makeup is counted once and inherits the original term and class; inconsistent linkage fails closed. A student sees groups by course code; a teacher or representative sees groups by course code and section code. Without a stable class code, staff see individual occurrences rather than incorrectly combining different classes. Legacy data without an academic year is isolated by school-local calendar year and semester, not assumed to span an official academic year. The original lesson determines a makeup's legacy year.
 
If the existing evidence reader detects an invalid roster or too many QR rounds, the affected lesson is marked unavailable. Affected group/overall rates and warnings are suppressed (not treated as absence). Export preserves these unavailable counts and blank affected rates.
 
## Data and REST
 
All API calls require a verified Firebase account. The repository rechecks grants in the transaction. No new client Firestore access rules.
 
* POST `/v1/schools/{schoolId}/analytics/meta`: `{role}` — scope/version and advisory settings; used before export.
* POST `/v1/schools/{schoolId}/analytics/terms`: `{role,cursor?}` — up to 150 scoped timetable rows per page, newest first; older terms can be loaded.
* POST `/v1/schools/{schoolId}/analytics/report`: `{role,term:{academicYear,semester,legacyYear},cursor?,version?,groupId?}`. A nonempty academicYear requires legacyYear:null; otherwise legacyYear is a calendar year. Exact semester and year filtering, with a legacy fallback; 16 student or 4 staff lesson rows per page. Only lecturers receive student UID/display name/counts. Server authorizes each page. Partial page results are merged once in the client; final rates and export only enable once the complete selection is loaded. Changes to the timetable or attendance policy invalidate the cursor version. A multi-page report uses live attendance evidence in each bounded transaction, not a frozen official academic ledger. The app automatically loads up to 25 pages, supports pause/resume, and explicitly marks incomplete reports.
* POST `/v1/schools/{schoolId}/analytics/policy`: `{role:"school_admin",warningPercent}`.
* POST `/v1/admin/analytics`: `{}` — platform admin only, grant rechecked after count queries.
 
Two composite index shapes (semester/startAt, semester/academicYear/startAt) are required for canonical/projection collections; collection group single-field indexes for QR round opening time and lesson-change creation time are defined in `firestore.indexes.json`. Review and deploy to a test project with the backend; no production index deployment has occurred.
 
The report is computed live, bounded by page size and the existing 120-student/50-round safety limits. Full-school or dense historical reports can require many reads and pages. Materialized incremental result indexes, background risk alerts and snapshot-based institution-wide exports belong to the later throughput phase. A report is not an official grade or a cross-school disclosure.
 
The Excel exporter uses the already resolved archive 4.0.5 package to create real OOXML workbooks with summary and, for lecturers only, student details. Text is encoded as inline strings to avoid formula injection. No personal data is uploaded to an external spreadsheet service. FilePicker saves the workbook on the user's device/browser. Exports recheck role and timetable version; the user controls exported files after saving.
 
## Verification
 
Run `npm --prefix functions test`, `flutter test`, and the local Firebase emulator. In this branch the Node test script includes both the prior lesson-change tests and the new analytics tests. In a seeded/imported class, record regular and supplemental check-ins, excused absence, unrecorded and manual results, cancel an empty lesson and create makeup. Verify per-role term summaries, exactly one attendance result per lesson, no wrong-school access, warning threshold changes, legacy term separation, cursor paging/reload, and platform counts. Download the .xlsx for a lecturer and representative; open it in Excel and verify only the lecturer gets a student sheet. Confirm device file-picker functionality on Android/iOS/web. Test on DEV only.
