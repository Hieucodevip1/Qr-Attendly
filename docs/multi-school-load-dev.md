# Multi-school load and isolation validation (development only)

The previous single-class drill covered 120 students, at most 24 concurrent
logical operations. This independent drill exercises simultaneous classes
across multiple schools and retains that earlier regression job unchanged.

## Safe, reproducible CI profile

| Profile item | Default CI value |
| --- | ---: |
| Schools | 3 |
| Classes per school | 2 |
| Students per class | 60 |
| Total live classes | 6 |
| Total distinct students | 360 |
| Individual class lecturers | 6 |
| Additional shared multi-school lecturer | 1 |
| Maximum in-flight logical work | 30 |

Node 22, Java 21 and Firebase CLI 14.27.0, repository root:

```sh
npm --prefix functions ci
npm --prefix functions test
GCLOUD_PROJECT=demo-qr-attendly QR_PERF_TIMING=1 \
  QR_MULTI_SCHOOLS=3 QR_MULTI_CLASSES=2 QR_MULTI_STUDENTS=60 QR_MULTI_CONCURRENCY=30 \
  firebase emulators:exec --project demo-qr-attendly \
  --config firebase.account-v2-dev.json --only auth,firestore,functions \
  "npm --prefix functions run test:multi-school"
```

Optional local profile options: 2–5 schools, 1–2 live classes per school,
30/60/120 students per class, 1–36 concurrent logical operations, **at most
600 total students**. These are safety bounds, not tested capacity promises.
For a quick local debug use two schools, one class each, 30 students each
and concurrency 8. Only the default CI profile is a release gate.

The test refuses a non-demo project, a non-loopback host, a different port
or an emulator with any Firestore root collections or Auth accounts. Start a
fresh emulator without importing any snapshot. No real users, school
credentials, FCM, SMS, data imports, remote base URL, or production deployment
are involved. No private demo should be copied into this test environment.

## Scenario and correctness gates

- Create synthetic Auth actors and canonical per-school membership/lesson
  data. Reuse live lesson IDs between schools while assigning distinct
  classes and users. A single additional lecturer has non-overlapping
  lessons at every school and is authorized at each.
- Open six live QR rounds through the actual Functions API using the real
  Admin SDK/Firestore emulator. Confirm duplicates fail without extra
  rounds or duplicate notifications. One student in each class has exactly
  one canonical timing record, occupied installation and inbox event.
- Ramp then peak across all classes via deterministic interleaving.
  For the default profile, the first two waves cover 120 students each,
  at up to 18 and 30 concurrent logical operations respectively.
- While one synthetic school is administratively suspended, require its
  check-in, schedule and inbox to fail closed. Other schools must complete
  80 remaining check-ins and two schedule probes; the shared lecturer
  must see a partial consolidated schedule containing only the two healthy
  schools. Restore the school, complete the remaining 40 check-ins, and
  verify the shared schedule contains all three schools again. This tests
  **tenant-level unavailability**, not failure of the shared Auth, Functions
  or Firestore infrastructure. Earlier worker-injected failure tests still
  run independently.
- Test cross-school schedule, inbox, lecturer roster, QR and direct
  Firestore membership/attendance access; reject scanning the wrong class
  even within a valid school membership. Verify own direct membership access
  works, and each lesson/round's roster belongs exactly to that class.
- Read schedule and notification inbox for all students, compare contents
  against the exact canonical roster, close all six rounds, reject subsequent
  scans, verify per-class and per-school stored records, installations,
  inbox events and lecturer roster sets. No raw GPS or raw installation IDs.
- Genuine rotating QR tokens are refreshed by the authorized lecturer
  endpoint, single-flight per class. Only explicit QR_EXPIRED is retried
  (maximum four attempts); no transport error, HTTP 5xx or unexpected
  business failure is retried or counted as successful. No security rule,
  QR TTL, radius, roster limit or runtime capacity setting is relaxed.

## Reports

The job publishes `qr-multi-school-report` (7-day artifact retention with log
summary), with configuration, result, actual observed peak in-flight logical
and HTTP work, number of schools active during each stage, stage wall duration
and throughput, status counts, p50/p95/p99/max HTTP and logical operation
latency, plus opt-in emulator phase durations (auth, access, repository,
handler and outside-handler). All performance summaries are both aggregate
and per-school. Full student check-in duration includes refresh/retries;
per-HTTP p95 may include expected QR expiry responses. Percentiles are
not additive. No actual user identities, QR contents or credential values
are included.

An expected 403/404/409 denial is distinguished from unexpected errors.
Pass requires complete canonical reconciliation; throughput/latency are
measured, not held to an invented production SLA. The default profile is not
360 requests at exactly the same instant. At most 30 bounded logical work
items and HTTP requests are in flight, with observed overlap reported.
The emulator's cold start, local runtime queuing, concurrency, quotas and
latency differ from production. Before changing live resource settings,
establish a dedicated staging project with synthetic data, cost/quotas and
realistic target SLOs, then test larger multi-school traffic and fault
recovery there. This job does not deploy a staging or production system.
