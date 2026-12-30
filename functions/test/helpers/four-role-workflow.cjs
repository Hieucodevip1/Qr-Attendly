'use strict';
const assert=require('node:assert/strict');
const {extendedHeader,weekWindow}=require('../../src/timetable.cjs');

// The identical scenario is exercised over HTTP by the in-memory integration
// test and by the separate Firebase Emulator Suite. No secrets/real schedule.
async function runFourRoleWorkflow({request,now,check=()=>{},direct=async()=>{}}){
  const student='demo-api-student',teacher='demo-api-lecturer',rep='demo-api-admin',admin='demo-api-platform',outside='demo-api-outsider';
  const prefix='/v1/schools/demo-api-school',other='/v1/schools/demo-api-other';
  const me='/v1/me/account',ops='/v1/admin/operations/status',accounts='/v1/admin/accounts';
  const get=(path,actor,status=200)=>call(path,actor,null,status);
  const post=(path,actor,data,status=200)=>call(path,actor,data,status);
  async function call(path,actor,body,status){
    const result=await request(path,actor,body);
    assert.equal(result.status,status,actor+' '+path+' expected '+status+' got '+result.status+
      (result.body?.error?.code?' ('+result.body.error.code+')':''));
    return result.body;
  }
  const schedule=(role,uid,path=prefix,status=200)=>get(path+'/schedule?role='+role,uid,status);
  const members=(action,uid,body,status=200)=>body==null?get(prefix+'/members/'+action,uid,status):
    post(prefix+'/members/'+action,uid,body,status);
  const notify=(action,actor,body,status=200)=>post(prefix+'/notifications/'+action,actor,body,status);
  const attendance=(action,actor,body,status=200)=>post(prefix+'/attendance/'+action,actor,body,status);
  const leave=(action,actor,body,status=200)=>post(prefix+'/leave/'+action,actor,body,status);
  const lesson=(action,actor,body,status=200)=>post(prefix+'/lesson-changes/'+action,actor,body,status);
  const day=86400000;
  const date=offset=>new Date(now().getTime()+offset*day).toISOString();

  await get('/v1/health',null);
  await get('/v1/me',null,401);
  await get('/v1/me','invalid-token',401);
  await direct('read-own-membership',student);
  await direct('deny-cross-member',outside);
  await direct('deny-forged-membership',student);
  for(const uid of [student,teacher,rep,admin,outside])assert.equal((await get('/v1/me',uid)).uid,uid);
  const studentSchedule=await schedule('student',student);
  assert.equal(studentSchedule.source,'demo');assert.equal(studentSchedule.items.length,2);
  assert.equal((await schedule('lecturer',teacher)).items.length,2);
  for(const [role,uid] of [['lecturer',student],['student',teacher],['student',rep],['student',admin],['student',outside]])await schedule(role,uid,prefix,403);
  await schedule('student',student,other,403);
  await get(other+'/timetable/roster',rep,403);
  for(const uid of [student,teacher,rep,outside])await get(ops,uid,403);
  assert.equal((await get(ops,admin)).requestPath,'reachable');
  check('Verified identity and four-role tenant isolation');

  const roster=await get(prefix+'/timetable/roster',rep);
  assert.equal(roster.members.length,2);
  assert.equal((await members('list',rep,null)).items.length,2);
  await members('list',teacher,null,403);
  await get(prefix+'/timetable/roster',student,403);
  // Import and preview are isolated and use the assigned canonical roster.
  const row=(id,n)=>[id,'HK1','TEST-IT','Integration lesson '+id,'B2',date(n),new Date(Date.parse(date(n))+3600000).toISOString(),
    teacher,student,'2026-2027','TEST-SECTION','DEMO-IT01','01','Demo Lecturer','3','1','2','18'].join(',');
  const csv=[extendedHeader.join(','),row('integration-leave',2),row('integration-cancel',3)].join('\n');
  const importBody={csv,timeZone:'Asia/Ho_Chi_Minh'};
  await post(prefix+'/timetable/import',student,importBody,403);
  const preview=await post(prefix+'/timetable/preview',rep,importBody);
  assert.equal(preview.published,false);
  assert.equal((await schedule('student',student)).items.some(x=>x.id==='integration-leave'),false);
  await post(prefix+'/timetable/import',rep,{...importBody,csv:csv.replaceAll(student,'unknown-student')},400);
  assert.equal((await post(prefix+'/timetable/import',rep,importBody)).published,true);
  await post(prefix+'/timetable/import',rep,importBody,409);
  for(const [role,uid] of [['student',student],['lecturer',teacher]]){
    const data=await schedule(role,uid),item=data.items.find(x=>x.id==='integration-leave');
    assert.equal(item.sectionCode,'TEST-SECTION');assert.equal(item.studentUids,undefined);
  }
  check('Representative preview, publish and synchronized schedules');

  const examList=role=>({role,from:date(0),until:date(12)});
  const examDraft={role:'school_admin',lessonId:'integration-leave',requestId:'c'.repeat(32),
    startAt:date(7),endAt:new Date(Date.parse(date(7))+7200000).toISOString(),room:'EXAM-TEST',mode:'in_person'};
  assert.deepEqual((await post(prefix+'/exams/list',student,examList('student'))).items,[]);
  assert.ok((await post(prefix+'/exams/targets',rep,{role:'school_admin',from:date(0),until:date(7)})).targets
    .some(x=>x.sectionCode==='TEST-SECTION'));
  await post(prefix+'/exams/preview',student,examDraft,403);
  await post(prefix+'/exams/list',admin,examList('school_admin'),403);
  const examPreview=await post(prefix+'/exams/preview',rep,examDraft);
  assert.equal(examPreview.studentCount,1);
  const exam=(await post(prefix+'/exams/publish',rep,{...examDraft,previewHash:examPreview.previewHash})).item;
  for(const [role,uid] of [['student',student],['lecturer',teacher],['school_admin',rep]]){
    const data=await post(prefix+'/exams/list',uid,examList(role));
    assert.equal(data.items[0].id,exam.id);assert.equal(data.items[0].studentUids,undefined);
  }
  assert.equal((await post(prefix+'/exams/list',student,{role:'student',academicYear:'2026-2027',semester:'HK1'})).items[0].id,exam.id);
  assert.deepEqual((await post(prefix+'/exams/list',student,{role:'student',academicYear:'2026-2027',semester:'HK2'})).items,[]);
  await post(other+'/exams/list',student,examList('student'),403);
  await direct('deny-exam-roster',student,exam.id);
  await post(prefix+'/exams/cancel',rep,{role:'school_admin',id:exam.id,revision:1});
  assert.equal((await post(prefix+'/exams/list',student,examList('student'))).items[0].status,'cancelled');
  check('Scoped exam preview, publication, read-only student and lecturer access, cancellation and private roster');

  const csvExam=['examKey,lessonId,startAt,endAt,room,mode',
    ['import-1','integration-leave',examDraft.startAt,examDraft.endAt,'R2','in_person'].join(',')].join('\n');
  const bulk=await post(prefix+'/exams/import-preview',rep,{role:'school_admin',csv:csvExam});
  assert.equal(bulk.published,false);assert.equal(bulk.count,1);
  assert.equal((await post(prefix+'/exams/import-publish',rep,{role:'school_admin',csv:csvExam,previewHash:bulk.previewHash})).published,true);
  const personal='/v1/me/personal-exams';
  const privateRange={from:date(0),until:date(12)};
  const privateEntry=(await post(personal+'/save',student,{requestId:'d'.repeat(32),title:'Private exam',
    startAt:examDraft.startAt,endAt:examDraft.endAt,room:'Room',notes:'private synthetic reminder'})).item;
  assert.equal((await post(personal+'/list',student,privateRange)).items[0].id,privateEntry.id);
  assert.deepEqual((await post(personal+'/list',rep,privateRange)).items,[]);
  await post(personal+'/delete',rep,{id:privateEntry.id,revision:1},409);
  await direct('deny-personal-exam',student,privateEntry.id);
  await post(personal+'/delete',student,{id:privateEntry.id,revision:1});
  check('Verified bulk exam import and owner-only personal exam calendar');



  await notify('preferences',student,{role:'student',remindersEnabled:true,reminderMinutes:15});
  const scoped=await notify('lesson-settings',student,{role:'student',lessonId:'integration-leave',enabled:false});
  assert.equal(scoped.classEnabled,false);
  assert.equal((await notify('lesson-settings',student,{role:'student',lessonId:'integration-cancel'})).classEnabled,false);
  assert.equal((await notify('lesson-settings',teacher,{role:'lecturer',lessonId:'integration-leave'})).classEnabled,true);
  await notify('lesson-settings',student,{role:'lecturer',lessonId:'integration-leave'},403);
  await notify('preferences',student,{role:'student',remindersEnabled:false});
  assert.equal((await notify('lesson-settings',student,{role:'student',lessonId:'integration-leave'})).classEnabled,false);
  check('Reminder master, course toggle and independent role settings');

  const loc={latitude:13,longitude:109,accuracy:5,mocked:false};
  const settings={lessonId:'demo-01',radius:50,durationMinutes:5,lateAfterMinutes:2,...loc};
  await attendance('open',student,settings,403);
  await attendance('open',teacher,{...settings,lessonId:'integration-leave'},409);
  const opened=await attendance('open',teacher,settings);
  assert.equal(opened.active,true);assert.equal(opened.secret,undefined);
  await direct('deny-secret-round',student,opened.sessionId);
  const schoolDayRequest={role:'school_admin'};
  // Use the scheduled occurrence's school-local date (robust if the test runs
  // across midnight while the active lesson started yesterday).
  const live=studentSchedule.items.find(x=>x.id==='demo-01');
  const localParts=new Intl.DateTimeFormat('en-CA',{timeZone:studentSchedule.timeZone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date(live.startAt));
  const part=type=>localParts.find(p=>p.type===type).value;
  const liveDay=part('year')+'-'+part('month')+'-'+part('day');
  const dayBody={...schoolDayRequest,date:liveDay};
  const monitored=await post(prefix+'/analytics/school-day',rep,dayBody);
  assert.equal(monitored.lessons.find(x=>x.lessonId==='demo-01').status,'open');
  assert.ok(!JSON.stringify(monitored.lessons).includes(opened.sessionId));
  await post(prefix+'/analytics/school-day',student,schoolDayRequest,403);
  await post(other+'/analytics/school-day',rep,schoolDayRequest,403);

  async function scan(actor,overrides={},expected=200){
    // The QR rotates every 20s; retry only an expired QR, not a policy failure.
    for(let i=0;i<3;i++){
      const qr=(await attendance('status',teacher,{lessonId:'demo-01'})).qr;
      const result=await request(prefix+'/attendance/check-in',actor,{lessonId:'demo-01',qr,deviceId:'a'.repeat(64),...loc,...overrides});
      if(result.body?.error?.code==='QR_EXPIRED')continue;
      assert.equal(result.status,expected,'check-in '+actor+' '+(result.body?.error?.code||''));
      return result.body;
    }
    throw Error('QR repeatedly expired during integration test.');
  }
  await scan(outside,{},403);
  await scan(student,{latitude:13.01},403);
  await scan(student,{mocked:true},400);
  const receipt=await scan(student);
  assert.equal(receipt.status,'present');
  assert.equal((await scan(student)).alreadyRecorded,true);
  await attendance('close',teacher,{lessonId:'demo-01',sessionId:opened.sessionId});
  const closedDay=await post(prefix+'/analytics/school-day',rep,dayBody);
  assert.equal(closedDay.lessons.find(x=>x.lessonId==='demo-01').status,'closed');
  const countDay=await post(prefix+'/analytics/school-day-detail',rep,{...schoolDayRequest,
    day:closedDay.day,version:closedDay.version,lessonId:'demo-01'});
  assert.equal(countDay.counts.present,1);assert.equal(countDay.rows,undefined);
  check('School-day monitor scoped reads, real open/closed state and aggregate-only check-ins');

  const records=await attendance('records-lesson',teacher,{lessonId:'demo-01'});
  assert.equal(records.students.find(r=>r.studentUid===student).status,'present');
  await attendance('records-lesson',student,{lessonId:'demo-01'},403);
  assert.equal((await schedule('student',student)).items.find(x=>x.id==='demo-01').studentAttendance.status,'present');
  check('QR time/radius and location checks, deduplication and attendance records');

  assert.equal((await leave('submit',student,{lessonId:'integration-leave',reason:'Integration leave request'})).request.status,'pending');
  await leave('submit',student,{lessonId:'integration-leave',reason:'Duplicate request'},409);
  await leave('review',rep,{lessonId:'integration-leave',studentUid:student,decision:'approved'},403);
  const pending=await leave('lesson',teacher,{role:'lecturer',lessonId:'integration-leave'});
  assert.equal(pending.items.length,1);
  assert.equal((await leave('review',teacher,{lessonId:'integration-leave',studentUid:student,decision:'approved'})).request.status,'approved');
  assert.equal((await leave('lesson',student,{role:'student',lessonId:'integration-leave'})).request.status,'approved');
  check('Student leave request, lecturer approval and role-specific inbox');

  await lesson('cancel',student,{lessonId:'integration-cancel',reason:'Not authorized'},403);
  await lesson('cancel',teacher,{lessonId:'demo-01',reason:'Attendance already exists'},409);
  assert.equal((await lesson('cancel',teacher,{lessonId:'integration-cancel',reason:'Demo change'})).status,'cancelled');
  const makeup=await lesson('makeup',teacher,{lessonId:'integration-cancel',reason:'Demo makeup',startAt:date(4),room:'C3'});
  assert.equal(makeup.status,'scheduled');
  const changed=await schedule('student',student);
  assert.equal(changed.items.find(x=>x.id==='integration-cancel').status,'cancelled');
  assert.equal(changed.items.find(x=>x.id===makeup.lessonId).makeupOf,'integration-cancel');
  const audit=await lesson('audit',rep,{});
  assert.equal(audit.items.length,2);
  await lesson('audit',teacher,{},403);
  const inbox=await notify('list',student,{role:'student'});
  for(const type of ['leave_approved','lesson_cancelled','makeup_scheduled'])assert.ok(inbox.items.some(x=>x.type===type),type);
  const terms=await post(prefix+'/analytics/terms',rep,{role:'school_admin'});
  const courseDirectory=await post(prefix+'/analytics/school-classes',rep,{role:'school_admin',term:terms.terms[0],version:terms.version});
  assert.ok(courseDirectory.classes.length>0);assert.equal(courseDirectory.classes[0].students,undefined);

  assert.ok(terms.terms.length);
  await post(prefix+'/analytics/policy',student,{role:'school_admin',warningPercent:85},403);
  assert.equal((await post(prefix+'/analytics/policy',rep,{role:'school_admin',warningPercent:85})).warningPercent,85);
  check('Automatic cancellation/makeup, durable notifications, school audit and analytics');

  const target={uid:student,role:'student',reason:'Integration permission test'};
  await members('suspend',teacher,target,403);
  assert.equal((await members('suspend',rep,target)).status,'suspended');
  await schedule('student',student,prefix,403);
  assert.equal((await get('/v1/me',student)).uid,student); // only school access restricted
  assert.equal((await members('restore',rep,target)).status,'active');
  assert.equal((await schedule('student',student)).items.find(x=>x.id==='demo-01').studentAttendance.status,'present');
  assert.equal((await members('audit',rep,null)).items.length,2);
  const directory=await get(accounts+'/list',admin);
  assert.ok(directory.items.some(x=>x.uid===student));assert.ok(directory.items.every(x=>x.email===undefined));
  await get(accounts+'/list',rep,403);
  const detailed=await get(accounts+'/list?roleDetails=1',admin);
  for(const [uid,role] of [[student,'student'],[teacher,'lecturer'],[rep,'school_admin'],[admin,'platform_admin']])
    assert.ok(detailed.items.find(x=>x.uid===uid)?.roles.includes(role));
  const schools=await get('/v1/admin/directory/schools',admin);
  assert.equal(schools.scope,'platform');assert.ok(schools.items.some(s=>s.id==='demo-api-school'));
  await get('/v1/admin/directory/schools',rep,403);
  await get('/v1/admin/directory/schools',student,403);
  const globalTarget={uid:student,reason:'Integration account test'};
  await post(accounts+'/suspend',rep,globalTarget,403);
  assert.equal((await post(accounts+'/suspend',admin,globalTarget)).status,'suspended');
  await get('/v1/me',student,403);
  await direct('deny-own-when-blocked',student);
  assert.equal((await get(me+'/status',student)).status,'suspended');
  assert.equal((await post(accounts+'/restore',admin,globalTarget)).status,'active');
  const platformAudit=await get('/v1/admin/directory/account-audit',admin);
  assert.ok(platformAudit.items.some(x=>x.targetUid===student&&x.action==='restore'));
  assert.ok(platformAudit.items.every(x=>x.email===undefined));
  await get('/v1/admin/directory/account-audit',rep,403);
  assert.equal((await get('/v1/admin/directory/school-audit',admin)).kind,'school-audit');
  assert.equal((await get('/v1/me',student)).uid,student);
  await direct('read-own-membership',student);
  assert.equal((await post(me+'/request-deletion',student,{})).deletionStatus,'pending');
  assert.ok((await get(accounts+'/deletion-list',admin)).items.some(x=>x.uid===student));
  await schedule('student',student,prefix,403);
  assert.equal((await post(me+'/cancel-deletion',student,{})).status,'active');
  const restored=await attendance('records-lesson',teacher,{lessonId:'demo-01'});
  assert.equal(restored.students.find(r=>r.studentUid===student).status,'present');
  const platformAnalytics=await post('/v1/admin/analytics',admin,{});
  assert.equal(platformAnalytics.scope,'platform');
  assert.ok(Number.isInteger(platformAnalytics.profileAccounts));
  await post('/v1/admin/analytics',rep,{},403);
  check('Scoped membership lock, platform lock, deletion review and retained attendance');

  // A lecturer at a school not using the app: create a separate class, preview
  // invite before joining, and merge that timetable without gaining school-admin rights.
  const zone='Asia/Ho_Chi_Minh',makeupTime=Date.parse(makeup.startAt);
  const weekStart=weekWindow(new Date(makeupTime),zone,0).weekStart;
  let first=new Date(makeupTime+2*3600000);
  if(weekWindow(first,zone,0).weekStart!==weekStart||weekWindow(new Date(+first+3600000-1),zone,0).weekStart!==weekStart)
    first=new Date(makeupTime-2*3600000);
  // Independent slots must not cross a local calendar day. Choose a short
  // slot immediately after/before the makeup in the same local week.
  const localDay=stamp=>new Date(+stamp+7*3600000).toISOString().slice(0,10);
  if(localDay(first)!==localDay(new Date(+first+3600000-1)))first=new Date(+first+3600000);
  const last=new Date(+first+3600000);
  const newClass={requestId:'9'.repeat(32),schoolName:'Independent Demo University',
    title:'Independent integration course',courseCode:'IND100',sectionCode:'IND-01',academicYear:'2026-2027',semester:'1',weeks:2,
    meetings:[{startAt:first.toISOString(),endAt:last.toISOString(),room:'TEST-IND'}]};
  const created=await post('/v1/independent-classes/create',teacher,newClass);
  await post('/v1/independent-classes/create',teacher,{...newClass,requestId:'8'.repeat(32)},409);
  const invite=await post('/v1/independent-classes/invite',teacher,{classId:created.classId});
  const previewJoin=await post('/v1/independent-classes/join-preview',student,{code:invite.code});
  assert.equal(previewJoin.title,'Independent integration course');
  await post('/v1/independent-classes/join',student,{code:invite.code,expectedClassId:'self-'+'0'.repeat(32)},409);
  const joined=await post('/v1/independent-classes/join',student,{code:invite.code,expectedClassId:created.classId});
  assert.equal(joined.classId,created.classId);
  const independent='/v1/schools/'+created.classId;
  assert.equal((await get(independent+'/schedule?role=student&weekOffset=0',student)).items.length,1);
  await get(independent+'/schedule?role=student&weekOffset=0',outside,403);
  await get(independent+'/timetable/roster',rep,403);
  const combined=await get('/v1/me/teaching-schedule?weekStart='+weekStart,teacher);
  assert.equal(combined.partial,false);
  assert.ok(combined.items.some(x=>x.id===makeup.lessonId&&x.scopeKind==='official'));
  assert.ok(combined.items.some(x=>x.scopeId===created.classId&&x.scopeKind==='independent'));
  assert.equal(combined.conflictCount,0);
  check('Independent lecturer classroom, confirmed join and aggregated timetable');
  return {roundId:opened.sessionId,makeupId:makeup.lessonId,classId:created.classId};
}
module.exports={runFourRoleWorkflow};
