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

The first optimized run (52134594904) retained 120/120 reconciliation and
reported p95 check-in 7784.88 ms and schedule 5282.37 ms (about 19% lower
than the baseline for each). The second trial is intended to investigate
the remaining long-tail latency.

The 117 distinct check-ins exclude the three students exercised through the
same-account and shared-installation race cases. Final reconciliation was
120/120. This is a single emulator measurement, not a cloud SLA.

## Changes and invariants

- The school and membership HTTP authorization reads share one Admin SDK
  batch, preserving the membership-first decision and the independent-class
  owner checks. There is no authorization cache.
- Check-in previously made seven sequential document reads inside a read-write
  transaction. The first optimization made two transactional batches. A second
  optimization trial reads an untrusted round locator outside the transaction
  then batches account, school, membership, round, canonical lesson, and unique
  record/device documents in one locked read. If the actual round's lesson or
  secret differs, the transaction reads the correct paths instead.
  Transactional authorization, archived term, canonical assignment,
  cancellation, QR freshness/signature, location, device uniqueness and atomic
  record/device creation remain enforced. A malformed or missing round fails
  closed. Batching itself does not reduce billable reads; the locator trial
  adds one round read per check-in, so keep it only if measured benefits warrant it.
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
