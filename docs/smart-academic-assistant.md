# Academic assistant (development)

- Separate, read-only Flutter service and page for active student or lecturer workspaces. Student answers describe only their own account; lecturer answers are aggregates of assigned classes, not personal attendance or student names.
- Select an academic term supplied by existing authorized analytics and optionally an exact course/section. Supported questions: absences, excused absences, lateness, attendance, rate, today's/this week's schedule. The answer states scope and term/date.
- Uses existing authenticated attendance analytics and timetable APIs, with account/scope verification, sequential bounded report pagination and no incomplete figures presented as final. Unknown questions ask for a supported question. Pending or unrecorded results are not absences; held or cancelled lessons are not confirmed schedule.
- No external LLM, credential use beyond the existing authenticated client, automatic permissions, record writes, new backend collections or saved question history. Unsupported roles and broader natural language are not implemented in this first version.
- School administration and platform administration retain existing authorized analytics dashboards. No production deployment or billing.
