'use strict';
const assert=require('node:assert/strict');
const {seed, users, password, projectId}=require('../scripts/seed-demo.cjs');

async function token(email) {
  const response=await fetch('http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key',{
    method:'POST',headers:{'Content-Type':'application/json'},
    body:JSON.stringify({email,password,returnSecureToken:true}),
  });
  if (!response.ok) throw new Error('Demo sign-in failed.');
  return (await response.json()).idToken;
}
async function main() {
  await seed();
  const base='http://127.0.0.1:5001/'+projectId+'/asia-southeast1/qrApi';
  async function get(path,idToken) {
    return fetch(base+path,{headers:idToken?{Authorization:'Bearer '+idToken}:{}});
  }
  assert.equal((await get('/v1/health')).status,200);
  assert.equal((await get('/v1/me')).status,401);
  for (const user of users) {
    const idToken=await token(user.email);
    assert.equal((await get('/v1/me',idToken)).status,200);
    const role=user.role||'student';
    const response=await get('/v1/schools/demo-api-school/schedule?role='+role,idToken);
    assert.equal(response.status,user.role ? 200 : 403);
    if (user.role) {
      const body=await response.json();
      assert.equal(body.source,'demo');
      assert.equal(body.items.length,2);
      assert.equal((await get('/v1/schools/demo-api-other/schedule?role='+role,idToken)).status,403);
      assert.equal((await get('/v1/schools/demo-api-school/schedule?role='+
        (role==='student'?'lecturer':'student'),idToken)).status,403);
    }
  }
  const admin=await token('admin.demo@example.test');
  const student=await token('student.demo@example.test');
  const lecturer=await token('lecturer.demo@example.test');
  const prefix='/v1/schools/demo-api-school';
  const roster=await get(prefix+'/timetable/roster',admin);
  assert.equal(roster.status,200);
  assert.equal((await roster.json()).members.length,2);
  assert.equal((await get(prefix+'/timetable/roster',student)).status,403);
  assert.equal((await get('/v1/schools/demo-api-other/timetable/roster',admin)).status,403);
  const start=new Date(Date.now()+2*86400000), end=new Date(start.getTime()+3600000);
  const id='smoke-'+Date.now();
  const csv='sessionId,semester,courseCode,title,room,startAt,endAt,lecturerUid,studentUids,academicYear,sectionCode,classCode,groupCode,lecturerName,credits,periodStart,periodEnd,academicWeek\n'+
    [id,'DEMO','IT101','Smoke import','B2',start.toISOString(),end.toISOString(),'demo-api-lecturer','demo-api-student','2026-2027','SMOKE-01','DEMO-IT01','01','Demo Lecturer','3','1','2','18'].join(',');
  async function post(action,idToken,text=csv){
    return fetch(base+prefix+'/timetable/'+action,{method:'POST',
      headers:{Authorization:'Bearer '+idToken,'Content-Type':'application/json'},
      body:JSON.stringify({csv:text,timeZone:'Asia/Ho_Chi_Minh'})});
  }
  assert.equal((await post('import',student)).status,403);
  const preview=await post('preview',admin);
  assert.equal(preview.status,200);
  const previewData=await preview.json();
  assert.equal(previewData.published,false);
  assert.equal(previewData.sessions[0].sectionCode,'SMOKE-01');
  const read=async (role,t)=> (await (await get(prefix+'/schedule?role='+role,t)).json()).items;
  assert.equal((await read('student',student)).some(s=>s.id===id),false);
  const fake=csv.replace(id,'bad-'+id).replace('demo-api-student','unknown-student');
  assert.equal((await post('import',admin,fake)).status,400);
  const publication=await post('import',admin);
  assert.equal(publication.status,200);
  assert.equal((await publication.json()).published,true);
  assert.equal((await post('import',admin)).status,409);
  const imported=(await read('student',student)).find(s=>s.id===id);
  assert.equal(imported.sectionCode,'SMOKE-01');
  assert.equal(imported.lecturerName,'Demo Lecturer');
  assert.equal(imported.credits,3);
  assert.equal(imported.studentUids,undefined);
  assert.equal((await read('lecturer',lecturer)).some(s=>s.id===id),true);
  async function attendance(action,idToken,body){
    return fetch(base+prefix+'/attendance/'+action,{method:'POST',
      headers:{Authorization:'Bearer '+idToken,'Content-Type':'application/json'},body:JSON.stringify(body)});
  }
  async function notification(action,idToken,body){
    return fetch(base+prefix+'/notifications/'+action,{method:'POST',
      headers:{Authorization:'Bearer '+idToken,'Content-Type':'application/json'},body:JSON.stringify(body)});
  }
  const studentRole={role:'student'};
  const prefs=await notification('preferences',student,{...studentRole,remindersEnabled:true,reminderMinutes:15});
  assert.equal(prefs.status,200);
  assert.equal((await prefs.json()).reminderMinutes,15);
  const personal=await notification('lesson-settings',student,{...studentRole,lessonId:id,enabled:false});
  assert.equal(personal.status,200);
  const personalData=await personal.json();
  assert.equal(personalData.classScoped,true);
  assert.equal(personalData.classEnabled,false);
  const teaching=await notification('lesson-settings',lecturer,{role:'lecturer',lessonId:id});
  assert.equal(teaching.status,200);
  assert.equal((await teaching.json()).classEnabled,true);
  assert.equal((await notification('lesson-settings',student,{role:'lecturer',lessonId:id})).status,403);
  await notification('preferences',student,{...studentRole,remindersEnabled:false});
  const persisted=await notification('lesson-settings',student,{...studentRole,lessonId:id});
  assert.equal((await persisted.json()).classEnabled,false);
  const loc={latitude:13,longitude:109,accuracy:5,mocked:false};
  const settings={lessonId:'demo-01',radius:50,durationMinutes:5,lateAfterMinutes:2,...loc};
  assert.equal((await attendance('open',student,settings)).status,403);
  const prior=await attendance('status',lecturer,{lessonId:'demo-01'});
  assert.equal(prior.status,200);
  const priorBody=await prior.json();
  if(priorBody.active)assert.equal((await attendance('close',lecturer,{lessonId:'demo-01',sessionId:priorBody.sessionId})).status,200);
  const opened=await attendance('open',lecturer,settings);
  assert.equal(opened.status,200);
  const activeRound=await opened.json();
  assert.equal(activeRound.active,true);assert.equal(activeRound.secret,undefined);
  const fresh=async()=> (await (await attendance('status',lecturer,{lessonId:'demo-01'})).json()).qr;
  async function scan(overrides={}){
    for(let attempt=0;attempt<3;attempt++){
      const response=await attendance('check-in',student,{qr:await fresh(),deviceId:'a'.repeat(64),...loc,...overrides});
      const body=await response.json();
      if(body.error?.code!=='QR_EXPIRED')return {status:response.status,body};
    }
    throw Error('QR rotated repeatedly during smoke test.');
  }
  assert.equal((await scan({latitude:13.01})).status,403);
  const receipt=await scan();
  assert.equal(receipt.status,200);assert.equal(receipt.body.status,'present');
  assert.equal((await scan()).body.alreadyRecorded,true);
  const secretDoc=await fetch('http://127.0.0.1:8188/v1/projects/'+projectId+
    '/databases/(default)/documents/schools/demo-api-school/attendance_rounds/'+activeRound.sessionId,
    {headers:{Authorization:'Bearer '+student}});
  assert.equal(secretDoc.status,403);
  assert.equal((await attendance('close',lecturer,{lessonId:'demo-01',sessionId:activeRound.sessionId})).status,200);
  console.log('Emulator REST smoke test passed (Auth + Functions + Firestore + timetable + attendance).');
}
main().catch(error=>{console.error(error.message);process.exitCode=1;});
