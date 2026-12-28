'use strict';
const assert=require('node:assert/strict');
const {boundedMap}=require('./load-runner.cjs');

// Bounds are deliberately small enough for a disposable local emulator.
// The default profile is the one exercised by CI; larger allowed profiles
// are not a claim of verified cloud or emulator capacity.
function multiSchoolConfig(env=process.env){
  function number(key,fallback,allowed){
    const raw=env[key]??String(fallback);
    if(!/^[1-9][0-9]*$/.test(String(raw))||!allowed(Number(raw)))
      throw Error('Invalid synthetic multi-school load option: '+key);
    return Number(raw);
  }
  const schools=number('QR_MULTI_SCHOOLS',3,n=>[2,3,4,5].includes(n));
  const classesPerSchool=number('QR_MULTI_CLASSES',2,n=>[1,2].includes(n));
  const studentsPerClass=number('QR_MULTI_STUDENTS',60,n=>[30,60,120].includes(n));
  const concurrency=number('QR_MULTI_CONCURRENCY',30,n=>n>=1&&n<=36);
  const classes=schools*classesPerSchool,students=classes*studentsPerClass;
  if(students>600)throw Error('Synthetic multi-school total must not exceed 600 students.');
  return {schools,classesPerSchool,studentsPerClass,classes,students,concurrency};
}
// Explicit readiness tiers; larger rosters are spread over independent
// classes without changing the production 120-student roster constraint.
// The concurrency is a bounded admission cap, not the number of identities.
const capacityProfiles=Object.freeze({
  '100':Object.freeze({schools:2,classesPerSchool:1,studentsPerClass:50,concurrency:24}),
  '500':Object.freeze({schools:5,classesPerSchool:1,studentsPerClass:100,concurrency:36}),
  '1000':Object.freeze({schools:5,classesPerSchool:2,studentsPerClass:100,concurrency:48}),
  '5000':Object.freeze({schools:10,classesPerSchool:5,studentsPerClass:100,concurrency:60}),
});
function capacityConfig(env=process.env){
  const profile=String(env.QR_ADVANCED_PROFILE??'');
  if(!Object.hasOwn(capacityProfiles,profile))throw Error('Choose an explicit synthetic capacity tier: 100, 500, 1000 or 5000.');
  if(['QR_MULTI_SCHOOLS','QR_MULTI_CLASSES','QR_MULTI_STUDENTS','QR_MULTI_CONCURRENCY']
    .some(key=>env[key]!==undefined))throw Error('Do not combine advanced and standard load options.');
  const {schools,classesPerSchool,studentsPerClass,concurrency}=capacityProfiles[profile];
  return {profile,schools,classesPerSchool,studentsPerClass,classes:schools*classesPerSchool,
    students:schools*classesPerSchool*studentsPerClass,concurrency};
}
// Higher scale tests retain a single emulator/database but process distinct
// legal 5k cohorts. Increase bounded demand without pretending all users
// are simultaneous; a failed cohort stops further cohorts and levels.
const scaleLimits=Object.freeze({'5000':60,'10000':72,'20000':84,'50000':96});
function scaleConfig(env=process.env){
  const scaleProfile=String(env.QR_SCALE_PROFILE??'');
  if(!Object.hasOwn(scaleLimits,scaleProfile))throw Error('Choose explicit scale profile: 5000, 10000, 20000 or 50000.');
  if(['QR_ADVANCED_PROFILE','QR_MULTI_SCHOOLS','QR_MULTI_CLASSES','QR_MULTI_STUDENTS','QR_MULTI_CONCURRENCY']
    .some(k=>env[k]!==undefined))throw Error('Do not combine scale and other load options.');
  const targetStudents=Number(scaleProfile),base=capacityConfig({QR_ADVANCED_PROFILE:'5000'});
  return {scaleProfile,targetStudents,cohorts:targetStudents/base.students,
    cohortConfig:{...base,scaleProfile,concurrency:scaleLimits[scaleProfile]}};
}
const pad=(n,width=2)=>String(n).padStart(width,'0');
function planTenants(config,namespace=''){
  // Revalidate even when called outside the env parser.
  assert.deepEqual(config.scaleProfile?scaleConfig({QR_SCALE_PROFILE:config.scaleProfile}).cohortConfig:config.profile===undefined?multiSchoolConfig({
    QR_MULTI_SCHOOLS:config.schools,QR_MULTI_CLASSES:config.classesPerSchool,
    QR_MULTI_STUDENTS:config.studentsPerClass,QR_MULTI_CONCURRENCY:config.concurrency,
  }):capacityConfig({QR_ADVANCED_PROFILE:config.profile}),config);
  const cohort=/^scale-(5000|10000|20000|50000)-c([0-9]{2})$/.exec(namespace);
  assert.ok(config.scaleProfile?cohort?.[1]===config.scaleProfile&&Number(cohort[2])>=1&&
    Number(cohort[2])<=Number(config.scaleProfile)/config.students:namespace==='','Invalid cohort namespace');
  const ns=namespace?namespace+'-':'';
  const actor=(uid,role,schoolId)=>({uid,role,schoolId,email:uid+'@example.test'});
  const schools=Array.from({length:config.schools},(_,s)=>{
    const schoolId='demo-ms-'+ns+'school-'+pad(s+1);
    const classes=Array.from({length:config.classesPerSchool},(_,c)=>{
      const prefix='demo-ms-'+ns+'s'+pad(s+1)+'-c'+pad(c+1);
      // Deliberately reuse the same lesson IDs in different schools to
      // exercise tenant scoping, while actors and canonical assignments differ.
      const lessonId='ms-live-'+pad(c+1);
      const teacher=actor(prefix+'-teacher','lecturer',schoolId);
      const students=Array.from({length:config.studentsPerClass},(_,i)=>({
        ...actor(prefix+'-student-'+pad(i+1,3),'student',schoolId),lessonId,
      }));
      return {schoolId,lessonId,teacher,students};
    });
    return {schoolId,classes,name:'Synthetic School '+pad(s+1)};
  });
  const sharedLecturer=actor('demo-ms-'+ns+'shared-lecturer','lecturer',null);
  const classes=schools.flatMap(s=>s.classes);
  const actors=[...classes.flatMap(c=>[c.teacher,...c.students]),sharedLecturer];
  return {schools,classes,actors,sharedLecturer};
}

// Deterministic class-interleaving, not a claim that every RPC starts at
// exactly the same instant. Supports uneven buckets without starving a tenant.
function interleave(buckets){
  const result=[];
  for(let index=0;index<Math.max(0,...buckets.map(b=>b.length));index++){
    for(const bucket of buckets)if(index<bucket.length)result.push(bucket[index]);
  }
  return result;
}
function splitStudents(classes){
  const size=classes[0]?.students.length??0;
  assert.ok(size>0&&classes.every(c=>c.students.length===size));
  const first=Math.floor(size/3),second=Math.floor(size*2/3);
  return {
    ramp:interleave(classes.map(c=>c.students.slice(0,first))),
    peak:interleave(classes.map(c=>c.students.slice(first,second))),
    fault:interleave(classes.map(c=>c.students.slice(second))),
  };
}

// Track actual logical work in flight (also drain every scheduled item on
// failure via boundedMap); this is not an estimate from configured limits.
async function measuredPool(items,limit,work,onSample=()=>{}){
  const active=new Map();let inFlight=0,peakInFlight=0,peakActiveSchools=0;
  const sample=()=>{
    peakInFlight=Math.max(peakInFlight,inFlight);
    peakActiveSchools=Math.max(peakActiveSchools,active.size);
    onSample({inFlight,activeSchools:active.size});
  };
  const results=await boundedMap(items,limit,async(item,index)=>{
    const id=item.schoolId??null;
    inFlight++;
    if(id)active.set(id,(active.get(id)||0)+1);
    sample();
    try{return await work(item,index);}
    finally{
      inFlight--;
      if(id){
        if(active.get(id)===1)active.delete(id);else active.set(id,active.get(id)-1);
      }
      sample();
    }
  });
  assert.equal(inFlight,0);
  assert.equal(active.size,0);
  return {results,peakInFlight,peakActiveSchools};
}
module.exports={multiSchoolConfig,capacityConfig,scaleConfig,planTenants,interleave,splitStudents,measuredPool};
