'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const {createApiHandler} = require('../src/api.cjs');
const {createFirestoreRepository, sessionDto} = require('../src/firestore-repository.cjs');

function fixture() {
  const calls = [];
  const memberships = {
    'alice:demo-a:student': {schoolId:'demo-a',role:'student',status:'active'},
    'alice:demo-b:lecturer': {schoolId:'demo-b',role:'lecturer',status:'active'},
    'bob:demo-a:student': {schoolId:'demo-a',role:'student',status:'pending'},
    'eve:demo-a:student': {schoolId:'different',role:'student',status:'active'},
  };
  const handler = createApiHandler({
    verifyToken: async token => {
      if (token === 'invalid') throw new Error('token secret');
      return {uid:token, email_verified:token !== 'unverified'};
    },
    repository: {
      membership: async (uid,school,role) => {
        calls.push(['membership',uid,school,role]);
        return memberships[uid + ':' + school + ':' + role];
      },
      school: async id => ({name:'School ' + id,countryCode:'VN',status:'active',privateKey:'secret'}),
      schedule: async (uid,school,role) => {
        calls.push(['schedule',uid,school,role]);
        return {source:'demo',items:[{id:'session',title:'Demo lesson',room:'A1',
          startAt:'2026-01-01T08:00:00.000Z',endAt:'2026-01-01T09:00:00.000Z'}]};
      },
    },
  });
  return {handler,calls};
}

async function request(handler, path, {token,role,method='GET'}={}) {
  const response = {headers:{}};
  const req = {method,path,query:role === undefined ? {} : {role},
    get(name) { return name === 'authorization' && token ? 'Bearer ' + token : undefined; }};
  const res = {set(k,v) { response.headers[k]=v; return this; },
    status(code) { response.status=code; return this; },
    json(body) { response.body=body; return this; }};
  await handler(req,res);
  return response;
}

test('health is public; non-GET and unknown endpoint are rejected', async () => {
  const {handler}=fixture();
  assert.equal((await request(handler,'/v1/health')).status,200);
  assert.equal((await request(handler,'/v1/me',{method:'POST'})).status,405);
  assert.equal((await request(handler,'/v2/me')).status,404);
});
test('missing, invalid, and unverified identity do not access repository', async () => {
  const {handler,calls}=fixture();
  for (const token of [undefined,'invalid','unverified']) {
    const res=await request(handler,'/v1/schools/demo-a/schedule',{token,role:'student'});
    assert.equal(res.status,token==='unverified'?403:401);
  }
  assert.equal(calls.length,0);
});
test('authenticated me returns only own identity', async () => {
  const {handler}=fixture();
  assert.deepEqual((await request(handler,'/v1/me',{token:'alice'})).body,
    {uid:'alice',emailVerified:true});
});
test('role is explicitly validated, including duplicate query values', async () => {
  const {handler,calls}=fixture();
  for (const role of [undefined,'admin','platform_admin',['student','lecturer']]) {
    assert.equal((await request(handler,'/v1/schools/demo-a/schedule',{token:'alice',role})).status,400);
  }
  assert.equal(calls.length,0);
});
test('unauthorized school, wrong role, pending, missing, or forged scope fail closed', async () => {
  const {handler,calls}=fixture();
  for (const [token,school,role] of [
    ['alice','demo-c','student'],['alice','demo-a','lecturer'],['alice','demo-b','student'],
    ['bob','demo-a','student'],['eve','demo-a','student'],['root','demo-a','student'],
  ]) {
    assert.equal((await request(handler,'/v1/schools/'+school+'/schedule',{token,role})).status,403);
  }
  assert.equal(calls.filter(c=>c[0]==='schedule').length,0);
});
test('one identity can open multiple actual school-role grants with isolated scope', async () => {
  const {handler,calls}=fixture();
  for (const [school,role] of [['demo-a','student'],['demo-b','lecturer']]) {
    const workspace=await request(handler,'/v1/schools/'+school+'/workspace',{token:'alice',role});
    assert.equal(workspace.status,200);
    assert.deepEqual(workspace.body.membership,{schoolId:school,role,status:'active'});
    assert.equal(workspace.body.school.privateKey,undefined);
    const schedule=await request(handler,'/v1/schools/'+school+'/schedule',{token:'alice',role});
    assert.equal(schedule.status,200);
    assert.equal(schedule.body.schoolId,school);
    assert.equal(schedule.body.role,role);
    assert.equal(schedule.body.source,'demo');
    assert.equal(schedule.headers['Cache-Control'],'no-store');
  }
  assert.deepEqual(calls.filter(c=>c[0]==='schedule'),[
    ['schedule','alice','demo-a','student'],['schedule','alice','demo-b','lecturer'],
  ]);
});
test('unexpected errors are sanitized', async () => {
  const handler=createApiHandler({verifyToken:async()=>({uid:'alice',email_verified:true}),
    repository:{membership:async()=>{throw new Error('private credential');}}});
  const res=await request(handler,'/v1/schools/demo-a/workspace',{token:'alice',role:'student'});
  assert.equal(res.status,500);
  assert.equal(res.body.error.code,'INTERNAL');
  assert.ok(!JSON.stringify(res.body).includes('private credential'));
});
test('schedule mapper only returns whitelisted DTO fields and rejects malformed dates', () => {
  const timestamp=iso=>({toDate:()=>new Date(iso)});
  const data={title:'Demo',room:'A1',startAt:timestamp('2026-01-01T08:00:00Z'),
    endAt:timestamp('2026-01-01T09:00:00Z'),studentUids:['secret'],notes:'private'};
  assert.deepEqual(sessionDto('s',data),{id:'s',title:'Demo',room:'A1',
    startAt:'2026-01-01T08:00:00.000Z',endAt:'2026-01-01T09:00:00.000Z'});
  assert.equal(sessionDto('s',{...data,endAt:data.startAt}),null);
  assert.equal(sessionDto('s',{...data,startAt:'invalid'}),null);
});

test('student schedule reads scoped projection plus canonical own results, never another student', async () => {
  const reads=[],batches=[],transactionOptions=[];
  const school='schools/demo-a',uid='alice',teacher='teacher';
  let instant=Date.parse('2026-01-01T08:30:00Z');
  const stamp=iso=>({toDate:()=>new Date(iso),toMillis:()=>Date.parse(iso)});
  const startAt=stamp('2026-01-01T08:00:00Z'),endAt=stamp('2026-01-01T09:00:00Z');
  const base={title:'Demo',room:'A1',startAt,endAt,schoolId:'demo-a',lecturerUid:teacher,studentUids:[uid,'bob']};
  const view=school+'/schedule_views/'+uid+'/roles/student/sessions';
  const round=school+'/attendance_rounds/round1';
  const documents=new Map([
    [school,{status:'active'}],
    [school+'/api_config/schedule',{mode:'demo',timeZone:'UTC'}],
    ['schools/demo-b/api_config/schedule',{mode:'unconfigured'}],
    ['users/alice/memberships/student__demo-a',{schoolId:'demo-a',role:'student',status:'active'}],
    [view+'/demo',base],[view+'/stale',base],
    [school+'/timetable_sessions/demo',base],
    [school+'/timetable_sessions/stale',{...base,studentUids:['bob']}],
    [round,{lessonId:'demo',lecturerUid:teacher,state:'open',expiresAt:new Date(instant+60000),kind:'regular',secret:'PRIVATE_QR'}],
    [round+'/records/bob',{uid:'bob',status:'present',recordedAt:new Date(instant)}],
  ]);
  function snapshot(path){return {id:path.split('/').at(-1),ref:ref(path),exists:documents.has(path),data:()=>documents.get(path)};}
  function ref(path,filters=[],isQuery=false){
    const q={path,filters,isQuery,collection:name=>ref(path+'/'+name),doc:id=>ref(path+'/'+id),
      where:(field,op,value)=>ref(path,[...filters,[field,op,value]],true),
      orderBy:()=>ref(path,filters,true),limit:()=>ref(path,filters,true),get:async()=>get(q)};
    return q;
  }
  function get(r){
    reads.push(r.path);
    if(!r.isQuery)return snapshot(r.path);
    return {docs:[...documents.keys()].filter(p=>p.startsWith(r.path+'/')&&
      p.split('/').length===r.path.split('/').length+1).map(snapshot).filter(d=>r.filters.every(([field,op,value])=>{
        const v=d.data()[field];
        return op==='=='?v===value:op==='>='?v.toMillis()>=value.getTime():v.toMillis()<value.getTime();
      }))};
  }
  const db={collection:name=>ref(name),runTransaction:async (fn,options)=>{
    transactionOptions.push(options);
    return fn({get:async r=>get(r),getAll:async(...rs)=>{batches.push(rs.map(r=>r.path));return rs.map(get);}});
  }};
  const repo=createFirestoreRepository(db,()=>new Date(instant));
  const list=()=>repo.schedule(uid,'demo-a','student',0);
  const opened=await list();
  assert.equal(opened.items.length,1,'stale projection must not expose an unassigned lesson');
  assert.equal(opened.items[0].id,'demo');
  assert.deepEqual(opened.items[0].studentAttendance,{status:'pending',hasRounds:true,activeUntil:new Date(instant+60000).toISOString()});
  assert.equal(opened.serverNow,new Date(instant).toISOString());
  assert.ok(reads.includes(view));
  assert.deepEqual(transactionOptions,[{readOnly:true}]);
  assert.equal(batches.length,2,'one canonical/auth batch and one private evidence batch');
  assert.ok(batches[0].includes('account_controls/alice'));
  assert.ok(batches[0].includes(school+'/timetable_sessions/demo'));
  assert.deepEqual(batches[1],[school+'/attendance_corrections/demo/students/alice',
    school+'/leave_requests/demo/students/alice',round+'/records/alice']);
  assert.ok(reads.includes(round+'/records/alice'));
  assert.ok(!reads.includes(round+'/records/bob'));
  assert.ok(!JSON.stringify(opened).includes('PRIVATE_QR'));
  assert.equal(opened.items[0].studentUids,undefined);
  documents.set(round+'/records/alice',{uid:'alice',status:'present',recordedAt:new Date(instant)});
  assert.equal((await list()).items[0].studentAttendance.status,'present');
  documents.set(round+'/records/alice',{uid:'alice',status:'late',recordedAt:new Date(instant)});
  assert.equal((await list()).items[0].studentAttendance.status,'late');
  documents.delete(round+'/records/alice');
  const leave=school+'/leave_requests/demo/students/alice';
  documents.set(leave,{schoolId:'demo-a',lessonId:'demo',studentUid:'alice',status:'approved',reviewedAt:new Date(instant),reason:'PRIVATE_REASON'});
  const excused=await list();
  assert.equal(excused.items[0].studentAttendance.status,'excused');
  assert.equal(excused.items[0].studentAttendance.leaveStatus,'approved');
  assert.ok(!JSON.stringify(excused).includes('PRIVATE_REASON'));
  documents.set(leave,{...documents.get(leave),status:'pending'});
  const pending=await list();
  assert.equal(pending.items[0].studentAttendance.status,'pending');
  assert.equal(pending.items[0].studentAttendance.leaveStatus,'pending');
  documents.delete(leave);
  documents.set(round,{...documents.get(round),state:'closed'});
  assert.deepEqual((await list()).items[0].studentAttendance,{status:'pending',hasRounds:true});
  instant=Date.parse('2026-01-01T09:31:00Z');
  assert.deepEqual((await list()).items[0].studentAttendance,{status:'absent',hasRounds:true});
  documents.delete(round);
  assert.deepEqual((await list()).items[0].studentAttendance,{status:'unrecorded',hasRounds:false});
  documents.set('account_controls/alice',{status:'suspended'});
  await assert.rejects(list(),e=>e.code==='ACCOUNT_RESTRICTED');
  documents.delete('account_controls/alice');
  documents.delete('users/alice/memberships/student__demo-a');
  await assert.rejects(list(),e=>e.code==='MEMBERSHIP_REQUIRED');
  reads.length=0;
  assert.deepEqual(await repo.schedule(uid,'demo-b','lecturer'),{source:'unconfigured',items:[]});
  assert.deepEqual(reads,['schools/demo-b/api_config/schedule']);
});

test('schedule DTO includes validated academic details without leaking member identities',()=>{
  const stamp=iso=>({toDate:()=>new Date(iso)});
  const base={title:'Demo',room:'A1',startAt:stamp('2026-01-01T08:00:00Z'),
    endAt:stamp('2026-01-01T09:00:00Z'),lecturerUid:'private-lecturer',
    studentUids:['private-student'],classCode:'IT01',sectionCode:'C101-05',
    lecturerName:'Demo Lecturer',groupCode:'05',academicYear:'2026-2027',credits:3,
    academicWeek:18,periodStart:1,periodEnd:2};
  const dto=sessionDto('s',base);
  assert.equal(dto.lecturerName,'Demo Lecturer');
  assert.equal(dto.sectionCode,'C101-05');
  assert.equal(dto.periodEnd,2);
  assert.equal(dto.academicWeek,18);
  assert.equal(dto.credits,3);
  assert.equal(dto.lecturerUid,undefined);
  assert.equal(dto.studentUids,undefined);
  const bad=sessionDto('s',{...base,credits:'3',periodEnd:0,academicWeek:61});
  assert.equal(bad.credits,undefined);
  assert.equal(bad.academicWeek,undefined);
  assert.equal(bad.periodStart,undefined);
});
test('batched school authorization preserves membership-first rejection and fails closed',async()=>{
  let grant={schoolId:'demo-a',role:'student',status:'active'},school={status:'active',name:'Synthetic'};
  let fail=false,calls=0;
  const handler=createApiHandler({verifyToken:async token=>({uid:token,email_verified:true}),repository:{
    schoolAccess:async(uid,id,role)=>{
      calls++;
      assert.deepEqual([uid,id,role],['alice','demo-a','student']);
      if(fail)throw Error('synthetic database unavailable');
      return {membership:grant,school};
    },
    membership:async()=>{assert.fail('unexpected redundant grant lookup');},
    school:async()=>{assert.fail('unexpected redundant school lookup');},
  }});
  const read=()=>request(handler,'/v1/schools/demo-a/workspace',{token:'alice',role:'student'});
  assert.equal((await read()).status,200);
  assert.equal(calls,1);
  grant=null;school=null;
  assert.equal((await read()).status,403);
  grant={schoolId:'demo-a',role:'student',status:'active'};
  assert.equal((await read()).status,404);
  fail=true;
  const failed=await read();
  assert.equal(failed.status,500);
  assert.equal(failed.body.error.code,'INTERNAL');
});

test('phase timing is opt-in and exposes only fixed numeric duration labels',async()=>{
  const repository={
    membership:async()=>({schoolId:'demo-a',role:'student',status:'active'}),
    school:async()=>({status:'active'}),
    schedule:async()=>({source:'demo',items:[]}),
  };
  for(const performanceTiming of [false,true]){
    const handler=createApiHandler({verifyToken:async()=>({uid:'private',email_verified:true}),repository,performanceTiming});
    const result=await request(handler,'/v1/schools/demo-a/schedule',{token:'private',role:'student'});
    assert.equal(result.status,200);
    if(performanceTiming)assert.match(result.headers['Server-Timing'],
      /^auth;dur=\d+\.\d{2}, access;dur=\d+\.\d{2}, repository;dur=\d+\.\d{2}, handler;dur=\d+\.\d{2}$/);
    else assert.equal(result.headers['Server-Timing'],undefined);
  }
});
