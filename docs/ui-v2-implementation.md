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

## Remaining V2 fidelity work
- School representative and system administrator: detailed dashboards (live attendance monitoring, scope-aware metrics, audit views) and pixel-level refinements. Current sections route to existing authorized pages.
- Student/lecturer: full class directory, attendance analytics/detail, profile/account management, notification settings, and pixel-level refinements against the prototype.
- Prototype-only features (personal QR, timer, random grouping, device/security settings) must be implemented and authorized separately before showing real actions. No fake metrics or mock actions in the app.
- Validate both themes, Vietnamese/English, small Android screens, Windows layout, and all roles with the existing private K46 emulator fixture. Use only synthetic material for CI. Do not publish private demo data.

Git flow: feature branch from dev; no changes to main. Merge into dev only after CI and device acceptance.
