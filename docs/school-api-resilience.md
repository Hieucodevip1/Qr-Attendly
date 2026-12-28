# School API resilience (feature branch)

## Inbound timetable
- The mobile app reads the authorized Firestore projections, not the school's API on demand. The existing five-minute scheduler imports incremental cursor events; no nightly full reconciliation is attempted because the v1 feed does not define a snapshot/version contract.
- Four independent connector slots; a finished slot immediately takes the next school. Per request default timeout 5 seconds, optionally 3–8 seconds in the operator secret. No redirects; bounded response size and page count.
- On failure, retain the last committed cursor and timetable. Exponential retry with per-school jitter and bounded Retry-After (429/503), max one hour. After three failures the circuit is open. The next eligible worker owns a half-open probe; success closes it. Even an administrator refresh request cannot bypass cooldown. Existing school account materialization jobs still run.
- School representatives see last successful sync, circuit state, next retry, pending receipts and review flags. The per-school calendar warns when imported data may be stale (failed sync, backlog, or last success more than 15 minutes ago). This is not a claim of offline authentication or Firestore availability.

## Outbound attendance (explicitly opt in)
The QR transaction stores the original receipt and one stable, server-only outbox event together; no school HTTP requests are on the QR path. Independent/manual schools are unaffected. A separate five-minute background worker sends at most 100 events per request and up to five successful full batches per school per invocation, four schools concurrently. Backlogs remain durable; actual throughput, queue age, delivery error rate and school rate limits must be measured before raising these limits.

This is an integration contract proposal, not a claim that any university provides this endpoint. Before activating a connector:
1. Verify the school controls the HTTPS endpoint, agree its schema, data processing authorization, audit/retention and idempotency guarantees. Use a limited credential from Secret Manager. Do not store credentials in Firestore or logs.
2. Add optional `attendance: {url, token, timeoutMs}` under that school's existing `QR_SCHOOL_API_CONFIG` entry. A malformed optional attendance config does not disable the timetable connector.
3. Create the server-only document `school_api_sync/{schoolId}/settings/attendance` with `enabled: true` **only** after testing the agreed endpoint and reviewing mappings. Setting false pauses new receipts and delivery; existing records remain. Feature is off by default. Removal of the outbound secret also stops delivery; do not leave an enabled setting with absent credentials.
4. Existing imported lesson IDs are hashes. New imports (or identical verified feed replays) store authoritative external ID mappings in `lesson_links`. Existing lessons without mappings require a verified migration/replay, never guessing the original ID. Check-ins remain valid locally; missing mappings produce a review record instead of sending an incorrect student/lesson identity.

POST JSON:
```json
{"version":1,"schoolId":"synthetic-school","events":[{"id":"<stable SHA-256>","schoolId":"synthetic-school","lessonId":"external-lesson-id","studentId":"official-student-id","status":"present","roundKind":"regular","recordedAt":"2027-01-07T01:00:00.000Z"}]}
```
The endpoint must return exact per-event acknowledgements:
```json
{"version":1,"schoolId":"synthetic-school","results":[{"eventId":"<same event ID>","status":"accepted"}]}
```
- `accepted` or `duplicate`: sent. `retry`: per-event backoff, review after ten explicit retry acknowledgements. `rejected`: operator review. Missing/duplicate/foreign acknowledgement IDs, timeout, malformed response, HTTP errors: keep pending, retry connector independently. A lost acknowledgement can cause a retransmission; the school must deduplicate durably by the stable event ID.
- Local records are the QR evidence; school acknowledgement is a separate state. Export does NOT represent final attendance, absence, corrections, leave approvals or manual attendance. Those require a separately agreed integration contract. No historical bulk export is enabled.
- Outbox, lesson links and settings are server-only under existing deny rules. No raw location, device ID, QR secret, password, Firebase UID or email is sent in the outbound payload. Outbox contains restricted academic evidence. Define retention/purge and reviewed re-drive before production; do not manually mark failed receipts as sent.

## Validation
- `npm --prefix functions test`: includes 20 simulated school connectors, breaker recovery, cache preservation, QR replay, missing mappings, bounded batches, partial and invalid acknowledgements, and cross-tenant isolation.
- CI includes localhost-only actual Firestore transaction tests (two simultaneous QR scans, persistent receipt, outbound failure while inbound succeeds, duplicate acknowledgement) and direct rules denials.
- Neither the CI nor emulator uses a real school endpoint, FCM, SMS, private student records or production credentials. No standby deployment is included.
