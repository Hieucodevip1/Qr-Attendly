# School registration and scoped administration (DEV)

Branch `feature/school-management` is stacked on `feature/school-dashboard`.
Test locally and only deploy rules to `qr-attendly-695d7` (DEV).

1. Run `flutter test` and `npm --prefix tools/firestore-rules-tests test`.
2. Only after both pass, deploy:
   `firebase deploy --only firestore:rules --project=qr-attendly-695d7 --config firebase.account-v2-test.json`.
3. Run `flutter run -d chrome --dart-define=QR_ACCOUNT_V2=true`. Sign in with a verified
   representative account, separate from the platform admin. On Your schools choose
   Register a school. Submit dummy details, e.g. code sg-demo-campus, country SG,
   official website https://example.test. The email comes from the verified account.
4. The school must not appear in the public picker before review. Sign in as an existing
   platform admin (`admins/{uid}` with role platform_admin). Choose Review school
   registrations. Verify the actual institution and authorization independently for
   non-demo requests. A platform admin cannot approve their own request.
5. Approval atomically creates the school and scoped grant:
   `schools/{schoolId}`, `users/{representativeUid}/school_admins/{schoolId}`, and
   updates `users/{representativeUid}/school_registration_requests/{schoolId}`.
   Rejection creates neither school nor admin grant. Existing school codes cannot
   be overwritten by approval. Public catalogues do not contain representative UID/email.
6. Return to the representative account. Refresh Your schools. School administration
   appears for each granted school. Test with a third account requesting student
   membership. The school's admin can approve that account only for the approved school.
   Keep the existing membership_requests schoolId Collection Group single-field index
   (see docs/review-dev.md) for scoped review queries.

Scope: new admin grants allow membership review only, not access to legacy academic
collections, not delegated admin creation. Multiple school grants can coexist per UID.
No automatic verification of an official website/representative and no credential
collection. Review decisions are final for now. For DEV, revocation can be handled
by a trusted operator in the console; dedicated revocation/admin management,
school data isolation, audit/reporting, trial policy, REST API and academic tools
remain later steps. Do not deploy to production.
