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
  closed. The number of billable document reads is not reduced by batching.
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
