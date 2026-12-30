'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {createMemoryFirestore}=require('./helpers/memory-firestore.cjs');
const {createPlatformAdminRepository,parsePlatformRead}=require('../src/platform-admin.cjs');
const {createPlatformAccounts,parseAccountRequest}=require('../src/account-lifecycle.cjs');
const now=()=>new Date('2027-01-05T01:00:00Z');
function fixture(){
  const {db,docs}=createMemoryFirestore(new Map([
    ['admins/root-admin',{role:'platform_admin'}],
    ['admins/rep',{role:'admin',schoolId:'school-00'}],
  ]));
  return {db,docs,read:createPlatformAdminRepository(db,now)};
}
test('platform directory has bounded paging and only safe school/sync fields',async()=>{
  const {read,docs}=fixture();
  for(let i=0;i<28;i++)docs.set('schools/school-'+String(i).padStart(2,'0'),{name:'School '+i,countryCode:'VN',status:'active',secret:'never'});
  docs.set('school_api_sync/school-00',{configured:true,status:'success',lastSuccessAt:now(),token:'never'});
  docs.set('school_api_sync/school-01',{configured:true,status:'error',lastSuccessAt:new Date(+now()-3600000),circuitState:'open'});
  const one=await read('root-admin','schools',{});
  assert.equal(one.items.length,25);assert.equal(one.nextCursor,'school-24');
  assert.equal(one.items[0].configured,true);assert.equal(one.items[0].stale,false);
  assert.equal(one.items[1].stale,true);assert.equal(one.items[1].circuitOpen,true);
  assert.equal(one.items[2].configured,null);assert.equal(one.items[2].syncStatus,'unknown');
  assert.ok(!JSON.stringify(one).includes('never'));
  const two=await read('root-admin','schools',{cursor:one.nextCursor});
  assert.equal(two.items.length,3);assert.equal(two.nextCursor,null);
  for(const uid of ['rep','student','unknown'])await assert.rejects(read(uid,'schools',{}),e=>e.status===403);
  docs.set('account_controls/root-admin',{status:'suspended'});
  await assert.rejects(read('root-admin','schools',{}),e=>e.status===403);
});
test('admin audit only returns real sanitized events and reviewed school decisions',async()=>{
  const {read,docs}=fixture();
  const id='a'.repeat(32);
  docs.set('account_admin_audit/'+id,{actorUid:'root-admin',targetUid:'student',createdAt:now(),action:'suspend',
    previous:'active',status:'suspended',reason:'test',email:'private@example.invalid'});
  docs.set('users/rep/school_registration_requests/school-00',{schoolId:'school-00',status:'approved',
    reviewedBy:'root-admin',reviewedAt:now(),contactEmail:'private@example.invalid'});
  docs.set('users/rep/school_registration_requests/school-01',{schoolId:'school-01',status:'pending'});
  const a=await read('root-admin','account-audit',{});
  assert.equal(a.items.length,1);assert.equal(a.items[0].action,'suspend');
  assert.equal(a.items[0].reason,'test');assert.equal(a.items[0].email,undefined);
  const s=await read('root-admin','school-audit',{});
  assert.equal(s.items.length,1);assert.equal(s.items[0].action,'approve-school');
  assert.equal(s.items[0].schoolId,'school-00');assert.equal(s.items[0].contactEmail,undefined);
  assert.deepEqual((await read('root-admin','school-audit',{cursor:s.items[0].id})).items,[]);
  for(const action of ['account-audit','school-audit'])await assert.rejects(read('rep',action,{}),e=>e.status===403);
  for(const query of [{cursor:'../bad'},{extra:'yes'},{cursor:'bad|x'}])assert.throws(()=>parsePlatformRead('school-audit',query));
  assert.deepEqual(parsePlatformRead('account-audit',{cursor:id}),{cursor:id});
});
test('optional account role enrichment trusts grants, not profile claims',async()=>{
  const {db,docs}=fixture();
  docs.set('users/student/memberships/student__school-00',{role:'student',schoolId:'school-00',status:'active'});
  docs.set('users/teacher/memberships/lecturer__school-00',{role:'lecturer',schoolId:'school-00',status:'active'});
  docs.set('users/rep/school_admins/school-00',{role:'school_admin',schoolId:'school-00',status:'active'});
  docs.set('users/forged',{role:'platform_admin'});
  docs.set('users/forged/memberships/wrong-id',{role:'lecturer',schoolId:'school-00',status:'active'});
  for(let i=0;i<9;i++)docs.set('users/multi/memberships/student__school-'+i,{role:'student',schoolId:'school-'+i,status:'active'});
  const users=['root-admin','student','teacher','rep','forged','multi'].map(uid=>({uid,displayName:uid,email:'private@example.invalid'}));
  const auth={listUsers:async size=>{assert.equal(size,20);return {users,pageToken:'next'};},getUser:async uid=>users.find(u=>u.uid===uid)};
  const run=createPlatformAccounts(db,now,auth);
  const r=await run('root-admin','list',{roleDetails:'1'});
  const roles=Object.fromEntries(r.items.map(u=>[u.uid,u.roles]));
  assert.deepEqual(roles,{'root-admin':['platform_admin'],student:['student'],teacher:['lecturer'],rep:['school_admin'],forged:[],multi:['student']});
  assert.equal(r.items.find(u=>u.uid==='multi').rolesComplete,false);
  assert.ok(r.items.every(u=>u.email===undefined));assert.equal(r.nextCursor,'next');
  assert.throws(()=>parseAccountRequest('platform','list',{roleDetails:'false'}));
});
