'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {aggregate,createAttendanceRecordsRepository}=require('../src/attendance-records.cjs');
const {parseLeave,createLeaveRepository}=require('../src/leave-requests.cjs');
const {createApiHandler}=require('../src/api.cjs');
const when=Date.parse('2026-12-27T02:00:00Z');
const schoolId='school-a',lessonId='lesson-1',teacher='teacher',a='student-a',b='student-b';
const code=name=>e=>e.code===name;
function fixture(){
  let millis=when;
  const school='schools/'+schoolId,lesson=school+'/timetable_sessions/'+lessonId;
  const docs=new Map([[school,{status:'active'}],
    [school+'/api_config/schedule',{mode:'demo',timeZone:'UTC'}],
    [lesson,{schoolId,lecturerUid:teacher,studentUids:[a,b],title:'Testing',room:'A101',
      startAt:new Date(when-60000),endAt:new Date(when+30*60000)}],
    ...[[teacher,'lecturer'],[a,'student'],[b,'student'],['other-teacher','lecturer'],['outsider','student']].map(([uid,role])=>
      ['users/'+uid+'/memberships/'+role+'__'+schoolId,{schoolId,role,status:'active'}]),
    ...[[teacher,'lecturer'],[a,'student'],[b,'student']].map(([uid,role])=>
      [school+'/schedule_views/'+uid+'/roles/'+role+'/sessions/'+lessonId,{startAt:new Date(when-60000)}]),
  ]);
  function ref(path){return {path,id:path.split('/').at(-1),collection:n=>query(path+'/'+n),doc:n=>ref(path+'/'+n)};}
  function query(path,filters=[],sort=null,size=Infinity){
    return {...ref(path),where:(key,op,value)=>query(path,[...filters,[key,op,value]],sort,size),
      orderBy:(key,dir='asc')=>query(path,filters,[key,dir],size),
      limit:n=>query(path,filters,sort,n),kind:'query',filters,sort,size};
  }
  function snap(path){return {id:path.split('/').at(-1),ref:ref(path),exists:docs.has(path),data:()=>docs.get(path)};}
  function get(r){
    if(r.kind!=='query')return snap(r.path);
    let results=[...docs.keys()].filter(p=>p.startsWith(r.path+'/')&&p.split('/').length===r.path.split('/').length+1)
      .map(snap).filter(d=>r.filters.every(([key,op,value])=>{
        const v=d.data()[key];
        return op==='=='?v===value:op==='>='?v>=value:v<value;
      }));
    if(r.sort)results.sort((a,b)=>{
      const [key,dir]=r.sort;const x=a.data()[key],y=b.data()[key];
      return (x===y?0:x<y?-1:1)*(dir==='desc'?-1:1);
    });
    return {docs:results.slice(0,r.size)};
  }
  const db={collection:query,runTransaction:async fn=>{
    const writes=[];
    const result=await fn({get:async r=>get(r),getAll:async(...refs)=>refs.map(get),
      set:(r,d)=>writes.push([r.path,d]),update:(r,d)=>writes.push([r.path,{...docs.get(r.path),...d}]),create:(r,d)=>{
        if(docs.has(r.path))throw Error('duplicate audit');writes.push([r.path,d]);
      }});
    for(const [path,value] of writes)docs.set(path,value);
    return result;
  }};
  const run=createAttendanceRecordsRepository(db,()=>new Date(millis),async()=>new Map([[a,'Demo Student']]));
  const leave=createLeaveRepository(db,()=>new Date(millis),async()=>new Map([[a,'Demo Student']]));
  return {run,leave,docs,school,advance:delta=>millis+=delta};
}

test('strict leave validation rejects forged actor, status, identity and empty rejection reason',()=>{
  assert.equal(parseLeave('submit',{lessonId,reason:'Family commitment'}).reason,'Family commitment');
  for(const delta of [{reason:'  '},{reason:'a'.repeat(501)},{studentUid:b},{status:'approved'}]){
    assert.throws(()=>parseLeave('submit',{lessonId,reason:'Family commitment',...delta}),code('INVALID_LEAVE'));
  }
  assert.throws(()=>parseLeave('review',{lessonId,studentUid:a,decision:'rejected',reason:''}),code('INVALID_LEAVE'));
  assert.throws(()=>parseLeave('week',{role:'admin',weekOffset:0}),code('INVALID_LEAVE'));
  assert.equal(parseLeave('review',{lessonId,studentUid:a,decision:'approved'}).reason,'');
});
test('student creates one own request; assigned lecturer reviews and approved leave affects records',async()=>{
  const {leave,run,docs,school}=fixture();
  const own=await leave(a,schoolId,'week',{role:'student',weekOffset:0});
  assert.equal(own.items[0].canSubmit,true);
  await assert.rejects(leave('outsider',schoolId,'submit',{lessonId,reason:'Family commitment'}),code('NOT_ASSIGNED'));
  const created=await leave(a,schoolId,'submit',{lessonId,reason:'Family commitment'});
  assert.equal(created.request.status,'pending');
  await assert.rejects(leave(a,schoolId,'submit',{lessonId,reason:'Family commitment'}),code('LEAVE_EXISTS'));
  const other=await leave(b,schoolId,'lesson',{role:'student',lessonId});
  assert.equal(other.request,null);
  const week=await leave(teacher,schoolId,'week',{role:'lecturer',weekOffset:0});
  assert.equal(week.items[0].pendingCount,1);
  const detail=await leave(teacher,schoolId,'lesson',{role:'lecturer',lessonId});
  assert.equal(detail.items[0].name,'Demo Student');
  assert.equal(detail.items[0].studentUid,a);
  await assert.rejects(leave('other-teacher',schoolId,'review',{lessonId,studentUid:a,decision:'approved',reason:''}),code('NOT_ASSIGNED'));
  await assert.rejects(leave(a,schoolId,'review',{lessonId,studentUid:a,decision:'approved',reason:''}),code('MEMBERSHIP_REQUIRED'));
  await leave(teacher,schoolId,'review',{lessonId,studentUid:a,decision:'approved',reason:'Accepted'});
  await assert.rejects(leave(teacher,schoolId,'review',{lessonId,studentUid:a,decision:'rejected',reason:'Changed'}),code('LEAVE_CHANGED'));
  const approved=await run(a,schoolId,'records-week',{role:'student',weekOffset:0});
  assert.equal(approved.items[0].status,'excused');
  assert.equal(approved.items[0].method,'leave');
  assert.equal(approved.rate,null);
  const notices=[...docs.entries()].filter(([path])=>path.includes('/notification_inboxes/'));
  assert.equal(notices.length,2);
  assert.ok(notices.some(([path,d])=>path.includes('/lecturer__'+teacher+'/')&&d.type==='leave_submitted'&&d.reason===undefined));
  assert.ok(notices.some(([path,d])=>path.includes('/student__'+a+'/')&&d.type==='leave_approved'&&d.reviewReason===undefined));
  const path=school+'/leave_requests/'+lessonId+'/students/'+a;
  assert.equal(docs.get(path+'/history/1').status,'pending');
  assert.equal(docs.get(path+'/history/2').changedBy,teacher);
  assert.equal(docs.get(path+'/history/2').reason,'Accepted');
  // Existing or later QR evidence keeps its actual attendance status.
  const round=school+'/attendance_rounds/regular';
  docs.set(round,{lessonId,lecturerUid:teacher,state:'closed',kind:'regular',expiresAt:new Date(when+60000)});
  docs.set(round+'/records/'+a,{uid:a,status:'present',recordedAt:new Date(when)});
  const present=await run(a,schoolId,'records-week',{role:'student',weekOffset:0});
  assert.equal(present.items[0].status,'present');
  assert.equal(present.items[0].method,'qr');
});
test('withdrawal is terminal, rejected requests do not mark attendance excused',async()=>{
  const {leave,run}=fixture();
  await leave(a,schoolId,'submit',{lessonId,reason:'Family reason'});
  await leave(a,schoolId,'withdraw',{lessonId});
  await assert.rejects(leave(teacher,schoolId,'review',{lessonId,studentUid:a,decision:'approved',reason:''}),code('LEAVE_CHANGED'));
  await leave(b,schoolId,'submit',{lessonId,reason:'Personal reason'});
  await leave(teacher,schoolId,'review',{lessonId,studentUid:b,decision:'rejected',reason:'Not accepted'});
  const result=await run(b,schoolId,'records-week',{role:'student',weekOffset:0});
  assert.equal(result.items[0].status,'pending');
  const other=await leave(b,schoolId,'lesson',{role:'student',lessonId});
  assert.equal(other.request.reviewReason,'Not accepted');
});
test('request deadline and configured policy enforce school-specific limits',async()=>{
  const {leave,advance,docs,school}=fixture();
  docs.set(school+'/api_config/leave',{postLessonRequestHours:0});
  advance(31*60000);
  await assert.rejects(leave(a,schoolId,'submit',{lessonId,reason:'Family reason'}),code('LEAVE_DEADLINE'));
  docs.set(school+'/api_config/leave',{postLessonRequestHours:24});
  const request=await leave(a,schoolId,'submit',{lessonId,reason:'Family reason'});
  assert.equal(request.request.status,'pending');
});
test('manual correction and QR have priority over an approved leave',()=>{
  const approvedLeave={status:'approved',reviewedAt:new Date(when)};
  const base={records:[],approvedLeave,hasRounds:false,finalized:true};
  assert.equal(aggregate(base).status,'excused');
  assert.equal(aggregate({...base,records:[{status:'late',recordedAt:new Date(when)}]}).status,'late');
  assert.equal(aggregate({...base,override:{status:'absent',revision:1,updatedAt:new Date(when),reason:'Manual'}}).status,'absent');
});
test('REST enforces roles and tenant before repository call',async()=>{
  const handler=createApiHandler({verifyToken:async token=>({uid:token,email_verified:true}),
    repository:{school:async()=>({status:'active'}),membership:async(uid,id,role)=>
      id===schoolId&&((uid===teacher&&role==='lecturer')||(uid===a&&role==='student'))?{schoolId:id,status:'active',role}:null,
      leave:async()=>({schoolId})}});
  async function send(uid,action,body,school=schoolId){
    const result={};
    await handler({method:'POST',path:'/v1/schools/'+school+'/leave/'+action,body,
      get:()=>uid?'Bearer '+uid:''},{set(){},status(n){result.status=n;return this;},json(v){result.body=v;}});
    return result;
  }
  assert.equal((await send(a,'review',{lessonId,studentUid:a,decision:'approved'})).status,403);
  assert.equal((await send(a,'week',{role:'student',weekOffset:0},'other-school')).status,403);
  assert.equal((await send(a,'week',{role:'lecturer',weekOffset:0})).status,403);
  assert.equal((await send(a,'week',{role:'student',weekOffset:0})).status,200);
});
