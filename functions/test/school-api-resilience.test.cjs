'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {createHash}=require('node:crypto');
const {createMemoryFirestore}=require('./helpers/memory-firestore.cjs');
const {parseConfigs,runSchoolSync,runSchoolSyncs,createSchoolApiAdmin,lessonId}=require('../src/school-api-integration.cjs');
const {createAttendanceRepository}=require('../src/attendance-repository.cjs');
const {parseAttendance}=require('../src/attendance.cjs');
const {runSchoolAttendanceSync,runSchoolAttendanceSyncs}=require('../src/school-attendance-outbox.cjs');
const school='school-a',root='school_api_sync/'+school,setting=root+'/settings/attendance',queue=root+'/attendance_outbox/';
const config=(id=school)=>({schoolId:id,url:'https://school.example/feed',token:'synthetic-inbound-token-not-real',attendance:{url:'https://school.example/receipts',token:'synthetic-outbound-token-not-real'}});
const feed=id=>new Response(JSON.stringify({version:1,schoolId:id,timeZone:'Asia/Ho_Chi_Minh',events:[],hasMore:false}),{headers:{'Content-Type':'application/json'}});
const ack=(body,choose=()=> 'accepted')=>new Response(JSON.stringify({version:1,schoolId:body.schoolId,results:body.events.map(e=>({eventId:e.id,status:choose(e)}))}),{headers:{'Content-Type':'application/json'}});
function fixture(){
  const {db,docs}=createMemoryFirestore(new Map([['schools/'+school,{status:'active'}]]));
  let time=Date.parse('2027-01-07T01:00:00Z');
  const now=()=>new Date(time),advance=ms=>{time+=ms;},resume=path=>{time=+docs.get(path).retryAt+1;};
  return {db,docs,now,advance,resume};
}
test('configuration validates independent endpoints and timeout without breaking valid inbound',()=>{
  const c=config();
  assert.equal(parseConfigs(JSON.stringify([c])).configs[0].attendance.url,c.attendance.url);
  for(const attendance of [{...c.attendance,url:'http://school.example'}, {...c.attendance,timeoutMs:9000}, {...c.attendance,token:'short'}]){
    const r=parseConfigs(JSON.stringify([{...c,attendance}]));
    assert.equal(r.configs.length,1);assert.equal(r.configs[0].attendance,undefined);assert.equal(r.invalidCount,1);
  }
  assert.equal(parseConfigs(JSON.stringify([{...c,timeoutMs:2000}])).configs.length,0);
});
test('three failures open breaker; Retry-After honored; administrator cannot bypass; half-open recovery',async()=>{
  const f=fixture(),{db,docs,now}=f;
  docs.set('users/rep/school_admins/'+school,{schoolId:school,role:'school_admin',status:'active'});
  let calls=0;
  const fetcher=async()=>{calls++;return new Response('',{status:429,headers:{'Retry-After':'1800'}});};
  for(let i=0;i<3;i++){
    const r=await runSchoolSync(db,config(),{now,fetcher});
    assert.equal(r.status,'error');assert.ok(+docs.get(root).retryAt-+now()>=1800000);
    if(i<2)f.resume(root);
  }
  assert.equal(docs.get(root).circuitState,'open');
  const admin=createSchoolApiAdmin(db,now);
  assert.equal((await admin('rep',school,'request')).requestPending,true);
  assert.equal((await runSchoolSync(db,config(),{now,fetcher})).status,'skipped');assert.equal(calls,3);
  assert.equal((await admin('rep',school,'status')).stale,true);
  f.resume(root);
  const recovered=await runSchoolSync(db,config(),{now,fetcher:async()=>{
    assert.equal(docs.get(root).circuitState,'half_open');return feed(school);
  }});
  assert.equal(recovered.status,'success');assert.equal(docs.get(root).circuitState,'closed');
  assert.equal(docs.get(root).failures,0);assert.equal((await admin('rep',school,'status')).stale,false);
});
test('20 schools: slow first tenant does not impose a batch barrier, peak 4',async()=>{
  const {db,docs,now}=fixture(),configs=Array.from({length:20},(_,i)=>({...config('school-'+i),url:'https://school-'+i+'.example/feed'}));
  for(const c of configs)docs.set('schools/'+c.schoolId,{status:'active'});
  let release,entered;const gate=new Promise(r=>release=r),fifth=new Promise(r=>entered=r);
  let active=0,peak=0;
  const syncing=runSchoolSyncs(db,configs,{now,fetcher:async(url)=>{
    const id=url.hostname.split('.')[0];active++;peak=Math.max(peak,active);
    if(id==='school-0'){await gate;active--;return new Response('',{status:503});}
    if(id==='school-4')entered();
    active--;return feed(id);
  }});
  try{await Promise.race([fifth,new Promise((_,reject)=>{const timer=setTimeout(()=>reject(Error('next tenant blocked')),1000);timer.unref();})]);}
  finally{release();}
  const result=await syncing;
  assert.equal(result[0].status,'error');assert.equal(result.slice(1).filter(r=>r.status==='success').length,19);assert.ok(peak<=4);
});
async function qrFixture({enabled=true,mapping=true}={}){
  const f=fixture(),{db,docs,now}=f,id=lessonId('external-lesson'),lessonPath='schools/'+school+'/timetable_sessions/'+id;
  docs.set(lessonPath,{schoolId:school,provider:'school_api',lecturerUid:'teacher',studentUids:['student'],title:'Testing',
    startAt:new Date(+now()-60000),endAt:new Date(+now()+1800000)});
  docs.set('users/teacher/memberships/lecturer__'+school,{schoolId:school,role:'lecturer',status:'active'});
  docs.set('users/student/memberships/student__'+school,{schoolId:school,role:'student',status:'active',source:'school_api',sourceMemberId:'official-student'});
  docs.set(setting,{enabled});
  if(mapping)docs.set(root+'/lesson_links/'+id,{schoolId:school,localLessonId:id,externalLessonId:'external-lesson'});
  const repo=createAttendanceRepository(db,now),loc={latitude:13,longitude:109,accuracy:5,mocked:false};
  const opened=await repo('teacher',school,'open',parseAttendance('open',{lessonId:id,...loc,radius:50,durationMinutes:5,lateAfterMinutes:2}));
  const scan=()=>repo('student',school,'check-in',parseAttendance('check-in',{qr:opened.qr,...loc,deviceId:'a'.repeat(64)}));
  return {...f,opened,scan,receipt:'schools/'+school+'/attendance_rounds/'+opened.sessionId+'/records/student'};
}
const outbox=f=>[...f.docs.entries()].filter(([p])=>p.startsWith(queue));
test('valid QR persists receipt and a minimal school event atomically; repeat does not enqueue twice; delivery outage is independent',async()=>{
  const f=await qrFixture();
  assert.equal((await f.scan()).alreadyRecorded,false);assert.equal((await f.scan()).alreadyRecorded,true);
  assert.ok(f.docs.has(f.receipt));assert.equal(outbox(f).length,1);
  const [path,row]=outbox(f)[0];
  assert.equal(row.event.lessonId,'external-lesson');assert.equal(row.event.studentId,'official-student');
  assert.equal(row.event.id,path.split('/').at(-1));assert.equal(Object.keys(row.event).length,7);
  assert.equal((await runSchoolAttendanceSync(f.db,config(),{now:f.now,fetcher:async()=>{throw Error('unavailable');}})).status,'error');
  assert.equal(f.docs.get(path).state,'pending');assert.ok(f.docs.has(f.receipt));
  f.resume(setting);
  const r=await runSchoolAttendanceSync(f.db,config(),{now:f.now,fetcher:async(url,req)=>{
    assert.equal(req.redirect,'error');assert.equal(req.headers.Authorization,'Bearer '+config().attendance.token);
    const body=JSON.parse(req.body);assert.deepEqual(body.events,[row.event]);return ack(body,()=> 'duplicate');
  }});
  assert.equal(r.sent,1);assert.equal(f.docs.get(path).state,'sent');
});
test('opt-in required; missing verified mapping records QR and queues review without exposing guessed IDs',async()=>{
  const off=await qrFixture({enabled:false});await off.scan();assert.equal(outbox(off).length,0);assert.ok(off.docs.has(off.receipt));
  const missing=await qrFixture({mapping:false});await missing.scan();assert.ok(missing.docs.has(missing.receipt));
  const row=outbox(missing)[0][1];assert.equal(row.state,'dead_letter');assert.equal(row.event,undefined);
  let calls=0;await runSchoolAttendanceSync(missing.db,config(),{now:missing.now,fetcher:async()=>{calls++;}});
  assert.equal(calls,0);
});
function enqueue(f,id,n){
  const key=createHash('sha256').update(id+':'+n).digest('hex'),prefix='school_api_sync/'+id+'/attendance_outbox/';
  f.docs.set(prefix+key,{schoolId:id,state:'pending',attempts:0,createdAt:f.now(),nextAttemptAt:f.now(),event:{
    id:key,schoolId:id,lessonId:'lesson',studentId:'student-'+n,status:'present',roundKind:'regular',recordedAt:f.now().toISOString()}});
  return prefix+key;
}
test('101 receipts batched 100 + 1; partial acknowledgement handles retry and rejection independently',async()=>{
  const f=fixture();f.docs.set(setting,{enabled:true});for(let i=0;i<101;i++)enqueue(f,school,i);
  const sizes=[];
  const r=await runSchoolAttendanceSync(f.db,config(),{now:f.now,fetcher:async(url,req)=>{
    const body=JSON.parse(req.body);sizes.push(body.events.length);return ack(body,e=>e.studentId==='student-100'?'retry':e.studentId==='student-99'?'rejected':'accepted');
  }});
  assert.ok(sizes.every(n=>n<=100));
  // If the first batch contains a partial response, a later scheduled run drains the remaining ready event.
  const next=await runSchoolAttendanceSync(f.db,config(),{now:f.now,fetcher:async(url,req)=>{const body=JSON.parse(req.body);sizes.push(body.events.length);return ack(body);}});
  assert.equal(r.sent+next.sent,99);assert.deepEqual(sizes,[100,1]);
  assert.equal(outbox(f).filter(([,v])=>v.state==='sent').length,99);
  assert.equal(outbox(f).filter(([,v])=>v.state==='dead_letter').length,1);
  assert.equal(outbox(f).filter(([,v])=>v.state==='pending').length,1);
});
test('foreign tenant or missing acknowledgement cannot mark receipt sent; an independent tenant can succeed',async()=>{
  const f=fixture(),other='school-b';f.docs.set('schools/'+other,{status:'active'});
  f.docs.set(setting,{enabled:true});f.docs.set('school_api_sync/'+other+'/settings/attendance',{enabled:true});
  const a=enqueue(f,school,1),b=enqueue(f,other,1);
  const results=await runSchoolAttendanceSyncs(f.db,[config(),config(other)],{now:f.now,fetcher:async(url,req)=>{
    const body=JSON.parse(req.body);return body.schoolId===school?ack({...body,schoolId:other}):ack(body);
  }});
  assert.equal(results[0].status,'error');assert.equal(f.docs.get(a).state,'pending');assert.equal(f.docs.get(b).state,'sent');
  f.resume(setting);const second=await runSchoolAttendanceSync(f.db,config(),{now:f.now,fetcher:async(url,req)=>ack({...JSON.parse(req.body),events:[]})});
  assert.equal(second.status,'error');assert.equal(f.docs.get(a).state,'pending');
});
test('duplicate outbox document aborts the entire new QR transaction rather than losing its receipt',async()=>{
  const f=await qrFixture();
  const key=createHash('sha256').update(JSON.stringify([school,f.opened.sessionId,'student'])).digest('hex');
  f.docs.set(queue+key,{state:'pending'});
  await assert.rejects(f.scan(),/duplicate/);
  assert.equal(f.docs.has(f.receipt),false);
  assert.equal([...f.docs.keys()].filter(p=>p.includes('/attendance_rounds/'+f.opened.sessionId+'/devices/')).length,0);
});
test('a lost lease does not acknowledge a receipt; the next worker retries the identical event',async()=>{
  const f=fixture();f.docs.set(setting,{enabled:true});const path=enqueue(f,school,5),event=f.docs.get(path).event;
  const first=await runSchoolAttendanceSync(f.db,config(),{now:f.now,fetcher:async(url,req)=>{
    const body=JSON.parse(req.body);assert.deepEqual(body.events,[event]);f.advance(5*60000+1);return ack(body);
  }});
  assert.equal(first.status,'lease_lost');assert.equal(f.docs.get(path).state,'pending');
  const again=await runSchoolAttendanceSync(f.db,config(),{now:f.now,fetcher:async(url,req)=>{
    const body=JSON.parse(req.body);assert.deepEqual(body.events,[event]);return ack(body,()=> 'duplicate');
  }});
  assert.equal(again.sent,1);assert.equal(f.docs.get(path).state,'sent');
});
test('ten explicitly requested retries require review; persistent network failure is not permanent rejection',async()=>{
  const f=fixture();f.docs.set(setting,{enabled:true});const path=enqueue(f,school,7);
  f.docs.get(path).attempts=9;
  const response=await runSchoolAttendanceSync(f.db,config(),{now:f.now,fetcher:async(url,req)=>ack(JSON.parse(req.body),()=> 'retry')});
  assert.equal(response.review,1);assert.equal(f.docs.get(path).state,'dead_letter');
  const p=enqueue(f,school,8);f.docs.get(p).attempts=9;
  const error=await runSchoolAttendanceSync(f.db,config(),{now:f.now,fetcher:async()=>{throw Error('timeout');}});
  assert.equal(error.status,'error');assert.equal(f.docs.get(p).state,'pending');assert.equal(f.docs.get(p).attempts,9);
});
