'use strict';
const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const p = require('../src/staging-policy.cjs');
const t = require('../../tools/staging.cjs');
const {fixturePlan} = require('../scripts/seed-staging.cjs');
const id = 'qr-attendly-stg-ci01';
const env = {QR_STAGING_PROJECT_ID:id,GCLOUD_PROJECT:id,FIREBASE_CONFIG:JSON.stringify({projectId:id})};
const actor = {uid:'stg-student',aud:id,email:'student@example.test',email_verified:true,qr_staging_tester:true};
test('staging refuses production, demo, URLs and malformed project IDs', () => {
  for(const value of ['qr-attendly','demo-qr-attendly','qr-attendly-stg-x','qr-attendly-stg-ci01\n','qr-attendly-stg-ci01.example.com','qr-attendly-stg-CI01',null])
    assert.throws(()=>p.projectId(value));
  assert.equal(p.projectId(id),id);
  assert.equal(p.apiBase(id),'https://asia-southeast1-'+id+'.cloudfunctions.net/qrStageApi');
  assert.deepEqual(p.hostingOrigins(id),['https://'+id+'.web.app','https://'+id+'.firebaseapp.com']);
});
test('runtime must match the explicit Firebase project and reject emulator variables', () => {
  assert.equal(p.assertCloudRuntime(id,env),id);
  for(const overrides of [{GCLOUD_PROJECT:'qr-attendly'},{FIREBASE_CONFIG:'{"projectId":"qr-attendly"}'},
    {QR_STAGING_PROJECT_ID:''},{FIRESTORE_EMULATOR_HOST:'localhost:8188'},
    {FIREBASE_AUTH_EMULATOR_HOST:'localhost:9099'},{FUNCTIONS_EMULATOR:'true'},
    {GOOGLE_CLOUD_PROJECT:'qr-attendly'},{FIREBASE_CONFIG:'invalid'},
    {GCLOUD_PROJECT:undefined,FIREBASE_CONFIG:undefined}])
    assert.throws(()=>p.assertCloudRuntime(id,{...env,...overrides}));
});
test('only a verified, invited synthetic account in this project is admitted', () => {
  assert.equal(p.isTester(actor,id),true);
  for(const overrides of [{aud:'qr-attendly'},{uid:'real-user'},{email:'actual@gmail.com'},
    {email:'student@example.test.evil'},{email_verified:false},{qr_staging_tester:undefined},{qr_staging_tester:'true'}])
    assert.equal(p.isTester({...actor,...overrides},id),false);
});
test('staging rule overlay is closed and fails if strict templates change', () => {
  const original = fs.readFileSync(path.resolve(__dirname,'../../firestore.account-v2.rules'),'utf8');
  const rules = p.stagingRules(original);
  assert(!rules.includes('allow read: if true;'));
  assert.equal(rules.split('\n').length, original.split('\n').length + 5);
  assert.equal(rules.split("match /databases/{database}/documents").length, 2);
  assert(rules.includes("request.auth.uid.matches('^stg-[a-z0-9-]{1,100}$')"));
  assert(rules.includes("request.auth.token.get('email', '').matches('^[a-z0-9._+-]+@example[.]test$')"));
  assert(rules.includes("request.auth.token.get('qr_staging_tester', false) == true"));
  assert(rules.includes("request.auth.token.get('email_verified', false) == true"));
  assert(rules.includes('accountOpen(request.auth.uid) && passwordReady(request.auth.uid)'));
  assert.throws(()=>p.stagingRules(original.replace('allow read: if true;','allow read: if false;')));
});
test('web config, explicit arguments, deployment scope and build all bind to staging', () => {
  const c=t.offlineConfig();
  assert.equal(t.assertWebConfig(id,c.appId,c),c);
  for(const overrides of [{projectId:'qr-attendly'},{authDomain:'qr-attendly.firebaseapp.com'},{appId:'1:123456789012:web:aa'},{messagingSenderId:'999999999999'}])
    assert.throws(()=>t.assertWebConfig(id,c.appId,{...c,...overrides}));
  assert.throws(()=>t.deployArgs('qr-attendly'));
  assert.throws(()=>t.parseArgs(['deploy','--project',id,'--web-app',c.appId,'--confirm-project',id]));
  assert.throws(()=>t.parseArgs(['prepare','--project',id,'--web-app',c.appId,'--confirm-project','qr-attendly']));
  assert.equal(t.parseArgs(['deploy','--project',id,'--confirm-project',id,'--web-app',c.appId,'--execute','yes']).id,id);
  assert(t.deployArgs(id).includes('functions:qr-staging,firestore:rules,firestore:indexes,hosting'));
  assert(t.webBuildArgs(id,c).includes('--dart-define=QR_STRICT_ACCOUNT_V2=true'));
  assert.equal(t.deployConfig(id).hosting.site,id);
});
test('HTTP staging boundary rejects wrong project, missing/revoked/ordinary token and demo lookup', async () => {
  let runtime=true, calls=0;
  const handler=p.createStagingHandler({id,initialize:()=>{if(!runtime)throw Error();},verifyToken:async token=>{
    if(token==='revoked')throw Error();
    return token==='tester'?actor:{...actor,qr_staging_tester:false};
  },dispatch:(_req,res,token,identity)=>{calls++;assert.equal(token,'tester');assert.equal(identity,actor);return res.status(200).json({ok:true});}});
  async function request(path,token) {
    const res={set(){},status(value){this.code=value;return this;},json(body){this.body=body;return this;}};
    await handler({path,method:'GET',get:()=>token?'Bearer '+token:''},res);
    return res;
  }
  assert.equal((await request('/v1/staging/health')).body.projectId,id);
  assert.equal((await request('/v1/me')).code,401);
  assert.equal((await request('/v1/me','revoked')).code,401);
  assert.equal((await request('/v1/me','ordinary')).code,403);
  assert.equal((await request('/v1/demo-school/resolve-id','tester')).code,404);
  assert.equal((await request('/v1/me','tester')).code,200);
  runtime=false;
  assert.equal((await request('/v1/staging/health')).code,503);
  assert.equal(calls,1);
});
test('fixture plan contains five synthetic actors, isolated memberships and canonical sessions', () => {
  const plan=fixturePlan(new Date('2026-12-27T08:00:00Z'));
  assert.equal(plan.users.length,5);
  assert(plan.users.every(u=>p.isTester({...actor,uid:u.uid,email:u.email},id)));
  assert(plan.documents.some(d=>d.path==='users/stg-student/memberships/student__demo-api-school'));
  assert(plan.documents.some(d=>d.path==='admins/stg-platform'));
  assert(plan.documents.some(d=>d.data.lecturerUid==='stg-lecturer'));
  assert(!JSON.stringify(plan).includes('demo-api-student'));
});
test('bundle includes only staging entrypoint and replaces production web push', () => {
  const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'qr-stage-test-'));
  try {
    const source=path.resolve(__dirname,'../..');
    for(const dir of ['functions/src','build/web','output']) fs.mkdirSync(path.join(tmp,dir),{recursive:true});
    for(const file of ['firestore.account-v2.rules','firestore.indexes.json','functions/staging-index.cjs','functions/package.json'])
      fs.copyFileSync(path.join(source,file),path.join(tmp,file));
    fs.writeFileSync(path.join(tmp,'functions/package-lock.json'),'{}');
    fs.writeFileSync(path.join(tmp,'functions/index.cjs'),'PRODUCTION');
    fs.writeFileSync(path.join(tmp,'functions/.env'),'DO NOT COPY');
    fs.writeFileSync(path.join(tmp,'functions/src/staging-policy.cjs'),'stage');
    fs.writeFileSync(path.join(tmp,'build/web/firebase-messaging-sw.js'),'// STAGING: Firebase Messaging intentionally disabled.\n');
    t.makeBundle(tmp,path.join(tmp,'output'),id);
    const files=fs.readdirSync(path.join(tmp,'output','functions'));
    assert.deepEqual(files.sort(),['.env.'+id,'package-lock.json','package.json','src','staging-index.cjs'].sort());
    assert.equal(JSON.parse(fs.readFileSync(path.join(tmp,'output/functions/package.json'))).main,'staging-index.cjs');
  } finally {fs.rmSync(tmp,{recursive:true,force:true});}
});
test('smoke checks fixed URL, project identity, worker state and auth rejection', async () => {
  const routes=[];
  await t.smoke(id,async (url,options)=>{routes.push(url);assert.equal(options.redirect,'error');return url.endsWith('/health')?
    {status:200,json:async()=>({environment:'staging',projectId:id,workers:'disabled'})}:{status:401};});
  assert.deepEqual(routes,[p.apiBase(id)+'/v1/staging/health',p.apiBase(id)+'/v1/me']);
  await assert.rejects(t.smoke(id,async()=>({status:200,json:async()=>({environment:'staging',projectId:'qr-attendly',workers:'disabled'})})));
});
