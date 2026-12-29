# Academic term context (QIRI and attendance analytics)

## Contract and behavior

- The school/role membership and each canonical assigned occurrence remain
  checked by the API transaction. The catalog retains the exact term identity
  (academicYear, semester, legacyYear). It adds a separate termWindows array
  and server-local today. Independent classes and eligible fixed demo terms
  use configured boundaries; ordinary schools use the observed range of
  authorized timetable lessons, not a fabricated official semester calendar.
- 150-occurrence catalog pages can naturally contain the same term. The shared
  Flutter accumulator merges date ranges, checks version, source, time zone,
  server date, repeated cursors and contradictory configured metadata. Legacy
  clients can still read the identity-only terms array. New continuation
  requests pin the version; an invalid cursor or changed version must reload.
- QIRI and analytics select the unique current range when known; if there is no
  current range, prefer the most recently ended term or the next future one.
  Explicit user selections are retained while valid. Overlapping, incomplete
  or missing dates are labeled rather than claimed as a known current term.
  "Previous term" is automatically resolved only with a unique current
  range and a known unambiguous earlier non-overlapping range; otherwise the
  user selects the exact term.
- QIRI scans up to 12 catalog pages per batch (1800 occurrences), with a
  continue-history action. School representatives keep one page per batch to
  avoid unbounded school-wide scans. No persistent cross-user cache or new
  Firestore index/backfill is introduced: a materialized scope/term index
  can be added later when all timetable writers and membership invalidation
  are coordinated. This preserves safe authorization today.
- QIRI reads the same report pages as attendance statistics, pins the
  selected catalog version, and can scan up to 200 pages (3200 student or
  800 lecturer occurrences); it displays progress and permits cancellation.
  Beyond that bound, it does not guess; the existing statistics page offers
  incremental continuation. No attendance data is written. Report pages are
  not a cross-page frozen snapshot of live attendance edits.
- No configured source, no assigned terms, invalid scope/version, no
  finalized result, and an actual zero count are distinct states. Today/this
  week is calculated using server time and the current calendar/academic
  week, not a stale selected dashboard week.
- No real school credentials or private demo bundles are committed. Feature
  CI runs backend and Flutter integration; full capacity and Android QA
  continue on dev. Physical acceptance still requires Windows/Android.

## Acceptance

Run npm --prefix functions test, flutter analyze --no-fatal-infos, flutter test.
Synthetic coverage includes >150 occurrences over multiple pages, repeated
term IDs across page boundaries, version/cursor/scope rejection, configured
fixed dates, old/current/future and overlapping periods, long 172-occurrence
student and lecturer reports, missing results and cancellation.

On a local private demo, select QIRI and Statistics with the same assigned
account and term: verify both agree when all pages complete, the previous
term selection stays correct, no-result terms are distinguished from zeros,
and scope changes/permission revocations do not show an old answer.
