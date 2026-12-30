'use strict';
const test=require('node:test'),assert=require('node:assert/strict'),http=require('node:http');
const {buildSyntheticDemo,buildScheduleDemo}=require('../scripts/demo-plan.cjs');
const {assertLocal,parseArgs}=require('../scripts/seed-demo.cjs');
const {createApiHandler}=require('../src/api.cjs');
const {createFirestoreRepository}=require('../src/firestore-repository.cjs');
const {createMemoryFirestore}=require('./helpers/memory-firestore.cjs');
const {runFourRoleWorkflow}=require('./helpers/four-role-workflow.cjs');

for (const stampISO of ['2027-01-05T01:00:00Z', '2026-12-30T17:25:00Z']) {
test('four-role integration over loopback HTTP with production API and repository (in-memory data adapter) · '+stampISO,async t=>{
  const stamp=new Date(stampISO),now=()=>stamp;
  const plan=buildSyntheticDemo(now());
  const {docs,db}=createMemoryFirestore(new Map(plan.documents.map(r=>[r.path,r.data])));
  const identities=new Map(plan.users.map(u=>[u.uid,{uid:u.uid,email:u.email,email_verified:true,auth_time:Math.floor(+stamp/1000),displayName:u.name}]));
  const authDirectory={getUser:async uid=>{if(!identities.has(uid))throw Error('Not found');return identities.get(uid);},
    listUsers:async()=>({users:[...identities.values()]})};
  const repository=createFirestoreRepository(db,now,async uids=>new Map(uids.map(uid=>[uid,identities.get(uid)?.displayName||''])),{local:true,authDirectory,documentId:'__name__'});
  const api=createApiHandler({repository,verifyToken:async token=>{
    const identity=identities.get(token);if(!identity)throw Error('Invalid synthetic token');return identity;
  }});
  const server=http.createServer(async(req,res)=>{
    try{
      const url=new URL(req.url,'http://127.0.0.1'),parts=[];
      for await(const part of req)parts.push(part);
      const body=parts.length?JSON.parse(Buffer.concat(parts).toString('utf8')):undefined;
      await api({method:req.method,path:url.pathname,query:Object.fromEntries(url.searchParams),body,get:key=>req.headers[key]},
        {set:(key,value)=>res.setHeader(key,value),status(code){res.statusCode=code;return this;},json(value){res.setHeader('content-type','application/json');res.end(JSON.stringify(value));}});
    }catch(_){res.statusCode=500;res.end('{}');}
  });
  await new Promise((resolve,reject)=>{server.once('error',reject);server.listen(0,'127.0.0.1',resolve);});
  t.after(()=>new Promise(resolve=>server.close(resolve)));
  const base='http://127.0.0.1:'+server.address().port;
  const request=async(path,actor,body)=>{
    const r=await fetch(base+path,{method:body==null?'GET':'POST',headers:{
      ...(actor?{Authorization:'Bearer '+actor}:{}),...(body==null?{}:{'content-type':'application/json'})},
      ...(body==null?{}:{body:JSON.stringify(body)})});
    return {status:r.status,body:await r.json()};
  };
  const result=await runFourRoleWorkflow({request,now,check:label=>t.diagnostic(label)});
  assert.ok(docs.has('schools/demo-api-school/attendance_rounds/'+result.roundId+'/records/demo-api-student'));
});
}

const lesson=(overrides={})=>({title:'Synthetic test course',courseCode:'SYN101',sectionCode:'SYN-1',classCode:'DEMO-GROUP',
  lecturerNumber:1,credits:3,room:'TEST-A',startAt:'2027-01-04T07:00:00+07:00',endAt:'2027-01-04T08:40:00+07:00',periodStart:1,periodEnd:2,...overrides});
const config=rows=>({version:1,schoolName:'Synthetic demo university',academicYear:'2026-2027',semester:'HK1',termStart:'2027-01-04',termWeeks:24,lessons:rows});
test('private timetable plan keeps all student occurrences but maps each teacher only to assigned lessons and grants all four roles',()=>{
  const data=config([lesson(),lesson({lecturerNumber:2,sectionCode:'SYN-2',startAt:'2027-01-04T09:00:00+07:00',endAt:'2027-01-04T10:40:00+07:00'})]);
  const plan=buildScheduleDemo(data,new Date('2027-01-01T00:00:00Z'));
  const paths=plan.documents.map(d=>d.path);
  assert.equal(plan.sessions.length,2);assert.equal(plan.users.length,5);
  assert.equal(plan.schoolId,'demo-personal-school');
  assert.equal(paths.filter(s=>s.includes('/schedule_views/demo-personal-student/')).length,2);
  for(const n of ['01','02'])assert.equal(paths.filter(s=>s.includes('/schedule_views/demo-personal-lecturer-'+n+'/')).length,1);
  assert.ok(paths.includes('users/demo-personal-representative/school_admins/demo-personal-school'));
  assert.ok(paths.includes('admins/demo-personal-platform'));
  assert.notEqual(plan.schoolId,buildSyntheticDemo().schoolId);
  assert.equal(plan.fingerprint,buildScheduleDemo(data,new Date()).fingerprint);
  assert.equal(plan.sessions[0].lecturerName,'Giảng viên demo 01');
  assert.equal(plan.sessions[0].academicWeek,1);
  assert.equal(plan.documents.find(r=>r.path==='schools/demo-personal-school').data.termWeeks,24);
  assert.equal(plan.sessions[0].startAt.toISOString(),'2027-01-04T00:00:00.000Z');
});
test('private plan rejects collisions, duplicate IDs including across chunks, invalid dates and arbitrary fields',()=>{
  assert.throws(()=>buildScheduleDemo(config([lesson(),lesson({sectionCode:'SYN-2',lecturerNumber:2})])),/Overlapping/);
  const rows=Array.from({length:21},(_,i)=>lesson({startAt:new Date(Date.UTC(2027,0,4+i,0)).toISOString(),endAt:new Date(Date.UTC(2027,0,4+i,1)).toISOString()}));
  rows[20]=lesson({...rows[0],sectionCode:'SYN-NEW'});
  assert.throws(()=>buildScheduleDemo(config(rows)),/Overlapping/);
  assert.throws(()=>buildScheduleDemo(config([lesson({startAt:'2027-02-30T07:00:00+07:00'})])),/invalid/i);
  assert.throws(()=>buildScheduleDemo(config([lesson({uid:'real-id'})])),/metadata/);
  assert.throws(()=>buildScheduleDemo(config([lesson({academicWeek:7})])),/academicWeek/);
  assert.throws(()=>buildScheduleDemo({...config([lesson()]),termStart:'2027-01-05'}),/Monday/);
  assert.throws(()=>buildScheduleDemo(config([lesson({credits:'3'})])),/numeric/);
});
test('local seed denies cloud/non-loopback hosts, disallows mixed demo switches',()=>{
  const env={FIRESTORE_EMULATOR_HOST:'127.0.0.1:8188',FIREBASE_AUTH_EMULATOR_HOST:'localhost:9099',GCLOUD_PROJECT:'demo-qr-attendly'};
  assert.doesNotThrow(()=>assertLocal(env));
  assert.throws(()=>assertLocal({...env,GCLOUD_PROJECT:'real-school'}),/non-demo/);
  assert.throws(()=>assertLocal({...env,FIRESTORE_EMULATOR_HOST:'example.test:8188'}),/local emulator/);
  assert.throws(()=>assertLocal({}),/local emulator/);
  assert.deepEqual(parseArgs(['--schedule-file','local.json']),{scheduleFile:'local.json'});
  assert.throws(()=>parseArgs(['--schedule-file','local.json','--reminder-demo']),/Usage/);
});

test('semester-sized personal seed resumes an interrupted chunk, keeps access closed until complete and does not overwrite history',async()=>{
  const {writePersonalPlan}=require('../scripts/seed-demo.cjs');
  const lessons=Array.from({length:180},(_,i)=>lesson({
    startAt:new Date(Date.UTC(2027,0,4+Math.floor(i/2),i%2*3)).toISOString(),
    endAt:new Date(Date.UTC(2027,0,4+Math.floor(i/2),i%2*3+1)).toISOString(),
  }));
  const plan=buildScheduleDemo(config(lessons));
  assert.ok(plan.documents.length>500);
  const {db,docs,lastWrites}=createMemoryFirestore();
  const root='schools/demo-personal-school',membership='users/demo-personal-student/memberships/student__demo-personal-school';
  const actualRun=db.runTransaction;
  let failed=false,provisionCalls=0;
  db.runTransaction=async fn=>{
    if(!failed&&docs.get(root)?.demoSeedNext===300){failed=true;throw Error('Injected interrupted chunk');}
    const result=await actualRun(fn);
    assert.ok(lastWrites()<=301,'bounded transaction');
    if(docs.get(root)?.status==='provisioning')assert.equal(docs.has(membership),false);
    return result;
  };
  const provision=async()=>{provisionCalls++;};
  await assert.rejects(writePersonalPlan(db,plan,provision),/interrupted chunk/);
  assert.equal(docs.get(root).status,'provisioning');
  assert.equal(docs.get(root).demoSeedNext,300);
  assert.equal(docs.has(membership),false);
  const repo=createFirestoreRepository(db,()=>new Date('2027-01-04T00:00:00Z'));
  assert.equal(await repo.membership('demo-personal-student',plan.schoolId,'student'),null);
  await writePersonalPlan(db,plan,provision);
  assert.equal(docs.get(root).status,'active');
  assert.equal(docs.get(root).demoSeedState,'complete');
  assert.equal(docs.has(membership),true);
  const fullWeek=await repo.schedule('demo-personal-student',plan.schoolId,'student',0);
  assert.equal(fullWeek.termWeeks,24);assert.equal(fullWeek.termWeek,0);assert.equal(fullWeek.items.length,14);
  const lastWeek=await repo.schedule('demo-personal-student',plan.schoolId,'student',23);
  assert.equal(lastWeek.termWeek,23);assert.equal(lastWeek.items.length,0);
  await assert.rejects(repo.schedule('demo-personal-student',plan.schoolId,'student',24),e=>e.code==='INVALID_WEEK');
  const historicRepo=createFirestoreRepository(db,()=>new Date('2030-01-01T00:00:00Z'));
  const historic=await historicRepo.schedule('demo-personal-student',plan.schoolId,'student',0);
  assert.equal(historic.archived,true);assert.equal(historic.items.length,14);
  assert.equal([...docs.keys()].filter(p=>p.startsWith(root+'/timetable_sessions/')).length,180);
  const first=root+'/timetable_sessions/'+plan.sessions[0].sessionId;
  docs.set(first,{...docs.get(first),status:'cancelled'});
  assert.equal((await writePersonalPlan(db,plan,provision)).alreadySeeded,true);
  assert.equal(docs.get(first).status,'cancelled');
  assert.equal(provisionCalls,2);
  const changed=buildScheduleDemo(config([lesson()]));
  await assert.rejects(writePersonalPlan(db,changed,provision),/Different personal demo/);
  assert.equal(provisionCalls,2);
});
