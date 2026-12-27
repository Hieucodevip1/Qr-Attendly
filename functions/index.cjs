'use strict';
const {onRequest} = require('firebase-functions/v2/https');
const {onDocumentCreated} = require('firebase-functions/v2/firestore');
const {onSchedule} = require('firebase-functions/v2/scheduler');
const {getMessaging} = require('firebase-admin/messaging');
const {deliverNotification,runReminders} = require('./src/notifications.cjs');
const {initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {getFirestore} = require('firebase-admin/firestore');
const {createApiHandler} = require('./src/api.cjs');
const {createFirestoreRepository} = require('./src/firestore-repository.cjs');

initializeApp();
const local=process.env.FUNCTIONS_EMULATOR==='true'||!!process.env.FIRESTORE_EMULATOR_HOST||process.env.GCLOUD_PROJECT==='demo-qr-attendly';

exports.qrApi = onRequest({
  region: 'asia-southeast1',
  // Development browser origins only. Add the real web host explicitly later.
  cors: [/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/],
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
  }, {local}),
  onError: () => console.error('QR API request failed.'),
}));

// Emulator never sends real FCM. Durable inbox records remain testable locally.
exports.qrNotificationPush = onDocumentCreated({
  document:'schools/{schoolId}/notification_inboxes/{inboxId}/items/{notificationId}',
  region:'asia-southeast1', maxInstances:3, retry:false,
}, async event=>{
  if(local||!event.data)return;
  await deliverNotification(getFirestore(),message=>getMessaging().send(message),event.data.ref);
});

// Independent class push delivery uses the same durable event checks.
exports.qrIndependentNotificationPush = onDocumentCreated({
  document:'independent_classes/{schoolId}/notification_inboxes/{inboxId}/items/{notificationId}',
  region:'asia-southeast1',maxInstances:3,retry:false,
},async event=>{
  if(local||!event.data)return;
  await deliverNotification(getFirestore(),message=>getMessaging().send(message),event.data.ref);
});

// UTC schedule; actual lesson startAt is an absolute instant regardless of school zone.
exports.qrLessonReminders = onSchedule({
  schedule:'every 2 minutes',timeZone:'UTC',region:'asia-southeast1',maxInstances:1,timeoutSeconds:120,
},async()=>{
  if(local)return;
  const result=await runReminders(getFirestore());
  if(result.truncated)console.warn('Lesson reminder batch limit reached.');
  if(result.failed)console.warn('Lesson reminder processing failures:',result.failed);
});
