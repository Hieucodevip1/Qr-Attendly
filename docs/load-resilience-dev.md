# Load and resilience validation — development only

## Run safely

This drill uses actual local Firebase Auth, Functions and Firestore emulators
with the strict Account V2 security policy. It creates only synthetic accounts,
schools, tokens and lessons. It refuses non-loopback hosts, a non-demo project,
or an emulator containing existing accounts or schools, including any private
K46 demo. Do not run against production. No real FCM, school API calls, OTP,
billing project credentials or real roster are needed.

From the repository root (Node 22, Java 21, Firebase CLI 14.27.0):

```sh
npm --prefix functions ci
npm --prefix functions test
QR_LOAD_STUDENTS=120 QR_LOAD_CONCURRENCY=24 \
  firebase emulators:exec --project demo-qr-attendly --config firebase.account-v2-dev.json --only auth,firestore,functions "node functions/test/load-resilience-emulator.cjs"
```

PowerShell:

```powershell
$env:QR_LOAD_STUDENTS = "120"
$env:QR_LOAD_CONCURRENCY = "24"
firebase emulators:exec --project demo-qr-attendly --config firebase.account-v2-dev.json --only auth,firestore,functions "node functions/test/load-resilience-emulator.cjs"
```

Stop other emulator sessions first and do not import an existing snapshot.
The permitted synthetic roster sizes are 30, 60 and 120; concurrency is
bounded to 1–30, with the CI profile set to 120 and a maximum of 24 in-flight
student operations. The load tool deliberately has no remote server URL.
Use the smaller rosters for local debugging, not as a substitute for the
full CI profile. All traffic targets loopback only.

## What is verified

- Real Auth emulator provisioning and login, with a bounded pool.
- Two concurrent attempts to open the same lesson: exactly one round,
  one lock and one durable inbox item per assigned active student.
- Competing check-ins by the same account: exactly one record and idempotent
  responses on replay. Two accounts sharing one installation cannot both
  claim it; the denied account can check in with its own installation.
- Unique assigned students check in in waves (at most 8, 16, 24 in flight;
  reduced by the configured cap), followed by concurrent schedule/inbox reads.
- Current, server-issued 20-second QR codes are used throughout. Only an
  explicit QR_EXPIRED business response is retried, with bounded attempts.
  Unexpected network, HTTP 5xx or other policy failures fail the test.
- Unauthorized access and check-in after session closure are rejected.
  Final reconciliation checks the authoritative records, installation
  ownership and lecturer roster, with no raw student GPS or installation ID.
- Notification provider failure is injected into the actual delivery worker:
  another installation still receives the synthetic delivery, the inbox
  survives, the worker reports degraded and a claimed event is not resent.
- One school API feed fails through an injected transport, another school
  imports successfully, retry backoff prevents hammering the failed feed,
  and a simulated recovery resumes from the persisted cursor.
- Other authorized school reads continue while these drills run. Additional
  unit tests exercise the shared authorization dependency failing closed,
  isolated request errors and unsuccessful invalid-token cleanup.

## Changes made for load and fault isolation

The attendance/lesson-change recipient lookup batches membership and account
control reads within the existing Firestore transaction. Maximum roster
size 120, authorization, canonical assignments and transaction atomicity
are unchanged. This replaces up to 240 separate document RPCs with one
ordered batch read, not fewer billable document reads in production.

Failed invalid-device cleanup is best-effort; it no longer aborts push
fan-out or erases the durable event. A later event may retry invalid-token
cleanup. Ambiguous FCM delivery itself is not automatically retried, to avoid
duplicate visible notifications. The inbox remains the source of truth.

## Metrics and release limits

The GitHub Actions job stores a synthetic JSON report (artifact retention
7 days) and prints it in the log. Per HTTP operation it reports counts, status
distribution, p50/p95/p99/max duration; per logical stage it reports wall
duration and logical operations/second. Logical operations/second are not
HTTP requests/second; a student operation can make several HTTP requests.
The report distinguishes expected QR/device/open conflicts from unexpected
failures. Success requires correct records and no unexpected errors, rather
than an invented SLA. The tool imposes a 35-second HTTP request deadline.

Do not interpret emulator latencies as cloud production capacity. No actual
FCM/SMS delivery, real device behavior, production Firestore quotas, production
function autoscaling, cold-start behavior at all regions, or infrastructure SLA
is certified by this drill. The API uses a shared Functions entrypoint and
Firebase Auth/Firestore; an outage of those common dependencies can affect
many features. Worker/tenant fault isolation does not mean every application
function is a separate independently deployed service.

Next steps: establish production-like staging budgets/targets with school
operators, measure realistic simultaneous lecture openings and much larger
multi-school populations using synthetic data, add rate-limit/backpressure
and recovery policies as measurements warrant, and perform real backup/restore
and Android/iOS permission/notification tests before any release.
