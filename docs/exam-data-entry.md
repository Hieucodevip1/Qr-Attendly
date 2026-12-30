# Exam data entry

Representatives can import CSV/TSV in the official school exam calendar.
Use UTF-8, at most 100 records per batch, and these columns:

    examKey,lessonId,startAt,endAt,room,mode

`examKey` is a stable unique exam identifier for that school; `lessonId`
is the source `sessionId` from the school's confirmed timetable. The
representative may copy it from a selected source lesson in the manual
exam editor. Use ISO 8601 timestamps with an explicit offset and a mode of
`in_person`, `online` or `other`. Do not put identities/rosters in the file.
The server resolves all rows and recipient lists within the verified school
scope. Preview is write-free. A SHA-256 content/roster fingerprint is
rechecked on confirmation, and the batch is atomic. Replaying an unchanged
batch does not duplicate exams; use the manual editor to change a published
exam if its stable identifier is already in use.

Personal exam entries live separately under the authenticated owner's account.
The personal workspace and independent-class schedule offer a private
calendar with monthly navigation, create/edit/delete and explicit personal
source labeling. Those entries are not published to a school or class and
do not grant attendance rights. On global account deletion the existing
recursive user-data cleanup includes the personal exams subcollection.

No actual exam timetable is seeded for K46. An official external API adapter
requires the school's authenticated contract and field mapping.
