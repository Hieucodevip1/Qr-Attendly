# Timetable document import

Independent lecturers can select a PDF/JPG/PNG on Android, review locally recognized text, set explicit term dates and period hours, then use the existing server preview and publish. On other platforms, paste text copied from the original. The native bundled OCR model handles Latin-script text, not every layout or Vietnamese diacritic perfectly. The source file stays on-device; only reviewed structured data is submitted. The reader processes at most 8 MiB / eight pages, bounds image raster sizes and deletes its temporary PDF. The operating system/file picker may retain its own local cache.

The strict document path accepts explicit date ranges or week ranges, including odd/even week ranges. It never guesses missing weeks, missing rooms or period hours. Review repeated weeks, holidays and single-period exceptions before continuing. For irregular occurrence dates, use separate rows. A printed course without a schedule must be excluded explicitly; it is not invented. For example, the QNU demo's 10th period ending at 17:30 differs from the existing configurable default grid: confirm the applicable period table rather than silently shift a lesson.

School representatives can choose one section with confirmed lecturer and student UIDs from the existing school roster, then select a bounded week range. The server still validates membership, conflicts, and batch write limits. This does not provision accounts, scrape school portals, automatically link names/identifiers, or change the original school API. School spreadsheet import accepts the extended XLSX template with explicit ISO-8601 timestamps stored as text. Formulas and oversized/unsupported workbooks are rejected. Existing CSV/TSV and independent XLSX paths remain.

Device OCR requires an Android build and manual testing with real documents, including blurred photographs, rotated pages and Vietnamese text. No production credentials, outbound messages or new load tests are used.

Android CI pins Flutter 3.47.0. The wrapper uses Gradle 8.14.3, AGP 8.13.2 and Kotlin plugin 2.2.20 to meet that SDK’s minimum tooling requirements. Validate the Android build before integrating into dev; do not bypass dependency checks.

Use NDK 29.0.14206865 (stable r29) instead of the obsolete preview NDK; the CI runner already supplies it.
