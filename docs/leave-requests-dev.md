# Leave requests MVP

Branch `feature/leave-requests`, based on `feature/attendance-records`. Local emulator only. No cloud deployment.

- Student: select a scheduled lesson from the account/home leave menu or lesson detail. Write a reason (5–500 characters). Track pending, approved, rejected or withdrawn state, submit and review times, and review note.
- Assigned lecturer: open the attendance hub or lesson detail to review leave requests. Weekly pending counts and per-lesson status filters are available. Approval note optional; rejection reason requires 3–200 characters.
- One request per student per lesson. A pending request may be withdrawn but not resubmitted in this MVP. Reviewed requests are terminal. Contact the lecturer for exceptional corrections.
- Default submission deadline is 24 hours after the scheduled end, to permit emergencies. Set the trusted school configuration `schools/{schoolId}/api_config/leave.postLessonRequestHours` to 0–72 to change that window. The app displays the deadline. Review may occur later.
- A transaction checks active school membership, canonical lesson assignment and current state. Student identity and reviewer are derived from the authenticated token, not the client. Transition and immutable history event commit together. Direct Firestore writes are denied by existing default-deny rules.
- Storage: `schools/{schoolId}/leave_requests/{lessonId}/students/{uid}`, history `history/{revision}`.
- Approved leave appears as an excused result on the existing attendance read endpoints when there is no valid QR check-in or manual correction. Original QR records and manual correction history are never overwritten. If an actual check-in exists, its on-time/late result wins; an explicit manual correction always wins. Excused lessons are excluded from the default weekly rate.
- Attachment upload is deferred until Firebase Storage policy, per-school access rules and retention are configured. No dummy upload button or public attachment link. Push notifications for reviewed requests are deferred until the notifications branch. Results are available after refresh.
- Week list has the existing 50-lesson limit; per-lesson requests limited to the 120-person roster. For large deployments use materialized pending counters/pagination.

## Local verification
`flutter test --no-pub` and `npm --prefix functions test`; restart the emulators and run the demo using the existing seed script. Camera is not needed for this branch.

1. Sign in as `student.demo@example.test`, open leave menu, choose current Software Engineering, enter reason and submit.
2. In another Chrome profile or port, sign in as `lecturer.demo@example.test`, open Attendance → Leave requests, select the lesson, review the reason and approve.
3. Refresh student leave and Attendance. Verify approved and excused; if the student had already checked in or the lecturer manually corrected attendance, confirm the original priority is kept.
4. Submit for a second scheduled lesson, reject with a reason and confirm rejection shown. Test withdrawal of a pending request using a fresh emulator or a separate scheduled lesson.
5. Ensure wrong role/tenant and repeated review are refused.
