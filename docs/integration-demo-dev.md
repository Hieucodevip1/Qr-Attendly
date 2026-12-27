# Integration and demo data (development only)

Use `dev` or a feature branch. Nothing here deploys Firebase or overwrites a
school's production data. Node.js 22, Java 21, Firebase CLI and the Flutter
SDK are needed for the complete local run.

## Automated backend tests

From the repository root:

```sh
npm --prefix functions ci
npm --prefix functions test
npm --prefix functions run test:integration
```

The integration suite starts a loopback HTTP server using the production API
handler and repository with a deterministic in-memory Firestore adapter. It
exercises the student, lecturer, school representative, platform admin and
an outsider across timetable import, reminders, QR attendance, leave, makeup,
membership changes, account restrictions, audit and independent classes.
It does not verify real Firebase Auth, security rules, transaction contention
or Flutter devices.

For the same scenario against actual local Firebase services and direct
Firestore Security Rules assertions, stop other emulators and run a fresh
emulator process (do not import a personal demo snapshot):

```sh
firebase emulators:exec --project demo-qr-attendly --config firebase.api-dev.json --only auth,firestore,functions "npm --prefix functions run test:emulator"
```

No school API secrets or FCM credentials are needed. External scheduled
workers and FCM delivery stay disabled in local demo mode.

## Seed a timetable with four roles

Use a private **JSON** file, not a real student identity or school API
credential. The seed accepts 1–1000 explicit dated lesson occurrences.
A minimal synthetic input has this form:

```json
{
  "version": 1,
  "schoolName": "Synthetic Demo University",
  "academicYear": "2026-2027",
  "semester": "HK1",
  "termStart": "2027-01-04",
  "termWeeks": 19,
  "lessons": [
    {
      "title": "Synthetic course",
      "courseCode": "DEMO101",
      "sectionCode": "DEMO101-01",
      "classCode": "DEMO-CLASS",
      "lecturerNumber": 1,
      "credits": 3,
      "room": "TEST-ROOM",
      "startAt": "2027-01-04T07:00:00+07:00",
      "endAt": "2027-01-04T08:40:00+07:00",
      "periodStart": 1,
      "periodEnd": 2,
      "academicWeek": 1
    }
  ]
}
```

The seed rejects overlapping student, room or lecturer assignments and invalid
dates; it assigns each occurrence to the one demo student and the designated
numbered demo lecturer. Specify the confirmed Monday term start and 1–24 term weeks. The seed calculates
and validates each academicWeek against its occurrence date; the app can
navigate every week including empty ones and preserve the term after it ends.
Optional lecturerName is display metadata from the private file only; the Auth
accounts remain fictitious. Never guess missing official dates.
The timetable file stays outside the Git repository. Do not commit user
schedules, account identifiers or actual school credentials.

Start the emulators:

```sh
firebase emulators:start --project demo-qr-attendly --config firebase.api-dev.json --only auth,firestore,functions
```

In another terminal on Windows PowerShell:

```powershell
$env:FIRESTORE_EMULATOR_HOST = "127.0.0.1:8188"
$env:FIREBASE_AUTH_EMULATOR_HOST = "127.0.0.1:9099"
npm --prefix functions run demo:seed -- --schedule-file "C:\path\to\private-timetable.json"
flutter run -d chrome --dart-define=QR_ACCOUNT_V2=true --dart-define=QR_LOCAL_API_DEMO=true
```

The local-only accounts use the demo-only password `DemoOnly123!`:

| Role | Local demo login |
|---|---|
| Student | `student.schedule@example.test` |
| Lecturer | `teacher01.schedule@example.test`, `teacher02.schedule@example.test`, etc. (one account per lecturerNumber) |
| School representative | `representative.schedule@example.test` |
| Platform admin | `platform.schedule@example.test` |

The seeded timetable lives in a school labeled Demo. The seed creates a
private, isolated local school separate from the automated synthetic test
school, staged in bounded transactions. During staging its status is
provisioning, with grants published only when every lesson is present.
The same file resumes an interrupted seed without overwriting existing
documents; rerunning a completed seed preserves attendance, cancellations
and memberships. A different file requires a fresh isolated emulator (or
normal authorized timetable administration); it never erases old data.

The synthetic fixture remains available with `npm --prefix functions run
demo:seed` (without a schedule file). It includes a lesson open for live QR
testing and a separate outsider. Run automated emulator tests against a
fresh synthetic emulator, not the personal demo.

## Manual device acceptance still required

- Login/sign out/switch all four roles in Flutter.
- Verify Chrome/Android/iOS schedule rendering, camera permission and QR scan.
- Confirm notifications, sound, foreground/background delivery and reminder
  permission on an appropriate non-production device/project.
- Test representative and platform audit screens and blocked-account flows.

A passing backend integration test is not a release acceptance test or a
load/availability guarantee.
