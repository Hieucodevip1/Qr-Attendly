# Attendance scan permissions

Account V2 starts camera directly when the user enters attendance scan, including
supported local-demo devices. Android checks camera then location permission;
browser/iOS/macOS use the camera plugin's OS prompt and block barcode submission
until the location preflight completes. Permission is checked again when
needed rather than persisted as a Boolean. Denial closes the route; permanent
denial can open OS settings. No live GPS data is acquired by the app until
a valid QR is submitted. Browser permission APIs may only resolve their grants
at capture time. Each check-in obtains fresh coordinates; the backend retains
validation of signature, session/lesson, membership, radius, accuracy,
device deduplication and server time. No token, coordinates or secret logs.
The desktop-only synthetic QR paste is restricted to isolated local-demo builds;
Android uses a camera and synthetic location remains explicit opt-in.
Scanner is removed on submission, cancel, background or route coverage; the
server receipt is shown only after confirmation. No changes to legacy direct
Firestore attendance or production authorization. Lecturer status supports
pull-to-refresh and suspends background polling, preserving server QR timing.
Hardware permissions and camera availability still require real-device QA.
