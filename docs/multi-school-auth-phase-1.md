# Multi-school authentication — phase 1A

## Implemented
- Bind successful Firebase sign-in to the exact account UID, selected school, account code and profile role, using a server-read profile.
- Recognize the platform administrator role only via a console-managed admin override. School administrators and staff cannot write outside their school for the migrated administrative collections.
- Protect school, role, identifiers, email and enrollment fields from ordinary self-edits. Profile email is temporarily read-only until a verified email-change flow exists.
- Filter student timetable and dashboard by the school of the loaded student profile, before applying semester and course filters.
- Preserve the legacy qnu scope for documents missing schoolId, and prevent cross-school session attendance writes.

## Before deployment
**Do not deploy these rules to a production Firebase project yet.** Test using the Firebase emulator or a separate development project. Authentication by student/lecturer ID currently still queries public profile data before sign-in; closing those reads requires a coordinated backend login migration. Existing legacy course/announcement rules and broad read queries are not secured by this phase. Initial self-registration (including a user's ability to delete and recreate their own profile) still requires a school-approved roster/verification workflow; a self-created school or class is not proof of enrollment. This is not complete tenant isolation or production readiness. Faculty-level permissions and cross-school ID collisions in legacy class/schedule documents also require migration.

Use the Firebase console or a trusted backend for role overrides in `admins/{uid}`. Example: `{role:"platform_admin"}` for platform administration, or `{role:"admin",schoolId:"school-a"}` for school administration. Do not let users grant these roles to themselves. No existing accounts are migrated by this change.

## Tests
On a machine with Flutter and the local Firebase configuration set up:
```sh
flutter analyze
flutter test test/multi_school_auth_test.dart
flutter test
```

Firestore rules integration tests (requires Firebase CLI and Java installed):
```sh
npm --prefix tests/firestore install
firebase emulators:exec --only firestore --project demo-qrattendly-auth "npm --prefix tests/firestore test"
```

The demo project is intentionally separate from the live Firebase project. The rules tests refuse to run without FIRESTORE_EMULATOR_HOST.

## Next
1. Backend-authoritative invitations/roster verification and school-specific sign-in without public profile lookup. Migrate existing accounts; then remove public profile reads.
2. School-scoped Firestore queries and IDs; enforce faculty-level access, protect attendance/announcements/legacy data.
3. Attendance session signing, GPS validation and device registration in Cloud Functions.
