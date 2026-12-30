'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {syntheticBundle}=require('./fixtures/profile-demo-bundle.cjs');
const {sanitizeK46,buildStagingK46Plan}=require('../scripts/staging-k46-plan.cjs');
const {parseSeedArgs,assertEmptyOrDisjoint}=require('../scripts/seed-staging.cjs');
const {createMemoryFirestore}=require('./helpers/memory-firestore.cjs');
const {createFirestoreRepository}=require('../src/firestore-repository.cjs');
const {parseTeachingWeek}=require('../src/teaching-schedule.cjs');
const policy=require('../src/staging-policy.cjs');
const now=new Date('2026-08-31T01:00:00Z');
const legacy='qr-attendly-695d7',school='demo-k46-school';
function source(){
  const raw=syntheticBundle();
  raw.classes[0].classCode='CNTT46A';
  raw.accounts[0].profile={classCode:'CNTT46A',phone:'0900000000',schoolEmail:'fixture@example.edu'};
  for(const c of raw.courses)c.classCode='CNTT46A';
  for(const r of raw.sessions)r.classCodes=['CNTT46A'];
  return raw;
}
test('offline migration preserves exact occurrences and removes source account/room/course identifiers',()=>{
  const raw=source(),safe=sanitizeK46(raw);
  assert.equal(safe.sessions.length,raw.sessions.length);
  for(let i=0;i<safe.sessions.length;i++)for(const key of ['title','startAt','endAt','periodStart','periodEnd','academicWeek','importStatus'])assert.equal(safe.sessions[i][key],raw.sessions[i][key]);
  const plan=buildStagingK46Plan(safe,now);
  assert.equal(plan.semesterSessions,1);assert.equal(plan.reviewSessions,2);assert.equal(plan.users.length,5);
  const json=JSON.stringify([safe,plan]);
  for(const a of raw.accounts)for(const value of [a.name,a.identifier,a.initialPassword,a.authEmail])assert(!json.includes(value));
  for(const value of ['0900000000','fixture@example.edu','demo_login_index','demo_credentials','initialPassword','"authMode"'])assert(!json.includes(value));
  assert(safe.sessions.every(r=>r.room==='QA-ROOM-001'));assert(plan.users.every(u=>policy.isTester({uid:u.uid,email:u.email,email_verified:true,qr_staging_tester:true,aud:legacy},legacy)));
  assert(plan.documents.some(d=>d.path==='schools/'+school+'/unassigned_courses/QA-CNTT-A__QA-SEC-003'));
  assert(!plan.documents.some(d=>d.path==='schools/'+school+'/timetable_sessions/qa-lesson-000001'));
  assert(plan.documents.some(d=>d.path==='schools/'+school+'/review_sessions/qa-lesson-000001'));
});
test('cloud seed format fails closed for raw source, extra private fields, swapped identities and invalid review flags',()=>{
  assert.throws(()=>buildStagingK46Plan(source()));
  const safe=sanitizeK46(source());
  for(const modify of [
    f=>f.accounts[0].phone='0900000000',
    f=>f.accounts[0].id='k46-student-f-001',
    f=>f.sessions[0].room='real-room',
    f=>f.sessions[0].importStatus='ready',
    f=>f.sessions[0].studentIds=[],
    f=>f.sessions[0].title='example@gmail.com',
    f=>f.sessions[0].lecturerName='Actual Name',
  ]){const f=structuredClone(safe);modify(f);assert.throws(()=>buildStagingK46Plan(f));}
});
test('legacy ID requires explicit confirmation and sanitized bundle; dry run never needs a project',()=>{
  const args=['--project',legacy,'--confirm-project',legacy,'--execute','yes'];
  assert.throws(()=>parseSeedArgs(args));
  assert.throws(()=>parseSeedArgs([...args,'--reuse-legacy','yes']));
  assert.throws(()=>parseSeedArgs([...args,'--bundle-file','safe.json']));
  assert.deepEqual(parseSeedArgs([...args,'--reuse-legacy','yes','--bundle-file','safe.json']),{id:legacy,legacy:true,bundle:'safe.json'});
  assert.deepEqual(parseSeedArgs(['--plan','--bundle-file','safe.json']),{plan:true,bundle:'safe.json'});
  assert.throws(()=>parseSeedArgs(['--plan','--project',legacy]));
  assert.throws(()=>parseSeedArgs(['--project','qr-attendly-stg-test1','--confirm-project','qr-attendly-stg-test1','--execute','yes','--reuse-legacy','yes']));
});
test('read-only reuse preflight refuses old staging users, existing K46 documents or orphaned subcollections',async()=>{
  const plan=buildStagingK46Plan(sanitizeK46(source()),now);
  const fakeAuth=users=>({listUsers:async()=>({users})});
  let orphaned=false,collision=false,reads=0;
  const db={doc:path=>({path,listCollections:async()=>orphaned?[{}]:[]}),getAll:async(...refs)=>{reads+=refs.length;return refs.map((_,i)=>({exists:collision&&i===0}));}};
  await assertEmptyOrDisjoint(fakeAuth([{uid:'old-demo',email:'dummy@example.test'}]),db,plan,true);
  assert.equal(reads,plan.documents.length);
  for(const u of [{uid:plan.users[0].uid},{uid:'other',email:plan.users[0].email},{uid:'other',customClaims:{qr_staging_tester:true}}])await assert.rejects(()=>assertEmptyOrDisjoint(fakeAuth([u]),db,plan,true));
  collision=true;await assert.rejects(()=>assertEmptyOrDisjoint(fakeAuth([]),db,plan,true));
  collision=false;orphaned=true;await assert.rejects(()=>assertEmptyOrDisjoint(fakeAuth([]),db,plan,true));
});
test('closed cloud repository displays held timetable only in review lane without private numeric login',async()=>{
  const plan=buildStagingK46Plan(sanitizeK46(source()),now);
  const {db}=createMemoryFirestore(new Map(plan.documents.map(d=>[d.path,d.data])));
  const repo=createFirestoreRepository(db,()=>now,async()=>new Map(),{local:false,profileDemo:false,reviewDemo:true,reviewStage:true});
  for(const role of ['student','lecturer']){
    const u=plan.users.find(a=>a.role===role);
    const result=await repo.schedule(u.uid,school,role,1);
    assert.equal(result.items.length,1);assert.equal(result.reviewItems.length,2);
    assert(result.reviewItems.every(r=>r.status==='pending_review'&&!r.attendance));
  }
  const teacher=plan.users.find(u=>u.role==='lecturer');
  const aggregate=await repo.teachingSchedule(teacher.uid,parseTeachingWeek({weekStart:'2026-08-31'}));
  assert.equal(aggregate.reviewItems.length,2);
});
