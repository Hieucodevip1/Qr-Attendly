# Production environment preparation — no deployment yet

`firebase.production.json` is an explicit separate backend configuration
using the strict Account V2 rules, Firestore indexes and the Node 22 API.
The existing emulator and closed staging configs stay unchanged. No
production project ID is committed, no actual Firebase project has been
created, and no cloud commands are run by preflight.

## Operator inputs and staged validation

1. Choose an organization-owned Firebase/GCP production project and a unique
   Android application ID. Use a separate test project for real-device FCM,
   recovery and OAuth; never reuse private demo identities or passwords.
2. In the production project, provision Auth, Firestore and Functions (same
   project for all services), verify supported region, service-account IAM,
   Secret Manager access, billing limits and alerting. Enable only the
   approved authentication providers. Verify email/phone ownership and
   initial password reset security; never derive passwords from student IDs.
3. Review Firestore strict permissions, indexes, retention, backups, data
   deletion, admin provisioning (least privilege and audit) and school
   consent. School endpoints and credentials must be separately authorized.
4. Use Secure Secret Manager for `QR_SCHOOL_API_CONFIG`. An explicitly
   authorized empty JSON array is the configuration when no school connector
   has yet been approved. Never put tokens or service-account keys in Git,
   issue text, build artifacts or chat. Keep the scheduled academic-risk
   worker disabled initially (`QR_ACADEMIC_RISK_ENABLED=0`). Evaluate costs,
   backlog and accuracy before enabling.
5. For a native-only rollout leave `QR_PRODUCTION_WEB_ORIGINS` empty (web
   CORS disabled). If web is explicitly approved, provide a comma-separated
   exact HTTPS origin allowlist. Emulator localhost CORS is not available
   in the cloud. Never add wildcard origins.
6. Set `QR_PRODUCTION_PROJECT_ID` and the matching HTTPS
   `QR_API_BASE_URL=https://asia-southeast1-<project>.cloudfunctions.net/qrApi`
   via secure environment configuration and set the same runtime policy on
   the Cloud Functions project. Remove emulator and private demo flags.
   Run the local preflight from a complete checkout:
   ```sh
   node tools/production-preflight.cjs
   node tools/release-check.cjs
   ```
   Both preflights deliberately reject missing configuration. The first
   verifies local backend configuration; the second needs the actual
   production native Firebase config and release signing inputs.
7. Obtain operator approval after device acceptance and staging security
   checks. Before deployment validate the exact commit, project ID, IAM and
   paid-service impacts. If approved, the operator uses the explicit
   `--config firebase.production.json --project <approved-project-id>`
   options with Firebase CLI. Do not use the default project, deploy an
   emulator configuration, or execute automatic deployment from this branch.
8. Verify backend health, token checks, tenant isolation, approved school
   cache and outbox state, FCM receipt, account recovery and rollback in
   production with a small controlled authorized test cohort. Inspect
   operational logs without student/teacher personal data. Use the existing
   [release checklist](release-1.0.0.md) for actual signed AAB preparation.

No multi-thousand-user stress test, deployed service, real production
signature, actual school API credential or paid service cost has been
validated by these local checks. Resume the load ladder separately after
approval. Keep main untouched until a release review is complete.
