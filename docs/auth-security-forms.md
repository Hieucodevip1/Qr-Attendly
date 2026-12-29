# Auth/security forms and feedback

This function-first stage keeps the existing interface layout and fixes input
visibility, feedback, validation and recovery flows. The final UI redesign is
separate. Work targets dev, not main or the UI backup.

- Shared text/input theme: visible focus/cursor, error and disabled states in
  both light and dark themes; sign-in, signup, password and leave forms use
  consistent control states. Attendance roster cards have a visible outline.
- School sign-in validates required ID/password and shows actionable error
  messages. Real school credentials are recovered through the school's provider,
  not an unrelated personal-account recovery flow.
- The initial-password screen uses the server-provided minimum, with a safe
  12-character fallback. The 8-character minimum is restricted to eligible
  student/lecturer accounts in the isolated private emulator (verified
  synthetic identity, server-owned demo credential, local deferral enabled);
  composition, maximum length, old/identifier checks and recent login still
  apply. Privileged accounts retain the 12-character minimum. Production
  policies and existing ordinary signup requirements are not relaxed.
- On RECENT_LOGIN_REQUIRED, the initial-password form reveals the current
  password input, reauthenticates the same Firebase user, refreshes the token
  and retries. Only actual server success displays a success state and offers
  return to sign-in. Ordinary password change similarly waits for confirmed
  same-account verification and update.
- Optional reminder visibility is stored locally per UID, with a profile toggle
  to restore it. The server must first approve demo deferral; this setting
  cannot bypass mandatory first-login or server authorization checks.
- Phone recovery verifies an already linked number and correct account before
  updating a password. It reports unavailable native SMS flows instead of
  claiming recovery; real SMS/email/Google and school SSO require environment
  and device acceptance with authorized test accounts.

## Validation

Run `npm --prefix functions test`, `flutter analyze`, and `flutter test`.
The integration workflow runs backend, Flutter and emulator validation for
this feature. Load drills remain on dev and are not repeated on this
form-specific feature branch. Emulator smoke tests use synthetic accounts only.

On Windows/Android with the private emulator: test both themes, narrow view
and keyboard, password visibility, wrong/mismatched/short password, stale login
and reauthentication, correct change and subsequent login, reminder deferral
and restoration, school selection, inline recovery states, and student vs
lecturer/admin/representative access. Keep the private bundle outside Git.
