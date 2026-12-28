'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {riskOf,keyOf,thresholdOf,evaluateRisk}=require('../src/academic-risk.cjs');
const {reminderScope}=require('../src/notifications.cjs');
const schoolId='school-a',base='schools/'+schoolId,stamp=new Date('2026-12-28T02:00:00Z');
const student='student-a',other='student-b',teacher='teacher-a';
const prefs=uid=>base+'/notification_preferences/'+uid+'/roles/student';
const section={academicYear:'2026-2027',semester:'HK1',courseCode:'CODE',sectionCode:'SEC'};
function fixture(){
  const docs=new Map([[base,{status:'active'}],
    ['users/'+student+'/memberships/student__'+schoolId,{schoolId,role:'student',status:'active'}],
    ['users/'+other+'/memberships/student__'+schoolId,{schoolId,role:'student',status:'active'}],
    [prefs(student),{remindersEnabled:true}],[prefs(other),{remindersEnabled:false}]]);
  const ref=p=>({path:p,id:p.split('/').at(-1),collection:n=>query(p+'/'+n),doc:n=>ref(p+'/'+n)});
  const query=(p,f=[],sort='',limit=Infinity)=>({...ref(p),kind:'query',f,sort,lim:limit,
    where:(k,op,v)=>query(p,[...f,[k,op,v]],sort,limit),orderBy:k=>query(p,f,k,limit),limit:n=>query(p,f,sort,n)});
  const snap=p=>({id:p.split('/').at(-1),ref:ref(p),exists:docs.has(p),data:()=>docs.get(p)});
  const get=r=>{
    if(!r.kind)return snap(r.path);
    let rows=[...docs.keys()].filter(p=>p.startsWith(r.path+'/')&&p.split('/').length===r.path.split('/').length+1).map(snap)
      .filter(d=>r.f.every(([k,op,v])=>op==='=='?d.data()[k]===v:d.data()[k]<=v));
    if(r.sort)rows.sort((a,b)=>a.data()[r.sort]-b.data()[r.sort]);
    return {docs:rows.slice(0,r.lim)};
  };
  const db={collection:query,runTransaction:async fn=>{
    const writes=[];
    const read=async r=>{assert.equal(writes.length,0);return get(r);};
    const result=await fn({get:read,getAll:async(...refs)=>Promise.all(refs.map(read)),
      create:(r,data)=>{assert.equal(docs.has(r.path),false);writes.push(()=>docs.set(r.path,data));}});
    writes.forEach(w=>w());return result;
  }};
  function lesson(id,offset,record,extra={}){
    const startAt=new Date(+stamp-offset*3600000),endAt=new Date(+startAt+3600000);
    const row={schoolId,...section,lecturerUid:teacher,studentUids:[student,other],title:'Test course',startAt,endAt,...extra};
    docs.set(base+'/timetable_sessions/'+id,row);
    if(record!==null){
      const round=base+'/attendance_rounds/r-'+id;
      docs.set(round,{lessonId:id,lecturerUid:teacher,kind:'regular',state:'closed',expiresAt:endAt});
      if(record)docs.set(round+'/records/'+student,{uid:student,status:record,recordedAt:startAt});
    }
    return row;
  }
  const alerts=()=>[...docs.entries()].filter(([p])=>p.includes('/notification_inboxes/')).map(([,d])=>d);
  return {db,docs,lesson,alerts};
}
test('threshold, minimum evidence, excused and unrecorded exclusion',()=>{
  assert.equal(thresholdOf({}),80);
  assert.equal(thresholdOf({analyticsWarningPercent:99}),99);
  assert.equal(riskOf({present:1,late:0,absent:1,excused:10,unrecorded:10},80),null);
  assert.deepEqual(riskOf({present:1,late:1,absent:1,excused:10},80),{percent:67,counted:3,threshold:80});
  assert.equal(riskOf({present:3,late:1,absent:1},80),null);
  assert.equal(keyOf({...section,sectionCode:''}),null);
});
test('only eligible student gets one private section alert, cancelled and unrecorded excluded',async()=>{
  const f=fixture();
  f.lesson('lesson1',120,'present');f.lesson('lesson2',96,'late');f.lesson('lesson3',8,'');
  f.lesson('no-qr',20,null);f.lesson('cancelled',36,'',{status:'cancelled'});
  f.lesson('other-section',24,'',{sectionCode:'OTHER'});
  assert.equal((await evaluateRisk(f.db,schoolId,'lesson3',stamp)).created,1);
  assert.equal(f.alerts().length,1);
  const alert=f.alerts()[0];
  assert.equal(alert.uid,student);
  assert.equal(alert.type,'academic_risk');
  assert.deepEqual(alert.risk,{percent:67,counted:3,threshold:80});
  assert.equal((await evaluateRisk(f.db,schoolId,'lesson3',stamp)).created,0);
  assert.equal((await evaluateRisk(f.db,schoolId,'lesson3',new Date(+stamp+86400000))).created,0);
});
test('respects class disable and absent membership, no invented results',async()=>{
  const f=fixture();
  f.lesson('lesson1',120,'present');f.lesson('lesson2',96,'');const l=f.lesson('lesson3',8,'');
  f.docs.set(prefs(student)+'/classes/'+reminderScope(l,'lesson3').key,{enabled:false});
  assert.equal((await evaluateRisk(f.db,schoolId,'lesson3',stamp)).created,0);
  assert.equal(f.alerts().length,0);
  const g=fixture();
  g.lesson('lesson1',120,null);g.lesson('lesson2',96,null);g.lesson('lesson3',8,'present');
  assert.equal((await evaluateRisk(g.db,schoolId,'lesson3',stamp)).created,0);
});
