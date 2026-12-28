'use strict';
const {onRequest} = require('firebase-functions/v2/https');
const {onDocumentCreated} = require('firebase-functions/v2/firestore');
const {onSchedule} = require('firebase-functions/v2/scheduler');
const {defineSecret}=require('firebase-functions/params');
const {parseConfigs,runSchoolSyncs}=require('./src/school-api-integration.cjs');
const {runAcademicRisk}=require('./src/academic-risk.cjs');
const {runSchoolAttendanceSyncs}=require('./src/school-attendance-outbox.cjs');
const schoolApiSecret=defineSecret('QR_SCHOOL_API_CONFIG');
const {getMessaging} = require('firebase-admin/messaging');
const {deliverNotification,runReminders} = require('./src/notifications.cjs');
const {initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {getFirestore,FieldPath} = require('firebase-admin/firestore');
const {runAccountDeletionJobs}=require('./src/account-lifecycle.cjs');
const {monitorWorker}=require('./src/operations.cjs');
const {createApiHandler} = require('./src/api.cjs');
const {apiCors}=require('./src/production-config.cjs');
const {createFirestoreRepository} = require('./src/firestore-repository.cjs');

initializeApp();
const local=process.env.FUNCTIONS_EMULATOR==='true'||!!process.env.FIRESTORE_EMULATOR_HOST||process.env.GCLOUD_PROJECT==='demo-qr-attendly';

exports.qrApi = onRequest({
  region: 'asia-southeast1',
  // Cloud web requests require an explicit HTTPS origin allowlist.
  cors: apiCors(local,process.env.QR_PRODUCTION_WEB_ORIGINS,()=>console.warn('Invalid web origin configuration; web CORS disabled.')),
  maxInstances: 3,
  timeoutSeconds: 30,
  memory: '256MiB',
}, createApiHandler({
  verifyToken: token => getAuth().verifyIdToken(token, true),
  repository: createFirestoreRepository(getFirestore(), () => new Date(), async uids => {
    const names=new Map();
    for(let i=0;i<uids.length;i+=100){
      try{
        const result=await getAuth().getUsers(uids.slice(i,i+100).map(uid=>({uid})));
        for(const user of result.users)if(user.displayName)names.set(user.uid,user.displayName);
      }catch(_){ /* Fall back to the roster identifier, not private email. */ }
    }
    return names;
  }, {local,profileDemo:process.env.FUNCTIONS_EMULATOR==='true'&&process.env.GCLOUD_PROJECT==='demo-qr-attendly'&&/^(127\.0\.0\.1|localhost):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST||'')&&/^(127\.0\.0\.1|localhost):\d+$/.test(process.env.FIREBASE_AUTH_EMULATOR_HOST||''),profileDefer:process.env.QR_PRIVATE_DEMO_DEFER==='1',documentId:FieldPath.documentId(),authDirectory:{getUser:uid=>getAuth().getUser(uid),listUsers:(size,cursor)=>getAuth().listUsers(size,cursor),updatePassword:(uid,password)=>getAuth().updateUser(uid,{password})}}),
  performanceTiming:process.env.FUNCTIONS_EMULATOR==='true'&&process.env.GCLOUD_PROJECT==='demo-qr-attendly'&&
    process.env.QR_PERF_TIMING==='1',
  onError: () => console.error('QR API request failed.'),
}));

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

// Separate worker, no queries in the attendance or schedule request path.
exports.qrAcademicRiskAlerts=onSchedule({
  schedule:'every 10 minutes',timeZone:'UTC',region:'asia-southeast1',
  maxInstances:1,concurrency:1,timeoutSeconds:240,memory:'512MiB',
},async()=>{
  if(local||process.env.QR_ACADEMIC_RISK_ENABLED!=='1')return;
  const result=await runAcademicRisk(getFirestore());
  if(result.failed||result.truncated)console.warn('Academic risk worker needs another sweep:',result.failed,result.truncated);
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
