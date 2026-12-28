'use strict';
// Only synthetic data in isolated local Auth/Firestore emulators.
const assert = require('node:assert/strict');
const {randomBytes} = require('node:crypto');
const {initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {getFirestore} = require('firebase-admin/firestore');
const id='demo-qr-attendly';
async function main(){
  for(const key of ['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST'])
    assert.match(process.env[key]||'',/^(127\.0\.0\.1|localhost):\d+$/);
  for(const key of ['GCLOUD_PROJECT','GOOGLE_CLOUD_PROJECT','GCP_PROJECT'])
    if(process.env[key])assert.equal(process.env[key],id);
  const app=initializeApp({projectId:id}),auth=getAuth(app),db=getFirestore(app);
  const password=randomBytes(24).toString('base64url')+'Aa1!';
  const actors=[
    {uid:'stg-student',email:'stage-student@example.test',emailVerified:true,claim:true},
    {uid:'stg-ordinary',email:'stage-ordinary@example.test',emailVerified:true,claim:false},
    {uid:'stg-unverified',email:'stage-unverified@example.test',emailVerified:false,claim:true},
    {uid:'stg-realemail',email:'not-invited@invalid.example',emailVerified:true,claim:true},
    {uid:'regular-user',email:'regular-user@example.test',emailVerified:true,claim:true},
  ];
  const tokens={};
  for(const {uid,email,emailVerified,claim} of actors){
    await auth.createUser({uid,email,emailVerified,password});
    if(claim)await auth.setCustomUserClaims(uid,{qr_staging_tester:true});
    const result=await fetch('http://'+process.env.FIREBASE_AUTH_EMULATOR_HOST+'/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key',{
      method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email,password,returnSecureToken:true}),
    });
    assert.equal(result.status,200);
    tokens[uid]=(await result.json()).idToken;
    assert(tokens[uid]);
  }
  const fixtures={
    'schools/stage-school':{name:'Synthetic school',status:'active'},
    'departments/stage-department':{name:'Synthetic department'},
    'faculties/stage-faculty':{name:'Synthetic faculty'},
    'classes/stage-class':{name:'Synthetic class'},
    'schools/stage-school/timetable_sessions/stage-lesson':{marker:'synthetic'},
    'schools/stage-school/school_api_members/stage-entry':{marker:'synthetic'},
    'system_health/stage-worker':{marker:'synthetic'},
    'users/stg-student/memberships/student__stage-school':{schoolId:'stage-school',role:'student',status:'active'},
    'users/stg-ordinary/memberships/student__stage-school':{schoolId:'stage-school',role:'student',status:'active'},
  };
  const batch=db.batch();
  for(const [key,value] of Object.entries(fixtures))batch.set(db.doc(key),value);
  await batch.commit();
  const base='http://'+process.env.FIRESTORE_EMULATOR_HOST+'/v1/projects/'+id+'/databases/(default)/documents/';
  let checks=0;
  async function read(doc,actor,status){
    const response=await fetch(base+doc,{headers:actor?{Authorization:'Bearer '+tokens[actor]}:{}});
    assert.equal(response.status,status,doc+' '+(actor||'anonymous'));
    checks++;
  }
  for(const doc of Object.keys(fixtures).slice(0,4)){
    await read(doc,null,403);
    await read(doc,'stg-student',200);
    for(const actor of actors.slice(1))await read(doc,actor.uid,403);
  }
  await read('users/stg-student/memberships/student__stage-school','stg-student',200);
  await read('users/stg-ordinary/memberships/student__stage-school','stg-ordinary',403);
  await read('users/stg-ordinary/memberships/student__stage-school','stg-student',403);
  for(const doc of Object.keys(fixtures).slice(4,7))await read(doc,'stg-student',403);
  await db.doc('account_controls/stg-student').set({status:'suspended'});
  await read('schools/stage-school','stg-student',403);
  console.log('Staging strict rules:',checks,'checks passed.');
}
main().catch(error=>{console.error(error.message);process.exitCode=1;});
