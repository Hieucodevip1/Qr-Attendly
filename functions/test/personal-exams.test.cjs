'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {parsePersonalExam,createPersonalExamRepository}=require('../src/personal-exams.cjs');
const {createMemoryFirestore}=require('./helpers/memory-firestore.cjs');
const range={from:'2027-01-01T00:00:00Z',until:'2027-02-01T00:00:00Z'};
const draft={requestId:'a'.repeat(32),title:'Personal exam',notes:'Synthetic',room:'R1',
  startAt:'2027-01-18T07:00:00+07:00',endAt:'2027-01-18T09:00:00+07:00'};
test('personal exam never grants school scope; owners can create, edit and delete only their own item',async()=>{
  const {db}=createMemoryFirestore(),repo=createPersonalExamRepository(db);
  const call=(uid,action,data)=>repo(uid,action,parsePersonalExam(action,data));
  const result=await call('a','save',draft),id=result.item.id;
  assert.equal(result.item.source,'personal');
  assert.equal((await call('a','save',draft)).item.id,id);
  assert.equal((await call('a','list',range)).items.length,1);
  assert.equal((await call('b','list',range)).items.length,0);
  assert.throws(()=>parsePersonalExam('save',{...draft,schoolId:'forged'}),e=>e.code==='INVALID_PERSONAL_EXAM');
  await assert.rejects(call('b','delete',{id,revision:1}),e=>e.code==='PERSONAL_EXAM_CHANGED');
  const edit={...draft,id,revision:1,room:'R2'};delete edit.requestId;
  assert.equal((await call('a','save',edit)).item.revision,2);
  await assert.rejects(call('a','delete',{id,revision:1}),e=>e.code==='PERSONAL_EXAM_CHANGED');
  await call('a','delete',{id,revision:2});
  assert.equal((await call('a','list',range)).items.length,0);
});
