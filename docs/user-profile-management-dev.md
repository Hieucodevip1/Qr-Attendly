# Account profiles and private multi-cohort demo (dev)

Use the Account V2 workspace. All actual school data and account lists must
stay outside the Git checkout. The multi-cohort demo loader only accepts a
dedicated local Firebase **Auth and Firestore Emulator**, with project
`demo-qr-attendly`. It is not a production user importer.

## Local verification

From the repository root, install the existing Node dependencies and run:

```sh
npm --prefix functions ci
npm --prefix functions test
npm --prefix functions run demo:validate-bundle -- "/path/to/private-demo-bundle.json"
```

The last command parses and validates the private bundle without opening
Firebase, writing data or printing credentials. No real names, identifiers,
emails, phone numbers, calendar rows or initial passwords belong in Git.
The test suite only uses invented data.

On a clean local emulator, start:

```sh
node tools/private-demo-rules.cjs
QR_PRIVATE_DEMO_DEFER=1 firebase emulators:start --project demo-qr-attendly --config firebase.private-demo.json --only auth,firestore,functions
```

On Windows PowerShell, instead of the preceding launch command use
`$env:QR_PRIVATE_DEMO_DEFER = "1"` and
`firebase emulators:start --project demo-qr-attendly --config firebase.private-demo.json --only auth,firestore,functions`
after generating the rules. This dedicated config is **emulator only**; never
deploy it. The ordinary strict rules and closed staging rules remain unchanged.

In another terminal (Windows PowerShell):

```powershell
$env:GCLOUD_PROJECT = "demo-qr-attendly"
$env:FIRESTORE_EMULATOR_HOST = "127.0.0.1:8188"
$env:FIREBASE_AUTH_EMULATOR_HOST = "127.0.0.1:9099"
npm --prefix functions run demo:seed -- --bundle-file "C:\path\to\private-demo-bundle.json"
flutter pub get
flutter run -d chrome --dart-define=QR_STRICT_ACCOUNT_V2=true --dart-define=QR_LOCAL_API_DEMO=true
```

Select School account sign-in, select the isolated demo school, enter the
demo student/staff number and initial password from the separate private
account list. The numeric login resolves an emulator-only synthetic email
alias without exposing any real school contact address. School representative
and platform administrator use email sign-in with their synthetic addresses.
Student and fictitious lecturer numbers may be their initial passwords only
in the isolated emulator. At first sign-in, choose **Change password now** or
**Set up later**. Deferral requires the local opt-in, a seeded student/lecturer
account and a recent verified Auth session, and expires after eight hours or
on a new login. The initial-password marker stays pending, visible in the
workspace and personal-profile security section; the user can change it later
(reauthenticate with the current password if necessary). School representative
and platform administrator accounts must change before accessing their data.
Choose a new password of at least 12 characters with letters and digits and
sign in again. Production/staging do not accept the defer action or weak
numeric passwords. No real email/OTP is sent by this private demo.

Seed is fingerprinted, stages bounded transactions under the reserved school,
creates password guards before Auth provisioning, and publishes memberships
only when complete. Restarting an unchanged bundle preserves changed passwords
and history. For a changed source bundle use a fresh isolated emulator;
do not erase or overwrite an existing demo with attendance records.

The imported ready calendar is operational. Conflicting occurrences are held
in private review collections, are visible to their assigned users or school
representative, and do not create QR, reminder or operational schedule rows.
Unscheduled courses are retained in the course profile and the representative's
review list. No guessed dates or silent changes. To correct held records,
obtain a corrected timetable and validate a new private demo snapshot. The
ordinary timetable importer continues to reject collisions before publishing;
the existing school API feed's authoritative-overlap behavior is unchanged.

For the synthetic profile smoke test, stop other emulator sessions and run
against a fresh emulator (no private dataset required):

```sh
firebase emulators:exec --project demo-qr-attendly --config firebase.api-dev.json --only auth,firestore,functions "npm --prefix functions run test:profile-emulator"
```

## Real-school authentication and linking

Personal registration/email/Google sign-in remains independent of school
membership. A user may skip setup, later add several self-declared affiliations,
or link an official school. Self-declared fields never grant membership or
admin authority.

For a real school, an operator must configure a permitted OIDC identity
provider in Firebase Authentication/Identity Platform and set
`schools/{schoolId}.authProviderId` to its exact Firebase provider ID
(e.g. `oidc.example-school`). OIDC UI opens the school's own auth flow; the app
does not accept, store or copy school passwords. SAML is not exposed by
this Flutter screen. Existing verified-email school API claiming still works.

Optional school feed member fields:
- `profile`: displayName, memberCode, faculty and role-appropriate major,
  classCode, cohort, trainingMode or degree, academicRank, employmentType.
- `ssoSubject`: exact stable IdP subject (never a password). Persist only its
  hash, match the subject from the server-verified Firebase token for that
  school's configured provider.

Users with an existing personal UID should sign in to it and choose **Link
school account**, before first logging in separately with school SSO.
Identity binding is transactional; no silent merging or reassignment to
another UID. Contact the school if already bound to a different account.
The app's existing data remains on the same UID on successful linking.
Source profile changes automatically appear through the scoped profile API.

Email reset uses Firebase's normal email verification link. A phone number
entered in a profile is unverified, not a recovery credential. After linking
a phone with SMS verification, the user can prove that linked phone to regain
a password account and reset its password. Google can be linked to an existing
password account and re-authenticated for password recovery in production.
Enable the relevant Firebase providers, SMS regions, authorized domains and
app signing/configuration before real use; test with configured test numbers
or the emulator. Never send actual messages to contact details in the
private demo. School-provider password recovery stays with that provider.
Demo aliases intentionally do not receive real emails.

Only the owner can update personal profile metadata; official data is read-only,
scoped by current membership. Audit records contain only changed field names
and identity-link events, not plaintext contacts or passwords. The school
representative's review view is scoped; it cannot reveal other schools' data.
