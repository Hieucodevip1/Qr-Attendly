# V2 visual fidelity — implementation checkpoint 1

Source of truth: [owner-approved Design Studio V2](https://qr-attendly-design-studio-v2.willedseahorse128.chatgpt.site/) and logo option 02. This is the Flutter app, not a new prototype. Do not simplify the agreed screens into generic cards or replace live data with prototype values.

## Shared system

`lib/config/v2_design.dart` owns the palette, spacing, typography, radii and breakpoints-related metrics; `theme.dart` applies them to Material controls. `V2Components.dart` supplies panels, icon boxes, badges, tabs, heading, info rows and honest empty/error states. AuthPalette is a compatibility adapter, not an independent palette. Use the final V2 CSS overrides (light background #F1F5FA, ink #13263D, muted #54657A; default type 15 logical px), not the earlier base app rules. Legacy color aliases are retained for old routes until their migration can be verified. The app includes Inter Regular and Bold under OFL; other weights are matched to those weights. Dark accents and touch target minima prioritize readability and usability; they are not claimed to be pixel-identical to the web prototype.

## Complete design inventory

There are 47 distinct design IDs, some with multiple role variants. **None is yet marked accepted** by this patch. A = route-specific implementation work in this checkpoint; T = shared theme/components only or still requires dedicated route work. A is not a pass. Test on actual Flutter routes and each applicable role before acceptance.

| ID | Status | Next visual/functional check |
|---|:---:|---|
| welcome | T | Branding, QIRI, entry CTA, safe areas |
| account-type | T | Both entry choices and navigation |
| school-login | T | School picker/loading/error/select and credentials |
| personal-login | T | Email, password, recovery and alternate entry |
| register | T | All actual inputs and validation |
| recover | T | Email/phone recovery and success/error |
| home | A | Student and lecturer: scope, greeting, next lesson, shortcuts, tab bar; school and platform home still need dedicated review |
| schedule | A | Day/week/month, date, term, overlapping lessons and time zone |
| exams | A | School and independent timetable/exam switch, filters, refresh, empty/error; admin editor still needs review |
| scan | T | Camera, permissions, valid/invalid/expired QR, confirmation |
| attendance | A | Actual counts, reports, course cards, incomplete data |
| class-list | T | Search, term and class routing |
| class-detail | T | Course/lesson details and real roster actions |
| teacher-qr | T | Dynamic QR, GPS/radius, open/close, errors |
| roster | T | Status filters, counts, manual edit/reason/history |
| cancel-class | T | Select, reason, confirm, server outcome |
| makeup | T | Date/time, room, conflict and submission |
| import | T | Import, validation, review, confirm/cancel |
| personal-classes | T | Create/join/import and manage independent classes |
| notifications | A | Unread/all, categories, retry, empty, tap, mark read |
| qiri | A | Chat history, prompt chips, filters, send, privacy and real errors |
| qiri-settings | T | Floating shortcut settings and persistence |
| profile | A | Identity card, menu groups, school switch and actions |
| personal-info | A | Read-only official profile, contact edit sheet, save/retry |
| my-schools | A | Actual membership cards, choose/join/create, scope |
| settings | T | Distinct subpages and every real action |
| security | A | Verification status, recovery and linked credentials; further visual review needed |
| password | T | Current/new/confirm and server validation |
| notification-settings | T | Each toggle, reminder sound and permissions |
| appearance | T | Language, theme and responsive settings |
| support | T | Help, feedback and contact links |
| school-people | T | Directory/search/roles/status and actions |
| school-classes | T | Course and group list, details, edit/import |
| school-sync | T | Connector status and actual sync workflow |
| school-audit | T | Audit filters, pagination and records |
| school-report | T | Verified report data/filter/export capabilities |
| admin-schools | T | Catalogue, statuses, search and approval |
| admin-services | T | Live/synthetic QA status truthfully labeled |
| admin-accounts | T | Directory and controlled account actions |
| admin-audit | T | Actual audit records, filters and pagination |
| utilities | A | Grouped real tools; retain only supported actions and test individually |
| school-manage | T | School role navigation and all groups |
| school-attendance | T | Session monitor/status and detailed records |
| admin-system | T | Service, sync, logs and scope |
| user-qr | T | Review actual identity/membership QR capability; never fake a check-in QR |
| states | A | Cross-cutting loading, empty, error and permission-denied; continue migration across every live route |
| account-manage | T | Account info, copy IDs, sign out, deletion, supported cache behavior |

## Acceptance gate (every route)

- Show design and running Flutter route side by side at the same logical viewport, with the same locale, theme, font scale, and relevant data state. Inspect text, spacing, control size, icon, hierarchy, surface, navigation and all dialogs/sheets, not only the main screenshot.
- Exercise every visible action with the proper role and scope. Confirm action/navigation, successful result, server rejection, busy and disabled states, confirmation/cancel, and keyboard/back where applicable. No fake button handlers or invented metrics.
- Check at least 320×700, 390×844 and desktop; light and dark; larger text and keyboard/safe-area. Test Android camera and GPS on a physical device.
- CI must run Flutter analyze and widget tests and preserve actual Flutter review artifacts. Synthetic fixtures are acceptable for isolated tests, but are not device acceptance. This branch does not build an APK or deploy. No production credentials or private demo bundle in the commit.
- Do not merge to dev until review findings and regressions are resolved. Do not declare all 47 accepted from CI success alone.
