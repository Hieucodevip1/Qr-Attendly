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

test('Firestore repository reads only the scoped server-owned projection', async () => {
  const reads=[];
  const stamp=iso=>({toDate:()=>new Date(iso)});
  function ref(path) {
    return {
      collection(name) { return ref(path+'/'+name); },
      doc(id) { return ref(path+'/'+id); },
      where() { return this; }, orderBy() { return this; }, limit() { return this; },
      async get() {
        reads.push(path);
        if (path.endsWith('/api_config/schedule')) {
          return {exists:true,data:()=>({mode:path.includes('/demo-a/')?'demo':'unconfigured'})};
        }
        return {docs:[{id:'demo',data:()=>({title:'Demo',room:'A1',
          startAt:stamp('2026-01-01T08:00:00Z'),endAt:stamp('2026-01-01T09:00:00Z')})}]};
      },
    };
  }
  const db={collection:name=>ref(name)};
  const repo=createFirestoreRepository(db,()=>new Date('2026-01-01T00:00:00Z'));
  assert.equal((await repo.schedule('alice','demo-a','student')).source,'demo');
  assert.deepEqual(reads,[
    'schools/demo-a/api_config/schedule',
    'schools/demo-a/schedule_views/alice/roles/student/sessions',
  ]);
  reads.length=0;
  assert.deepEqual(await repo.schedule('alice','demo-b','lecturer'),{source:'unconfigured',items:[]});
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