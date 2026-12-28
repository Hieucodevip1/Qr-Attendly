'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {randomBytes}=require('node:crypto');
const {createMemoryFirestore}=require('./helpers/memory-firestore.cjs');
const {buildK46Demo}=require('../scripts/k46-demo-plan.cjs');
const {writeK46Plan}=require('../scripts/seed-demo.cjs');
const {syntheticBundle}=require('./fixtures/profile-demo-bundle.cjs');
const {createFirestoreRepository}=require('../src/firestore-repository.cjs');
const {createApiHandler}=require('../src/api.cjs');
const {peerTitles}=require('../src/timetable-conflicts.cjs');
const {parseTeachingWeek}=require('../src/teaching-schedule.cjs');
const fixed=new Date('2026-08-31T01:00:00Z');
const school='demo-k46-school',root='schools/'+school;
const actor=uid=>({uid,email:uid+'@example.test',email_verified:true,auth_time:Math.floor(+fixed/1000)});
async function fixture(){
  const plan=buildK46Demo(syntheticBundle(),fixed),{db,docs}=createMemoryFirestore();
  await writeK46Plan(db,plan,async()=>{});
  const repo=createFirestoreRepository(db,()=>fixed,async()=>new Map(),{local:true,authDirectory:{updatePassword:async()=>{}}});
  for(const user of plan.users)await repo.changeDemoPassword(actor(user.uid),{password:randomBytes(20).toString('hex')+'Aa1!'});
  return {plan,db,docs,repo,student:plan.users.find(u=>u.role==='student').uid,teacher:plan.users.find(u=>u.role==='lecturer').uid,
    rep:plan.users.find(u=>u.role==='school_admin').uid};
}
async function request(repo,identity,p,query){
  const response={status:200};
  await createApiHandler({repository:repo,verifyToken:async()=>identity})({
    method:'GET',path:p,query,get:()=>identity?'Bearer fixture-token':'',
  },{set(){},status(v){response.status=v;return this;},json(v){response.body=v;return this;}});
  return response;
}
test('weekly schedule exposes both held lessons only in read-only lane, for correct school member and role',async()=>{
  const {repo,docs,student,teacher,rep}=await fixture();
  for(const [uid,role] of [[student,'student'],[teacher,'lecturer']]){
    const result=await request(repo,actor(uid),'/v1/schools/'+school+'/schedule',{role,weekOffset:'1'});
    assert.equal(result.status,200);
    assert.deepEqual(result.body.items.map(r=>r.id),['s3']);
    assert.deepEqual(result.body.reviewItems.map(r=>r.id),['s1','s2']);
    assert(result.body.reviewItems.every(r=>r.status==='pending_review'&&r.reason==='TIMETABLE_CONFLICT'&&
      !('attendance' in r)&&!('studentAttendance' in r)&&!('lecturerUid' in r)&&!('studentUids' in r)));
    const next=await request(repo,actor(uid),'/v1/schools/'+school+'/schedule',{role,weekOffset:'2'});
    assert(!next.body.reviewItems?.length);
  }
  assert.equal((await request(repo,actor('outsider'),'/v1/schools/'+school+'/schedule',{role:'student',weekOffset:'1'})).status,403);
  assert.equal((await request(repo,actor(student),'/v1/schools/'+school+'/schedule',{role:'lecturer',weekOffset:'1'})).status,403);
  assert.equal(docs.has(root+'/timetable_sessions/s1'),false);
  assert.equal(docs.has(root+'/timetable_sessions/s2'),false);
  const review=await request(repo,actor(rep),'/v1/schools/'+school+'/timetable/review',{role:'school_admin'});
  assert.equal(review.status,200);
  assert.deepEqual(review.body.items[0].conflictTitles,['Course SYN2']);
});
test('stale/tampered held projection fails closed and review failure leaves verified operational schedule intact',async()=>{
  const {repo,db,docs,student,teacher}=await fixture();
  const original=docs.get(root+'/review_sessions/s1');
  docs.set(root+'/review_sessions/forged',{...original,title:'Unauthorized fixture',studentUids:['outsider'],lecturerUid:'outsider'});
  docs.set(root+'/review_views/'+student+'/roles/student/sessions/forged',{...original});
  const result=await repo.schedule(student,school,'student',1);
  assert.equal(result.reviewUnavailable,true);
  assert(!result.reviewItems.some(r=>r.id==='forged'));
  assert.deepEqual(result.items.map(r=>r.id),['s3']);
  const run=db.runTransaction;
  db.runTransaction=async()=>{throw Error('injected review outage');};
  const failed=await repo.schedule(teacher,school,'lecturer',1);
  assert.equal(failed.reviewUnavailable,true);assert.deepEqual(failed.items.map(r=>r.id),['s3']);assert(!failed.reviewItems);
  db.runTransaction=run;
  const outside=createFirestoreRepository(db,()=>fixed,async()=>new Map(),{local:false,profileDemo:false});
  assert(!((await outside.schedule(teacher,school,'lecturer',1)).reviewItems));
});
test('aggregated teaching timetable includes both held lessons separately, with authorized peer titles',async()=>{
  const {repo,teacher}=await fixture();
  const result=await repo.teachingSchedule(teacher,parseTeachingWeek({weekStart:'2026-08-31'}));
  assert.deepEqual(result.items.map(r=>r.id),['s3']);
  assert.deepEqual(result.reviewItems.map(r=>r.id),['s1','s2']);
  assert.equal(result.conflictCount,2);
  assert.deepEqual(result.reviewItems[0].conflictTitles,['Course SYN2']);
  assert.deepEqual(result.reviewItems[1].conflictTitles,['Course SYN1']);
});
test('school-wide warning only names genuine shared-room, class or lecturer conflict, not merely same time',()=>{
  const dates={startAt:new Date('2026-08-31T00:00:00Z'),endAt:new Date('2026-08-31T01:00:00Z'),status:'pending_review'};
  const a={id:'a',data:{...dates,title:'A',classCodes:['A'],room:'R1',lecturerUid:'t1'}};
  const b={id:'b',data:{...dates,title:'B',classCodes:['A'],room:'R2',lecturerUid:'t2'}};
  const c={id:'c',data:{...dates,title:'C',classCodes:['X'],room:'R3',lecturerUid:'t3'}};
  const d={id:'d',data:{...dates,title:'D',classCodes:['Y'],room:'R1',lecturerUid:'t4',status:'cancelled'}};
  const e={id:'e',data:{...dates,title:'E',classCodes:['A'],room:'R1',lecturerUid:'t1',startAt:dates.endAt,endAt:new Date(+dates.endAt+3600000)}};
  assert.deepEqual(peerTitles(a,[a,b,c,d,e],{schoolWide:true}),['B']);
});
