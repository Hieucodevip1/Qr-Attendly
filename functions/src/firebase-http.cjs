'use strict';
// Shared Firebase SDK wiring. The load diagnostic and the deployed HTTP
// function execute identical token verification and business repositories.
const {getAuth}=require('firebase-admin/auth');
const {getFirestore,FieldPath}=require('firebase-admin/firestore');
const {createApiHandler}=require('./api.cjs');
const {createFirestoreRepository}=require('./firestore-repository.cjs');
function createFirebaseApi({local,env=process.env}){
  return createApiHandler({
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
  }, {local,profileDemo:env.FUNCTIONS_EMULATOR==='true'&&env.GCLOUD_PROJECT==='demo-qr-attendly'&&/^(127\.0\.0\.1|localhost):\d+$/.test(env.FIRESTORE_EMULATOR_HOST||'')&&/^(127\.0\.0\.1|localhost):\d+$/.test(env.FIREBASE_AUTH_EMULATOR_HOST||''),profileDefer:env.QR_PRIVATE_DEMO_DEFER==='1',documentId:FieldPath.documentId(),authDirectory:{getUser:uid=>getAuth().getUser(uid),listUsers:(size,cursor)=>getAuth().listUsers(size,cursor),updatePassword:(uid,password)=>getAuth().updateUser(uid,{password})}}),
  performanceTiming:env.FUNCTIONS_EMULATOR==='true'&&env.GCLOUD_PROJECT==='demo-qr-attendly'&&
    env.QR_PERF_TIMING==='1',
  onError: () => console.error('QR API request failed.'),
});
}
module.exports={createFirebaseApi};
