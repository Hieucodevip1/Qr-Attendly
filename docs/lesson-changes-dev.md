# Automatic lesson cancellation and makeup (Account V2)
 
Feature branch based on `feature/push-notifications`. No production deployment.
 
## Lecturer and student flow
 
Open the assigned lesson in the timetable and select **Báo nghỉ buổi học**. The reason (3–300 characters) is shared with the class and school representative. A cancelled lesson stays visible with its cancellation label; its QR actions, normal reminders and leave actions are disabled. Any already-open QR rounds with no recorded attendance are closed. An ended lesson, existing QR check-in, or any manual attendance correction prevents automatic cancellation. Previous leave records remain stored; cancelled lessons are excluded from the normal leave and attendance views, and the original does not count towards attendance totals.
 
Open the cancelled original lesson and select **Tạo lịch dạy bù**. Choose a school-local date/time, room, and reason. The server preserves the original class roster, course, lecturer and exact teaching duration. It checks the proposed interval against other active lessons in the same school (room, lecturer, each student). The time must be in the future, at or after the original end, and within 84 days of server time. An original has at most one non-cancelled makeup. To move a makeup, cancel it before attendance/evidence and create a new one from the original. All versions stay in the timetable/audit; the original link points to the currently scheduled makeup only.
 
Student inbox notices for cancellation and makeup are independent of ordinary reminder preferences and school reminder policy. Native push uses the existing generic FCM payload, OS permission and device sound setting. If delivery fails the durable inbox notice still exists. Already delivered OS notifications cannot be recalled; old pending reminders are skipped and hidden in inbox reads. App and backend need a coordinated release because older apps do not recognize the new notice types.
 
## School representative
 
Open school management → timetable management → **Nhật ký báo nghỉ và dạy bù**. The authenticated REST endpoint returns 50 newest events per page with the actor UID/name (when available), action timestamp, reason, session, room and original lesson for makeup. No approval or edit/delete of the audit is required or exposed. Platform admins without a school-specific grant are not automatically authorized to see a school's private audit.
 
## Data and transactions
 
* POST `/v1/schools/{schoolId}/lesson-changes/cancel` with `lessonId, reason`.
* POST `/v1/schools/{schoolId}/lesson-changes/makeup` with original `lessonId, reason, startAt` (ISO 8601 with offset), `room`.
* POST `/v1/schools/{schoolId}/lesson-changes/audit` with optional `cursor`; school-representative-only.
 
All changes use a single Firestore transaction per action. Active role, ownership and school status are rechecked. The canonical lesson, per-role projections, durable notices and append-only audit under `schools/{schoolId}/lesson_change_audit/{eventId}` commit together. No new direct client Firestore grant is needed. The shared schedule config serializes makeup creation and imports. Canonical lesson reads in attendance and reminder transactions protect against concurrent cancellation. The existing 120-student cap and 50-round inspection limit bound writes under 500.
 
## Verification
 
Run `npm --prefix functions test` and `flutter test` in a configured project environment. In the Firebase emulator use a seeded or imported future lesson, sign in as its lecturer, cancel it, verify it is cancelled for the student, then schedule a non-overlapping makeup. Verify rejected room/lecturer/student conflicts, unauthorized actor, old QR, existing attendance, duplicate makeup, cancellation of a makeup and rebooking, audit pagination, and unaffected neighboring lessons. Native FCM and permissions still require a physical device and real authorization; the emulator never sends FCM. No Firebase indexes beyond existing single-field collection queries are expected.
