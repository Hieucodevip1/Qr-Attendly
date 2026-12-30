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

## Remaining V2 fidelity work
- School representative and system administrator: detailed dashboards (live attendance monitoring, scope-aware metrics, audit views) and pixel-level refinements. Current sections route to existing authorized pages.
- Student/lecturer: additional class workflow details, cross-school class directory (the current version is scoped to the selected school), and pixel-level refinements against the prototype. QR camera/expiry and physical-device legibility still require actual-device acceptance.
- Prototype-only features (personal QR, timer, random grouping, device/security settings) must be implemented and authorized separately before showing real actions. No fake metrics or mock actions in the app.
- Validate both themes, Vietnamese/English, small Android screens, Windows layout, and all roles with the existing private K46 emulator fixture. Use only synthetic material for CI. Do not publish private demo data.

Git flow: feature branch from dev; no changes to main. Merge into dev only after CI and device acceptance.
