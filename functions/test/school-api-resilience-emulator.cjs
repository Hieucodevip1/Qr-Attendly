'use strict';
// Actual Admin SDK transactions and Firestore queries on the isolated emulator.
// Every school HTTP response is injected; no real school endpoint is contacted.
const assert=require('node:assert/strict');
const {assertLocal,projectId}=require('../scripts/seed-demo.cjs');
const {initializeApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {lessonId,runSchoolSync}=require('../src/school-api-integration.cjs');
const {createAttendanceRepository}=require('../src/attendance-repository.cjs');
const {parseAttendance}=require('../src/attendance.cjs');
const {runSchoolAttendanceSync}=require('../src/school-attendance-outbox.cjs');
async function main(){
  assertLocal();initializeApp({projectId});const db=getFirestore();
  const schoolId='resilience-fixture',root=db.collection('schools').doc(schoolId),sync=db.collection('school_api_sync').doc(schoolId);
  const id=lessonId('synthetic-lesson'),teacher='synthetic-teacher',student='synthetic-student',stamp=new Date('2027-01-07T01:00:00Z');
  let time=+stamp;const now=()=>new Date(time);
  const config={schoolId,url:'https://school.example/feed',token:'synthetic-credential-not-real',attendance:{url:'https://school.example/ack',token:'synthetic-credential-not-real'}};
  const batch=db.batch();
  batch.set(root,{status:'active'});
  batch.set(root.collection('timetable_sessions').doc(id),{schoolId,provider:'school_api',title:'Synthetic',lecturerUid:teacher,studentUids:[student],startAt:new Date(time-60000),endAt:new Date(time+1800000)});
  batch.set(db.doc('users/'+teacher+'/memberships/lecturer__'+schoolId),{schoolId,role:'lecturer',status:'active'});
  batch.set(db.doc('users/'+student+'/memberships/student__'+schoolId),{schoolId,role:'student',status:'active',source:'school_api',sourceMemberId:'synthetic-student-id'});
  batch.set(sync.collection('settings').doc('attendance'),{enabled:true});
  batch.set(sync.collection('lesson_links').doc(id),{schoolId,localLessonId:id,externalLessonId:'synthetic-lesson'});
  await batch.commit();
  const attendance=createAttendanceRepository(db,now),loc={latitude:13,longitude:109,accuracy:5,mocked:false};
  const opened=await attendance(teacher,schoolId,'open',parseAttendance('open',{lessonId:id,...loc,radius:50,durationMinutes:5,lateAfterMinutes:2}));
  const scan=()=>attendance(student,schoolId,'check-in',parseAttendance('check-in',{qr:opened.qr,...loc,deviceId:'a'.repeat(64)}));
  const results=await Promise.all([scan(),scan()]);
  assert.equal(results.filter(r=>!r.alreadyRecorded).length,1);
  const receipts=sync.collection('attendance_outbox'),initial=await receipts.get();
  assert.equal(initial.size,1);const queued=initial.docs[0],event=queued.data().event;
  assert.equal(event.studentId,'synthetic-student-id');
  const offline=await runSchoolAttendanceSync(db,config,{now,fetcher:async()=>new Response('',{status:503})});
  assert.equal(offline.status,'error');assert.equal((await queued.ref.get()).data().state,'pending');
  assert.equal((await root.collection('attendance_rounds').doc(opened.sessionId).collection('records').doc(student).get()).exists,true);
  // Independent inbound scheduler can still fetch while outbound is cooling down.
  const inbound=await runSchoolSync(db,config,{now,fetcher:async()=>new Response(JSON.stringify({version:1,schoolId,timeZone:'Asia/Ho_Chi_Minh',events:[],hasMore:false}),{headers:{'Content-Type':'application/json'}})});
  assert.equal(inbound.status,'success');
  time=(await sync.collection('settings').doc('attendance').get()).data().retryAt.toMillis()+1;
  const recovered=await runSchoolAttendanceSync(db,config,{now,fetcher:async(url,request)=>{
    assert.equal(JSON.parse(request.body).events[0].id,event.id);
    return new Response(JSON.stringify({version:1,schoolId,results:[{eventId:event.id,status:'duplicate'}]}),{headers:{'Content-Type':'application/json'}});
  }});
  assert.equal(recovered.sent,1);assert.equal((await queued.ref.get()).data().state,'sent');
  assert.equal((await receipts.get()).size,1);console.log('School API resilience: concurrent QR, durable outbox, isolation and recovery passed.');
  await db.terminate();
}
main().catch(e=>{console.error('School resilience emulator failed:',e.message);process.exitCode=1;});
