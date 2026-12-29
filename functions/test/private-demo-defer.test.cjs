'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path'),{randomBytes}=require('node:crypto');
const {createMemoryFirestore}=require('./helpers/memory-firestore.cjs');
const {createFirestoreRepository}=require('../src/firestore-repository.cjs');
const {createApiHandler}=require('../src/api.cjs');
const {demoPasswordDigest}=require('../src/user-profiles.cjs');
const {buildK46Demo}=require('../scripts/k46-demo-plan.cjs');
const {syntheticBundle}=require('./fixtures/profile-demo-bundle.cjs');
const {privateDemoRules}=require('../../tools/private-demo-rules.cjs');
const {stagingRules}=require('../src/staging-policy.cjs');
const at=new Date('2026-09-01T01:00:00Z');
const uid='demo-k46-fixture-student',admin='demo-k46-fixture-admin';
const identity=(id,authTime=Math.floor(+at/1000))=>({uid:id,email:id+'@example.test',email_verified:true,auth_time:authTime});
async function request(repository,actor,method,path,body){
  const response={status:200};
  await createApiHandler({repository,verifyToken:async()=>actor})({
    method,path,body,query:{},get:()=>actor?'Bearer test-token':'',
  },{set(){},status(code){response.status=code;return this;},json(data){response.body=data;return this;}});
  return response;
}
test('private bundle permits numeric teacher initial password, not administrator password equal to identifier',()=>{
  const raw=syntheticBundle();
  const teacher=raw.accounts.find(a=>a.role==='lecturer');
  teacher.initialPassword=teacher.identifier;
  const plan=buildK46Demo(raw,at);
  assert.equal(plan.users.find(u=>u.role==='lecturer').initialPassword,teacher.identifier);
  for(const row of plan.guards){
    const user=plan.users.find(u=>row.path.endsWith('/'+u.uid));
    assert.equal(row.data.deferEligible,['student','lecturer'].includes(user.role));
  }
  const rep=raw.accounts.find(a=>a.role==='school_admin');
  rep.initialPassword=rep.identifier;
  assert.throws(()=>buildK46Demo(raw,at));
});
test('defer is explicit, session-bound, expiration-bound and restricted to local student/lecturer demo',async()=>{
  const initial=randomBytes(16).toString('hex'),changed='A1'+randomBytes(3).toString('hex');
  const {db,docs}=createMemoryFirestore(new Map([
    ['demo_credentials/'+uid,{mustChange:true,deferEligible:true,identifier:initial,initialDigest:demoPasswordDigest(uid,initial)}],
    ['demo_credentials/'+admin,{mustChange:true,deferEligible:false,identifier:'admin@example.test',initialDigest:demoPasswordDigest(admin,initial)}],
  ]));
  let stamp=at,passwordChanged=false;
  const repo=createFirestoreRepository(db,()=>stamp,async()=>new Map(),{local:true,profileDefer:true,authDirectory:{updatePassword:async(id,password)=>{
    assert.equal(id,uid);assert.equal(password,changed);passwordChanged=true;
  }}});
  const actor=identity(uid),defer='/v1/me/demo-password/defer';
  assert.equal((await request(repo,null,'POST',defer,{})).status,401);
  assert.equal((await request(repo,actor,'GET','/v1/me')).body.error.code,'PASSWORD_CHANGE_REQUIRED');
  const initialState=(await request(repo,actor,'GET','/v1/me/profile')).body;
  assert.equal(initialState.mustChangePassword,true);assert.equal(initialState.canDeferPassword,true);
  assert.equal(initialState.initialPasswordMinLength,8);
  assert.equal((await request(repo,identity(admin),'GET','/v1/me/profile')).body.initialPasswordMinLength,12);
  const change='/v1/me/demo-password/change';
  assert.equal((await request(repo,identity(admin),'POST',change,{password:changed})).status,400);
  for(const password of ['A1short','abcdefgh','12345678','Abcd123\x00',initial]){
    assert.equal((await request(repo,actor,'POST',change,{password})).status,400);
  }
  assert.equal(passwordChanged,false);
  assert.equal(docs.get('demo_credentials/'+uid).mustChange,true);

  assert.equal((await request(repo,actor,'POST',defer,{uid:admin})).status,400);
  assert.equal((await request(repo,identity(admin),'POST',defer,{})).status,403);
  assert.equal((await request(repo,{...actor,email:'fixture@invalid.example'},'POST',defer,{})).status,403);
  assert.equal((await request(repo,actor,'POST',defer,{})).status,200);
  assert.equal(docs.get('demo_credentials/'+uid).mustChange,true);
  assert.equal((await request(repo,actor,'GET','/v1/me')).status,200);
  const pending=(await request(repo,actor,'GET','/v1/me/profile')).body;
  assert.equal(pending.mustChangePassword,false);assert.equal(pending.initialPasswordPending,true);
  stamp=new Date(+at+1000);
  const next=identity(uid,Math.floor(+stamp/1000));
  assert.equal((await request(repo,next,'GET','/v1/me')).body.error.code,'PASSWORD_CHANGE_REQUIRED');
  assert.equal((await request(repo,next,'GET','/v1/me/profile')).body.mustChangePassword,true);
  stamp=new Date(+at+8*60*60*1000+1);
  assert.equal((await request(repo,actor,'GET','/v1/me')).status,403);
  assert.equal((await request(repo,actor,'POST',defer,{})).status,401);
  const recent=identity(uid,Math.floor(+stamp/1000));
  docs.set('account_controls/'+uid,{status:'suspended'});
  assert.equal((await request(repo,recent,'POST',defer,{})).body.error.code,'ACCOUNT_RESTRICTED');
  docs.delete('account_controls/'+uid);
  assert.equal((await request(repo,actor,'POST','/v1/me/demo-password/change',{password:changed})).status,401);
  assert.equal(passwordChanged,false);
  assert.equal((await request(repo,recent,'POST','/v1/me/demo-password/change',{password:changed})).status,200);
  assert(passwordChanged);
  assert.equal(docs.get('demo_credentials/'+uid).mustChange,false);
  assert.equal((await request(repo,recent,'GET','/v1/me/profile')).body.initialPasswordPending,false);
  assert.equal((await request(repo,recent,'POST',defer,{})).status,403);
});
test('ordinary local profile and production/staging repositories never enable password deferral',async()=>{
  const {db}=createMemoryFirestore();
  for(const options of [{local:true,profileDefer:false},{local:false,profileDefer:true},{local:true,profileDemo:false,profileDefer:true}]){
    const repo=createFirestoreRepository(db,()=>at,async()=>new Map(),options);
    assert.equal((await request(repo,identity(uid),'POST','/v1/me/demo-password/defer',{})).status,404);
  }
});
test('only generated private emulator rules accept a bounded deferral; normal strict and staging are unchanged',()=>{
  const source=fs.readFileSync(path.resolve(__dirname,'../../firestore.account-v2.rules'),'utf8');
  const rules=privateDemoRules(source);
  assert(rules.includes("request.auth.uid.matches('^demo-k46-[a-z0-9-]+$')"));
  assert(rules.includes("get(path).data.get('deferEligible', false) == true"));
  assert(rules.includes("request.time < get(path).data.get('deferredUntil', request.time)"));
  assert.equal(rules.split('match /databases/{database}/documents').length,2);
  assert(!source.includes('deferredAuthTime'));
  assert(!stagingRules(source).includes('deferredAuthTime'));
  assert.throws(()=>privateDemoRules(source.replace('get(\'mustChange\', true)','get(\'mustChange\', false)')));
});

test('short password policy is private-demo only; failed Auth update keeps the initial gate closed',async()=>{
  const initial='9876543210',changed='Ab1cd234';
  const {db,docs}=createMemoryFirestore(new Map([
    ['demo_credentials/'+uid,{mustChange:true,deferEligible:true,identifier:initial,initialDigest:demoPasswordDigest(uid,initial)}],
  ]));
  let writes=0;
  const authDirectory={updatePassword:async()=>{writes++;throw Error('synthetic failure');}};
  const actor=identity(uid),change='/v1/me/demo-password/change';
  const normal=createFirestoreRepository(db,()=>at,async()=>new Map(),{local:true,profileDefer:false,authDirectory});
  assert.equal((await request(normal,actor,'GET','/v1/me/profile')).body.initialPasswordMinLength,12);
  assert.equal((await request(normal,actor,'POST',change,{password:changed})).status,400);
  const prod=createFirestoreRepository(db,()=>at,async()=>new Map(),{local:false,profileDefer:true,authDirectory});
  assert.equal((await request(prod,actor,'POST',change,{password:changed})).status,404);
  assert.equal(writes,0);
  const demo=createFirestoreRepository(db,()=>at,async()=>new Map(),{local:true,profileDefer:true,authDirectory});
  assert.equal((await request(demo,actor,'POST',change,{password:changed})).status,500);
  assert.equal(writes,1);
  assert.equal(docs.get('demo_credentials/'+uid).mustChange,true);
  assert.equal((await request(demo,actor,'GET','/v1/me')).body.error.code,'PASSWORD_CHANGE_REQUIRED');
});
