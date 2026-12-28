# Role workspace detail pass

Student and lecturer home surfaces prioritize the existing attendance action,
today's schedule, real attendance summary and the appropriate support tools.
Both home and navigation use the same route selection logic; archived terms
must not open a QR scanner from the shortcut. The timetable retains both
conflicting lessons and their existing warnings, and wraps weekday controls
when space or accessibility text size requires it.

Platform administrators see **system operations** and **accounts/schools**
as separate action groups. Representatives see an explicitly scoped header
for each verified school and separate people/class and communications/report
groups. The existing server-side grant checks, IDs, routes and action
permissions are not changed. No fabricated metrics or access grants are shown.

The profile separates editable contact details, verified school records
(read-only), self-reported affiliations and recovery controls. Detailed
profile and account-management lists have a readable maximum width.

Tests: student and lecturer dashboard navigation at two viewport sizes;
management-card components at 320px with 180% text scale and both themes.
These supplement existing integration tests, not physical-device or visual
acceptance. Legacy screens outside Account V2 retain their existing layout.
