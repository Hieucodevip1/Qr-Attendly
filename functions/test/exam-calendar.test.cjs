'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {parseExam,createExamRepository}=require('../src/exam-calendar.cjs');
const {createMemoryFirestore}=require('./helpers/memory-firestore.cjs');
const school='school-a',root='schools/'+school;
const time=new Date('2026-12-30T02:00:00Z');
const list=role=>({role,from:'2027-01-01T00:00:00.000Z',until:'2027-02-01T00:00:00.000Z'});
const draft={role:'school_admin',lessonId:'lesson-a',requestId:'a'.repeat(32),startAt:'2027-01-18T00:00:00.000Z',
  endAt:'2027-01-18T02:00:00.000Z',room:'A1',mode:'in_person'};
function fixture(){
  const member=(uid,role)=>['users/'+uid+'/memberships/'+role+'__'+school,{schoolId:school,role,status:'active'}];
  const lesson={schoolId:school,academicYear:'2026-2027',semester:'HK01',courseCode:'CODE',sectionCode:'SEC',
    lecturerUid:'teacher',studentUids:['student'],title:'Synthetic exam',startAt:new Date('2026-12-31T02:00:00Z')};
  const store=new Map([[root,{status:'active'}],['schools/school-b',{status:'active'}],
    ['users/rep/school_admins/'+school,{schoolId:school,role:'school_admin',status:'active'}],
    member('teacher','lecturer'),member('student','student'),member('other','student'),
    [root+'/timetable_sessions/lesson-a',lesson]]);
  const {db}=createMemoryFirestore(store),repo=createExamRepository(db,()=>time);
  const call=(uid,action,body,id=school)=>Promise.resolve().then(()=>repo(uid,id,action,parseExam(action,body)));
  return {store,lesson,call};
}
test('strict exam payload, date, role and period validation',()=>{
  for(const n of [{...draft,studentUids:['other']},{...draft,role:'student'},{...draft,startAt:'2027-02-30T00:00:00.000Z'},
    {...draft,endAt:draft.startAt},{...draft,room:''}]){
    assert.throws(()=>parseExam('preview',n),e=>e.code==='INVALID_EXAM');
  }
  assert.throws(()=>parseExam('list',{...list('student'),until:'2027-04-01T00:00:00.000Z'}),e=>e.code==='INVALID_EXAM');
});
test('empty is real, targets and publish restricted; preview pins canonical roster and supports retry',async()=>{
  const {call,store,lesson}=fixture();
  assert.deepEqual((await call('student','list',list('student'))).items,[]);
  await assert.rejects(call('other','preview',draft),e=>e.code==='EXAM_FORBIDDEN');
  await assert.rejects(call('rep','preview',draft,'school-b'),e=>e.code==='EXAM_FORBIDDEN');
  const targets=await call('rep','targets',{role:'school_admin',from:'2026-12-28T00:00:00.000Z',until:'2027-01-04T00:00:00.000Z'});
  assert.equal(targets.targets[0].sectionCode,'SEC');
  const preview=await call('rep','preview',draft);
  assert.equal(preview.studentCount,1);
  assert.equal(store.has(root+'/exam_calendar/'+preview.item.id),false);
  store.set(root+'/timetable_sessions/lesson-a',{...lesson,studentUids:['other']});
  await assert.rejects(call('rep','publish',{...draft,previewHash:preview.previewHash}),e=>e.code==='EXAM_CHANGED');
  store.set(root+'/timetable_sessions/lesson-a',lesson);
  const published=await call('rep','publish',{...draft,previewHash:preview.previewHash});
  assert.deepEqual(await call('rep','publish',{...draft,previewHash:preview.previewHash}),published);
  for(const [uid,role,n] of [['student','student',1],['teacher','lecturer',1],['other','student',0],['rep','school_admin',1]]){
    const items=(await call(uid,'list',list(role))).items;
    assert.equal(items.length,n);
    assert.equal(items[0]?.studentUids,undefined);assert.equal(items[0]?.lecturerUid,undefined);
  }
});
test('current enrollment is verified, optimistic edits and cancellation are audited',async()=>{
  const {call,store,lesson}=fixture();
  const preview=await call('rep','preview',draft);
  const published=await call('rep','publish',{...draft,previewHash:preview.previewHash});
  const id=published.item.id;
  const edit={...draft,id,revision:1,room:'A2'};delete edit.requestId;
  const change=await call('rep','preview',edit);
  const saved=await call('rep','publish',{...edit,previewHash:change.previewHash});
  assert.equal(saved.item.revision,2);assert.equal(saved.item.room,'A2');
  await assert.rejects(call('rep','cancel',{role:'school_admin',id,revision:1}),e=>e.code==='EXAM_CHANGED');
  await call('rep','cancel',{role:'school_admin',id,revision:2});
  assert.equal((await call('student','list',list('student'))).items[0].status,'cancelled');
  assert.equal([...store.keys()].filter(k=>k.startsWith(root+'/exam_calendar_audit/')).length,3);
  store.set(root+'/timetable_sessions/lesson-a',{...lesson,studentUids:[]});
  assert.equal((await call('student','list',list('student'))).items.length,0);
  store.delete('users/student/memberships/student__'+school);
  await assert.rejects(call('student','list',list('student')),e=>e.code==='EXAM_FORBIDDEN');
});
test('bounded pagination exposes each authorized exam once and rejects another recipient cursor',async()=>{
  const {call,store,lesson}=fixture();
  for(let i=0;i<105;i++){
    const id=i.toString(16).padStart(64,'0');
    store.set(root+'/exam_calendar/'+id,{...lesson,lessonId:'lesson-a',
      startAt:new Date(Date.UTC(2027,0,2,0,i)),endAt:new Date(Date.UTC(2027,0,2,2,i)),
      room:'Room',mode:'in_person',status:'scheduled',revision:1,updatedAt:time});
  }
  const first=await call('student','list',list('student'));
  assert.equal(first.items.length,100);assert.ok(first.nextCursor);
  const second=await call('student','list',{...list('student'),cursor:first.nextCursor});
  assert.equal(second.items.length,5);assert.equal(second.nextCursor,null);
  assert.equal(new Set([...first.items,...second.items].map(e=>e.id)).size,105);
  await assert.rejects(call('other','list',{...list('student'),cursor:first.nextCursor}),e=>e.code==='EXAM_CHANGED');
});
test('exact academic term filter is independent of month and cannot spoof roster scope',async()=>{
  const {call}=fixture();
  const preview=await call('rep','preview',draft);
  await call('rep','publish',{...draft,previewHash:preview.previewHash});
  const term={role:'student',academicYear:'2026-2027',semester:'HK01'};
  assert.equal((await call('student','list',term)).items.length,1);
  assert.equal((await call('student','list',{...term,semester:'HK02'})).items.length,0);
  assert.equal((await call('other','list',term)).items.length,0);
  assert.throws(()=>parseExam('list',{...term,...list('student')}),e=>e.code==='INVALID_EXAM');
});
test('CSV preview is write-free, atomic publish verifies all canonical rows and rejects changed content',async()=>{
  const {call,store,lesson}=fixture();
  const row=(key,lessonId='lesson-a',room='R1')=>[key,lessonId,'2027-01-18T07:00:00+07:00','2027-01-18T09:00:00+07:00',room,'in_person'].join(',');
  const csv=['examKey,lessonId,startAt,endAt,room,mode',row('e1'),row('e2')].join('\n');
  const payload={role:'school_admin',csv};
  const preview=await call('rep','import-preview',payload);
  assert.equal(preview.published,false);assert.equal(preview.count,2);
  assert.equal((await call('student','list',list('student'))).items.length,0);
  await assert.rejects(call('rep','import-publish',{...payload,csv:csv.replace('R1','R2'),previewHash:preview.previewHash}),e=>e.code==='EXAM_CHANGED');
  store.set(root+'/timetable_sessions/lesson-a',{...lesson,studentUids:['other']});
  await assert.rejects(call('rep','import-publish',{...payload,previewHash:preview.previewHash}),e=>e.code==='EXAM_CHANGED');
  store.set(root+'/timetable_sessions/lesson-a',lesson);
  assert.equal((await call('rep','import-publish',{...payload,previewHash:preview.previewHash})).published,true);
  assert.equal((await call('student','list',list('student'))).items.length,2);
  await call('rep','import-publish',{...payload,previewHash:preview.previewHash});
  assert.equal((await call('student','list',list('student'))).items.length,2);
  await assert.rejects(call('other','import-preview',payload),e=>e.code==='EXAM_FORBIDDEN');
});
