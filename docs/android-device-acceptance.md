# Android real-device acceptance (isolated debug mode)

The GitHub Actions artifact `qr-attendly-android-usb-demo` is for developers,
not students or store publication. The app is named **QR Attendly • Test**
and uses a separate package `com.example.qrattend.devtest`. No actual
school account, FCM key, external API, or cloud Firebase project is bundled.
It uses a locally seeded Firebase Emulator Suite and strict Account V2.
Physical device acceptance has not been performed by CI compilation.

## Setup on a development PC (Windows PowerShell)

Use a fresh checkout of this branch or the merged dev branch. Do not use
a checkout containing real Firebase configuration. Install the pinned
Flutter SDK (see Actions), Android Platform Tools/USB driver, Node 22,
Java and Firebase CLI 14.27.0. Enable USB debugging only on your test phone,
connect it to your trusted PC and accept the device's debugging prompt.
Use `adb devices` to confirm the device. If several are connected, select
the specific device with `adb -s SERIAL ...`.

Terminal 1 (leave this running):

```powershell
npm --prefix functions ci
firebase emulators:start --project demo-qr-attendly --config firebase.account-v2-dev.json --only auth,firestore,functions
```

Terminal 2 (seed only synthetic accounts, not a personal dump):

```powershell
$env:FIRESTORE_EMULATOR_HOST = "127.0.0.1:8188"
$env:FIREBASE_AUTH_EMULATOR_HOST = "127.0.0.1:9099"
npm --prefix functions run demo:seed
adb devices
adb reverse tcp:9099 tcp:9099
adb reverse tcp:8188 tcp:8188
adb reverse tcp:5001 tcp:5001
```

Install the debug APK from the workflow artifact (extract the ZIP first):

```powershell
adb install -r path\to\app-debug.apk
```

Or build it locally in the clean checkout:

```powershell
node tools/device-demo.cjs
flutter pub get --enforce-lockfile
flutter build apk --debug --dart-define=QR_ANDROID_LOCAL_DEMO=true --dart-define=QR_LOCAL_API_DEMO=true --dart-define=QR_STRICT_ACCOUNT_V2=true
adb install -r build\app\outputs\flutter-apk\app-debug.apk
```

The Firebase emulator addresses remain on loopback and ADB forwards those
ports over USB or a trusted paired Wireless Debugging (ADB Wi-Fi) session. Android cannot use this mode in a production/profile
build. Keep the emulator services bound to 127.0.0.1, not the network.
For wireless QA, use Android Wireless debugging on the same trusted Wi-Fi
network, pair with the displayed pairing address (or Android Studio), then
connect to the separate device debugging address. Run the three `adb reverse`
commands against that connected device; do not expose emulator ports to the LAN.
If the school picker is empty, check the phone's browser can read the local
public school document, then reload the school catalogue in the app. A server
read is required for one-shot login catalogues; a disconnected SDK should show
a retryable error rather than a misleading empty list.

Use a fresh emulator per independent test; never import a real roster
or personal timetable. The synthetic accounts are all local-only:

| Role | Test email |
|---|---|
| Student | student.demo@example.test |
| Lecturer | lecturer.demo@example.test |
| School representative | admin.demo@example.test |
| Platform admin | platform.demo@example.test |
| Unauthorized control | outsider.demo@example.test |

Synthetic password: `DemoOnly123!` (never a production password).

## Record the actual device model, Android version, build commit and results

- [ ] Cold launch, onboarding/sign-in, switch school, logout and account restoration.
- [ ] Student: open timetable; both conflicting sessions remain visible with warnings;
  check attendance records and academic assistant; test profile and recovery controls.
- [ ] Lecturer: open the seeded current lesson, generate QR, view attendance list,
  cancel a test lesson/makeup and review teaching schedule.
- [ ] Student scans that session with a second device or displayed QR. Deny camera
  permission first and verify returning to the prior page; retry, grant and scan.
  Test real camera separately from demo pasted codes; if using the synthetic
  location switch, record that geolocation was simulated.
- [ ] School representative: manage only the school assigned to the account;
  review timetable, announcements, audit, member changes and attendance reports.
- [ ] Platform admin: global operational status and accounts, not an automatic
  grant to all school-specific actions. Outsider cannot enter restricted workspaces.
- [ ] Verify Vietnamese/English, dark/light themes, large text, small phone,
  landscape and offline/reconnection behavior; collect screenshots with synthetic
  data. On Android test PDF/image OCR through the document review flow.
- [ ] Verify native push permission, notifications, sound, background FCM and
  SMS on an authorized separate real staging Firebase project. USB demo does
  **not** deliver real FCM or SMS; mark these as not run here.
- [ ] Retest on at least one other Android model; iOS must be tested separately.

Afterward remove only this test package and the three USB mappings if desired.
Do not uninstall or clear an existing production app. The debug APK does
not prove a signed release, physical sensors, or production scalability.
