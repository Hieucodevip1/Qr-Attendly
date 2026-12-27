'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {aggregate,parseRecords,countStatuses,rate,createAttendanceRecordsRepository}=require('../src/attendance-records.cjs');
const {createApiHandler}=require('../src/api.cjs');
const when=Date.parse('2026-12-27T02:00:00Z');
const schoolId='school-a',lessonId='lesson-1',teacher='teacher',a='student-a',b='student-b';
const code=name=>e=>e.code===name;
const record=(status,kind='regular')=>({status,kind,recordedAt:new Date(when)});
test('multi-round aggregation preserves on-time and supplemental alone counts late',()=>{
  assert.equal(aggregate({records:[record('present','supplemental')],hasRounds:true,finalized:true}).status,'late');
  assert.equal(aggregate({records:[record('late'),record('present'),record('present','supplemental')]}).status,'present');
  assert.equal(aggregate({records:[],hasRounds:true,finalized:false}).status,'pending');
  assert.equal(aggregate({records:[],hasRounds:true,finalized:true}).status,'absent');
  assert.equal(aggregate({records:[],hasRounds:false,finalized:true}).status,'unrecorded');
  const manual=aggregate({records:[record('present')],override:{revision:2,status:'excused',reason:'Approved',
    updatedAt:new Date(when)}});
  assert.equal(manual.status,'excused');assert.equal(manual.revision,2);
  const counts=countStatuses(['present','late','absent','excused','pending','unrecorded'].map(status=>({status})));
  assert.equal(rate(counts),67);assert.equal(rate(countStatuses([{status:'pending'}])),null);
});
test('request body rejects forged identity, invalid statuses, reason and revision',()=>{
  const valid={lessonId,studentUid:a,status:'excused',reason:'Approved leave',expectedRevision:0};
  assert.equal(parseRecords('records-correct',valid).reason,'Approved leave');
  for(const delta of [{reason:' '},{reason:'a'.repeat(201)},{status:'pending'},{expectedRevision:-1},{actor:'fake'},{studentUid:'../x'}]){
    assert.throws(()=>parseRecords('records-correct',{...valid,...delta}),code('INVALID_RECORD_REQUEST'));
  }
  assert.throws(()=>parseRecords('records-week',{role:'admin',weekOffset:0}),code('INVALID_RECORD_REQUEST'));
});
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
  const transactions=[];
  const db={collection:query,runTransaction:async (fn,options)=>{
    const writes=[];
    transactions.push({options,writes});
    const result=await fn({get:async r=>get(r),getAll:async(...refs)=>refs.map(get),
      set:(r,d)=>writes.push([r.path,d]),create:(r,d)=>{
        if(docs.has(r.path))throw Error('duplicate audit');writes.push([r.path,d]);
      }});
    if(options?.readOnly)assert.equal(writes.length,0,'read-only history or results must not write');
    for(const [path,value] of writes)docs.set(path,value);
    return result;
  }};
  const run=createAttendanceRecordsRepository(db,()=>new Date(millis),async()=>new Map([[a,'Demo Student']]));
  return {run,docs,school,transactions,advance:delta=>millis+=delta};
}
test('roster, own weekly result, finalization, manual revision and audit are scoped',async()=>{
  const {run,docs,school,advance}=fixture();
  await assert.rejects(run('other-teacher',schoolId,'records-lesson',{lessonId}),code('NOT_ASSIGNED'));
  await assert.rejects(run(a,schoolId,'records-lesson',{lessonId}),code('MEMBERSHIP_REQUIRED'));
  let roster=await run(teacher,schoolId,'records-lesson',{lessonId});
  assert.equal(roster.students[0].name,'Demo Student');
  assert.equal(roster.students[1].status,'pending');
  const round=school+'/attendance_rounds/old';
  docs.set(round,{lessonId,lecturerUid:teacher,state:'closed',kind:'regular',expiresAt:new Date(when+60000),secret:'private'});
  docs.set(round+'/records/'+a,{uid:a,...record('present'),distanceMeters:7});
  const extra=school+'/attendance_rounds/extra';
  docs.set(extra,{lessonId,lecturerUid:teacher,state:'closed',kind:'supplemental',expiresAt:new Date(when+60000)});
  docs.set(extra+'/records/'+a,{uid:a,...record('present','supplemental')});
  const before=await run(a,schoolId,'records-week',{role:'student',weekOffset:0});
  assert.equal(before.items.length,1);assert.equal(before.items[0].status,'present');
  assert.equal(before.items[0].studentUid,undefined);assert.equal(before.items[0].distanceMeters,undefined);
  assert.equal(before.rate,100);
  advance(61*60000);
  roster=await run(teacher,schoolId,'records-lesson',{lessonId});
  assert.equal(roster.students[1].status,'absent');
  const request={lessonId,studentUid:b,status:'excused',reason:'Approved leave',expectedRevision:0};
  await assert.rejects(run(teacher,schoolId,'records-correct',{...request,studentUid:'outsider'}),code('NOT_ASSIGNED'));
  await run(teacher,schoolId,'records-correct',request);
  await assert.rejects(run(teacher,schoolId,'records-correct',request),code('RECORD_CHANGED'));
  const own=await run(b,schoolId,'records-week',{role:'student',weekOffset:0});
  assert.equal(own.items[0].status,'excused');assert.equal(own.rate,null);
  const audit=await run(teacher,schoolId,'records-history',{lessonId,studentUid:b});
  assert.equal(audit.items[0].previousStatus,'absent');assert.equal(audit.items[0].status,'excused');
  assert.equal(audit.items[0].changedBy,teacher);assert.equal(audit.items[0].reason,'Approved leave');
  assert.equal(docs.get(round+'/records/'+a).status,'present');
});
test('without any round ended lesson remains unrecorded, not absent',async()=>{
  const {run,advance}=fixture();advance(61*60000);
  const result=await run(b,schoolId,'records-week',{role:'student',weekOffset:0});
  assert.equal(result.items[0].status,'unrecorded');assert.equal(result.rate,null);
});
test('HTTP refuses student manual correction and forged school or role',async()=>{
  const handler=createApiHandler({verifyToken:async token=>({uid:token,email_verified:true}),
    repository:{school:async()=>({status:'active'}),membership:async(uid,id,role)=>
      id===schoolId&&((uid===teacher&&role==='lecturer')||(uid===a&&role==='student'))?
        {schoolId:id,status:'active',role}:null,
      attendanceRecords:async()=>({schoolId})}});
  async function send(uid,action,body,school=schoolId){
    const result={};
    await handler({method:'POST',path:'/v1/schools/'+school+'/attendance/'+action,body,
      get:()=>uid?'Bearer '+uid:''},{set(){},status(n){result.status=n;return this;},json(v){result.body=v;}});
    return result;
  }
  assert.equal((await send(a,'records-correct',{lessonId,studentUid:a,status:'present',reason:'Testing',expectedRevision:0})).status,403);
  assert.equal((await send(a,'records-week',{role:'student',weekOffset:0},'other-school')).status,403);
  assert.equal((await send(a,'records-week',{role:'lecturer',weekOffset:0})).status,403);
  assert.equal((await send(a,'records-week',{role:'student',weekOffset:0})).status,200);
});

test('attendance history and weekly results use current read-only snapshots; correction stays atomic',async()=>{
  const {run,docs,school,transactions}=fixture();
  const weekly=await run(a,schoolId,'records-week',{role:'student',weekOffset:0});
  assert.equal(weekly.items.length,1);
  assert.deepEqual(transactions.at(-1).options,{readOnly:true});
  await run(teacher,schoolId,'records-lesson',{lessonId});
  assert.deepEqual(transactions.at(-1).options,{readOnly:true});
  await run(teacher,schoolId,'records-correct',{lessonId,studentUid:a,status:'present',reason:'Test',expectedRevision:0});
  assert.equal(transactions.at(-1).options,undefined);
  assert.equal(transactions.at(-1).writes.length,2);
  await run(teacher,schoolId,'records-history',{lessonId,studentUid:a});
  assert.deepEqual(transactions.at(-1).options,{readOnly:true});
  docs.set('account_controls/'+a,{status:'suspended'});
  await assert.rejects(run(a,schoolId,'records-week',{role:'student',weekOffset:0}),code('ACCOUNT_RESTRICTED'));
  assert.equal(transactions.at(-1).writes.length,0);
  docs.delete('account_controls/'+a);
  // Never silently turn too many rounds into a false absence.
  for(let i=0;i<51;i++)docs.set(school+'/attendance_rounds/r'+i,{lessonId,lecturerUid:teacher,state:'closed'});
  await assert.rejects(run(a,schoolId,'records-week',{role:'student',weekOffset:0}),code('TOO_MANY_ROUNDS'));
});
