# Account V2 notifications — development

## Scope

- REST inbox per authenticated UID, approved school and role. Notifications are recorded atomically with attendance open, leave submission or review.
- The dashboard bell shows unread messages from that school's latest 50 items. Tap a message to mark read and view the appropriate existing screen, or mark it read separately.
- Students get a scan action when the round is open and their check-in has not been recorded. No QR content is ever delivered via notifications. Camera/GPS and all existing server checks remain mandatory.
- Lecturer reminders are off by default, per school. The trusted policy at `schools/{schoolId}/api_config/notifications` with `remindersEnabled: false` disables reminders. A Cloud Scheduler function checks every two minutes for lessons that began in the last 10 minutes and are still ongoing; it skips lessons where attendance has already opened. One reminder per lesson start; it never opens QR automatically.
- Native push is opt-in per account and installation. The FCM token is registered through the authenticated REST API, rotated/rebound to the current UID and removed on sign-out when possible. Tokens expire logically after 45 days without registration. OS notification text is generic and localized; private lesson details are fetched only after entering an authorized workspace. Foreground app refreshes badge/inbox instead of posting a duplicate OS alert. Tapping a push opens the app, not a camera or an unverified school.
- Push delivery is best effort and separate from business success: the inbox is authoritative. Unavailable FCM does not undo a valid attendance or leave request. Account V2 only; legacy announcements are unchanged.

## Local verification (Windows)

Keep a separate PowerShell emulator window open throughout, using JDK 25:

~~~powershell
cd "D:\Dự án\QrAttendly-main"
$jdk = Get-ChildItem "C:\Program Files\Microsoft" -Directory -Filter "jdk-25*" | Select-Object -First 1
$env:JAVA_HOME = $jdk.FullName
$env:Path = "$env:JAVA_HOME\bin;$env:Path"
firebase emulators:start --project demo-qr-attendly --config firebase.api-dev.json --only auth,firestore,functions
~~~

In a second terminal, after all emulators are ready, seed only when using a fresh test database or when intentionally updating the synthetic schedule. Seed does not erase existing attendance/leave requests.

~~~powershell
cd "D:\Dự án\QrAttendly-main"
$env:FIRESTORE_EMULATOR_HOST="127.0.0.1:8188"
$env:FIREBASE_AUTH_EMULATOR_HOST="127.0.0.1:9099"
node functions/scripts/seed-demo.cjs
npm --prefix functions test
flutter test --no-pub
flutter run -d chrome --web-port=8080 --dart-define=QR_ACCOUNT_V2=true --dart-define=QR_LOCAL_API_DEMO=true --no-pub
~~~

A second Flutter process on port 8081 with otherwise identical arguments allows independent lecturer/student Chrome sessions. Demo accounts: lecturer.demo@example.test and student.demo@example.test, password DemoOnly123!. Use a fresh emulator if leave request already processed for the demo lesson.

1. Log in as lecturer, select demo school and open bell. Turn on teaching reminders **before** opening attendance. The seeded live lesson begins about five minutes before seed; refresh within ten minutes of its start. Local refresh creates due reminders (Cloud Scheduler is not emulated).
2. Lecturer opens attendance from timetable. Student refreshes home or bell: unread badge, attendance alert and scan action. On close or expiry refresh and verify no scan action. Actual camera/GPS test is deferred to Android.
3. Student submits leave. Lecturer opens bell -> new leave request -> review, approves or rejects. Student receives result; mark read, count decreases. Neither reasons nor names are placed in notification records.
4. Outsider must not see the student's or lecturer's messages. Turn off reminders; no new reminders should be generated while off.

Local emulator does not send FCM messages. Do not use real accounts or production credentials in emulator.

## Before native/cloud testing (not deployed)

- Choose the separate dev Firebase project; configure Android/iOS app and REST HTTPS endpoint via `QR_API_BASE_URL`, enable `QR_ACCOUNT_V2=true`, do not set local-demo mode. Android manifest already includes notification permission. iOS requires Push Notifications capability and APNs credentials uploaded to Firebase; configure via Xcode, not a checked-in signing key.
- Deploy only after explicit approval: `qrApi`, `qrNotificationPush`, `qrLessonReminders` and Firestore indexes (including collection-group timetable startAt); verify region, IAM and appropriate Firebase billing/Cloud Scheduler/Eventarc configuration. Do not deploy the existing legacy rules to production without review. Never embed Admin SDK credentials.
- Physical Android/iOS: validate permission denied/allowed, background/terminated delivery, foreground unread badge, token rotation, disable and account switch. No web push/VAPID in this branch.
- Limits for MVP: last 50 messages per school/role (no pagination), up to 120 students per lesson, up to 10 device registrations per user, scheduler up to 1,000 lessons per overlapping window. Before multi-school rollout add partitioned scheduling, monitoring, retention/TTL cleanup and production load testing. Generic alerts may still appear if an offline sign-out or delivery race prevents immediate revocation; no private details are in OS notifications.

## Student timetable status

The schedule endpoint includes the requesting student's aggregate attendance result, round availability (expiry only), and optional own leave request status from canonical server-owned records. Roster and active membership are rechecked. No other student's identity, QR, location, or leave reason is returned. The student sees the status on today's cards, weekly agenda/grid and lesson detail. Open, closed, awaiting, and not started are UI labels for unresolved attendance; expiry never automatically marks absence. The current-week schedule refreshes every 20 seconds in the local demo, every 60 seconds in a configured deployment while visible, and after returning from detail. The scan action is in the header; scanning still requires the existing QR/GPS validations. The same evidence-reader as the weekly records page is used, so a later deployment at scale should measure the read cost and consider materialized summaries.

## Personal inbox cleanup

Student and lecturer workspaces share the same inbox actions. Delete a single
notification with the trash icon; the most recent deletion can be undone from
the bar at the bottom while the inbox remains open. The menu offers marking
all notifications read and deleting read notifications (confirmation required).
Both bulk actions cover the entire scoped inbox, not just the latest 50
displayed rows, in bounded batches of 200; repeat when more remain. Undo
restores the exact last batch and original read states, without overriding a
newer deletion made on another device. A hidden document retains the event
identity for deduplication and is excluded from the normal inbox queries.
Attendance, leave requests, and their audit records are not modified. A push
already delivered to the operating system cannot be recalled. Future admin
inboxes can reuse this pattern; it does not let admins erase other users'
messages. Legacy announcements are unchanged.

Test with both demo roles: delete one unread notification, undo it, mark all
read, cancel the bulk delete dialog, then confirm bulk delete and undo.
Refresh and check the other role/account is unaffected. Verify selected
filter text remains white on blue in both light and dark mode.
