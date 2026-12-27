'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {parseLessonChange,createLessonChangesRepository}=require('../src/lesson-changes.cjs');
const {createNotificationRepository,createDueReminders,deliverNotification,writeNotification}=require('../src/notifications.cjs');
const {createAttendanceRepository}=require('../src/attendance-repository.cjs');
const {createAttendanceRecordsRepository}=require('../src/attendance-records.cjs');
const {createLeaveRepository}=require('../src/leave-requests.cjs');
const {createApiHandler}=require('../src/api.cjs');
const id='lesson-1',schoolId='school-a',school='schools/'+schoolId,teacher='teacher',student='student';
const stamp=Date.parse('2026-12-28T02:00:00Z'),clock=()=>new Date(stamp);
const startAt=new Date(stamp+3600000),endAt=new Date(stamp+7200000);
const original={schoolId,lecturerUid:teacher,studentUids:[student,'inactive'],title:'Programming',
  sectionCode:'P01',courseCode:'CS101',semester:'HK1',academicYear:'2026-2027',room:'A1',
  startAt,endAt,periodStart:1,periodEnd:2};
const canonical=(id)=>school+'/timetable_sessions/'+id;
const projection=(uid,role,id)=>school+'/schedule_views/'+uid+'/roles/'+role+'/sessions/'+id;
const member=(uid,role,status='active')=>['users/'+uid+'/memberships/'+role+'__'+schoolId,{schoolId,role,status}];
const code=name=>e=>e.code===name;
const cancel={lessonId:id,reason:'Lecturer unavailable'};
const makeup={lessonId:id,reason:'Replacement class',room:'B2',startAt:'2026-12-29T02:00:00.000Z'};
function fixture(){
  const docs=new Map([[school,{status:'active'}],[school+'/api_config/schedule',{mode:'manual',timeZone:'UTC'}],
    [canonical(id),original],member(teacher,'lecturer'),member(student,'student'),member('inactive','student','suspended'),
    member('other-teacher','lecturer'),member('outsider','student'),
    ['users/rep/school_admins/'+schoolId,{schoolId,role:'school_admin',status:'active'}],
    [projection(teacher,'lecturer',id),original],[projection(student,'student',id),original],
    [projection('inactive','student',id),original]]);
  function ref(path){return {path,id:path.split('/').at(-1),collection:n=>query(path+'/'+n),
    doc:n=>ref(path+'/'+n),get:async()=>get(ref(path))};}
  function query(path,filters=[],sort=null,size=Infinity,after=null){
    return {...ref(path),kind:'query',filters,sort,size,after,
      where:(key,op,v)=>query(path,[...filters,[key,op,v]],sort,size,after),
      orderBy:(key,dir='asc')=>query(path,filters,[key,dir],size,after),
      limit:n=>query(path,filters,sort,n,after),
      startAfter:snap=>query(path,filters,sort,size,snap.id)};
  }
  function snap(path){
    const value=docs.get(path);
    return {id:path.split('/').at(-1),ref:ref(path),exists:docs.has(path),data:()=>value};
  }
  function get(r){
    if(r.kind!=='query')return snap(r.path);
    let rows=[...docs.keys()].filter(p=>p.startsWith(r.path+'/')&&p.split('/').length===r.path.split('/').length+1)
      .map(snap).filter(d=>r.filters.every(([k,op,v])=>op==='=='?d.data()[k]===v:
        d.data()[k]!=null&&(op==='>='?d.data()[k]>=v:op==='<'?d.data()[k]<v:d.data()[k]<=v)));
    if(r.sort){
      const [k,dir]=r.sort;
      rows=rows.filter(d=>d.data()[k]!==undefined);
      rows.sort((a,b)=>((a.data()[k]<b.data()[k]?-1:a.data()[k]>b.data()[k]?1:0)||a.id.localeCompare(b.id))*(dir==='desc'?-1:1));
    }
    if(r.after)rows=rows.slice(rows.findIndex(d=>d.id===r.after)+1);
    return {docs:rows.slice(0,r.size)};
  }
  let lastWrites=0;
  const db={collection:query,runTransaction:async fn=>{
    const writes=[];
    const read=async r=>{assert.equal(writes.length,0,'transaction must read before writing');return get(r);};
    const result=await fn({get:read,getAll:async(...refs)=>Promise.all(refs.map(read)),
      create:(r,d)=>{assert.equal(docs.has(r.path),false);writes.push(()=>docs.set(r.path,d));},
      update:(r,d)=>{assert.equal(docs.has(r.path),true,'missing '+r.path);writes.push(()=>docs.set(r.path,{...docs.get(r.path),...d}));},
      set:(r,d,opts)=>writes.push(()=>docs.set(r.path,opts?.merge?{...docs.get(r.path),...d}:d)),
      delete:r=>writes.push(()=>docs.delete(r.path)),
    });
    lastWrites=writes.length;assert.ok(lastWrites<=500);writes.forEach(w=>w());return result;
  }};
  const repo=createLessonChangesRepository(db,clock);
  const run=(action,body,uid=teacher)=>repo(uid,schoolId,action,parseLessonChange(action,body));
  const events=()=>[...docs.entries()].filter(([p])=>p.includes('/notification_inboxes/'));
  return {db,docs,run,events,ref,lastWrites:()=>lastWrites};
}
test('strict payload rejects fabricated ownership, end time and invalid local dates',()=>{
  assert.throws(()=>parseLessonChange('cancel',{...cancel,lecturerUid:'other'}),code('INVALID_LESSON_CHANGE'));
  assert.throws(()=>parseLessonChange('makeup',{...makeup,endAt:makeup.startAt}),code('INVALID_LESSON_CHANGE'));
  assert.throws(()=>parseLessonChange('makeup',{...makeup,startAt:'2026-02-30T09:00:00Z'}),code('INVALID_LESSON_CHANGE'));
  assert.throws(()=>parseLessonChange('audit',{cursor:'../x'}),code('INVALID_LESSON_CHANGE'));
  assert.throws(()=>parseLessonChange('cancel',{...cancel,reason:' '}),code('INVALID_LESSON_CHANGE'));
});
test('cancel updates canonical and projections, closes empty QR, notifies only active roster, logs representative audit',async()=>{
  const {db,docs,run,events}=fixture(),round='a'.repeat(32);
  docs.set(school+'/attendance_rounds/'+round,{lessonId:id,lecturerUid:teacher,state:'open',expiresAt:endAt});
  docs.set(school+'/attendance_locks/'+id,{sessionId:round});
  await assert.rejects(run('cancel',cancel,'other-teacher'),code('NOT_ASSIGNED'));
  await assert.rejects(run('cancel',cancel,student),code('MEMBERSHIP_REQUIRED'));
  assert.equal((await run('cancel',cancel)).status,'cancelled');
  assert.equal(docs.get(canonical(id)).status,'cancelled');
  assert.equal(docs.get(projection(student,'student',id)).cancellationReason,cancel.reason);
  assert.equal(docs.get(school+'/attendance_rounds/'+round).state,'closed');
  assert.equal(events().length,1);
  assert.equal(events()[0][1].uid,student);
  assert.equal(events()[0][1].type,'lesson_cancelled');
  const inbox=await createNotificationRepository(db,clock)(student,schoolId,'list',{role:'student'});
  assert.equal(inbox.remindersEnabled,false);assert.equal(inbox.items[0].changeReason,cancel.reason);
  assert.equal(inbox.items[0].lessonRoom,'A1');
  const audit=await run('audit',{},'rep');assert.equal(audit.items.length,1);
  assert.equal(audit.items[0].actorUid,teacher);assert.equal(audit.items[0].reason,cancel.reason);
  await assert.rejects(run('audit',{},teacher),code('SCHOOL_ADMIN_REQUIRED'));
  await assert.rejects(run('cancel',cancel),code('LESSON_CHANGED'));
  // Even stale clients cannot open QR, check in, correct records or request leave.
  const attendance=createAttendanceRepository(db,clock);
  await assert.rejects(attendance(teacher,schoolId,'status',{lessonId:id}),code('LESSON_CANCELLED'));
  await assert.rejects(attendance(student,schoolId,'check-in',{token:{sessionId:round}}),code('LESSON_CANCELLED'));
  await assert.rejects(createAttendanceRecordsRepository(db,clock)(teacher,schoolId,'records-lesson',{lessonId:id}),code('LESSON_CANCELLED'));
  await assert.rejects(createLeaveRepository(db,clock)(student,schoolId,'submit',{lessonId:id,reason:'Absent'}),code('LESSON_CANCELLED'));
});
test('attendance evidence and ended lessons are preserved; unsuccessful action creates no audit or notice',async()=>{
  const {docs,run,events}=fixture(),round='b'.repeat(32);
  docs.set(school+'/attendance_rounds/'+round,{lessonId:id,state:'open'});
  docs.set(school+'/attendance_rounds/'+round+'/records/'+student,{status:'present'});
  await assert.rejects(run('cancel',cancel),code('ATTENDANCE_EXISTS'));
  docs.delete(school+'/attendance_rounds/'+round+'/records/'+student);
  docs.set(school+'/attendance_corrections/'+id+'/students/'+student,{status:'excused'});
  await assert.rejects(run('cancel',cancel),code('ATTENDANCE_EXISTS'));
  docs.delete(school+'/attendance_corrections/'+id+'/students/'+student);
  docs.set(canonical(id),{...original,startAt:new Date(stamp-7200000),endAt:new Date(stamp-3600000)});
  await assert.rejects(run('cancel',cancel),code('LESSON_ENDED'));
  assert.equal(events().length,0);assert.equal((await run('audit',{},'rep')).items.length,0);
});
test('makeup after cancellation keeps assigned class, duration, and metadata; no duplicate or extra attendance count',async()=>{
  const {db,docs,run,events}=fixture();
  await assert.rejects(run('makeup',makeup),code('MAKEUP_NOT_AVAILABLE'));
  await run('cancel',cancel);
  const result=await run('makeup',makeup),next=docs.get(canonical(result.lessonId));
  assert.equal(next.makeupOf,id);assert.equal(next.lecturerUid,teacher);assert.deepEqual(next.studentUids,original.studentUids);
  assert.equal(next.endAt-next.startAt,endAt-startAt);assert.equal(next.periodStart,undefined);
  assert.equal(docs.get(canonical(id)).makeupLessonId,result.lessonId);
  assert.equal(docs.get(projection(student,'student',result.lessonId)).room,'B2');
  await assert.rejects(run('makeup',makeup),code('MAKEUP_NOT_AVAILABLE'));
  const records=await createAttendanceRecordsRepository(db,clock)(student,schoolId,'records-week',{role:'student',weekOffset:0});
  assert.equal(records.items.length,1);assert.equal(records.items[0].lessonId,result.lessonId);
  assert.equal(records.counts.pending,1);
  assert.equal(events().filter(([,v])=>v.type==='makeup_scheduled').length,1);
  // A cancelled makeup remains in the history, but frees the original to be rescheduled.
  await run('cancel',{lessonId:result.lessonId,reason:'Room unavailable'});
  assert.equal(docs.get(canonical(id)).makeupLessonId,null);
  const second=await run('makeup',{...makeup,room:'C3'});
  assert.notEqual(second.lessonId,result.lessonId);
  assert.equal(docs.get(canonical(result.lessonId)).status,'cancelled');
  assert.equal((await run('audit',{},'rep')).items.length,4);
});
test('overlapping room, lecturer or student rejects makeup; cancelled competitors do not block',async()=>{
  const {docs,run}=fixture();await run('cancel',cancel);
  const overlap={...original,startAt:new Date(makeup.startAt),endAt:new Date(Date.parse(makeup.startAt)+3600000)};
  const ref=canonical('competitor');
  for(const row of [
    {...overlap,room:'b2',lecturerUid:'other-teacher',studentUids:['outsider']},
    {...overlap,room:'Z9',lecturerUid:teacher,studentUids:['outsider']},
    {...overlap,room:'Z9',lecturerUid:'other-teacher',studentUids:[student]},
  ]){
    docs.set(ref,row);await assert.rejects(run('makeup',makeup),code('TIMETABLE_CONFLICT'));
    assert.equal(docs.get(canonical(id)).makeupLessonId,undefined);
  }
  await assert.rejects(run('makeup',{...makeup,startAt:startAt.toISOString()}),code('INVALID_MAKEUP_TIME'));
  docs.set(ref,{...overlap,status:'cancelled'});
  assert.equal((await run('makeup',makeup)).status,'scheduled');
});
test('cancelled lessons stop reminders, suppress queued pushes and preserve critical inbox notice',async()=>{
  const {db,docs,run,events,ref}=fixture();
  const notify=createNotificationRepository(db,clock);
  await notify(student,schoolId,'preferences',{role:'student',remindersEnabled:true});
  await db.runTransaction(async tx=>writeNotification(tx,ref(school),{schoolId,uid:student,role:'student',
    eventKey:'old-reminder',type:'schedule_reminder',lessonId:id,lessonTitle:original.title,createdAt:clock(),lessonStartAt:startAt}));
  const [oldPath]=events()[0];
  await run('cancel',cancel);
  assert.equal(await createDueReminders(db,schoolId,id,()=>new Date(startAt.getTime()-10*60000)),0);
  docs.set('push_devices/token',{uid:student,token:'token',expiresAt:endAt});
  let sends=0;
  await deliverNotification(db,async()=>sends++,ref(oldPath),{now:clock});
  assert.equal(sends,0);
  const result=await notify(student,schoolId,'list',{role:'student'});
  assert.deepEqual(result.items.map(r=>r.type),['lesson_cancelled']);
});
test('audit cursor is scoped and limited to 50 rows per page',async()=>{
  const {docs,run}=fixture();
  for(let i=0;i<51;i++)docs.set(school+'/lesson_change_audit/'+i.toString(16).padStart(32,'0'),{
    actorUid:teacher,action:'cancel',reason:'test',lesson:{lessonId:id},createdAt:new Date(stamp+i)});
  const first=await run('audit',{},'rep');
  assert.equal(first.items.length,50);assert.ok(first.nextCursor);
  const second=await run('audit',{cursor:first.nextCursor},'rep');
  assert.equal(second.items.length,1);assert.equal(second.nextCursor,null);
  await assert.rejects(run('audit',{cursor:'f'.repeat(32)},'rep'),code('INVALID_LESSON_CHANGE'));
});
test('full 120-student roster remains within Firestore transaction limit even when cancelling a makeup',async()=>{
  const {docs,run,lastWrites}=fixture();
  const roster=Array.from({length:120},(_,i)=>'s'+i);
  docs.set(canonical(id),{...original,studentUids:roster});
  for(const uid of roster){docs.set(...member(uid,'student'));docs.set(projection(uid,'student',id),original);}
  await run('cancel',cancel);
  const result=await run('makeup',makeup);assert.ok(lastWrites()<=500);
  await run('cancel',{lessonId:result.lessonId,reason:'Room unavailable'});assert.ok(lastWrites()<=500);
});
test('HTTP endpoint checks verified identity, school and role before repository calls',async()=>{
  const calls=[];
  const handler=createApiHandler({verifyToken:async token=>({uid:token,email_verified:token!=='unverified'}),
    repository:{school:async()=>({status:'active'}),schoolAdmin:async(uid,s)=>uid==='rep'&&s===schoolId,
      membership:async(uid,s,role)=>uid===teacher&&role==='lecturer'&&s===schoolId?{role,schoolId:s,status:'active'}:null,
      lessonChanges:async(uid,s,action,data)=>{calls.push({uid,s,action,data});return {schoolId:s};}}});
  const req=async(uid,action,body,s=schoolId,method='POST')=>{
    const out={};await handler({method,path:'/v1/schools/'+s+'/lesson-changes/'+action,body,get:()=>uid?'Bearer '+uid:''},
      {set(){},status(n){out.status=n;return this;},json(body){out.body=body;}});return out.status;
  };
  assert.equal(await req(student,'cancel',cancel),403);
  assert.equal(await req(teacher,'cancel',cancel,'school-b'),403);
  assert.equal(await req('unverified','cancel',cancel),403);
  assert.equal(await req(teacher,'cancel',cancel,schoolId,'GET'),405);
  assert.equal(await req(teacher,'audit',{}),403);
  assert.equal(await req('rep','audit',{}),200);
  assert.equal(await req(teacher,'cancel',cancel),200);
  assert.equal(await req(teacher,'makeup',makeup),200);
  assert.equal(calls.length,3);
});
