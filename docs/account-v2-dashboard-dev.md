# Account V2 school workspace (DEV)

- Run `flutter test`, then `flutter run -d chrome --dart-define=QR_ACCOUNT_V2=true`.
- Sign in as an approved member. Under Your active schools, tap the school/role. The app must read the active membership from the server and verify that the school exists before opening the new workspace.
- Switch school or role returns to the school list and reloads the grants. Test two school grants and student/lecturer grants with an authorized reviewer. Pending/rejected requests must not appear as selectable memberships.
- On network failure entering the workspace fails closed. The modules are deliberately unavailable until the school-scoped APIs are implemented; the display grants no access to legacy collections.
- Existing legacy profiles still have their separate entry. No new Firestore rules or deployments are required for this step. Not production ready; legacy collections remain an outstanding migration.
