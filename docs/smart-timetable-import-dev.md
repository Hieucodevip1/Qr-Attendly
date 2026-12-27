# Smart independent timetable import

A verified account can preview and publish its own independent teaching classes from Account Workspace, or add occurrences from an existing independent class. The server groups by school label, academic year, semester, course and section; school labels are unverified, not official memberships.

CSV/TSV (UTF-8), XLSX first visible worksheet using the template, or copied text in the existing supported printed timetable layout (including QNU-style rows). Formulas are not supported. PDF binary files, image scans and OCR are not supported. Confirm the semester start Monday, total weeks, and teaching-period clock times before conversion.

Header:
```csv
schoolName,academicYear,semester,courseCode,sectionCode,title,termStart,termWeeks,firstDate,startTime,endTime,room,repeats,interval
Example University,2026-2027,2,STAT101,STAT01,Statistics,2027-01-04,15,2027-01-07,08:00,10:00,A101,15,1
Example University,2026-2027,2,STAT101,STAT01,Statistics,2027-01-04,15,2027-01-08,13:00,15:00,B203,15,1
```

Dates use YYYY-MM-DD, times HH:mm in Vietnam (UTC+7); interval 1 or 2 weeks. Maximum 10 groups, 60 input rows, 180 occurrences, 150 per class, 400 writes per transaction. Large enrolled classes may require smaller batches. Preview binds the exact normalized plan and roster, publishing is transactional and retry-safe. Existing occurrences and attendance are never overwritten. Past new occurrences are skipped. Existing matching classes receive only new future occurrences with student projections. Invitations are previewed before class confirmation, distinct from attendance QR.

Run backend tests with `cd functions && npm test`. Flutter build/device validation requires Flutter SDK.
