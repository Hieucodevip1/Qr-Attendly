# Account V2 notifications — development

## Scope

- REST inbox per authenticated UID, approved school and role. Notifications are recorded atomically with attendance open, leave submission or review.
- The dashboard bell shows unread messages from that school's latest 50 items. Tap a message to mark read and view the appropriate existing screen, or mark it read separately.
- Students get a scan action when the round is open and their check-in has not been recorded. No QR content is ever delivered via notifications. Camera/GPS and all existing server checks remain mandatory.
- Student and lecturer schedule reminders are off by default, per account/school/role; the previous lecturer preference is preserved. The trusted policy at `schools/{schoolId}/api_config/notifications` with `remindersEnabled: false` disables both roles' reminders. The two-minute scheduler checks upcoming lessons (up to 30 minutes) and recent lesson starts. The separate lecturer open-attendance reminder skips lessons where attendance has already opened. No automatic QR open/close.
- Native push is opt-in per account and installation. The FCM token is registered through the authenticated REST API, rotated/rebound to the current UID and removed on sign-out when possible. Tokens expire logically after 45 days without registration. OS notification text is generic and localized; private lesson details are fetched only after entering an authorized workspace. Foreground app refreshes badge/inbox. With sound enabled, native foreground delivery can play one generic local alert; silent mode keeps inbox refresh without a local alert. Tapping a push opens the app, not a camera or an unverified school.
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
- Limits for MVP: last 50 messages per school/role (no pagination), up to 120 students per lesson, up to 10 device registrations per user, scheduler up to 1,000 lessons per overlapping window. Before multi-school rollout add partitioned scheduling, monitoring, retention/TTL cleanup and production load testing. Generic alerts may still appear if an offline sign-out or delivery race prevents immediate revocation; no private details are in OS notifications. The larger schedule scan window and fan-out add Firestore reads: record counts/errors per run, budget and load-test before campus-wide activation.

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


## Schedule reminders — student and lecturer

- Open the school's bell/inbox to enable or disable schedule reminders. Choose 5/10/15/30 minutes before each lesson (default 10). Lecturers also have a separate **Remind me to open attendance** switch, enabled by default when their master is enabled. The master and per-class switches gate both kinds of reminder for that lecturer. Leave and attendance-open events are independent and continue when reminders are muted.
- Open any assigned lesson in the timetable and toggle its reminder. The server derives the class preference from the canonical `academicYear + semester + courseCode + sectionCode` tuple, within the school. Changing a title, room or instructor does not change the class key. All occurrences of that section in that term share a preference. If any of those identifiers is missing, the UI explicitly falls back to that occurrence only; no guessing based on titles or roster. Imports should supply consistent class identifiers and future school API adapters should preserve them.
- Preferences are stored under `schools/{schoolId}/notification_preferences/{uid}/roles/{role}` and `classes/{scopeHash}`. The old unscoped lecturer setting is read only as a fallback (until the lecturer saves a new master setting). Master off suppresses generation but never erases class choices or lead times. The REST API accepts partial updates through `preferences`, and scoped `lesson-settings` accepts a canonical lesson ID and optional boolean. The backend rechecks active membership and assignment; only the requesting user's data is returned.
- A two-minute scheduler uses overlapping four-minute pre-class due windows, never after the scheduled start, and a 10-minute post-start window for the lecturer attendance reminder. It uses deterministic per-user/role/type/lesson/start event keys. Repeated runs, hidden notices and repeated refreshes do not resend the same event. A changed start time is a new occurrence of the event; stale pushes are suppressed before claim. Queued push rechecks preferences, policy, membership, roster and current start time. Already delivered OS alerts or already created inbox events are not recalled; an in-flight send can still race a preference change.
- In-app upcoming notices show the lesson title, section code and device-local start time; the OS message remains generic. Schedule notifications have no QR scan capability. The scheduler is separate from attendance and leave operations; individual lesson failures do not abort the rest of the batch. No new Firestore indexes are required for the existing startAt collection-group query.
- This is an MVP for enrolled students and assigned lecturers only. Existing school-admin/platform-admin roles have no new inbox access; add their role-specific events during the admin portal phase. Automatic close reminders, schedule-change events and per-event leave muting are outside this increment, not dummy toggles. Use with the matching app version; older clients do not recognize the new schedule_reminder type.

### Local reminder test
Use a fresh emulator database, not your active attendance/leave test dataset.
1. Start the same Auth/Firestore/Functions emulators, run the normal seed, then open both demo roles in different Chrome profiles/ports.
2. Enable each master's reminders, select 10 minutes. Open the detail of Demo — Database Systems (demo-02) and verify its switch is enabled. Toggle it off in one role and confirm the other role is unchanged. Turn it back on. In the lecturer inbox, turn off the separate attendance-open reminder, leaving teaching reminders on.
3. With the same local host variables, run `node functions/scripts/seed-demo.cjs --reminder-demo` to put demo-02 nine minutes in the future and demo-01 in the past. This intentionally changes synthetic lesson times, so do not run it against a database containing meaningful check-ins. Refresh the bell in each role immediately: both should receive one upcoming reminder in their own inbox. Refresh again; no duplicates. The emulator never sends FCM.
4. Turn off the student's demo-02 reminder. Re-run the reminder-demo seed with a new start time, refresh: only the lecturer gets the new reminder. Turn the student master off/on and verify the class selection remains off. Repeat with lecturer master disabled.
5. Verify existing leave status and QR alerts remain independent. Restore normal demo timing using the ordinary seed only in a fresh/test database. For native/cloud testing, deploy only to an approved DEV project and check the actual scheduler and Android notification permissions.


## Notification sound and switch appearance

- Account V2 notification switches (master, per-class, open-attendance and native push) have a blue active track and white thumb in both themes; inactive and disabled states are neutral. This is scoped to notification pages, not legacy app colors.
- The bell page offers **Default** and **None**. It is per signed-in account on the current installation/browser, across its schools and roles, not a school policy or a switch for receiving events. It never changes QR, leave, or scheduler decisions. New native token registrations advertise the selected sound mode; old clients omit it and retain their former payload.
- Web/Chrome: a short original synthesized alert is played once for fresh unread inbox notices while the app is updating a visible tab. First list load, refresh of already seen messages, read and undo operations are silent. Click the speaker to preview/unlock browser audio. Browser autoplay restrictions, tab throttling and device volume still apply. Web does not receive background FCM; on the local demo this is a foreground in-app sound only.
- Android uses separate pre-created Account V2 sound and silent channels because a channel sound cannot be freely replaced after creation. iOS background FCM includes the default sound only in Default mode. Native foreground Account V2 events can produce a single generic local alert when audible, without private lesson details; legacy announcement handling does not duplicate Account V2 events. Silent mode remains a visual/inbox notification. Android channel/user override, iOS permissions and Do Not Disturb can override sound behavior; already queued alerts cannot be recalled.
- Test locally on Chrome: choose Default and press the speaker; then trigger a new leave/attendance/reminder notice from the other role. Refresh repeatedly and confirm only one sound. Choose None, then trigger a new notice: it must arrive without sound. Reload/switch schools and confirm the saved choice, both light/dark switch colors and no false sound on undo. Native default/silent, permissions, terminated/background/foreground, and legacy tap navigation still require a separately approved DEV deployment and physical Android/iOS testing. No custom audio upload in this increment.

## Permission onboarding and camera denial

- Account V2 native Android/iOS workspace: explain notification benefits when the user enters a verified school/role without saved consent or with revoked OS permission. The native OS prompt is requested only after Allow and only when needed. Not now or denial leaves attendance and all other modules usable; offer again when entering a workspace later, not on each refresh. A permanent denial can be resolved using Open settings.
- Once account consent and OS permission exist, quietly restore the device registration; sign-out revokes the token binding while retaining consent for that account. Explicitly turning off push in the inbox is treated as an opt-out, not as a request to ask again automatically. Permission on the device for one account is not consent to enroll a different account. Chrome/emulator remain inbox-only, without native FCM permission requests.
- On accepted push enable, the server initializes a previously unset reminder master for the current verified school/role. Default lead is 10 minutes, classes are on and the lecturer attendance-open reminder is on unless previously customized. The school policy still controls actual delivery. Existing explicit false values, lead times, class settings, and sound choices are preserved.
- Student QR: MobileScanner requests OS/browser camera permission only when the scan route starts. Already authorized users get the camera immediately. If denied or unavailable, no QR is submitted; the route returns to its predecessor with a localized explanation and the native Settings shortcut for camera denial. Next scan retries the normal platform permission flow; browsers use site settings for blocked access. Both Account V2 and legacy scanner paths handle refusal. The existing explicit local-demo paste mode starts without an active camera so emulator testing remains possible; a requested camera that fails still closes the scan route. No gallery or camera result is accepted from the legacy scanner while camera permission is missing.
- Native test matrix: first entry allow / later / deny; enter again after denial; grant in Settings; sign out / sign back in; explicit manual off; check different accounts and roles; revoke permission while app is backgrounded. Camera: first scan Allow, subsequent scan without prompt, denial returns to previous page, permanent denial opens Settings, regrant and scan, cancel/back, device with no camera, QR/GPS validation unchanged. Run Flutter tests and backend suite before approved DEV deployment. Do not deploy production as part of this branch.
