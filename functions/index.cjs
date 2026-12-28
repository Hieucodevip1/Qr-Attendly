'use strict';
const {onRequest} = require('firebase-functions/v2/https');
const {onDocumentCreated} = require('firebase-functions/v2/firestore');
const {onSchedule} = require('firebase-functions/v2/scheduler');
const {defineSecret}=require('firebase-functions/params');
const {parseConfigs,runSchoolSyncs}=require('./src/school-api-integration.cjs');
const {runSchoolAttendanceSyncs}=require('./src/school-attendance-outbox.cjs');
const schoolApiSecret=defineSecret('QR_SCHOOL_API_CONFIG');
const {getMessaging} = require('firebase-admin/messaging');
const {deliverNotification,runReminders} = require('./src/notifications.cjs');
const {initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {getFirestore} = require('firebase-admin/firestore');
const {runAccountDeletionJobs}=require('./src/account-lifecycle.cjs');
const {monitorWorker}=require('./src/operations.cjs');
const {createFirebaseApi}=require('./src/firebase-http.cjs');

initializeApp();
const local=process.env.FUNCTIONS_EMULATOR==='true'||!!process.env.FIRESTORE_EMULATOR_HOST||process.env.GCLOUD_PROJECT==='demo-qr-attendly';

exports.qrApi = onRequest({
  region: 'asia-southeast1',
  // Development browser origins only. Add the real web host explicitly later.
  cors: [/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/],
  maxInstances: 3,
  timeoutSeconds: 30,
  memory: '256MiB',
}, createFirebaseApi({local}));

// Emulator never sends real FCM. Durable inbox records remain testable locally.
exports.qrNotificationPush = onDocumentCreated({
  document:'schools/{schoolId}/notification_inboxes/{inboxId}/items/{notificationId}',
  region:'asia-southeast1', maxInstances:3, retry:false,
}, async event=>{
  if(local||!event.data)return;
  const db=getFirestore();
  await monitorWorker(db,'notification-push',()=>deliverNotification(db,message=>getMessaging().send(message),event.data.ref),{summarize:r=>r||{}});
});

// Independent class push delivery uses the same durable event checks.
exports.qrIndependentNotificationPush = onDocumentCreated({
  document:'independent_classes/{schoolId}/notification_inboxes/{inboxId}/items/{notificationId}',
  region:'asia-southeast1',maxInstances:3,retry:false,
},async event=>{
  if(local||!event.data)return;
  const db=getFirestore();
  await monitorWorker(db,'independent-push',()=>deliverNotification(db,message=>getMessaging().send(message),event.data.ref),{summarize:r=>r||{}});
});

// UTC schedule; actual lesson startAt is an absolute instant regardless of school zone.
exports.qrLessonReminders = onSchedule({
  schedule:'every 2 minutes',timeZone:'UTC',region:'asia-southeast1',maxInstances:1,timeoutSeconds:120,
},async()=>{
  if(local)return;
  const db=getFirestore();
  const result=await monitorWorker(db,'lesson-reminders',()=>runReminders(db),{summarize:r=>r});
  if(result.truncated)console.warn('Lesson reminder batch limit reached.');
  if(result.failed)console.warn('Lesson reminder processing failures:',result.failed);
});

// An operator-provisioned Secret Manager entry holds allowlisted school feed
// endpoints and credentials. Never expose the secret to clients or logs.
exports.qrSchoolApiSync=onSchedule({
  schedule:'every 5 minutes',timeZone:'UTC',region:'asia-southeast1',
  maxInstances:1,timeoutSeconds:540,memory:'512MiB',secrets:local?[]:[schoolApiSecret],
},async()=>{
  if(local)return;
  const db=getFirestore();
  await monitorWorker(db,'school-api-sync',async()=>{
    const {configs,invalidCount}=parseConfigs(schoolApiSecret.value());
    if(invalidCount)console.warn('Invalid school API connector configurations:',invalidCount);
    const result=await runSchoolSyncs(db,configs,{maxPages:5});
    const failed=result.filter(r=>r.status==='error').length;
    if(failed)console.warn('School API synchronization failures:',failed);
    const backfillFailed=result.reduce((n,r)=>n+(r.backfillFailures||0),0);
    if(backfillFailed)console.warn('School API account backfill failures:',backfillFailed);
    return {failed:failed+backfillFailed+invalidCount,configured:configs.length};
  },{summarize:r=>r});
});

// Separate scheduler and leases: a failing school attendance endpoint cannot
// block schedule imports or QR check-in. No external delivery in emulators.
exports.qrSchoolAttendanceSync=onSchedule({
  schedule:'every 5 minutes',timeZone:'UTC',region:'asia-southeast1',
  maxInstances:1,timeoutSeconds:540,memory:'512MiB',secrets:local?[]:[schoolApiSecret],
},async()=>{
  if(local)return;
  const db=getFirestore();
  await monitorWorker(db,'school-attendance-sync',async()=>{
    const {configs,invalidCount}=parseConfigs(schoolApiSecret.value());
    const results=await runSchoolAttendanceSyncs(db,configs);
    const failed=results.filter(r=>['error','review','retry','lease_lost'].includes(r.status)).length;
    return {failed:failed+invalidCount,configured:configs.filter(c=>c.attendance).length};
  },{summarize:r=>r});
});

// No destructive work in emulator. Only reviewed Account V2 closure jobs
// are eligible; credentials and academic evidence never enter logs.
exports.qrAccountDeletion=onSchedule({
  schedule:'every 5 minutes',timeZone:'UTC',region:'asia-southeast1',maxInstances:1,timeoutSeconds:540,
},async()=>{
  if(local)return;
  const db=getFirestore();
  const result=await monitorWorker(db,'account-deletion',()=>runAccountDeletionJobs(db,uid=>getAuth().deleteUser(uid)),{summarize:r=>({failed:r.filter(v=>v.status==='error').length})});
  const failures=result.filter(r=>r.status==='error').length;
  if(failures)console.warn('Account deletion cleanup needs retry:',failures);
});
