# Account V2: personal entry and school routing

This branch retains the existing AuthShell and school dashboard layout. It
changes navigation and access to independent and personal workspaces, not the
visual redesign or production configuration.

## Entry behavior

- School login: reverify the selected school's unique active student/lecturer
  membership and enter its dashboard. If the selected school has multiple roles,
  use the last valid role at that school or ask the user to choose. Never switch
  to a different school automatically after explicit school sign-in.
- Personal email/Google login or signup: enter a personal workspace, with no
  required school selection. A linked school or administrative grant can still
  be opened from that workspace.
- Restoring an existing session: use the last valid official membership (or
  the single active official membership), unless the user deliberately stayed
  in the personal workspace. Ambiguous/missing permissions require selection.
  The preference is per UID, not a grant; server reads and scope revalidation
  are required each time.
- Returning from a dashboard to switch context does not reopen it automatically.
  School and class switching is still reachable from the dashboard and Me tab.
- Password change/isolated demo deferral and account lifecycle restrictions
  remain before auto-entry. School catalogue, legacy profile and membership
  request reads run independently of navigation.

## Personal drafts

Signed-in users, including unverified email accounts, can add, edit and delete
individual personal draft lessons. Drafts are stored on this device only, scoped
by UID; they are not shared or synced and are not school timetable entries.
Overlaps between local draft lessons are flagged. Language, theme and help are also
available in the personal workspace. Verification is still required
for shared class creation, joining, invites, attendance and school membership
requests. Verified users can import lessons or create/join independent classes
without a school grant. Existing school/admin scopes, backend validation and
Firestore rules are unchanged.

## Regression checklist (isolated demo, synthetic accounts)

- School account with one active membership: after password gate, dashboard opens
  without selecting the school again; Switch school returns to the workspace.
- School account with multiple active memberships/roles: selected school's
  unique grant wins; ambiguous role with no valid remembered grant shows choices;
  removed grant and nonexistent school never yield access.
- Personal email signup: personal shell, verification reminder and local drafts;
  create/join/import and admin review are not rendered before verification.
- Verify email and refresh: updated Firebase token used; create an independent
  class and join it using another verified personal account. Never grant a school
  or admin role by creating/joining an independent class.
- Verify draft add/edit/delete, overlap and account switching across two accounts.
- Verify existing platform/school admin cards, teacher combined schedule, school
  profile linking and local demo password deferral remain reachable.
- Verify catalogue/request failure does not prevent the authorized dashboard
  from opening or private schedule drafts being used.

CI runs the backend/emulator and Flutter suites on this feature branch. Synthetic
load drills are deferred to dev because this is a routing/UI-only change.

Do not seed real accounts or publish emulator credentials in GitHub.
