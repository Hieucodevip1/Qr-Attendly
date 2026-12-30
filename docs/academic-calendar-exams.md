# Date navigation and exam calendar

Date selection navigates the school-local timetable by civil calendar dates,
including across a year boundary. Independent and personal-demo terms use
zero-based offsets internally, 1-based weeks in the interface. Relative school
views retain the existing ±12-week API bounds.

Exam calendar is separate from ordinary timetable and attendance. It never
invents exams from lesson times. Representatives select a verified course
section by teaching week, enter the exam time/location/mode, preview the
canonical roster count, then confirm publication. Published exams can be
updated or cancelled with version checks and a durable server-side audit.
Student/lecturer lists require active membership plus the original published
roster and current canonical assignment; changes/cancellations are labeled.
Students and lecturers cannot edit exams and platform administrators cannot
read individual school exam rosters by virtue of their platform role.

The list is paginated, and Firestore collection access is server-only. The
preview fingerprint is tied to roster, class, date and version; a changed
roster requires preview again. If a student enrolls after publication, the
school representative needs to republish the exam to refresh its audience.
If the canonical lesson becomes unavailable, ordinary users fail closed;
the representative may select a current source lesson of the same section.
An external school-specific exam API still requires the school's documented
contract and access; actual official exam data is supplied by the school.
A separate data-entry branch adds CSV/TSV preview and personal entries.
