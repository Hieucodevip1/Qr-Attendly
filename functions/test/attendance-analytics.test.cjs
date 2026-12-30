'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {parseAnalytics,createAttendanceAnalyticsRepository,createPlatformAnalyticsRepository,termOf,groupInfo}=require('../src/attendance-analytics.cjs');
const {createApiHandler}=require('../src/api.cjs');
const {rate}=require('../src/attendance-records.cjs');
const schoolId='school-a',base='schools/'+schoolId,teacher='teacher',a='alice',b='bob';
const stamp=Date.parse('2026-12-28T02:00:00Z'),clock=()=>new Date(stamp);
const term={academicYear:'2026-2027',semester:'HK1',legacyYear:null};
const uidGrant=(uid,role,status='active')=>['users/'+uid+'/memberships/'+role+'__'+schoolId,{schoolId,role,status}];
const code=name=>e=>e.code===name;
const path=id=>base+'/timetable_sessions/'+id;
const projection=(uid,role,id)=>base+'/schedule_views/'+uid+'/roles/'+role+'/sessions/'+id;
const report=(role,extra={})=>({role,term,...extra});
function fixture(){
  const docs=new Map([[base,{status:'active'}],[base+'/api_config/schedule',{mode:'manual',timeZone:'UTC'}],
    [base+'/api_config/attendance',{graceMinutes:30}],
    uidGrant(teacher,'lecturer'),uidGrant(a,'student'),uidGrant(b,'student'),uidGrant('other-teacher','lecturer'),
    ['users/rep/school_admins/'+schoolId,{schoolId,status:'active',role:'school_admin'}],
    ['admins/root',{role:'platform_admin'}],['schools/school-b',{status:'active'}]]);
  function ref(p){return {path:p,id:p.split('/').at(-1),collection:n=>query(p+'/'+n),doc:n=>ref(p+'/'+n),
    get:async()=>get(ref(p))};}
  function query(p,filters=[],sort=null,size=Infinity,after=null,group=false){
    return {...ref(p),kind:'query',filters,sort,size,after,group,
      where:(k,o,v)=>query(p,[...filters,[k,o,v]],sort,size,after,group),
      orderBy:(k,d='asc')=>query(p,filters,[k,d],size,after,group),
      limit:n=>query(p,filters,sort,n,after,group),
      startAfter:s=>query(p,filters,sort,size,s.id,group),
      count:()=>({get:async()=>({data:()=>({count:get(query(p,filters,sort,size,after,group)).docs.length})})})};
  }
  function snap(p){const value=docs.get(p);return {id:p.split('/').at(-1),ref:ref(p),exists:docs.has(p),data:()=>value};}
  function get(r){
    if(r.kind!=='query')return snap(r.path);
    let rows=[...docs.keys()].filter(p=>r.group?p.split('/').at(-2)===r.path:
      p.startsWith(r.path+'/')&&p.split('/').length===r.path.split('/').length+1)
      .map(snap).filter(d=>r.filters.every(([k,op,v])=>op==='=='?d.data()[k]===v:
        d.data()[k]!=null&&(op==='>='?d.data()[k]>=v:op==='<'?d.data()[k]<v:d.data()[k]<=v)));
    if(r.sort){
      const [k,dir]=r.sort;
      rows=rows.filter(d=>d.data()[k]!=null).sort((a,b)=>((a.data()[k]<b.data()[k]?-1:a.data()[k]>b.data()[k]?1:0)||
        a.id.localeCompare(b.id))*(dir==='desc'?-1:1));
    }
    if(r.after)rows=rows.slice(rows.findIndex(d=>d.id===r.after)+1);
    return {docs:rows.slice(0,r.size)};
  }
  const db={collection:query,collectionGroup:n=>query(n,[],null,Infinity,null,true),runTransaction:async fn=>{
    const writes=[];
    const read=async r=>{assert.equal(writes.length,0,'read after write');return get(r);};
    const result=await fn({get:read,getAll:async(...refs)=>Promise.all(refs.map(read)),
      set:(r,d,o)=>writes.push(()=>docs.set(r.path,o?.merge?{...docs.get(r.path),...d}:d)),
      create:(r,d)=>{assert.equal(docs.has(r.path),false);writes.push(()=>docs.set(r.path,d));}});
    writes.forEach(w=>w());return result;
  }};
  let seq=0;
  const lesson=(id,changes={})=>{
    const startAt=new Date(stamp-86400000*(++seq));
    const l={schoolId,lecturerUid:teacher,studentUids:[a,b],courseCode:'CS101',sectionCode:'CS01',
      title:'Programming',room:'A1',academicYear:term.academicYear,semester:term.semester,startAt,
      endAt:new Date(startAt.getTime()+3600000),...changes};
    docs.set(path(id),l);docs.set(projection(l.lecturerUid,'lecturer',id),l);
    for(const student of l.studentUids)docs.set(projection(student,'student',id),l);
    return l;
  };
  let roundSeq=0;
  function round(id,records={},opts={}){
    const l=docs.get(path(id)),r=base+'/attendance_rounds/round'+(++roundSeq);
    docs.set(r,{lessonId:id,lecturerUid:l.lecturerUid,state:'closed',kind:'regular',
      openedAt:l.startAt,expiresAt:l.endAt,...opts});
    for(const [uid,status] of Object.entries(records))docs.set(r+'/records/'+uid,
      {uid,status,recordedAt:l.startAt,center:'private',secret:'private'});
    return r;
  }
  const repo=createAttendanceAnalyticsRepository(db,clock,async uids=>new Map(uids.map(u=>[u,'Name '+u])));
  const run=(uid,action,body)=>repo(uid,schoolId,action,parseAnalytics(action,body));
  const collect=async(uid,body)=>{
    const pages=[];let next;
    do{
      const page=await run(uid,'report',{...body,...(next?{cursor:next,version:pages[0].version}:{})});
      pages.push(page);next=page.nextCursor;
    }while(next);
    return pages;
  };
  return {db,docs,lesson,round,run,collect};
}
test('strict filters reject role forgery, bad year, cursor without version, and arbitrary student selection',()=>{
  assert.throws(()=>parseAnalytics('report',{...report('student'),studentUid:b}),code('INVALID_ANALYTICS_REQUEST'));
  assert.throws(()=>parseAnalytics('report',report('platform_admin')),code('INVALID_ANALYTICS_REQUEST'));
  assert.throws(()=>parseAnalytics('report',report('student',{term:{...term,academicYear:'',legacyYear:null}})),code('INVALID_ANALYTICS_REQUEST'));
  assert.throws(()=>parseAnalytics('report',report('student',{cursor:'old'})),code('INVALID_ANALYTICS_REQUEST'));
  assert.throws(()=>parseAnalytics('policy',{role:'student',warningPercent:80}),code('INVALID_ANALYTICS_REQUEST'));
  assert.throws(()=>parseAnalytics('policy',{role:'school_admin',warningPercent:101}),code('INVALID_ANALYTICS_REQUEST'));
});
test('student own course totals count makeup once, multi-round once, leave excused, pending/unrecorded separately',async()=>{
  const {docs,lesson,round,run}=fixture();
  lesson('cancelled',{status:'cancelled',makeupLessonId:'makeup'});
  lesson('makeup',{makeupOf:'cancelled'});round('makeup',{[a]:'present',[b]:'absent'});
  lesson('multiple');round('multiple',{[a]:'late'});round('multiple',{[a]:'present'});
  lesson('absent');round('absent',{[b]:'present'});
  lesson('excused');
  docs.set(base+'/leave_requests/excused/students/'+a,{schoolId,lessonId:'excused',studentUid:a,status:'approved',reviewedAt:clock()});
  lesson('unrecorded');
  lesson('future',{startAt:new Date(stamp+3600000),endAt:new Date(stamp+7200000)});
  lesson('manual');round('manual',{[a]:'present'});
  docs.set(base+'/attendance_corrections/manual/students/'+a,{status:'late',revision:1,reason:'private',updatedAt:clock()});
  lesson('other-term',{semester:'HK2'});round('other-term',{[a]:'present'});
  lesson('other-year',{academicYear:'2025-2026'});round('other-year',{[a]:'present'});
  lesson('outsider',{studentUids:[b]});docs.set(projection(a,'student','outsider'),docs.get(path('outsider')));
  const p=await run(a,'report',report('student'));
  assert.equal(p.groups.length,1);assert.equal(p.nextCursor,null);
  assert.deepEqual(p.totals.counts,{present:2,late:1,absent:1,excused:1,pending:1,unrecorded:1});
  assert.equal(p.totals.lessons,7);assert.equal(p.totals.cancelled,1);assert.equal(p.totals.makeups,1);
  assert.equal(rate(p.totals.counts),75);
  assert.equal(p.warningPercent,80);assert.equal(p.minCounted,3);
  assert.equal(p.groups[0].students,undefined);
  assert.equal(JSON.stringify(p).includes('private'),false);
  assert.equal(JSON.stringify(p).includes('bob'),false);
});
test('lecturer sees only assigned classes, named student details, no fabricated class when section code missing',async()=>{
  const {lesson,round,collect}=fixture();
  lesson('alpha');round('alpha',{[a]:'present',[b]:'late'});
  lesson('beta',{sectionCode:'CS02'});round('beta',{[b]:'present'});
  lesson('no-code-1',{sectionCode:''});round('no-code-1',{[a]:'present'});
  lesson('no-code-2',{sectionCode:''});round('no-code-2',{[b]:'present'});
  lesson('other',{lecturerUid:'other-teacher'});round('other',{[a]:'present'});
  const pages=await collect(teacher,report('lecturer'));
  const groups=pages.flatMap(p=>p.groups);
  assert.equal(groups.length,4);
  assert.equal(groups.filter(g=>g.occurrenceId).length,2);
  assert.equal(groups.find(g=>g.sectionCode==='CS01').students.find(s=>s.uid===a).name,'Name '+a);
  assert.equal(JSON.stringify(groups).includes('secret'),false);
});
test('school representative can see school totals across lecturers but never student identities; grants are rechecked',async()=>{
  const {docs,lesson,round,collect,run}=fixture();
  lesson('one');round('one',{[a]:'present',[b]:'late'});
  lesson('two',{lecturerUid:'other-teacher'});round('two',{[a]:'present'});
  const pages=await collect('rep',report('school_admin'));
  assert.equal(pages[0].totals.counts.present,2);assert.equal(pages[0].totals.counts.late,1);
  assert.equal(pages[0].totals.counts.absent,1);
  assert.equal(pages[0].groups[0].students,undefined);
  assert.equal(JSON.stringify(pages).includes('alice'),false);
  await assert.rejects(run('root','report',report('school_admin')),code('SCHOOL_ADMIN_REQUIRED'));
  await assert.rejects(run(a,'report',report('lecturer')),code('MEMBERSHIP_REQUIRED'));
  docs.delete('users/rep/school_admins/'+schoolId);
  await assert.rejects(run('rep','report',report('school_admin')),code('SCHOOL_ADMIN_REQUIRED'));
});
test('exact term grouping separates legacy years, makeup inherits original term, and invalid linkage fails closed',async()=>{
  const {docs,lesson,run}=fixture();
  const start=new Date('2025-12-30T04:00:00Z'),end=new Date('2025-12-30T05:00:00Z');
  const legacy={academicYear:'',semester:'HK1',legacyYear:2025};
  lesson('old',{academicYear:'',startAt:start,endAt:end,status:'cancelled',makeupLessonId:'new'});
  lesson('new',{academicYear:'',startAt:new Date('2026-01-02T04:00:00Z'),endAt:new Date('2026-01-02T05:00:00Z'),makeupOf:'old'});
  lesson('legacy-other',{academicYear:'',startAt:new Date('2026-01-03T04:00:00Z'),endAt:new Date('2026-01-03T05:00:00Z')});
  const catalog=await run(a,'terms',{role:'student'});
  assert.equal(catalog.terms.some(t=>t.legacyYear===2025),true);
  assert.equal(catalog.terms.some(t=>t.legacyYear===2026),true);
  const p=await run(a,'report',report('student',{term:legacy}));
  assert.equal(p.totals.lessons,1);assert.equal(p.totals.cancelled,1);assert.equal(p.totals.makeups,1);
  docs.set(path('old'),{...docs.get(path('old')),makeupLessonId:'another'});
  await assert.rejects(run(a,'report',report('student',{term:legacy})),code('ANALYTICS_LINK_INVALID'));
  assert.deepEqual(termOf({semester:'HK1',startAt:new Date('2025-12-31T18:00:00Z')},'Asia/Ho_Chi_Minh'),
    {academicYear:'',semester:'HK1',legacyYear:2026});
});
test('bounded report pages, exact filters and cursor invalidation on concurrent timetable change',async()=>{
  const {docs,lesson,round,run,collect}=fixture();
  for(let i=0;i<10;i++){lesson('s'+i,{sectionCode:i%2?'CS02':'CS01'});round('s'+i,{[a]:'present'});}
  const first=await run(teacher,'report',report('lecturer'));
  assert.equal(first.scanned,4);assert.ok(first.nextCursor);
  const pages=await collect(teacher,report('lecturer'));
  assert.equal(pages.length,3);assert.equal(pages.reduce((n,p)=>n+p.totals.lessons,0),10);
  const groupId=groupInfo('s0',docs.get(path('s0')),'lecturer').groupId;
  const filtered=await collect(teacher,report('lecturer',{groupId}));
  assert.equal(filtered.reduce((n,p)=>n+p.totals.lessons,0),5);
  docs.set(base+'/api_config/schedule',{...docs.get(base+'/api_config/schedule'),lastChangedAt:clock()});
  await assert.rejects(run(teacher,'report',report('lecturer',{cursor:first.nextCursor,version:first.version})),code('ANALYTICS_CHANGED'));
});
test('invalid or excessive attendance rows are marked unavailable, never converted into absence',async()=>{
  const {lesson,round,run}=fixture();
  lesson('crowded');
  for(let i=0;i<51;i++)round('crowded',{});
  const page=await run(a,'report',report('student'));
  assert.equal(page.totals.lessons,1);assert.equal(page.totals.unavailable,1);
  assert.equal(page.totals.counts.absent,0);
  assert.equal(rate(page.totals.counts),null);
});
test('school warning policy is configurable with existing config preserved and append-only audit',async()=>{
  const {docs,run}=fixture();
  await assert.rejects(run('root','policy',{role:'school_admin',warningPercent:90}),code('SCHOOL_ADMIN_REQUIRED'));
  assert.equal((await run('rep','policy',{role:'school_admin',warningPercent:90})).warningPercent,90);
  assert.equal(docs.get(base+'/api_config/attendance').graceMinutes,30);
  assert.equal((await run(a,'terms',{role:'student'})).warningPercent,90);
  const meta=await run(a,'meta',{role:'student'});
  assert.equal(meta.warningPercent,90);assert.equal(meta.terms,undefined);assert.equal(meta.groups,undefined);
  const rows=[...docs.entries()].filter(([p])=>p.includes('/analytics_policy_audit/'));
  assert.equal(rows.length,1);assert.equal(rows[0][1].previous,80);
  await run('rep','policy',{role:'school_admin',warningPercent:90});
  assert.equal([...docs.keys()].filter(p=>p.includes('/analytics_policy_audit/')).length,1);
});
test('platform exposes only aggregate counts for the trailing 30 days and rechecks platform role',async()=>{
  const {db,docs,lesson,round}=fixture();
  lesson('recent');round('recent',{[a]:'present'});
  const old=new Date(stamp-32*86400000);
  lesson('old',{startAt:old,endAt:new Date(old.getTime()+3600000)});round('old',{});
  docs.set(base+'/lesson_change_audit/event',{createdAt:new Date(stamp-1000),actorUid:teacher});
  const platform=createPlatformAnalyticsRepository(db,clock);
  await assert.rejects(platform('rep'),code('PLATFORM_ADMIN_REQUIRED'));
  const counts=await platform('root');
  assert.equal(counts.registeredSchools,2);assert.equal(counts.activeSchools,2);
  assert.equal(counts.scheduledOccurrences,1);assert.equal(counts.qrRounds,1);assert.equal(counts.lessonChanges,1);
  assert.equal(JSON.stringify(counts).includes('teacher'),false);
  docs.delete('admins/root');await assert.rejects(platform('root'),code('PLATFORM_ADMIN_REQUIRED'));
});
test('catalog pagination is bounded and can discover older semesters without guessing',async()=>{
  const {lesson,run}=fixture();
  for(let i=0;i<151;i++)lesson('lesson-'+i,{semester:i===150?'HK2':'HK1'});
  const first=await run(a,'terms',{role:'student'});
  assert.ok(first.nextCursor);assert.equal(first.terms.length,1);
  const next=await run(a,'terms',{role:'student',cursor:first.nextCursor});
  assert.equal(next.terms[0].semester,'HK2');assert.equal(next.nextCursor,null);
});
test('HTTP analytics authorization validates role and school scope, platform body and verified identity',async()=>{
  const calls=[];
  const handler=createApiHandler({verifyToken:async token=>({uid:token,email_verified:token!=='unverified'}),
    repository:{school:async()=>({status:'active'}),schoolAdmin:async(uid,s)=>uid==='rep'&&s===schoolId,
      membership:async(uid,s,role)=>uid===a&&s===schoolId&&role==='student'?{schoolId:s,role,status:'active'}:null,
      attendanceAnalytics:async(uid,s,action,data)=>{calls.push({uid,s,action,data});return {schoolId:s};},
      platformAnalytics:async uid=>{if(uid!=='root'){const {AttendanceError}=require('../src/attendance.cjs');
        throw new AttendanceError(403,'PLATFORM_ADMIN_REQUIRED','Denied');}return {scope:'platform'};}}});
  async function req(uid,p,body,method='POST'){
    const out={};
    await handler({method,path:p,body,get:()=>uid?'Bearer '+uid:''},{set(){},status(n){out.status=n;return this;},json(data){out.body=data;}});
    return out.status;
  }
  const url='/v1/schools/'+schoolId+'/analytics/';
  assert.equal(await req(a,url+'report',report('student')),200);
  assert.equal(await req(a,url+'report',report('lecturer')),403);
  assert.equal(await req(a,url+'report',report('school_admin')),403);
  assert.equal(await req('rep',url+'report',report('school_admin')),200);
  assert.equal(await req(a,'/v1/schools/school-b/analytics/report',report('student')),403);
  assert.equal(await req('unverified',url+'terms',{role:'student'}),403);
  assert.equal(await req('root','/v1/admin/analytics',{schoolId}),400);
  assert.equal(await req('rep','/v1/admin/analytics',{}),403);
  assert.equal(await req('root','/v1/admin/analytics',{}),200);
  assert.equal(await req('root','/v1/admin/analytics',{},'GET'),405);
  assert.equal(calls.length,2);
});

test('term pages repeat identities safely; scoped windows use server local day and reject changed version or revoked membership',async()=>{
  const {docs,lesson,run}=fixture();
  docs.set(base+'/api_config/schedule',{mode:'manual',timeZone:'Asia/Ho_Chi_Minh'});
  // Same term appears on two 150-row pages; a different academic year is distinct.
  const time=i=>new Date(Date.parse('2026-08-31T18:00:00Z')+i*86400000);
  for(let i=0;i<171;i++){
    const start=time(i);
    lesson('long-'+i,{startAt:start,endAt:new Date(+start+3600000)});
  }
  const old=lesson('archive',{academicYear:'2025-2026',startAt:new Date('2025-09-01T01:00:00Z'),endAt:new Date('2025-09-01T02:00:00Z')});
  const outsider=lesson('outsider-term',{semester:'PRIVATE',studentUids:[b]});
  docs.set(projection(a,'student','outsider-term'),outsider);
  const first=await run(a,'terms',{role:'student'});
  assert.equal(first.today,'2026-12-28');
  assert.ok(first.nextCursor);assert.ok(first.terms.some(t=>t.academicYear===term.academicYear));
  const second=await run(a,'terms',{role:'student',cursor:first.nextCursor,version:first.version});
  assert.ok(second.terms.some(t=>t.academicYear===term.academicYear));
  assert.ok(second.terms.some(t=>t.academicYear===old.academicYear));
  assert.equal([...first.terms,...second.terms].some(t=>t.semester==='PRIVATE'),false);
  const windows=[...first.termWindows,...second.termWindows].filter(w=>w.term.academicYear===term.academicYear);
  assert.equal(windows.map(w=>w.firstDay).sort()[0],'2026-09-01');
  assert.equal(windows.map(w=>w.lastDay).sort().at(-1),'2027-02-18');
  assert.ok(windows.every(w=>w.kind==='observed'));
  await assert.rejects(run(a,'terms',{role:'student',cursor:'not-in-view',version:first.version}),code('ANALYTICS_CHANGED'));
  docs.set(base+'/api_config/schedule',{...docs.get(base+'/api_config/schedule'),lastChangedAt:clock()});
  await assert.rejects(run(a,'terms',{role:'student',cursor:first.nextCursor,version:first.version}),code('ANALYTICS_CHANGED'));
  docs.delete('users/'+a+'/memberships/student__'+schoolId);
  await assert.rejects(run(a,'terms',{role:'student'}),code('MEMBERSHIP_REQUIRED'));
});

test('isolated fixed-term membership uses configured academic dates rather than just the observed lesson span',async()=>{
  const {docs,lesson,run}=fixture();
  docs.set(base,{status:'active',kind:'personal_demo',demoSeedFingerprint:'fixture',
    termStartAt:new Date('2026-08-23T17:00:00Z'),termEndAt:new Date('2027-01-24T17:00:00Z')});
  docs.set(base+'/api_config/schedule',{mode:'demo',timeZone:'Asia/Ho_Chi_Minh'});
  docs.set('users/'+a+'/memberships/student__'+schoolId,{schoolId,role:'student',status:'active',
    academicYear:term.academicYear,semester:term.semester});
  lesson('one');
  const found=await run(a,'terms',{role:'student'});
  assert.deepEqual(found.termWindows,[{term,kind:'configured',firstDay:'2026-08-24',lastDay:'2027-01-24'}]);
});

test('school day is scoped, local-time aware, bounded, and exposes only aggregate metadata',async()=>{
  const {docs,lesson,round,run,db}=fixture();
  docs.set(base+'/api_config/schedule',{mode:'manual',timeZone:'Asia/Ho_Chi_Minh'});
  const today={startAt:new Date('2026-12-27T17:00:00Z'),endAt:new Date('2026-12-28T04:00:00Z')};
  lesson('prior',{startAt:new Date('2026-12-27T16:59:00Z'),endAt:new Date('2026-12-27T18:00:00Z')});
  lesson('next',{startAt:new Date('2026-12-28T17:00:00Z'),endAt:new Date('2026-12-28T18:00:00Z')});
  for(const id of ['open','expired','closed','not-open','broken','cancelled'])lesson(id,{...today,...(id==='cancelled'?{status:'cancelled'}:{})});
  for(const [id,state,expiresAt] of [['open','open',new Date(stamp+60000)],['expired','open',new Date(stamp-1)],['closed','closed',new Date(stamp+60000)]]){
    const ref=round(id,{[a]:'present',[b]:'late'},{state,expiresAt,secret:'private-round-secret'});
    docs.set(base+'/attendance_locks/'+id,{sessionId:ref.split('/').at(-1)});
  }
  docs.set(base+'/attendance_locks/broken',{sessionId:'missing'});
  for(let i=0;i<12;i++)lesson('normal-'+i,{...today,startAt:new Date(stamp+i*1000),endAt:new Date(stamp+3600000)});
  const params={role:'school_admin'};
  const first=await run('rep','school-day',params);
  assert.equal(first.day,'2026-12-28');assert.equal(first.today,first.day);
  assert.equal(first.lessons.length,15);assert.ok(first.nextCursor);
  const continuation={...params,cursor:first.nextCursor,day:first.day,version:first.version};
  const second=await run('rep','school-day',continuation);
  assert.equal(second.lessons.length,3);assert.equal(second.nextCursor,null);
  const rows=[...first.lessons,...second.lessons];
  assert.equal(new Set(rows.map(l=>l.lessonId)).size,18);
  assert.equal(rows[0].startTime,'00:00');
  const status=Object.fromEntries(rows.map(l=>[l.lessonId,l.status]));
  assert.deepEqual([status.open,status.expired,status.closed,status['not-open'],status.broken,status.cancelled],
    ['open','closed','closed','not_open','needs_review','cancelled']);
  assert.ok(!rows.some(l=>['prior','next'].includes(l.lessonId)));
  for(const secret of ['private-round-secret','studentUids','lecturerUid','sessionId','alice','bob','counts'])
    assert.equal(JSON.stringify(rows).includes(secret),false);
  const detail=await run('rep','school-day-detail',{...params,lessonId:'open',day:first.day,version:first.version});
  assert.equal(detail.studentCount,2);assert.equal(detail.counts.present,1);assert.equal(detail.counts.late,1);
  assert.equal(detail.rows,undefined);assert.equal(detail.studentUids,undefined);
  await assert.rejects(async()=>run(a,'school-day',{role:'student'}),code('INVALID_ANALYTICS_REQUEST'));
  await assert.rejects(run('root','school-day',params),code('SCHOOL_ADMIN_REQUIRED'));
  await assert.rejects(createAttendanceAnalyticsRepository(db,clock)('rep','school-b','school-day',params),code('SCHOOL_ADMIN_REQUIRED'));
  await assert.rejects(run('rep','school-day',{...continuation,cursor:'prior'}),code('ANALYTICS_CHANGED'));
  await assert.rejects(run('rep','school-day',{...continuation,day:'2026-12-27'}),code('ANALYTICS_CHANGED'));
  await assert.rejects(run('rep','school-day',{...params,date:'2026-02-30'}),code('INVALID_ANALYTICS_REQUEST'));
  await assert.rejects(run('rep','school-day-detail',{...params,lessonId:'cancelled',day:first.day,version:first.version}),code('LESSON_UNAVAILABLE'));
  const historical=await run('rep','school-day',{...params,date:'2026-12-27'});
  assert.deepEqual(historical.lessons.map(l=>l.lessonId),['prior']);
  docs.delete('users/rep/school_admins/'+schoolId);
  await assert.rejects(run('rep','school-day',params),code('SCHOOL_ADMIN_REQUIRED'));
  await assert.rejects(run('rep','school-day-detail',{...params,lessonId:'open',day:first.day,version:first.version}),code('SCHOOL_ADMIN_REQUIRED'));
});

test('school course directory pages schedule metadata without student attendance or identity',async()=>{
  const {lesson,round,run}=fixture();
  for(let i=0;i<105;i++)lesson('directory-'+i,{sectionCode:i<101?'SECTION-A':'SECTION-B',...(i===2?{status:'cancelled'}:{})});
  round('directory-0',{[a]:'present'});
  const params={role:'school_admin',term};
  const first=await run('rep','school-classes',params);
  assert.equal(first.scanned,100);assert.ok(first.nextCursor);
  const second=await run('rep','school-classes',{...params,cursor:first.nextCursor,version:first.version});
  assert.equal(second.scanned,5);assert.equal(second.nextCursor,null);
  const all=[...first.classes,...second.classes];
  assert.equal(all.reduce((n,g)=>n+g.lessons,0),104);assert.equal(all.reduce((n,g)=>n+g.cancelled,0),1);
  assert.ok(all.every(g=>!('counts'in g)&&!('students'in g)));
  assert.equal(JSON.stringify(all).includes('alice'),false);
  await assert.rejects(async()=>run(a,'school-classes',{role:'student',term}),code('INVALID_ANALYTICS_REQUEST'));
  await assert.rejects(run('rep','school-classes',{...params,cursor:first.nextCursor,version:'999'}),code('ANALYTICS_CHANGED'));
});
