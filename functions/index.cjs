'use strict';
const {onRequest} = require('firebase-functions/v2/https');
const {initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {getFirestore} = require('firebase-admin/firestore');
const {createApiHandler} = require('./src/api.cjs');
const {createFirestoreRepository} = require('./src/firestore-repository.cjs');

initializeApp();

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
  }),
  onError: () => console.error('QR API request failed.'),
}));
