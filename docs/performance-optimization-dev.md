# Attendance and timetable performance — development validation

## Baseline

The previous isolated synthetic drill passed for 120 students and at most 24
in-flight student operations. GitHub Actions run 52130891093, commit
`dc75938a9e595e3d054cf77982d146e2655645aa`, reported:

| HTTP operation | Requests | p50 (ms) | p95 (ms) | p99 (ms) |
| --- | ---: | ---: | ---: | ---: |
| Assigned check-in | 117 | 665.14 | 9655.40 | 9788.88 |
| Schedule read | 120 | 820.62 | 6477.51 | 6980.93 |
| Inbox read | 120 | 852.85 | 1179.78 | 1278.36 |

The second baseline run (52131302163, same commit on dev) recorded p95
check-in 10214.14 ms (including 8 QR-expired responses) and schedule
7703.73 ms. The first optimized run (52134594904) retained 120/120 reconciliation
and reported p95 check-in 7784.88 ms and schedule 5282.37 ms (about 19% lower
than the first baseline for each).

The one-locked-read trial (52135443215) passed correctness, but
check-in p95 was 8512.38 ms, schedule p95 6426.74 ms, and 15 QR-expired
responses required refresh. It added an extra billable round read per
check-in without demonstrating a latency improvement over the first
optimization; it was therefore **removed**, retaining diagnostic timing.
For successful trial check-ins the p95 handler/repository/outside-handler
durations were 1956.47/236.83/6011.17 ms respectively. These are separate
percentiles, not additive; outside-handler timing includes the emulator,
transport and other overhead, and is not a measure of production latency.

The 117 distinct check-ins exclude the three students exercised through the
same-account and shared-installation race cases. Final reconciliation was
120/120. This is a single emulator measurement, not a cloud SLA.

## Changes and invariants

- The school and membership HTTP authorization reads share one Admin SDK
  batch, preserving the membership-first decision and the independent-class
  owner checks. There is no authorization cache.
- Check-in previously made seven sequential document reads inside a read-write
  transaction. Now it makes two batch reads: account/school/membership/round,
  followed by the canonical lesson and the two unique attendance/device
  documents. Transactional authorization, archived term, canonical assignment,
  cancellation, QR freshness/signature, location, device uniqueness and atomic
  record/device creation remain enforced. A malformed or missing round fails
  closed. Batching does not reduce the number of billable document reads.
  The rejected locator trial is not used; there is no extra round read.
- QR status, timetable evidence and attendance result/history display use
  read-only transactions with no past readTime. Firestore defaults to strong
  consistency when no readTime is set; these reads do not hold read-write locks.
  Mutations (open, check-in, close and manual correction) still use read-write
  transactions. Account restrictions and independent-class scope are rechecked
  inside the evidence transactions.
- The student's authorization, policy and canonical lessons are batched.
  After discovering a lesson's rounds, the requested student's records,
  correction and leave evidence are fetched together (bounded to 240 refs per
  batch). No peer record, raw QR or location is returned. Roster queries retain
  their over-limit checks, with at most five simultaneous round queries.
- No client contract, Firebase rules, roster limit, QR TTL, deployment capacity,
  private demo data, or production project is changed.

Firestore read-only transaction reference:
https://docs.cloud.google.com/firestore/docs/reference/rest/v1/TransactionOptions

## Verification

Run the unchanged synthetic load profile in
[load-resilience-dev.md](load-resilience-dev.md), using a fresh emulator and
strict rules. Compare p50/p95/p99, errors, stage duration and reconciliation to
the baseline; verify the regression suite as well. Compare across multiple
runs before accepting a production latency target: hosted runner resources,
emulator locks, cold starts and concurrent worker timing vary. Do not reduce
the load, relax QR/account policy, or retry unexplained 5xx to improve numbers.

### Opt-in timing

For the synthetic CI run only, `QR_PERF_TIMING=1` enables the emulator's
successful attendance/schedule response timing header: auth, school access,
repository and total handler duration. The drill records those durations
and end-to-end minus handler time separately under `backendTiming`.
Outside-handler time can include function/runtime queuing, connection,
transport, and JSON parsing; it is **not** necessarily Firestore latency.
Production responses never enable this instrumentation. No raw identity,
credential, QR or school information is logged by this feature.
