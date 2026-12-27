'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {parseAttendance,newRound,roundView,verifyQr,verifyLocation,recordStatus}=require('../src/attendance.cjs');
const {createAttendanceRepository}=require('../src/attendance-repository.cjs');
const {createApiHandler}=require('../src/api.cjs');
const time=Date.parse('2026-12-26T10:00:00Z'), schoolId='school-a', lessonId='lesson-1';
const teacher='teacher', a='student-a', b='student-b';
const loc={latitude:13,longitude:109,accuracy:5,mocked:false};
const lesson={schoolId,lecturerUid:teacher,studentUids:[a,b],title:'Testing',
  startAt:new Date(time-60000),endAt:new Date(time+30*60000)};
const settings={lessonId,radius:50,durationMinutes:5,lateAfterMinutes:2,...loc};
const openData=()=>parseAttendance('open',settings);
const check=(qr,overrides={})=>parseAttendance('check-in',{qr,deviceId:'a'.repeat(64),...loc,...overrides});
const code=name=>e=>e.code===name;
test('request bounds, simulated-location flag, and low accuracy are enforced',()=>{
  for(const bad of [{radius:10},{durationMinutes:11},{lateAfterMinutes:6},{latitude:91},{extra:1}])
    assert.throws(()=>parseAttendance('open',{...settings,...bad}),code('INVALID_ATTENDANCE'));
  assert.throws(()=>parseAttendance('open',{...settings,mocked:true}),code('MOCKED_LOCATION'));
  assert.throws(()=>parseAttendance('open',{...settings,accuracy:55}),code('LOW_ACCURACY'));
});
test('QR rotates, rejects tampering and wrong school, excludes secret',()=>{
  const {id,record}=newRound(lesson,teacher,openData(),time);
  const first=roundView(schoolId,lessonId,id,record,time);
  const second=roundView(schoolId,lessonId,id,record,time+20000);
  assert.notEqual(first.qr,second.qr);
  assert.equal(first.secret,undefined);assert.equal(first.center,undefined);
  assert.doesNotThrow(()=>verifyQr(schoolId,record,check(first.qr).token,time));
  assert.throws(()=>verifyQr(schoolId,record,check(first.qr).token,time+20000),code('QR_EXPIRED'));
  assert.throws(()=>verifyQr('other-school',record,check(first.qr).token,time),code('INVALID_QR'));
  const tampered=first.qr.slice(0,-1)+(first.qr.endsWith('0')?'1':'0');
  assert.throws(()=>verifyQr(schoolId,record,check(tampered).token,time),code('INVALID_QR'));
  assert.throws(()=>verifyQr(schoolId,record,check(first.qr).token,time+300000),code('SESSION_CLOSED'));
});
test('lesson window, GPS distance and late threshold',()=>{
  const {record}=newRound(lesson,teacher,openData(),time);
  assert.equal(verifyLocation(record,loc),0);
  assert.throws(()=>verifyLocation(record,{...loc,latitude:13.01}),code('OUTSIDE_RADIUS'));
  assert.equal(recordStatus(record,time+120000),'present');
  assert.equal(recordStatus(record,time+120001),'late');
  assert.throws(()=>newRound({...lesson,startAt:new Date(time+16*60000)},teacher,openData(),time),code('OUTSIDE_LESSON_WINDOW'));
});
function fixture(){
  const docs=new Map([
    ['schools/'+schoolId,{status:'active'}],
    ['schools/'+schoolId+'/timetable_sessions/'+lessonId,lesson],
    ['users/'+teacher+'/memberships/lecturer__'+schoolId,{schoolId,role:'lecturer',status:'active'}],
    ...[a,b,'outsider'].map(uid=>['users/'+uid+'/memberships/student__'+schoolId,{schoolId,role:'student',status:'active'}]),
    ['users/other-teacher/memberships/lecturer__'+schoolId,{schoolId,role:'lecturer',status:'active'}],
  ]);
  const preReads=[];
  let onPreRead;
  function ref(path){return {path,collection(n){return ref(path+'/'+n);},doc(n){return ref(path+'/'+n);},
    async get(){const value=docs.get(path);preReads.push(path);onPreRead?.(path);return {data:()=>value};}};}
  const transactions=[];
  const db={collection:n=>ref(n),runTransaction:async (fn,options)=>{
    const writes=[],trace={options,batches:[],single:[],writes};
    transactions.push(trace);
    const read=r=>({exists:docs.has(r.path),data:()=>docs.get(r.path)});
    const val=await fn({get:async r=>{trace.single.push(r.path);return read(r);},
      getAll:async(...refs)=>{trace.batches.push(refs.map(r=>r.path));return refs.map(read);},
      create:(r,d)=>{if(docs.has(r.path))throw Error('duplicate');writes.push([r.path,d]);},
      set:(r,d)=>writes.push([r.path,d]),update:(r,d)=>writes.push([r.path,{...docs.get(r.path),...d}])});
    if(options?.readOnly)assert.equal(writes.length,0,'read-only status must not write');
    for(const [path,data] of writes)docs.set(path,data);
    return val;
  }};
  let stamp=time;
  return {docs,transactions,preReads,setPreRead:fn=>{onPreRead=fn;},
    run:createAttendanceRepository(db,()=>new Date(stamp)),advance:ms=>stamp+=ms};
}
test('assigned lecturer, authorized student, one installation per round, repeat and close/reopen',async()=>{
  const {run,docs,advance}=fixture();
  await assert.rejects(run('other-teacher',schoolId,'open',openData()),code('NOT_ASSIGNED'));
  const opened=await run(teacher,schoolId,'open',openData());
  const notices=[...docs.entries()].filter(([path])=>path.includes('/notification_inboxes/'));
  assert.equal(notices.length,2);
  assert.ok(notices.every(([path,d])=>!path.includes('outsider')&&d.type==='attendance_open'&&d.roundId===opened.sessionId&&d.secret===undefined&&d.center===undefined));
  await assert.rejects(run(teacher,schoolId,'open',openData()),code('SESSION_ALREADY_OPEN'));
  await assert.rejects(run('outsider',schoolId,'check-in',check(opened.qr)),code('NOT_ASSIGNED'));
  await assert.rejects(run(a,schoolId,'check-in',check(opened.qr,{lessonId:'different'})),code('WRONG_LESSON'));
  await assert.rejects(run(a,schoolId,'check-in',check(opened.qr,{latitude:13.01})),code('OUTSIDE_RADIUS'));
  const first=await run(a,schoolId,'check-in',check(opened.qr));
  assert.equal(first.status,'present');assert.equal(first.alreadyRecorded,false);
  assert.equal((await run(a,schoolId,'check-in',check(opened.qr))).alreadyRecorded,true);
  await assert.rejects(run(b,schoolId,'check-in',check(opened.qr)),code('DEVICE_USED'));
  const rec=docs.get('schools/'+schoolId+'/attendance_rounds/'+opened.sessionId+'/records/'+a);
  assert.equal(rec.latitude,undefined);assert.equal(rec.deviceId,undefined);
  advance(121000);
  const refreshed=await run(teacher,schoolId,'status',{lessonId});
  assert.equal((await run(b,schoolId,'check-in',check(refreshed.qr,{deviceId:'b'.repeat(64)}))).status,'late');
  await run(teacher,schoolId,'close',{lessonId,sessionId:opened.sessionId});
  await assert.rejects(run(a,schoolId,'check-in',check(refreshed.qr)),code('SESSION_CLOSED'));
  const reopened=await run(teacher,schoolId,'open',openData());
  assert.notEqual(reopened.sessionId,opened.sessionId);
  await assert.rejects(run(teacher,schoolId,'close',{lessonId,sessionId:opened.sessionId}),code('SESSION_CHANGED'));
  assert.equal((await run(b,schoolId,'check-in',check(reopened.qr))).status,'present');
});
test('REST requires authenticated school membership and assigned role',async()=>{
  const calls=[];
  const handler=createApiHandler({verifyToken:async token=>({uid:token,email_verified:true}),
    repository:{school:async()=>({status:'active'}),membership:async(uid,school,role)=>
      school===schoolId&&((uid===teacher&&role==='lecturer')||(uid===a&&role==='student'))
        ?{schoolId:school,role,status:'active'}:null,
      attendance:async(...args)=>{calls.push(args);return {schoolId};}}});
  async function req(uid,action,body,school=schoolId,method='POST'){
    const out={};
    await handler({method,path:'/v1/schools/'+school+'/attendance/'+action,body,query:{},
      get:()=>uid?'Bearer '+uid:''},{set(){},status(n){out.status=n;return this;},json(v){out.body=v;}});
    return out;
  }
  assert.equal((await req(a,'open',settings)).status,403);
  assert.equal((await req(teacher,'open',settings,'other-school')).status,403);
  assert.equal((await req(null,'open',settings)).status,401);
  assert.equal((await req(teacher,'open',{...settings,radius:2})).status,400);
  assert.equal((await req(teacher,'status',{lessonId},schoolId,'GET')).status,405);
  assert.equal(calls.length,0);
  assert.equal((await req(teacher,'open',settings)).status,200);
  assert.equal(calls.length,1);
});

test('post-lesson opening requires a reason and keeps supplemental records separate',async()=>{
  const {run,docs,advance}=fixture();
  const first=await run(teacher,schoolId,'open',openData());
  assert.equal(first.kind,'regular');
  assert.equal(first.activeUntil,first.expiresAt);
  await run(a,schoolId,'check-in',check(first.qr));
  advance(31*60000);
  const status=await run(teacher,schoolId,'status',{lessonId});
  assert.equal(status.active,false);
  assert.equal(status.extensionUntil,new Date(time+60*60000).toISOString());
  await assert.rejects(run(teacher,schoolId,'open',openData()),code('EXTENSION_REASON_REQUIRED'));
  const supplemental=await run(teacher,schoolId,'open',parseAttendance('open',{...settings,reason:'Class ran over'}));
  assert.equal(supplemental.kind,'supplemental');
  assert.notEqual(supplemental.sessionId,first.sessionId);
  const base='schools/'+schoolId+'/attendance_rounds/';
  assert.equal(docs.get(base+supplemental.sessionId).extensionReason,'Class ran over');
  assert.equal(supplemental.extensionReason,undefined);
  const receipt=await run(a,schoolId,'check-in',check(supplemental.qr));
  assert.equal(receipt.kind,'supplemental');
  assert.equal(docs.get(base+first.sessionId+'/records/'+a).kind,'regular');
  assert.equal(docs.get(base+supplemental.sessionId+'/records/'+a).kind,'supplemental');
  advance(29*60000);
  await assert.rejects(run(teacher,schoolId,'open',parseAttendance('open',{...settings,reason:'Class ran over'})),code('OUTSIDE_LESSON_WINDOW'));
});
test('school may disable extension or cap it, and a round cannot exceed the boundary',async()=>{
  const {run,docs,advance}=fixture();
  const config='schools/'+schoolId+'/api_config/attendance';
  docs.set(config,{postLessonGraceMinutes:0});
  advance(30*60000);
  const request=parseAttendance('open',{...settings,reason:'Class ran over'});
  await assert.rejects(run(teacher,schoolId,'open',request),code('OUTSIDE_LESSON_WINDOW'));
  docs.set(config,{postLessonGraceMinutes:2});
  advance(60000);
  const round=await run(teacher,schoolId,'open',request);
  assert.equal(round.expiresAt,new Date(time+32*60000).toISOString());
  assert.throws(()=>parseAttendance('open',{...settings,reason:'x'.repeat(201)}),code('INVALID_ATTENDANCE'));
});

test('check-in uses one authoritative locked batch and atomic writes; status is read-only',async()=>{
  const {run,docs,transactions,preReads}=fixture();
  const root='schools/'+schoolId;
  const opened=await run(teacher,schoolId,'open',openData());
  const qr=opened.qr,round=root+'/attendance_rounds/'+opened.sessionId;
  await run(teacher,schoolId,'status',{lessonId});
  assert.deepEqual(transactions.at(-1).options,{readOnly:true});
  assert.equal(transactions.at(-1).writes.length,0);
  await run(a,schoolId,'check-in',check(qr));
  const trace=transactions.at(-1);
  assert.equal(trace.options,undefined,'check-in must remain a read-write transaction');
  assert.deepEqual(trace.single,[]);
  assert.deepEqual(preReads,[round]);
  assert.equal(trace.batches.length,1);
  assert.deepEqual(trace.batches[0].slice(0,6),['account_controls/'+a,root,
    'users/'+a+'/memberships/student__'+schoolId,round,root+'/timetable_sessions/'+lessonId,round+'/records/'+a]);
  assert.match(trace.batches[0][6],/\/devices\/[a-f0-9]{64}$/);
  assert.equal(trace.writes.length,2);
  // No cached authorization: even an earlier valid QR/record cannot bypass
  // account suspension, membership changes, cancellation or revocation.
  docs.set('account_controls/'+a,{status:'suspended'});
  await assert.rejects(run(a,schoolId,'check-in',check(qr)),code('ACCOUNT_RESTRICTED'));
  assert.equal(transactions.at(-1).writes.length,0);
  docs.delete('account_controls/'+a);
  const member='users/'+a+'/memberships/student__'+schoolId;
  docs.set(member,{schoolId,role:'student',status:'revoked'});
  await assert.rejects(run(a,schoolId,'check-in',check(qr)),code('MEMBERSHIP_REQUIRED'));
  docs.set(member,{schoolId,role:'student',status:'active'});
  docs.set(root+'/timetable_sessions/'+lessonId,{...lesson,studentUids:[b]});
  await assert.rejects(run(a,schoolId,'check-in',check(qr)),code('NOT_ASSIGNED'));
  assert.equal(transactions.at(-1).writes.length,0);
});

test('stale round hint cannot authorize a closed round or use obsolete secret/device evidence',async()=>{
  const {run,docs,transactions,setPreRead}=fixture();
  const opened=await run(teacher,schoolId,'open',openData());
  const path='schools/'+schoolId+'/attendance_rounds/'+opened.sessionId;
  const original=docs.get(path);
  setPreRead(key=>{if(key===path)docs.set(path,{...original,state:'closed'});});
  await assert.rejects(run(a,schoolId,'check-in',check(opened.qr)),code('SESSION_CLOSED'));
  assert.equal(transactions.at(-1).writes.length,0);
  docs.set(path,original);
  setPreRead(key=>{if(key===path)docs.set(path,{...original,secret:'f'.repeat(64)});});
  await assert.rejects(run(a,schoolId,'check-in',check(opened.qr)),code('INVALID_QR'));
  assert.equal(transactions.at(-1).batches.length,2,'changed locator must be re-read in transaction');
  assert.equal(transactions.at(-1).writes.length,0);
});
