'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {multiSchoolConfig,planTenants,interleave,splitStudents,measuredPool}=require('./helpers/multi-school-load.cjs');

test('multi-school default profile is bounded and unsafe totals/options fail closed',()=>{
  assert.deepEqual(multiSchoolConfig({}),{
    schools:3,classesPerSchool:2,studentsPerClass:60,classes:6,students:360,concurrency:30,
  });
  for(const env of [
    {QR_MULTI_SCHOOLS:'1'},{QR_MULTI_SCHOOLS:'6'},{QR_MULTI_CLASSES:'3'},
    {QR_MULTI_STUDENTS:'121'},{QR_MULTI_CONCURRENCY:'37'},{QR_MULTI_CONCURRENCY:'0'},
    {QR_MULTI_CONCURRENCY:'2.5'},{QR_MULTI_SCHOOLS:'5',QR_MULTI_STUDENTS:'120'},
    {QR_MULTI_SCHOOLS:'3e0'},
  ])assert.throws(()=>multiSchoolConfig(env));
});

test('tenant plan reuses lesson identifiers only across schools and never actor UIDs',()=>{
  const config=multiSchoolConfig({}),plan=planTenants(config);
  assert.equal(plan.schools.length,3);
  assert.equal(plan.classes.length,6);
  assert.equal(plan.actors.length,367);
  assert.equal(new Set(plan.actors.map(a=>a.uid)).size,367);
  assert.equal(new Set(plan.actors.map(a=>a.email)).size,367);
  assert.ok(plan.actors.every(a=>a.email.endsWith('@example.test')));
  assert.equal(new Set(plan.classes.map(c=>c.lessonId)).size,2);
  for(const s of plan.schools)assert.equal(new Set(s.classes.map(c=>c.lessonId)).size,2);
  assert.ok(plan.classes.every(c=>c.students.length===60&&c.students.every(u=>u.schoolId===c.schoolId&&u.lessonId===c.lessonId)));
  assert.equal(plan.sharedLecturer.schoolId,null);
  assert.throws(()=>planTenants({...config,students:361}));
});

test('interleaved waves cover every student once and include every class from the start',()=>{
  assert.deepEqual(interleave([[1,2],[3],[4,5,6]]),[1,3,4,2,5,6]);
  const plan=planTenants(multiSchoolConfig({}));
  const waves=splitStudents(plan.classes);
  assert.deepEqual(Object.values(waves).map(w=>w.length),[120,120,120]);
  assert.equal(new Set(Object.values(waves).flat().map(u=>u.uid)).size,360);
  for(const wave of Object.values(waves)){
    assert.equal(new Set(wave.slice(0,6).map(u=>u.schoolId+'/'+u.lessonId)).size,6);
    assert.equal(new Set(wave.slice(0,6).map(u=>u.schoolId)).size,3);
  }
});

test('measured pool reports observed cross-school overlap, obeys limits, and drains failed work',async()=>{
  const items=Array.from({length:18},(_,i)=>({schoolId:'s'+i%3,i}));
  const result=await measuredPool(items,6,async item=>{
    await new Promise(resolve=>setImmediate(resolve));return item.i;
  });
  assert.deepEqual(result.results,items.map(i=>i.i));
  assert.equal(result.peakInFlight,6);
  assert.equal(result.peakActiveSchools,3);
  let completed=0,last;
  await assert.rejects(measuredPool(items,4,async item=>{
    try{await new Promise(resolve=>setImmediate(resolve));if(item.i===3)throw Error('synthetic only');}
    finally{completed++;}
  },sample=>{last=sample;}),/synthetic only/);
  assert.equal(completed,items.length);
  assert.deepEqual(last,{inFlight:0,activeSchools:0});
});
