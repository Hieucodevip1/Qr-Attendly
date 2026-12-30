# QR Attendly — V2 approved visual baseline

Approved prototype (do not overwrite):
- V1 archive: https://qr-attendly-design-studio.willedseahorse128.chatgpt.site/
- V2 approved: https://qr-attendly-design-studio-v2.willedseahorse128.chatgpt.site/
- Logo: **02**, white four-corner scan mark + mint check on cobalt; same asset for in-app brand, launcher and splash.

## Scope of this feature
1. Shared V2 light/dark surface and typography colors; preserve legacy color-scheme contracts.
2. Student and lecturer brand toolbar, school switch, avatar, flat five-item navigation, real next-class preview, task shortcuts, grouped utilities and settings entry points.
3. Timetable day, week and month views. Week list on mobile and grid on wide displays; month selects an actual date/week with the existing API, rather than inventing schedule markers. Conflict rows and attendance guards are unchanged.
4. Separate five-destination management workspaces for server-verified platform administrators and school representatives, linked to the existing authorized tools.
5. Packaged logo for Android, iOS, web and Windows; no Firebase changes.

## Phase 2: detail screens
- Student/lecturer statistics as an embedded semester report: four real attendance counters, state-aware progress, course search, warning filter, and separate weekly history.
- Lecturer class directory uses the authorized current-school semester analytics groups. The report is bounded and paginated, and incomplete results are labeled; course sections are never combined across schools. Details show the authorized roster and a link to choose a real scheduled lesson for attendance (not a QR bypass).
- Profile menus group account, security, preferences and support. Official profiles remain read-only. Notification inbox and settings are separate routes with the same scoped service. Existing combined routes still work.
- Management workspaces share the metrics and profile/security components; remaining live and audit detail is a separate phase.
- No changes to authentication rules, private demo data, backend routes or production Firebase.

## Phase 3: QR attendance and lesson roster
- Lecturer: authorized lesson context, session configuration, prominent dynamic QR with server-derived MM:SS countdown and automatic rotation, manual refresh of the current code, close session and roster access. Expired codes are hidden, not redrawn from cached or fabricated tokens.
- The checked-in count is present + late for the whole lesson, not a per-round count. Fetch the existing authorized roster once per active round and explicitly refresh counts on request or on return from the roster. Display update time, unavailable as “—”, and discard counts on scope or session change. QR status polling remains unchanged and does not fetch the roster on each rotation.
- Student: responsive dark camera frame, separate location-permission status (not GPS verification), progress/error states and confirmed receipt from the server. Native camera/location refusal, lifecycle cancellation, duplicate submission, lesson and account checks remain unchanged. Demo paste and synthetic position remain restricted to local emulator builds.
- Roster: four real metrics, status filters, search, lazy list rendering; manual corrections and audit trail retain the existing permission and revision checks.
- No API contract, production Firebase or private demo data changes.

## Phase 4: school representative
- V2 academic-data shortcut grid: members, course directory, whole-school daily timetable, examinations, import and synchronization. Oversight retains review, audit, announcements and reports.
- Daily monitoring uses the school's time zone and canonical timetable. At most 15 lessons per request, with their current QR lock states; list cards never return QR payloads, GPS, student identities or per-student evidence. Cancelled lessons remain visible separately. A school-scoped aggregate count (present + late vs enrolled) loads only when requested, and a calendar date is available in the timetable (within one year of today). The four state metrics are for loaded lessons, not extrapolated school-wide counts. Refresh is explicit; no background polling.
- Semester course directory reads up to 100 canonical timetable occurrences per request with grouping by explicit course and section. No speculative faculty, unique enrollment or “active now” status; show lesson/cancellation counts and label incomplete pages. Term catalog and paging are versioned.
- Membership role/search filters act on loaded data, audit filters separate cancellation/makeup, integration status cards display real API metrics. Revoked/failed reads clear stale sensitive data.
- New backend actions: analytics/school-day, analytics/school-day-detail, analytics/school-classes. They require the existing school-admin authorization plus repository grant recheck. No writes, permission relaxation, production Firebase deployment or private K46 seed changes.
- Remaining design differences: whole-school timetable is paginated by selected day rather than a full weekly grid; faculty filter and distinct enrollment count need an authoritative faculty/course roster source. No invented data.

## Phase 5: platform administrator
- V2 overview, school directory, accounts and operations are embedded in the management navigation; quick links to school requests, membership requests, audit, analytics and the portal assistant are retained.
- Overview shows real registered-school counts, user profile documents (not an Auth-user total), current REST round-trip time, bounded deletion queue and 30-day aggregate activity. Missing telemetry is shown as unavailable. No illustrative uptime, p95, success-rate or historical trend numbers ship.
- Directory reads 25 schools per request with existing integration telemetry, not connector credentials. Unknown sync state is not treated as configured. Filters apply to loaded pages. Account listing can request bounded verified role enrichment (20 Auth accounts, at most eight grants per collection displayed); exact UID lookup is separate from local search.
- Audit reads 25 recorded account actions or reviewed school-registration decisions per page. It does not claim to be a complete immutable log of all system activity. Integration status is the latest observed snapshot, not historical audit.
- New GET routes under /v1/admin/directory are read-only and recheck the platform-admin grant and account status. School admins and ordinary users cannot access them. A collection-group single-field index on reviewedAt is required for production audit queries; no deployment or real-data seed performed.
- CI validates synthetic data only. Android/Windows visual acceptance remains separate.

## Phase 6 follow-up: entry screens (device feedback)
- Separate flat V2 authentication surface, rather than the earlier rounded card shell: stacked approved logo, heading, language controls, labeled outlined fields and buttons. Common/legacy login and signup, welcome, school account login and phone recovery use this entry surface; signed-in management screens retain their own layouts.
- Returning Account V2 users can choose school, personal or registration directly. No forced re-onboarding or automatic routing.
- School catalogue loading, empty and network-error states retain the heading and retry action. Local demo failure includes the emulator connection hint. No fake schools, authentication bypass, changes to data or Firebase.
- Preserve verified email/phone, school SSO, Google platform support, temporary demo restrictions and actual registration fields rather than implementing simulated prototype operations.
- Added tests for flat rendering at narrow width in both themes and retry on a failed school catalogue. Physical comparison and APK acceptance still required.

## Remaining V2 fidelity work
- System administrator: authoritative historical telemetry, additional audited operational controls and physical-device visual QA. School representative: weekly grid, authoritative faculty mapping and visual device QA.
- Student/lecturer: additional class workflow details, cross-school class directory (the current version is scoped to the selected school), and pixel-level refinements against the prototype. QR camera/expiry and physical-device legibility still require actual-device acceptance.
- Prototype-only features (personal QR, timer, random grouping, device/security settings) must be implemented and authorized separately before showing real actions. No fake metrics or mock actions in the app.
- Validate both themes, Vietnamese/English, small Android screens, Windows layout, and all roles with the existing private K46 emulator fixture. Use only synthetic material for CI. Do not publish private demo data.

Git flow: feature branch from dev; no changes to main. Merge into dev only after CI and device acceptance.

### V2 authentication fidelity correction (device feedback, build #88)

- Use the same signed-out entry route on physical Android demo and normal V2; restore authenticated sessions as before.
- Match the approved studio entry proportions, compact controls, white/dark surfaces, labels, hints, centered form layout and QIRI robot illustration; keep logo 02 as the approved production mark.
- Show the QIRI introduction before the three account choices on first launch; return users reach account choice directly. Separate the personal and school routes.
- Keep Google visible but disabled with an explanation in the isolated Android demo. The recovery screen selects email reset links or the existing verified-phone flow; no mock SMS or credentials. Registrar name is saved to Firebase Auth where supported and may be completed later in the profile.
- Local demo may preselect its sole supported school from the actual catalogue; when multiple schools are listed, selection remains explicit.
- Run entry-flow tests using strict Account V2 and local demo flags. Visual comparison on a real device is still required before merging.
- Auth review PNGs are rendered from actual Flutter widgets at 390 × 844 logical pixels with a CI system font, never from the mock-up or private account data. The preview branch uploads them without compiling APK or web bundles until the device review is approved; Android system typography and status/navigation bars may differ.
