'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {parseIndependent}=require('../src/independent-classes.cjs');
const {scopeWeek,validWeekOffset,independentId,zone}=require('../src/class-scope.cjs');
const {createFirestoreRepository}=require('../src/firestore-repository.cjs');
const {createApiHandler}=require('../src/api.cjs');
const {parseAttendance}=require('../src/attendance.cjs');
const {createDueReminders}=require('../src/notifications.cjs');
const data={requestId:'a'.repeat(32),schoolName:'Unverified university',title:'Java',courseCode:'CS1',sectionCode:'A',
  academicYear:'2026-2027',semester:'2',weeks:20,meetings:[
    {startAt:'2027-01-04T08:00:00+07:00',endAt:'2027-01-04T10:00:00+07:00',room:'A1'},
    {startAt:'2027-01-06T08:00:00+07:00',endAt:'2027-01-06T10:00:00+07:00',room:'A1'}]};
const code=name=>e=>e.code===name;
function fixture(){
  let stamp=new Date('2027-01-03T00:00:00Z');
  const docs=new Map([['schools/actual',{status:'active',name:'Official'}]]);
  // Date values mimic the Admin SDK Timestamp surface on snapshots only.
  const sdkData=data=>data&&Object.fromEntries(Object.entries(data).map(([k,v])=>{
    if(v instanceof Date){const copy=new Date(v);copy.toDate=()=>copy;return [k,copy];}
    return [k,v];
  }));
  function ref(path){return {path,id:path.split('/').at(-1),collection:n=>query(path+'/'+n),
    doc:n=>ref(path+'/'+n),get:async()=>get(ref(path))};}
  function query(path,filters=[],sort=null,size=Infinity,after=null,group=false){
    return {...ref(path),kind:'query',filters,sort,size,after,group,
      where:(key,op,v)=>query(path,[...filters,[key,op,v]],sort,size,after,group),
      orderBy:(key,dir='asc')=>query(path,filters,[key,dir],size,after,group),
      limit:n=>query(path,filters,sort,n,after,group),get:async()=>get(query(path,filters,sort,size,after,group)),
      startAfter:snap=>query(path,filters,sort,size,snap.ref.path,group)};
  }
  function snap(path){return {id:path.split('/').at(-1),ref:ref(path),exists:docs.has(path),data:()=>sdkData(docs.get(path))};}
  function get(r){
    if(r.kind!=='query')return snap(r.path);
    let rows=[...docs.keys()].filter(p=>r.group?p.split('/').at(-2)===r.path:p.startsWith(r.path+'/')&&p.split('/').length===r.path.split('/').length+1)
      .map(snap).filter(d=>r.filters.every(([k,op,v])=>{
        const x=d.data()[k];
        return op==='=='?x===v:op==='>'?x>v:op==='>='?x>=v:op==='<'?x<v:x<=v;
      }));
    if(r.sort){const [k,dir]=r.sort,val=d=>k==='__name__'?d.ref.path:d.data()[k];rows=rows.filter(d=>val(d)!==undefined);
      rows.sort((a,b)=>((val(a)<val(b)?-1:val(a)>val(b)?1:0)||a.ref.path.localeCompare(b.ref.path))*(dir==='desc'?-1:1));}
    else rows.sort((a,b)=>a.ref.path.localeCompare(b.ref.path));
    if(r.after)rows=rows.slice(rows.findIndex(d=>d.ref.path===r.after)+1);
    return {docs:rows.slice(0,r.size)};
  }
  let lastWrites=0;
  const db={collection:query,collectionGroup:path=>query(path,[],null,Infinity,null,true),
    recursiveDelete:async r=>{for(const k of [...docs.keys()])if(k===r.path||k.startsWith(r.path+'/'))docs.delete(k);},
    getAll:async(...refs)=>refs.map(get),runTransaction:async fn=>{
    const writes=[],read=async r=>{assert.equal(writes.length,0,'all reads must precede writes');return get(r);};
    const result=await fn({get:read,getAll:async(...refs)=>Promise.all(refs.map(read)),
      create:(r,d)=>{assert.ok(!docs.has(r.path),'duplicate '+r.path);writes.push(()=>docs.set(r.path,d));},
      update:(r,d)=>{assert.ok(docs.has(r.path),'missing '+r.path);writes.push(()=>docs.set(r.path,{...docs.get(r.path),...d}));},
      set:(r,d,opts)=>writes.push(()=>docs.set(r.path,opts?.merge?{...docs.get(r.path),...d}:d)),
      delete:r=>writes.push(()=>docs.delete(r.path))});
    assert.ok(writes.length<=500);lastWrites=writes.length;writes.forEach(w=>w());return result;
  }};
  const now=()=>stamp,repo=createFirestoreRepository(db,now),run=(uid,action,body)=>repo.independentClasses(uid,action,parseIndependent(action,body));
  return {docs,db,repo,run,now,advance:s=>{stamp=new Date(s);},lastWrites:()=>lastWrites};
}
async function setup(f){
  const result=await f.run('teacher','create',data),id=result.classId;
  const invite=await f.run('teacher','invite',{classId:id});
  return {id,code:invite.code,root:'independent_classes/'+id};
}
test('strict creation validation: term, slots, overlap, bounds and caller identity',()=>{
  for(const body of [
    {...data,ownerUid:'other'}, {...data,weeks:25}, {...data,academicYear:'2026-2028'}, {...data,semester:'4'},
    {...data,meetings:[data.meetings[0],data.meetings[0]]}, {...data,meetings:[data.meetings[0],{...data.meetings[1],startAt:'2027-01-13T08:00:00+07:00',endAt:'2027-01-13T10:00:00+07:00'}]},
    {...data,meetings:[{...data.meetings[0],endAt:'2027-01-04T07:00:00+07:00'}]},
  ])assert.throws(()=>parseIndependent('create',body),code('INVALID_CLASS'));
  assert.throws(()=>parseIndependent('join',{code:'qra1.secret'}),code('INVALID_CLASS'));
  assert.throws(()=>parseIndependent('invite',{classId:'actual'}),code('INVALID_CLASS'));
});
test('create atomically generates weekly lessons and owner-only membership; retry is idempotent',async()=>{
  const f=fixture(),{id,root}=await setup(f);
  assert.ok(independentId(id));assert.equal(f.docs.has('schools/'+id),false);
  assert.equal(f.docs.get(root).termWeeks,20);
  assert.equal(f.docs.get(root+'/timetable_sessions/week-20-2').academicWeek,20);
  assert.equal(f.docs.get(root+'/timetable_sessions/week-20-2').startAt.toISOString(),'2027-05-19T01:00:00.000Z');
  assert.equal(f.docs.get('users/teacher/memberships/lecturer__'+id).kind,'independent');
  assert.equal(f.docs.has('users/teacher/school_admins/'+id),false);
  const same=await f.run('teacher','create',data);assert.equal(same.classId,id);
  assert.equal(await f.repo.schoolAdmin('teacher',id),false);
  await assert.rejects(f.run('other','invite',{classId:id}),code('NOT_ASSIGNED'));
  await assert.rejects(f.run('other','rotate',{classId:id}),code('NOT_ASSIGNED'));
  assert.equal([...f.docs.keys()].filter(p=>p.startsWith(root+'/timetable_sessions/')).length,40);
});
test('join code grants only student class scope, synchronizes future lessons, rejects self and duplicate writes',async()=>{
  const f=fixture(),{id,code:invite,root}=await setup(f);
  await assert.rejects(f.run('teacher','join',{code:invite}),code('OWN_CLASS'));
  await f.run('student','join',{code:invite});
  assert.equal(f.docs.get(root).studentCount,1);
  assert.equal(f.docs.get(root+'/timetable_sessions/week-1-1').studentUids[0],'student');
  assert.ok(f.docs.has(root+'/schedule_views/student/roles/student/sessions/week-20-2'));
  assert.equal(f.docs.has('users/student/memberships/lecturer__'+id),false);
  assert.equal(f.docs.has('users/student/memberships/student__actual'),false);
  assert.equal((await f.run('student','join',{code:invite})).alreadyJoined,true);
  assert.equal(f.docs.get(root).studentCount,1);
  assert.equal(f.docs.get(root+'/api_config/schedule').lastChangedAt.getTime(),f.now().getTime());
  f.advance('2027-01-05T00:00:00Z');
  await f.run('late','join',{code:invite});
  assert.equal(f.docs.has(root+'/schedule_views/late/roles/student/sessions/week-1-1'),false);
  assert.deepEqual(f.docs.get(root+'/timetable_sessions/week-1-1').studentUids,['student']);
  assert.deepEqual(f.docs.get(root+'/timetable_sessions/week-1-2').studentUids,['student','late']);
});
test('rotate revokes old code, expiry and roster capacity fail without partial changes',async()=>{
  const f=fixture(),{id,root,code:old}=await setup(f);
  const replacement=(await f.run('teacher','rotate',{classId:id})).code;
  assert.notEqual(old,replacement);
  await assert.rejects(f.run('student','join',{code:old}),code('INVITE_UNAVAILABLE'));
  f.advance('2027-01-11T01:00:00Z');
  await assert.rejects(f.run('student','join',{code:replacement}),code('INVITE_UNAVAILABLE'));
  const fresh=(await f.run('teacher','rotate',{classId:id})).code;
  f.docs.get(root).studentCount=120;
  await assert.rejects(f.run('student','join',{code:fresh}),code('CLASS_FULL'));
  assert.equal(f.docs.has('users/student/memberships/student__'+id),false);
});
test('term weeks stay queryable years later while attendance, corrections, leave and makeup become read-only',async()=>{
  const f=fixture(),{id,root,code:invite}=await setup(f);
  await f.run('student','join',{code:invite});
  const current=await f.repo.schedule('student',id,'student');
  assert.equal(current.termWeek,0);assert.equal(current.items.length,2);
  f.advance('2030-01-01T00:00:00Z');
  const old=await f.repo.schedule('student',id,'student',19);
  assert.equal(old.archived,true);assert.equal(old.termWeek,19);
  assert.equal(old.items.length,2);assert.equal(old.items[0].studentAttendance.status,'unrecorded');
  const week=await f.repo.attendanceRecords('student',id,'records-week',{role:'student',weekOffset:0});
  assert.equal(week.items.length,2);
  const lesson=await f.repo.attendanceRecords('teacher',id,'records-lesson',{lessonId:'week-1-1'});
  assert.equal(lesson.canCorrect,false);
  await assert.rejects(f.repo.attendanceRecords('teacher',id,'records-correct',{lessonId:'week-1-1',studentUid:'student',status:'present',reason:'test',expectedRevision:0}),code('TERM_ARCHIVED'));
  await assert.rejects(f.repo.attendance('teacher',id,'open',{lessonId:'week-1-1'}),code('TERM_ARCHIVED'));
  await assert.rejects(f.repo.attendance('student',id,'check-in',{}),code('TERM_ARCHIVED'));
  await assert.rejects(f.repo.leave('student',id,'submit',{lessonId:'week-1-1',reason:'test'}),code('TERM_ARCHIVED'));
  await assert.rejects(f.repo.lessonChanges('teacher',id,'cancel',{lessonId:'week-1-1',reason:'test'}),code('TERM_ARCHIVED'));
  await assert.rejects(f.run('teacher','rotate',{classId:id}),code('TERM_ARCHIVED'));
  assert.equal((await f.run('teacher','invite',{classId:id})).code,null);
  assert.equal(await createDueReminders(f.db,id,'week-1-1',f.now),0);
  const next=await f.run('teacher','create',{...data,requestId:'b'.repeat(32),academicYear:'2029-2030',
    meetings:[{startAt:'2030-01-07T08:00:00+07:00',endAt:'2030-01-07T10:00:00+07:00',room:'B'}]});
  assert.notEqual(next.classId,id);assert.ok(f.docs.has(root+'/timetable_sessions/week-1-1'));
  assert.equal(validWeekOffset(19,id),true);assert.equal(validWeekOffset(19,'actual'),false);
  assert.throws(()=>scopeWeek(f.docs.get(root),f.now(),zone,20),code('INVALID_WEEK'));
});
test('cancel and makeup reuse the scoped notification and roster, including a newly joined student',async()=>{
  const f=fixture(),{id,root,code:invite}=await setup(f);
  await f.run('student','join',{code:invite});
  await f.repo.lessonChanges('teacher',id,'cancel',{lessonId:'week-1-1',reason:'Busy'});
  await f.run('late','join',{code:invite});
  const m=await f.repo.lessonChanges('teacher',id,'makeup',{lessonId:'week-1-1',reason:'Replacement',
    room:'B',startAt:new Date('2027-01-05T01:00:00Z')});
  assert.deepEqual(f.docs.get(root+'/timetable_sessions/'+m.lessonId).studentUids,['student','late']);
  assert.ok(f.docs.has(root+'/schedule_views/late/roles/student/sessions/'+m.lessonId));
  assert.ok([...f.docs.keys()].some(p=>p.startsWith(root+'/notification_inboxes/student__late/items/')));
  assert.ok([...f.docs.keys()].some(p=>p.startsWith(root+'/lesson_change_audit/')));
  const terms=await f.repo.attendanceAnalytics('teacher',id,'terms',{role:'lecturer'});
  assert.equal(terms.terms[0].academicYear,'2026-2027');
  await assert.rejects(f.repo.lessonChanges('teacher',id,'audit',{}),code('SCHOOL_ADMIN_REQUIRED'));
});
test('HTTP verified identity and exact scope; no school admin or arbitrary role grant',async()=>{
  const f=fixture(),{id,code:invite}=await setup(f);
  const handler=createApiHandler({verifyToken:async token=>({uid:token,email_verified:token!=='unverified'}),repository:f.repo});
  async function request(path,token,body,query={}){
    const result={};await handler({path,method:body?'POST':'GET',body,query,get:()=>token?'Bearer '+token:''},
      {set(){},status(n){result.status=n;return this;},json(body){result.body=body;return this;}});return result;
  }
  const path='/v1/independent-classes/join';
  assert.equal((await request(path,null,{code:invite})).status,401);
  assert.equal((await request(path,'unverified',{code:invite})).status,403);
  assert.equal((await request(path,'student',{code:invite,role:'lecturer'})).status,400);
  assert.equal((await request(path,'student',{code:invite})).status,200);
  const schedule='/v1/schools/'+id+'/schedule';
  assert.equal((await request(schedule,'student',null,{role:'student',weekOffset:'19'})).status,200);
  assert.equal((await request(schedule,'student',null,{role:'lecturer'})).status,403);
  assert.equal((await request(schedule,'outsider',null,{role:'student'})).status,403);
  assert.equal((await request('/v1/schools/'+id+'/analytics/policy','teacher',{role:'school_admin',warningPercent:90})).status,403);
});
test('QR attendance and schedule reminders work in independent scope; completed evidence survives archival',async()=>{
  const f=fixture(),{id,root,code:invite}=await setup(f);
  await f.run('student','join',{code:invite});
  await f.repo.notifications('student',id,'enable-defaults',{role:'student'});
  f.advance('2027-01-04T00:50:00Z');
  assert.equal(await createDueReminders(f.db,id,'week-1-1',f.now),1);
  assert.equal(await createDueReminders(f.db,id,'week-1-1',f.now),0);
  f.advance('2027-01-04T01:00:00Z');
  const loc={latitude:13,longitude:109,accuracy:5,mocked:false};
  const open=await f.repo.attendance('teacher',id,'open',parseAttendance('open',{
    lessonId:'week-1-1',radius:50,durationMinutes:5,lateAfterMinutes:2,...loc}));
  assert.ok(open.qr.startsWith('qra1.'));
  const check=parseAttendance('check-in',{qr:open.qr,deviceId:'a'.repeat(64),...loc});
  await assert.rejects(f.repo.attendance('outsider',id,'check-in',check),code('MEMBERSHIP_REQUIRED'));
  assert.equal((await f.repo.attendance('student',id,'check-in',check)).status,'present');
  assert.ok(f.docs.has(root+'/attendance_rounds/'+open.sessionId+'/records/student'));
  f.advance('2030-01-01T00:00:00Z');
  const rows=await f.repo.attendanceRecords('student',id,'records-week',{role:'student',weekOffset:0});
  assert.equal(rows.items[0].status,'present');
  assert.equal(rows.counts.present,1);
  const history=await f.repo.schedule('student',id,'student',0);
  assert.equal(history.items[0].studentAttendance.status,'present');
});

const {header:smartHeader,parseSmartImport}=require('../src/smart-timetable-import.cjs');
const smartRow=(changes={})=>Object.values({...{schoolName:'Independent university',academicYear:'2026-2027',semester:'2',courseCode:'STAT',sectionCode:'S01',title:'Statistics',termStart:'2027-01-04',termWeeks:'15',firstDate:'2027-01-07',startTime:'08:00',endTime:'10:00',room:'R1',repeats:'15',interval:'1'},...changes}).join(',');
const smartCsv=(...rows)=>[smartHeader.join(','),...rows].join('\n');
const smart=(f,action,csv,previewHash)=>f.repo.smartTimetable('teacher',action,parseSmartImport(action,{csv,...(previewHash?{previewHash}:{})}));
test('smart timetable groups recurring sections and rejects overlapping or invalid rows',()=>{
  const csv=smartCsv(smartRow(),smartRow({firstDate:'2027-01-08'}));
  const parsed=parseSmartImport('preview',{csv});
  assert.equal(parsed.classes.length,1);assert.equal(parsed.classes[0].lessons.length,30);
  assert.equal(parsed.classes[0].lessons.at(-1).academicWeek,15);
  assert.equal(parseSmartImport('preview',{csv:smartCsv(smartRow(),smartRow({schoolName:'Other university',firstDate:'2027-01-08'}))}).classes.length,2);
  for(const other of [smartRow(),smartRow({firstDate:'2027-01-06',termStart:'2027-01-05'}),smartRow({startTime:'25:00'}),smartRow({interval:'2'})])
    assert.throws(()=>parseSmartImport('preview',{csv:smartCsv(smartRow(),other)}),code('INVALID_SMART_IMPORT'));
});
test('smart preview, publish, invite confirmation, append to roster and repeat are atomic',async()=>{
  const f=fixture(),csv=smartCsv(smartRow()),before=f.docs.size;
  const preview=await smart(f,'preview',csv);assert.equal(f.docs.size,before);assert.equal(preview.additions,15);
  await assert.rejects(smart(f,'publish',smartCsv(smartRow({room:'R2'})),preview.previewHash),code('PREVIEW_CHANGED'));
  const result=await smart(f,'publish',csv,preview.previewHash),id=result.classes[0].classId,root='independent_classes/'+id;
  assert.equal(result.newClasses,1);assert.deepEqual(await smart(f,'publish',csv,preview.previewHash),result);
  assert.equal((await smart(f,'preview',csv)).additions,0);
  const invite=(await f.run('teacher','invite',{classId:id})).code;
  const size=f.docs.size,check=await f.run('student','join-preview',{code:invite});
  assert.equal(check.classId,id);assert.equal(f.docs.size,size);
  await assert.rejects(f.run('student','join',{code:invite,expectedClassId:'self-'+'a'.repeat(32)}),code('INVITE_CHANGED'));
  await f.run('student','join',{code:invite,expectedClassId:id});
  const extra=smartCsv(smartRow({firstDate:'2027-01-08',repeats:'1'}));
  const p=await smart(f,'preview',extra);assert.equal(p.classes[0].action,'append');
  const r=await smart(f,'publish',extra,p.previewHash);assert.equal(r.newClasses,0);assert.equal(r.additions,1);
  assert.equal([...f.docs.keys()].filter(k=>k.startsWith(root+'/schedule_views/student/roles/student/sessions/')).length,16);
  const conflict=smartCsv(smartRow({sectionCode:'S02'}));
  await assert.rejects(smart(f,'preview',conflict),code('TIMETABLE_CONFLICT'));
});
test('smart import skips past lessons without inventing history',async()=>{
  const f=fixture();f.advance('2027-01-08T00:00:00Z');
  const p=await smart(f,'preview',smartCsv(smartRow()));assert.equal(p.pastSkipped,1);assert.equal(p.additions,14);
});

const {parseTeachingWeek}=require('../src/teaching-schedule.cjs');
function officialLesson(f,schoolId,id,{uid='teacher',start='2027-01-05T01:00:00Z',end='2027-01-05T03:00:00Z',status='scheduled'}={}){
  const root='schools/'+schoolId,fields={title:'Official class '+schoolId,courseCode:'OFF',sectionCode:'01',room:'R2',
    startAt:new Date(start),endAt:new Date(end),status};
  f.docs.set(root,{status:'active',name:'University '+schoolId});
  f.docs.set('users/'+uid+'/memberships/lecturer__'+schoolId,{role:'lecturer',schoolId,status:'active'});
  f.docs.set(root+'/timetable_sessions/'+id,{...fields,schoolId,lecturerUid:uid,studentUids:[],source:'manual'});
  f.docs.set(root+'/schedule_views/'+uid+'/roles/lecturer/sessions/'+id,fields);
}
test('aggregate own official and independent schools by absolute week; scoped IDs and privacy',async()=>{
  const f=fixture();const {id}=await setup(f);
  officialLesson(f,'actual','common');
  officialLesson(f,'other-school','common',{start:'2027-01-08T01:00:00Z',end:'2027-01-08T03:00:00Z'});
  officialLesson(f,'outsider','secret',{uid:'other'});
  officialLesson(f,'revoked','secret');f.docs.get('users/teacher/memberships/lecturer__revoked').status='revoked';
  const result=await f.repo.teachingSchedule('teacher',parseTeachingWeek({weekStart:'2027-01-04'}));
  assert.equal(result.items.length,4);assert.equal(result.schools.length,3);
  assert.deepEqual(result.items.map(l=>l.scopeId),[id,'actual',id,'other-school']);
  assert.equal(result.items.filter(l=>l.id==='common').length,2);
  assert.ok(result.items.every(l=>!('lecturerUid'in l)&&!('studentUids'in l)));
  assert.equal(result.conflictCount,0);assert.equal(result.partial,false);
  f.advance('2030-01-01T00:00:00Z');
  assert.equal((await f.repo.teachingSchedule('teacher',parseTeachingWeek({weekStart:'2027-01-04'}))).items.filter(l=>l.archived).length,2);
  assert.equal((await f.repo.teachingSchedule('student',parseTeachingWeek({weekStart:'2027-01-04'}))).items.length,0);
  for(const query of [{weekStart:'2027-01-05'},{weekStart:'2027-02-30'},{uid:'teacher'}])
    assert.throws(()=>parseTeachingWeek(query),code('INVALID_WEEK'));
});
test('aggregate shows old conflicts and isolates invalid scope; cancelled lesson is not conflicting',async()=>{
  const f=fixture();await setup(f);
  officialLesson(f,'actual','clash',{start:'2027-01-04T01:30:00Z',end:'2027-01-04T02:00:00Z'});
  officialLesson(f,'broken','bad');f.docs.delete('schools/broken/timetable_sessions/bad');
  const week=parseTeachingWeek({weekStart:'2027-01-04'});
  const r=await f.repo.teachingSchedule('teacher',week);
  assert.equal(r.conflictCount,2);assert.equal(r.partial,true);assert.equal(r.items.length,3);
  f.docs.get('schools/actual/timetable_sessions/clash').status='cancelled';
  const cancelled=await f.repo.teachingSchedule('teacher',week);assert.equal(cancelled.conflictCount,0);
});
test('global conflict blocks manual class creation, smart import and makeup but not back-to-back lessons',async()=>{
  const f=fixture();
  officialLesson(f,'actual','overlap',{start:'2027-01-04T01:30:00Z',end:'2027-01-04T02:00:00Z'});
  const before=f.docs.size;
  await assert.rejects(f.run('teacher','create',data),code('TEACHING_CONFLICT'));
  assert.equal(f.docs.size,before);
  const csv=smartCsv(smartRow({firstDate:'2027-01-04'}));
  await assert.rejects(smart(f,'preview',csv),code('TEACHING_CONFLICT'));
  f.docs.get('schools/actual/timetable_sessions/overlap').status='cancelled';
  const {id}=await setup(f);
  assert.ok(f.docs.has('lecturer_schedule_locks/teacher'));
  await f.repo.lessonChanges('teacher',id,'cancel',{lessonId:'week-1-1',reason:'Busy'});
  officialLesson(f,'other-school','clash',{start:'2027-01-05T01:00:00Z',end:'2027-01-05T03:00:00Z'});
  await assert.rejects(f.repo.lessonChanges('teacher',id,'makeup',{lessonId:'week-1-1',reason:'Replacement',
    room:'B',startAt:new Date('2027-01-05T01:00:00Z')}),code('TEACHING_CONFLICT'));
  const m=await f.repo.lessonChanges('teacher',id,'makeup',{lessonId:'week-1-1',reason:'Replacement',
    room:'B',startAt:new Date('2027-01-05T03:00:00Z')});assert.ok(m.lessonId);
});
test('official administrator import cannot schedule teacher over another institution and discloses no other school',async()=>{
  const f=fixture();await setup(f);
  f.docs.set('users/admin/school_admins/actual',{role:'school_admin',schoolId:'actual',status:'active'});
  f.docs.set('users/teacher/memberships/lecturer__actual',{role:'lecturer',schoolId:'actual',status:'active'});
  const input={timeZone:zone,sessions:[{sessionId:'new',title:'Official',room:'R2',courseCode:'OFF',semester:'2',lecturerUid:'teacher',studentUids:[],
    startAt:new Date('2027-01-04T01:00:00Z'),endAt:new Date('2027-01-04T03:00:00Z')}]};
  await assert.rejects(f.repo.applyTimetable('admin','actual',input,true),e=>e.code==='TEACHING_CONFLICT'&&!e.message.includes('Java'));
  assert.equal(f.docs.has('schools/actual/timetable_sessions/new'),false);
  input.sessions[0].startAt=new Date('2027-01-04T03:00:00Z');input.sessions[0].endAt=new Date('2027-01-04T04:00:00Z');
  assert.equal((await f.repo.applyTimetable('admin','actual',input,true)).published,true);
});
test('aggregate endpoint uses verified caller and rejects forged query scope',async()=>{
  const f=fixture();await setup(f);
  const handler=createApiHandler({verifyToken:async token=>({uid:token,email_verified:token!=='unverified'}),repository:f.repo});
  async function req(token,query){
    const result={};await handler({path:'/v1/me/teaching-schedule',method:'GET',query,get:()=>token?'Bearer '+token:''},
      {set(){},status(n){result.status=n;return this;},json(body){result.body=body;return this;}});return result;
  }
  assert.equal((await req(null,{})).status,401);assert.equal((await req('unverified',{})).status,403);
  assert.equal((await req('student',{uid:'teacher'})).status,400);
  assert.equal((await req('student',{weekStart:'2027-01-04'})).body.items.length,0);
  assert.equal((await req('teacher',{weekStart:'2027-01-04'})).body.items.length,2);
});

const {parseFeed,parseConfigs,fetchFeed,runSchoolSync,runSchoolSyncs,emailKey,lessonId:schoolApiLessonId}=require('../src/school-api-integration.cjs');
const schoolApiMember=(id,email,role,status='active')=>({id,email,role,status});
const schoolApiRoster=[
  schoolApiMember('teacher-1','lecturer@school.example','lecturer'),
  schoolApiMember('student-1','student@school.example','student'),
  schoolApiMember('student-2','second@school.example','student'),
];
const schoolApiLesson={id:'stat-thu-1',title:'Statistics',courseCode:'STAT',sectionCode:'S01',academicYear:'2026-2027',
  semester:'2',academicWeek:1,room:'A101',startAt:'2027-01-07T08:00:00+07:00',endAt:'2027-01-07T10:00:00+07:00',
  lecturerId:'teacher-1',studentIds:['student-1','student-2']};
const schoolApiEvent=(sequence,type,data)=>({sequence,type,data});
const schoolFeed=(schoolId,events,hasMore=false)=>({version:1,schoolId,timeZone:zone,events,hasMore});
const schoolApiConfig=(schoolId='actual')=>({schoolId,url:'https://school.example/qr-feed',token:'test-token-not-a-real-secret-123'});
const fetchSchool=(schoolId,events,options={})=>async (url,request)=>{
  assert.equal(request.redirect,'error');assert.equal(request.headers.Authorization,'Bearer '+schoolApiConfig(schoolId).token);
  const after=Number(url.searchParams.get('after'));
  if(options.failure)throw Error('mock school offline');
  if(options.requested)options.requested.push(after);
  const outstanding=events.filter(e=>e.sequence>after);
  const page=outstanding.slice(0,options.pageSize??20);
  return new Response(JSON.stringify(schoolFeed(schoolId,page,outstanding.length>page.length)),{headers:{'Content-Type':'application/json'}});
};
test('school API config and feed validation: trusted HTTPS, exact tenant, ordered delta and roles only',async()=>{
  const c=schoolApiConfig();
  const parsed=parseConfigs(JSON.stringify([c,{...c,schoolId:'bad',url:'http://school.example/feed'},{...c,schoolId:'bad2',url:'https://127.0.0.1/feed'}]));
  assert.equal(parsed.configs.length,1);assert.equal(parsed.invalidCount,2);
  assert.equal(parseConfigs(JSON.stringify([c,c])).configs.length,0);
  assert.equal(parseConfigs(JSON.stringify([{...c,url:'https://school.example/feed?token=x'}])).configs.length,0);
  assert.equal(parseConfigs(JSON.stringify([{...c,url:'https://foo.internal/feed'}])).configs.length,0);
  for(const bad of [
    schoolFeed('another',[schoolApiEvent(1,'members',schoolApiRoster)]),
    schoolFeed('actual',[schoolApiEvent(2,'members',schoolApiRoster)]),
    schoolFeed('actual',[schoolApiEvent(1,'members',[schoolApiMember('a','a@school.example','school_admin')])]),
    schoolFeed('actual',[schoolApiEvent(1,'members',[schoolApiMember('a','a@school.example','student'),schoolApiMember('b','A@school.example','student')])]),
    schoolFeed('actual',[schoolApiEvent(1,'lesson',{...schoolApiLesson,studentIds:['teacher-1']})]),
    schoolFeed('actual',[schoolApiEvent(1,'lesson',{...schoolApiLesson,lecturerUid:'forged'})]),
    schoolFeed('actual',[],true)
  ])assert.throws(()=>parseFeed(bad,'actual',0),code('INVALID_SCHOOL_FEED'));
  const feed=await fetchFeed(c,0,fetchSchool('actual',[schoolApiEvent(1,'members',schoolApiRoster)]));
  assert.equal(feed.events[0].data[0].emailHash,emailKey('lecturer@school.example'));
  assert.equal('email'in feed.events[0].data[0],false);
  await assert.rejects(fetchFeed(c,0,async()=>new Response('x'.repeat(513*1024),{headers:{'Content-Type':'application/json'}})),code('INVALID_SCHOOL_FEED'));
});
test('school feed imports roster and schedule before account sign-in; exact verified email claim fills correct canonical projections',async()=>{
  const f=fixture(),events=[schoolApiEvent(1,'members',schoolApiRoster),schoolApiEvent(2,'lesson',schoolApiLesson)];
  const r=await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',events)});
  assert.equal(r.status,'success');assert.equal(r.cursor,2);
  const root='schools/actual',id=schoolApiLessonId(schoolApiLesson.id),canonical=root+'/timetable_sessions/'+id;
  assert.equal(f.docs.get(canonical).studentUids.length,0);
  assert.ok(f.docs.get(canonical).lecturerUid.startsWith('api-pending-'));
  assert.equal(f.docs.get(root+'/api_config/schedule').provider,'school_api');
  assert.equal([...f.docs.values()].some(v=>JSON.stringify(v).includes('student@school.example')),false);
  assert.equal((await f.repo.claimSchoolApi('stranger','stranger@school.example')).linked.length,0);
  const first=await f.repo.claimSchoolApi('student','STUDENT@school.example');
  assert.equal(first.linked.length,1);assert.equal(first.linked[0].attached,1);
  assert.deepEqual(f.docs.get(canonical).studentUids,['student']);
  assert.ok(f.docs.has(root+'/schedule_views/student/roles/student/sessions/'+id));
  assert.equal(f.docs.get('users/student/memberships/student__actual').source,'school_api');
  assert.equal((await f.repo.claimSchoolApi('impostor','student@school.example')).linked.length,0);
  assert.equal(f.docs.has('users/impostor/memberships/student__actual'),false);
  await f.repo.claimSchoolApi('teacher','lecturer@school.example');
  assert.equal(f.docs.get(canonical).lecturerUid,'teacher');
  assert.ok(f.docs.has(root+'/schedule_views/teacher/roles/lecturer/sessions/'+id));
  assert.ok(f.docs.has('lecturer_schedule_locks/teacher'));
  assert.equal((await f.repo.claimSchoolApi('teacher','lecturer@school.example')).linked[0].attached,0);
  assert.equal((await f.repo.teachingSchedule('teacher',parseTeachingWeek({weekStart:'2027-01-04'}))).items[0].id,id);
  assert.equal((await f.repo.schedule('student','actual','student',1)).items[0].id,id);
  assert.equal(await f.repo.schoolAdmin('teacher','actual'),false);
  const again=await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',events)});
  assert.equal(again.cursor,2);assert.equal(f.docs.get('school_api_sync/actual').lessonsCreated,1);
});
test('school API queued sync isolates outage, preserves previously published timetable, resumes from cursor without duplicates',async()=>{
  const f=fixture();f.docs.set('schools/second',{status:'active',name:'Second'});
  const events=[schoolApiEvent(1,'members',schoolApiRoster),schoolApiEvent(2,'lesson',schoolApiLesson)];
  const first=await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',events,{pageSize:1}),maxPages:1});
  assert.equal(first.cursor,1);assert.equal(f.docs.get('school_api_sync/actual').hasMore,true);
  await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',events)});
  await f.repo.claimSchoolApi('teacher','lecturer@school.example');
  const id=schoolApiLessonId(schoolApiLesson.id);
  const result=await runSchoolSyncs(f.db,[schoolApiConfig(),{...schoolApiConfig('second'),url:'https://second.example/feed'}],{
    now:f.now,fetcher:async (url,request)=>{
      if(url.hostname==='school.example')throw Error('offline');
      return fetchSchool('second',events)(url,request);
    }});
  assert.equal(result[0].status,'error');assert.equal(result[1].status,'success');
  assert.equal(f.docs.get('school_api_sync/actual').cursor,2);
  assert.ok(f.docs.has('schools/actual/timetable_sessions/'+id));
  assert.ok(f.docs.has('schools/second/timetable_sessions/'+id));
  assert.equal((await f.repo.teachingSchedule('teacher',parseTeachingWeek({weekStart:'2027-01-04'}))).items.length,1);
  f.docs.set('users/admin/school_admins/actual',{schoolId:'actual',role:'school_admin',status:'active'});
  const s=await f.repo.schoolApiAdmin('admin','actual','status');assert.equal(s.status,'error');assert.equal(s.errorCode,'SCHOOL_API_UNAVAILABLE');
  assert.equal('lease'in s,false);assert.equal('token'in s,false);
  assert.equal((await f.repo.schoolApiAdmin('admin','actual','request')).requestPending,true);
  const requested=[];
  const next=events.concat(schoolApiEvent(3,'lesson',{...schoolApiLesson,id:'stat-fri-1',startAt:'2027-01-08T08:00:00+07:00',endAt:'2027-01-08T10:00:00+07:00'}));
  const retry=await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',next,{requested})});
  assert.equal(retry.status,'success');assert.equal(retry.cursor,3);assert.deepEqual(requested,[2]);
  assert.equal(f.docs.get('school_api_sync/actual').lessonsCreated,2);
});
test('explicit school roster revocation removes access; cancellation notifies linked accounts; changed lesson cannot overwrite attendance history',async()=>{
  const f=fixture(),events=[schoolApiEvent(1,'members',schoolApiRoster),schoolApiEvent(2,'lesson',schoolApiLesson)];
  await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',events)});
  await f.repo.claimSchoolApi('teacher','lecturer@school.example');await f.repo.claimSchoolApi('student','student@school.example');
  const cancel=events.concat(schoolApiEvent(3,'cancel',{id:schoolApiLesson.id,reason:'School holiday'}));
  assert.equal((await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',cancel)})).status,'success');
  const id=schoolApiLessonId(schoolApiLesson.id),root='schools/actual';
  assert.equal(f.docs.get(root+'/timetable_sessions/'+id).status,'cancelled');
  assert.equal(f.docs.get(root+'/schedule_views/student/roles/student/sessions/'+id).status,'cancelled');
  assert.ok([...f.docs.keys()].some(k=>k.startsWith(root+'/notification_inboxes/student__student/items/')));
  assert.ok([...f.docs.keys()].some(k=>k.startsWith(root+'/notification_inboxes/lecturer__teacher/items/')));
  const revoked=cancel.concat(schoolApiEvent(4,'members',[schoolApiMember('student-1','student@school.example','student','revoked')]));
  assert.equal((await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',revoked)})).cursor,4);
  assert.equal(f.docs.get('users/student/memberships/student__actual').status,'revoked');
  assert.equal((await f.repo.claimSchoolApi('student','student@school.example')).linked.length,0);
  const changed=revoked.concat(schoolApiEvent(5,'lesson',{...schoolApiLesson,room:'Different'}));
  const r=await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',changed)});
  assert.equal(r.errorCode,'SYNC_REVIEW_REQUIRED');assert.equal(r.cursor,4);
  assert.equal(f.docs.get(root+'/timetable_sessions/'+id).room,'A101');
  assert.equal(f.docs.get(root+'/timetable_sessions/'+id).status,'cancelled');
});
test('school API preserves manual source and never backfills past attendance',async()=>{
  const f=fixture();f.docs.set('schools/actual/api_config/schedule',{mode:'manual',timeZone:zone});
  const events=[schoolApiEvent(1,'members',schoolApiRoster),schoolApiEvent(2,'lesson',schoolApiLesson)];
  const r=await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',events)});
  assert.equal(r.errorCode,'SYNC_SOURCE_LOCKED');assert.equal(r.cursor,0);
  assert.equal(f.docs.get('schools/actual/api_config/schedule').mode,'manual');
  const g=fixture();
  await runSchoolSync(g.db,schoolApiConfig(),{now:g.now,fetcher:fetchSchool('actual',events)});
  g.advance('2027-01-08T01:00:00Z');
  await g.repo.claimSchoolApi('student','student@school.example');
  assert.equal(g.docs.get('schools/actual/timetable_sessions/'+schoolApiLessonId(schoolApiLesson.id)).studentUids.length,0);
  assert.equal([...g.docs.keys()].some(k=>k.includes('/schedule_views/student/')),false);
  await g.repo.schoolApiAdmin('untrusted','actual','status').then(()=>assert.fail('unauthorized'),e=>assert.equal(e.code,'SCHOOL_ADMIN_REQUIRED'));
});
test('school API endpoints reject supplied identity, credentials, unauthorized admin and unverified email',async()=>{
  const f=fixture();
  await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',[schoolApiEvent(1,'members',schoolApiRoster)])});
  f.docs.set('users/admin/school_admins/actual',{schoolId:'actual',role:'school_admin',status:'active'});
  const handler=createApiHandler({verifyToken:async token=>({uid:token,email_verified:token!=='unverified',email:token+'@school.example'}),repository:f.repo});
  async function req(path,token,body,query={}){
    const result={};await handler({path,method:body?'POST':'GET',body,query,get:()=>token?'Bearer '+token:''},
      {set(){},status(n){result.status=n;return this;},json(body){result.body=body;return this;}});return result;
  }
  const claim='/v1/me/school-api/claim';
  assert.equal((await req(claim,null,{})).status,401);
  assert.equal((await req(claim,'unverified',{})).status,403);
  assert.equal((await req(claim,'attacker',{email:'student@school.example',role:'lecturer'})).status,400);
  assert.equal((await req(claim,'student',{})).body.linked[0].role,'student');
  assert.equal((await req('/v1/schools/actual/school-api/status','student',null)).status,403);
  assert.equal((await req('/v1/schools/actual/school-api/request','admin',{url:'https://evil.example'})).status,400);
  assert.equal((await req('/v1/schools/actual/school-api/status','admin',null)).body.configured,true);
  assert.equal((await req('/v1/schools/actual/school-api/request','admin',{})).body.requestPending,true);
});
test('school-synchronized lesson supports real QR/GPS backend check-in while the upstream school is offline',async()=>{
  const f=fixture(),events=[schoolApiEvent(1,'members',schoolApiRoster),schoolApiEvent(2,'lesson',schoolApiLesson)];
  await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',events)});
  await f.repo.claimSchoolApi('teacher','lecturer@school.example');
  await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',events,{failure:true})});
  f.advance('2027-01-07T01:00:00Z');
  // The school has already authorized this student; linking an in-progress
  // lesson is allowed, but completed lessons are never added retroactively.
  await f.repo.claimSchoolApi('student','student@school.example');
  const loc={latitude:13,longitude:109,accuracy:5,mocked:false};
  const id=schoolApiLessonId(schoolApiLesson.id);
  const opened=await f.repo.attendance('teacher','actual','open',parseAttendance('open',{
    lessonId:id,radius:50,durationMinutes:5,lateAfterMinutes:2,...loc}));
  const check=parseAttendance('check-in',{qr:opened.qr,deviceId:'a'.repeat(64),...loc});
  assert.equal((await f.repo.attendance('student','actual','check-in',check)).status,'present');
  const root='schools/actual';
  assert.ok(f.docs.has(root+'/attendance_rounds/'+opened.sessionId+'/records/student'));
  const cancelled=events.concat(schoolApiEvent(3,'cancel',{id:schoolApiLesson.id,reason:'Invalid late change'}));
  const r=await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',cancelled)});
  assert.equal(r.errorCode,'SYNC_REVIEW_REQUIRED');assert.equal(r.cursor,2);
  assert.ok(f.docs.has(root+'/attendance_rounds/'+opened.sessionId+'/records/student'));
  assert.equal(f.docs.get(root+'/timetable_sessions/'+id).status,'scheduled');
});
test('same verified account can join two school feeds and consolidated schedule identifies authoritative overlap',async()=>{
  const f=fixture();f.docs.set('schools/second',{status:'active',name:'Second'});
  const events=[schoolApiEvent(1,'members',schoolApiRoster),schoolApiEvent(2,'lesson',schoolApiLesson)];
  for(const school of ['actual','second'])await runSchoolSync(f.db,schoolApiConfig(school),{now:f.now,fetcher:fetchSchool(school,events)});
  const result=await f.repo.claimSchoolApi('teacher','lecturer@school.example');
  assert.equal(result.linked.length,2);
  const schedule=await f.repo.teachingSchedule('teacher',parseTeachingWeek({weekStart:'2027-01-04'}));
  assert.equal(schedule.items.length,2);assert.equal(schedule.conflictCount,2);
});
test('large school account backfills remaining lessons automatically even with upstream API unavailable',async()=>{
  const f=fixture(),events=[schoolApiEvent(1,'members',schoolApiRoster)];
  for(let i=0;i<125;i++)events.push(schoolApiEvent(i+2,'lesson',{...schoolApiLesson,id:'lesson-'+i}));
  const r=await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',events),maxPages:7});
  assert.equal(r.cursor,126);
  const claim=await f.repo.claimSchoolApi('student','student@school.example');
  assert.equal(claim.partial,true);assert.equal(claim.linked[0].attached,120);
  assert.ok(f.docs.has('school_api_sync/actual/backfill_jobs/student-1'));
  const res=await runSchoolSyncs(f.db,[schoolApiConfig()],{now:f.now,fetcher:fetchSchool('actual',events,{failure:true})});
  assert.equal(res[0].status,'error');assert.equal(res[0].backfillFailures,0);
  assert.equal(f.docs.has('school_api_sync/actual/backfill_jobs/student-1'),false);
  assert.equal([...f.docs.keys()].filter(k=>k.startsWith('schools/actual/schedule_views/student/roles/student/sessions/')).length,125);
});

const {createPlatformAccounts,parseAccountRequest,runAccountDeletionJobs}=require('../src/account-lifecycle.cjs');
function adminFixture(){
  const f=fixture();
  f.docs.set('users/rep/school_admins/actual',{role:'school_admin',schoolId:'actual',status:'active'});
  f.docs.set('admins/platform',{role:'platform_admin'});
  const users=new Map(['student','teacher','rep','platform'].map(uid=>[uid,{uid,displayName:'Synthetic '+uid,disabled:false}]));
  const directory={getUser:async uid=>{if(!users.has(uid)){const e=Error();e.code='auth/user-not-found';throw e;}return users.get(uid);},
    listUsers:async()=>({users:[...users.values()]}),
    deleteUser:async uid=>{users.delete(uid);}};
  const platform=createPlatformAccounts(f.db,f.now,directory);
  return {...f,platform,directory,users};
}
test('school representative can paginate exact tenant members and audit status changes; other schools unaffected',async()=>{
  const f=adminFixture();
  for(let i=0;i<53;i++){
    const uid='member'+String(i).padStart(2,'0');
    f.docs.set('users/'+uid+'/memberships/student__actual',{schoolId:'actual',role:'student',status:'active'});
  }
  f.docs.set('users/student/memberships/student__actual',{schoolId:'actual',role:'student',status:'active'});
  f.docs.set('users/student/memberships/student__other-school',{schoolId:'other-school',role:'student',status:'active'});
  const first=await f.repo.schoolMembers('rep','actual','list',{});assert.equal(first.items.length,50);assert.ok(first.nextCursor);
  const second=await f.repo.schoolMembers('rep','actual','list',{cursor:first.nextCursor});
  assert.equal(second.items.length,4);assert.equal(second.nextCursor,null);
  assert.equal(new Set([...first.items,...second.items].map(x=>x.uid)).size,54);
  await assert.rejects(f.repo.schoolMembers('student','actual','list',{}),code('ADMIN_REQUIRED'));
  await assert.rejects(f.repo.schoolMembers('rep','other-school','list',{}),code('ADMIN_REQUIRED'));
  await f.repo.schoolMembers('rep','actual','suspend',{uid:'student',role:'student',reason:'Manual review'});
  assert.equal(f.docs.get('users/student/memberships/student__actual').status,'suspended');
  assert.equal(f.docs.get('users/student/memberships/student__other-school').status,'active');
  assert.equal((await f.repo.schoolMembers('rep','actual','audit',{})).items[0].status,'suspended');
  await f.repo.schoolMembers('rep','actual','revoke',{uid:'student',role:'student',reason:'Enrollment ended'});
  await f.repo.schoolMembers('rep','actual','restore',{uid:'student',role:'student',reason:'Reviewed again'});
  assert.equal(f.docs.get('users/student/memberships/student__actual').status,'active');
  assert.equal((await f.repo.schoolMembers('rep','actual','audit',{})).items.length,3);
});
test('school feed cannot override administrative suspension; restore requires an active source',async()=>{
  const f=adminFixture(),events=[schoolApiEvent(1,'members',schoolApiRoster),schoolApiEvent(2,'lesson',schoolApiLesson)];
  await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',events)});
  await f.repo.claimSchoolApi('student','student@school.example');
  await f.repo.schoolMembers('rep','actual','suspend',{uid:'student',role:'student',reason:'Review'});
  const updated=events.concat(schoolApiEvent(3,'members',[schoolApiMember('student-1','student@school.example','student','revoked')]),
    schoolApiEvent(4,'members',[schoolApiMember('student-1','student@school.example','student','active')]));
  assert.equal((await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',updated)})).cursor,4);
  assert.equal(f.docs.get('users/student/memberships/student__actual').status,'suspended');
  assert.equal((await f.repo.claimSchoolApi('student','student@school.example')).linked.length,0);
  await f.repo.schoolMembers('rep','actual','restore',{uid:'student',role:'student',reason:'Review completed'});
  assert.equal(f.docs.get('users/student/memberships/student__actual').status,'active');
  const revoked=updated.concat(schoolApiEvent(5,'members',[schoolApiMember('student-1','student@school.example','student','revoked')]));
  await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',revoked)});
  await assert.rejects(f.repo.schoolMembers('rep','actual','restore',{uid:'student',role:'student',reason:'Not authorized'}),code('SOURCE_STATUS_LOCKED'));
});
test('platform lock blocks across schools, prevents self/platform targeting, self deletion requires recent identity',async()=>{
  const f=adminFixture();await setup(f);
  assert.equal((await f.platform('platform','list',{})).items.length,4);
  await assert.rejects(f.platform('rep','list',{}),code('ADMIN_REQUIRED'));
  await assert.rejects(f.platform('platform','suspend',{uid:'platform',reason:'self action'}),code('ADMIN_REQUIRED'));
  await f.platform('platform','suspend',{uid:'teacher',reason:'Account review'});
  assert.equal((await f.repo.accountState('teacher')).status,'suspended');
  const handler=createApiHandler({verifyToken:async token=>({uid:token,email_verified:true,auth_time:Math.floor(f.now().getTime()/1000)}),repository:f.repo});
  const request=async(path,uid,body)=>{const result={};await handler({path,method:body?'POST':'GET',body,query:{},get:()=>uid?'Bearer '+uid:''},
    {set(){},status(n){result.status=n;return this;},json(body){result.body=body;return this;}});return result;};
  assert.equal((await request('/v1/me/teaching-schedule','teacher')).body.error.code,'ACCOUNT_RESTRICTED');
  assert.equal((await request('/v1/me/account/status','teacher')).body.status,'suspended');
  assert.equal((await request('/v1/me/account/request-deletion','teacher',{uid:'student'})).status,400);
  await assert.rejects(f.repo.accountSelf('teacher','request-deletion',0),code('RECENT_LOGIN_REQUIRED'));
  assert.equal((await f.repo.accountSelf('teacher','request-deletion',Math.floor(f.now().getTime()/1000))).status,'deletion_pending');
  assert.equal((await f.repo.accountSelf('teacher','cancel-deletion')).status,'suspended');
  await f.platform('platform','restore',{uid:'teacher',reason:'Review complete'});
  assert.equal((await f.repo.accountState('teacher')).status,'active');
  assert.equal((await request('/v1/me/teaching-schedule','teacher')).status,200);
});
test('approved closure cleans private Account V2 data and Auth only, keeps canonical attendance and never recreates deleted membership',async()=>{
  const f=adminFixture(),events=[schoolApiEvent(1,'members',schoolApiRoster),schoolApiEvent(2,'lesson',schoolApiLesson)];
  await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',events)});
  await f.repo.claimSchoolApi('student','student@school.example');
  const id=schoolApiLessonId(schoolApiLesson.id),root='schools/actual';
  f.docs.set(root+'/attendance_rounds/synthetic/records/student',{status:'present'});
  f.docs.set(root+'/notification_preferences/student',{remindersEnabled:true});
  f.docs.set('push_devices/synthetic',{uid:'student',token:'synthetic'});
  const requested=await f.repo.accountSelf('student','request-deletion',Math.floor(f.now().getTime()/1000));
  assert.equal(requested.status,'deletion_pending');
  assert.equal((await f.platform('platform','deletion-list',{})).items[0].uid,'student');
  await assert.rejects(f.platform('rep','approve-deletion',{uid:'student',reason:'Reviewed'}),code('ADMIN_REQUIRED'));
  await f.platform('platform','approve-deletion',{uid:'student',reason:'Eligible Account V2'});
  assert.equal((await f.repo.accountState('student')).status,'closing');assert.equal(f.users.has('student'),true);
  await assert.rejects(f.repo.accountSelf('student','cancel-deletion'),code('ACCOUNT_ACTION_LOCKED'));
  const r=await runAccountDeletionJobs(f.db,uid=>f.directory.deleteUser(uid),f.now);
  assert.equal(r[0].status,'completed');assert.equal(f.users.has('student'),false);
  assert.equal((await f.repo.accountState('student')).status,'deleted');
  assert.equal(f.docs.has('users/student/memberships/student__actual'),false);
  assert.equal(f.docs.has(root+'/schedule_views/student/roles/student/sessions/'+id),false);
  assert.equal(f.docs.has(root+'/notification_preferences/student'),false);
  assert.equal(f.docs.has('push_devices/synthetic'),false);
  assert.ok(f.docs.has(root+'/attendance_rounds/synthetic/records/student'));assert.ok(f.docs.has(root+'/timetable_sessions/'+id));
  const updated=events.concat(schoolApiEvent(3,'members',[schoolApiMember('student-1','student@school.example','student','active')]),
    schoolApiEvent(4,'lesson',{...schoolApiLesson,id:'next-lesson'}));
  assert.equal((await runSchoolSync(f.db,schoolApiConfig(),{now:f.now,fetcher:fetchSchool('actual',updated)})).cursor,4);
  assert.equal(f.docs.has('users/student/memberships/student__actual'),false);
  assert.equal(f.docs.get(root+'/timetable_sessions/'+schoolApiLessonId('next-lesson')).studentUids.includes('student'),false);
  assert.equal((await f.repo.claimSchoolApi('replacement','student@school.example')).linked.length,0);
});
test('closure protects legacy and active teaching accounts; rejection restores prior status',async()=>{
  const f=adminFixture();
  await setup(f);
  await f.repo.accountSelf('teacher','request-deletion',Math.floor(f.now().getTime()/1000));
  await assert.rejects(f.platform('platform','approve-deletion',{uid:'teacher',reason:'Requested'}),code('DELETION_REVIEW_REQUIRED'));
  await f.platform('platform','reject-deletion',{uid:'teacher',reason:'Active class handoff required'});
  assert.equal((await f.repo.accountState('teacher')).status,'active');
  f.docs.set('students/student',{schoolId:'actual'});
  await f.repo.accountSelf('student','request-deletion',Math.floor(f.now().getTime()/1000));
  await assert.rejects(f.platform('platform','approve-deletion',{uid:'student',reason:'Requested'}),code('DELETION_REVIEW_REQUIRED'));
  assert.equal(f.docs.has('students/student'),true);
});
test('account action parsers reject invented privilege, UID, role or query fields',()=>{
  for(const [kind,action,body] of [
    ['self','request-deletion',{uid:'other'}],['school','suspend',{uid:'other',role:'school_admin',reason:'test'}],
    ['school','list',{cursor:'bad'}],['platform','suspend',{uid:'a/b',reason:'test'}],
    ['platform','approve-deletion',{uid:'student',reason:'ok',force:true}]
  ])assert.throws(()=>parseAccountRequest(kind,action,body),code('INVALID_ACCOUNT_ACTION'));
});
