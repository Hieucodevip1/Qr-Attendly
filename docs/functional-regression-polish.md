# Functional regression checklist

This change keeps the existing design system and finishes the interaction
details before the full UI redesign. It adds:

- QIRI intro fade, tap-to-continue, reduced-motion handling; account sessions
  still bypass first-run onboarding.
- Pinned chat composer, school/term/course scope chips, filters behind the
  header, confirmed clear-history, keyboard-aware layout; QIRI remains a
  deterministic read-only assistant.
- Exam shortcut on the timetable tab; exact school-defined academic year
  and term query (no system-wide assumption about semester count); month
  picker, pagination, membership and roster validation.
- Week grid sheet for fixed-term calendars; clickable date range, same
  civil-date handling across year boundaries.
- Gesture refresh for the account workspace, timetable and attendance; keep
  desktop and error actions. Account workspace deliberately revalidates
  identity and membership before exposing data.

## Required verification

- Flutter analyze and all widget/unit tests, strict Account V2 and builds.
- Backend unit tests, loopback HTTP and local Firebase four-role integration.
- Manual Android/Windows test: sign in with private local demo bundle,
  select school, open QIRI, ask and clear history, choose term/day/week,
  inspect exam list, pull to refresh, open/cancel QR permissions, verify
  both denied and granted flows on actual hardware.
- The school must supply actual exam data; this iteration supports manual
  verified section publication and does not synthesize exam entries.
  The follow-up exam-data-entry branch adds bulk CSV and private personal
  exams. A school-specific external adapter remains dependent on the
  school's actual exam API contract.
- No production deployment or changes to main or the UI backup.
