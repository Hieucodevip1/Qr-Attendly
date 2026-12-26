# Account V2: school dashboard navigation

Branch `feature/school-dashboard` is stacked on the existing verified-membership feature.
It does not migrate the legacy dashboards, nor modify Firestore rules.

## Flow
- Open an active school membership from Account V2.
- The home screen shows the actual signed-in account name (or email) and school,
  with an explicitly unavailable attendance summary and schedule until integrations exist.
- Five bottom destinations: Home, Schedule, QR (check-in for lecturers), Attendance, Account.
- Notification and leave entries open dedicated connection-state screens.
- Account supports returning to the school picker and signing out through the existing
  account flow. Lecturer and student share the shell but see role-specific labels.
- English and Vietnamese translations, narrow-phone and dark-mode layout support.

## DEV verification
Run `flutter test` then `flutter run -d chrome --dart-define=QR_ACCOUNT_V2=true`.
Test the five destinations on a narrow viewport and a larger screen; verify both roles
and switching school. Do not expect QR generation, scanning, scheduling, attendance
statistics, push delivery or leave submission to work until their APIs are integrated.
No Firestore rules deployment necessary for this change.

Next: school registration, platform approval and school administration, then REST API
and academic data integration.
