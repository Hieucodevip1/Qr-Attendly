'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {parseAnnouncement,createAnnouncementRepository}=require('../src/school-announcements.cjs');
const school='school-a',root='schools/'+school,teacher='teacher',student='student',other='other',rep='rep';
const stamp=new Date('2026-12-28T02:00:00Z');
const body=(role,audience,extra={})=>({role,audience,title:'Test announcement',message:'Please review the schedule.',requestId:'a'.repeat(32),...extra});
function fixture(){
  const store=new Map([[root,{status:'active'}],['schools/school-b',{status:'active'}],
    ['users/'+teacher+'/memberships/lecturer__'+school,{schoolId:school,role:'lecturer',status:'active'}],
    ['users/'+student+'/memberships/student__'+school,{schoolId:school,role:'student',status:'active'}],
    ['users/'+other+'/memberships/student__'+school,{schoolId:school,role:'student',status:'active'}],
    ['users/'+rep+'/school_admins/'+school,{schoolId:school,role:'school_admin',status:'active'}]]);
  const l={schoolId:school,academicYear:'2026-2027',semester:'HK1',courseCode:'CODE',sectionCode:'SEC',
    lecturerUid:teacher,studentUids:[student],title:'Course',startAt:new Date(+stamp+86400000)};
  store.set(root+'/timetable_sessions/lesson1',l);
  store.set(root+'/timetable_sessions/not-assigned',{...l,lecturerUid:'another-teacher'});
  store.set(root+'/schedule_views/'+teacher+'/roles/lecturer/sessions/lesson1',l);
  function ref(p){return {path:p,id:p.split('/').at(-1),collection:n=>query(p+'/'+n),doc:n=>ref(p+'/'+n)};}
  function query(p,f=[],sort=null,lim=Infinity){return {...ref(p),kind:'query',f,sort,lim,
    where:(k,op,v)=>query(p,[...f,[k,op,v]],sort,lim),orderBy:(k,dir='asc')=>query(p,f,[k,dir],lim),limit:n=>query(p,f,sort,n)};}
  const snap=p=>({id:p.split('/').at(-1),ref:ref(p),exists:store.has(p),data:()=>store.get(p)});
  function get(r){
    if(!r.kind)return snap(r.path);
    let rows=[...store.keys()].filter(p=>p.startsWith(r.path+'/')&&p.split('/').length===r.path.split('/').length+1).map(snap)
      .filter(d=>r.f.every(([k,op,v])=>op==='=='?d.data()[k]===v:op==='in'?v.includes(d.data()[k]):
        op==='array-contains'?Array.isArray(d.data()[k])&&d.data()[k].includes(v):op==='>='?d.data()[k]>=v:d.data()[k]<=v));
    if(r.sort)rows.sort((a,b)=>(a.data()[r.sort[0]]-b.data()[r.sort[0]])*(r.sort[1]==='desc'?-1:1));
    return {docs:rows.slice(0,r.lim)};
  }
  const db={collection:query,runTransaction:async fn=>{
    const writes=[];
    const read=async r=>{assert.equal(writes.length,0);return get(r);};
    const result=await fn({get:read,getAll:async(...r)=>Promise.all(r.map(read)),create:(r,d)=>{assert.equal(store.has(r.path),false);writes.push(()=>store.set(r.path,d));},
      set:(r,d)=>writes.push(()=>store.set(r.path,d)),update:(r,d)=>writes.push(()=>store.set(r.path,{...store.get(r.path),...d}))});
    writes.forEach(w=>w());return result;
  }};
  const run=createAnnouncementRepository(db,()=>stamp);
  const call=(uid,action,data,id=school)=>run(uid,id,action,parseAnnouncement(action,data));
  return {call,store};
}
test('validates exact scope and forbids forged recipients/role',()=>{
  assert.throws(()=>parseAnnouncement('publish',body('student','all')));
  assert.throws(()=>parseAnnouncement('publish',body('lecturer','all')));
  assert.throws(()=>parseAnnouncement('publish',body('lecturer','class',{lessonId:'lesson1',recipientUids:[other]})));
  assert.throws(()=>parseAnnouncement('publish',body('school_admin','class',{lessonId:'lesson1'})));
});
test('lecturer roster snapshot; no unauthorized readers or cross-school publication; idempotent',async()=>{
  const f=fixture();
  assert.equal((await f.call(teacher,'targets',{role:'lecturer'})).targets[0].sectionCode,'SEC');
  await assert.rejects(f.call(teacher,'publish',body('lecturer','class',{lessonId:'not-assigned'})),e=>e.code==='ANNOUNCEMENT_FORBIDDEN');
  const payload=body('lecturer','class',{lessonId:'lesson1'});
  const one=await f.call(teacher,'publish',payload);
  assert.deepEqual(await f.call(teacher,'publish',payload),one);
  assert.equal((await f.call(student,'list',{role:'student'})).items[0].title,payload.title);
  const item=(await f.call(student,'list',{role:'student'})).items[0];
  assert.equal(item.recipientUids,undefined);assert.equal(item.authorUid,undefined);assert.equal(item.canRetract,false);
  assert.equal((await f.call(other,'list',{role:'student'})).items.length,0);
  await assert.rejects(f.call(student,'publish',body('lecturer','class',{lessonId:'lesson1'})),e=>e.code==='ANNOUNCEMENT_FORBIDDEN');
  await assert.rejects(f.call(teacher,'publish',payload,'school-b'),e=>e.code==='ANNOUNCEMENT_FORBIDDEN');
  await f.call(rep,'retract',{role:'school_admin',id:one.id});
  assert.equal((await f.call(student,'list',{role:'student'})).items.length,0);
});
test('school audience visibility, active membership and bounded spam control',async()=>{
  const f=fixture();
  await f.call(rep,'publish',body('school_admin','student'));
  assert.equal((await f.call(student,'list',{role:'student'})).items.length,1);
  assert.equal((await f.call(other,'list',{role:'student'})).items.length,1);
  assert.equal((await f.call(teacher,'list',{role:'lecturer'})).items.length,0);
  await assert.rejects(f.call(rep,'publish',body('school_admin','all',{requestId:'b'.repeat(32)})),e=>e.code==='ANNOUNCEMENT_RATE_LIMIT');
  f.store.delete('users/'+student+'/memberships/student__'+school);
  await assert.rejects(f.call(student,'list',{role:'student'}),e=>e.code==='ANNOUNCEMENT_FORBIDDEN');
});
