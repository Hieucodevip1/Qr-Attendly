# Android Staging QA over the Internet (no Emulator)

Status: code and synthetic CI only until the operator provisions a dedicated
project, explicitly authorizes billing/deployment, and runs the cloud smoke.
Never use the production project, real student/staff data or school passwords.

## 1. Console (operator, no production changes)

* Create an empty Firebase project `qr-attendly-stg-<4-14 lower-case letters or digits>`.
  `qr-attendly-stg-k46qa` is a suggested ID only, not a provisioned project.
* Enable Email/Password sign-in, not Google/Phone/OIDC. Create a default
  Firestore database in production/restricted mode and choose its location
  deliberately; the API uses asia-southeast1. Do not provision real push,
  Storage, school API integrations or analytics.
* Register the Android app with exact package
  `com.example.qrattend.staging` and nickname QR Attendly Staging. Download its
  **client SDK** `google-services.json` to a private local folder (no Admin
  service-account JSON/key). Do not edit or store this file in Git.
* Cloud Functions requires the Blaze plan. Only enable it after approving
  charges, setting a project-specific budget alert and reviewing quotas.
  Alerts alone are not a spending cap; use service-specific spend protection
  if available and appropriate. Staging has at most 2 function instances,
  no scheduled workers and no production triggers.

## 2. Prepare and deploy only the backend (Windows PowerShell)

Use a clean checkout of the merged dev branch; Node 22 and Firebase CLI
14.27.0. Verify the project in the Console first. No local Flutter build or
Android USB debugging is needed for this deployment. Explicitly replace the
example ID with the real project ID. Run the deploy portion only after
owner approval. The prepare command itself is offline and does not write cloud.

```powershell
cd "$HOME\Qr-Attendly-QA"
git switch dev
git pull --ff-only
$stage = "qr-attendly-stg-k46qa"
npm --prefix functions ci
$backend = (node tools/staging.cjs backend-prepare --project $stage --confirm-project $stage).Trim()
$backend
```

The generated bundle contains only the isolated API entrypoint and restricted
staging rules/indexes. Review its firebase.json before continuing. The next
commands write the explicitly named cloud project; do not run against an
existing production project. Login in the browser as the authorized operator.

```powershell
Push-Location $backend
npm --prefix functions ci --omit=dev
npx --yes firebase-tools@14.27.0 login
npx --yes firebase-tools@14.27.0 deploy --project $stage --config firebase.json --only functions:qr-staging,firestore:rules,firestore:indexes
Pop-Location
node tools/staging.cjs smoke --project $stage --confirm-project $stage
```

If the CLI requests a billing upgrade, confirm project/budget first; do not
switch to production. Wait for indexes if they are still building.

## 3. Seed synthetic accounts (first time only)

Run `node functions/scripts/seed-staging.cjs --plan` offline to show counts.
The dataset is generated exclusively from fictional accounts/course IDs/rooms.
It has 36 invited accounts, including an outsider to test denials, and a
22-week timetable patterned for 4 groups. Initial semester bounds are
24/08/2026–20/01/2027; later fresh seeds shift the artificial term to be live.
A separate tiny synthetic school has a QR test lesson live at seed time.
No private K46 bundle is accepted. All accounts use distinct random passwords;
only verified invited accounts with the staging claim can access APIs/rules.
All accounts remain disabled until bounded Firestore write batches finish.
If any batch fails, stop, review the staging project's partial data, and
do not automatically delete anything.

Use Google Cloud CLI Application Default Credentials (ADC) on the trusted
operator machine, not a service-account-key upload. Authenticate an authorized
identity specifically authorized for the staging project. Stop an existing
emulator only when safe, or use a separate terminal with no emulator host env.

```powershell
gcloud auth application-default login
$env:QR_STAGING_PROJECT_ID = $stage
$env:GOOGLE_CLOUD_PROJECT = $stage
Remove-Item Env:FIRESTORE_EMULATOR_HOST,Env:FIREBASE_AUTH_EMULATOR_HOST -ErrorAction SilentlyContinue
node functions/scripts/seed-staging.cjs --project $stage --confirm-project $stage --execute yes
```

The password list is private at `build/<actual-id>-test-accounts.json`.
It is ignored by Git. Do not send its contents to chat or commit it.
Seed fails on any nonempty Auth or Firestore project and never resets data.

## 4. Build a real staging APK through GitHub (avoids local Gradle/RAM)

After the APK-support branch is merged into dev, in the repository's
Settings → Secrets and variables → Actions:

* Variable `QR_STAGING_PROJECT_ID`: exact actual project ID.
* Secret `QR_STAGING_ANDROID_CONFIG`: full contents of the downloaded client
  SDK google-services.json for `com.example.qrattend.staging` only.
  It is client configuration, not an Admin service account. Never store
  a private key/password in this setting.

Re-run the Integration validation workflow on the merged dev commit (or a
subsequent authorized dev push). The Android staging job is enabled when
the variable exists. It verifies exact project/package/application/key,
creates temporary native and Dart config in CI, builds an isolated debug
APK and archives it as `qr-attendly-android-staging`. A feature-branch CI
compile uses synthetic config only; no fake-config APK is delivered.
No Firebase writes occur during this build. The generated APK connects
only to that staging project and never the USB emulator.

Alternative on a developer PC with sufficient RAM, in a **fresh checkout**
without any Firebase configuration:
```powershell
flutter pub get --enforce-lockfile
node tools/staging-android.cjs build --project $stage --confirm-project $stage --config "D:\path\to\google-services.json"
```

Install QR Attendly • Staging from the artifact. Sign in using the generated
private credential list. The package is separate from USB demo and production.
No USB/ADB is needed at runtime; internet access is required.
Email/password only, no public registration; native FCM auto-init is disabled,
as are real push, SMS, and scheduled reminders/school sync in staging.
The inbox works in-app; actual background push requires separately approved
integration tests. Android sensors and real cloud latency still require
physical UAT. This is not a signed production release.

A later UI change on dev can trigger a fresh APK; keep backend unchanged,
and use the same staging test accounts unless a controlled reset is required.
