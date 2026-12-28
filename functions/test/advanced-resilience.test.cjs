'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {capacityConfig,scaleConfig,multiSchoolConfig,planTenants,splitStudents}=require('./helpers/multi-school-load.cjs');
const {createMemoryFirestore}=require('./helpers/memory-firestore.cjs');
const {buildSyntheticDemo}=require('../scripts/demo-plan.cjs');
const {createFirestoreRepository}=require('../src/firestore-repository.cjs');
const {createApiHandler}=require('../src/api.cjs');

test('explicit capacity tiers keep standard bounds, unique synthetic actors and safe class sizes',()=>{
  for(const [profile,concurrency] of [['100',24],['500',36],['1000',48],['5000',60]]){
    const config=capacityConfig({QR_ADVANCED_PROFILE:profile});
    const plan=planTenants(config),waves=splitStudents(plan.classes);
    assert.equal(config.students,Number(profile));
    assert.equal(config.concurrency,concurrency);
    assert.ok(config.studentsPerClass<=120);
    assert.equal(plan.classes.length,config.classes);
    assert.equal(new Set(plan.actors.map(a=>a.uid)).size,config.students+config.classes+1);
    assert.ok(plan.actors.every(a=>a.email.endsWith('@example.test')));
    assert.equal(new Set(Object.values(waves).flat().map(u=>u.uid)).size,Number(profile));
    assert.throws(()=>planTenants({...config,concurrency:5000}));
  }
  for(const profile of ['0','101','1e3','10000',''])assert.throws(()=>capacityConfig({QR_ADVANCED_PROFILE:profile}));
  assert.throws(()=>capacityConfig({QR_ADVANCED_PROFILE:'500',QR_MULTI_CONCURRENCY:'100'}));
  assert.equal(multiSchoolConfig({}).concurrency,30);
  assert.throws(()=>multiSchoolConfig({QR_MULTI_CONCURRENCY:'37'}));
});

const school='demo-api-school',teacher='demo-api-lecturer',student='demo-api-student';
const path='/v1/schools/'+school,lessonId='demo-01',location={latitude:13,longitude:109,accuracy:5,mocked:false};
const term={semester:'HK1',academicYear:'2026-2027',legacyYear:null};
function fixture(overrides){
  const stamp=new Date('2027-01-05T01:00:00Z'),now=()=>stamp;
  const plan=buildSyntheticDemo(stamp),{db,docs}=createMemoryFirestore(new Map(plan.documents.map(d=>[d.path,d.data])));
  const repo=createFirestoreRepository(db,now,async()=>new Map(),{local:true});
  let errors=0;
  const api=createApiHandler({
    repository:{...repo,...overrides(repo)},verifyToken:async uid=>({uid,email_verified:true,auth_time:Math.floor(+stamp/1000)}),
    onError:()=>errors++,
  });
  async function request(p,uid,body){
    const u=new URL(p,'http://127.0.0.1'),response={};
    await api({path:u.pathname,method:body===undefined?'GET':'POST',query:Object.fromEntries(u.searchParams),body,
      get:()=> 'Bearer '+uid}, {set(){return this;},status(n){response.status=n;return this;},json(v){response.body=v;return this;}});
    return response;
  }
  const open=()=>request(path+'/attendance/open',teacher,{lessonId,radius:50,durationMinutes:10,lateAfterMinutes:10,...location});
  const scan=qr=>request(path+'/attendance/check-in',student,{lessonId,qr,deviceId:'a'.repeat(64),...location});
  return {docs,request,open,scan,errors:()=>errors};
}

test('while a slow assistant analytics request is stalled, valid QR and schedule finish; notification failure and recovery stay isolated',
  {timeout:5000},async()=>{
  let analyticsUnavailable=true,noticesUnavailable=true,release,entered;
  const gate=new Promise(resolve=>{release=resolve;}),started=new Promise(resolve=>{entered=resolve;});
  const f=fixture(repo=>({
    attendanceAnalytics:async(...args)=>{
      if(analyticsUnavailable){entered();await gate;throw Error('injected private analytics failure');}
      return repo.attendanceAnalytics(...args);
    },
    notifications:async(...args)=>{
      if(noticesUnavailable&&args[2]==='list')throw Error('injected private inbox failure');
      return repo.notifications(...args);
    },
  }));
  const opened=await f.open();assert.equal(opened.status,200);
  const analytics=()=>f.request(path+'/analytics/report',student,{role:'student',term});
  const slow=analytics();
  let report;
  try{
    await started;
    const [receipt,notice]=await Promise.all([
      f.scan(opened.body.qr),
      f.request(path+'/notifications/list',student,{role:'student'}),
    ]);
    assert.equal(receipt.status,200);assert.equal(receipt.body.alreadyRecorded,false);
    assert.equal(notice.status,500);assert.equal(notice.body.error.code,'INTERNAL');
    const schedule=await f.request(path+'/schedule?role=student',student);
    assert.equal(schedule.status,200);
    assert.equal(schedule.body.items.find(i=>i.id===lessonId).studentAttendance.status,'present');
    const record='schools/'+school+'/attendance_rounds/'+opened.body.sessionId+'/records/'+student;
    assert.ok(f.docs.has(record));
    assert.equal(f.docs.get(record).status,'present');
  }finally{release();report=await slow;}
  assert.equal(report.status,500);assert.equal(report.body.error.code,'INTERNAL');
  assert.ok(!JSON.stringify(report).includes('private'));
  analyticsUnavailable=false;noticesUnavailable=false;
  const recovered=await analytics();assert.equal(recovered.status,200);assert.equal(recovered.body.totals.counts.present,1);
  const replay=await f.scan(opened.body.qr);assert.equal(replay.status,200);assert.equal(replay.body.alreadyRecorded,true);
  assert.equal((await f.request(path+'/notifications/list',student,{role:'student'})).status,200);
  assert.equal(f.errors(),2);
});

test('shared authorization outage denies dependent reads and writes, never records an unverified QR; recovery preserves exactly one record',async()=>{
  let unavailable=false;
  const f=fixture(repo=>({accountState:async uid=>{
    if(unavailable)throw Error('injected shared repository outage');
    return repo.accountState(uid);
  }}));
  const opened=await f.open();assert.equal(opened.status,200);
  const record='schools/'+school+'/attendance_rounds/'+opened.body.sessionId+'/records/'+student;
  unavailable=true;
  const failures=await Promise.all([
    f.scan(opened.body.qr),f.request(path+'/schedule?role=student',student),
    f.request(path+'/analytics/report',student,{role:'student',term}),
  ]);
  assert.ok(failures.every(r=>r.status===500&&r.body.error.code==='INTERNAL'));
  assert.equal(f.docs.has(record),false);
  assert.equal((await f.request('/v1/health',student)).status,200);
  unavailable=false;
  const receipt=await f.scan(opened.body.qr);assert.equal(receipt.status,200);assert.equal(receipt.body.alreadyRecorded,false);
  assert.equal((await f.scan(opened.body.qr)).body.alreadyRecorded,true);
  assert.equal([...f.docs.keys()].filter(k=>k===record).length,1);
  assert.equal(f.errors(),3);
});

test('low priority analytics has bounded student and staff lanes; overload never blocks QR, slots release after failure', {timeout:5000}, async()=>{
  const {createAnalyticsAdmission}=require('../src/analytics-admission.cjs');
  const admission=createAnalyticsAdmission({totalLimit:2,staffLimit:1});
  const first=admission.tryAcquire(true);
  assert.ok(first);assert.equal(admission.tryAcquire(true),null);
  const second=admission.tryAcquire(false);assert.ok(second);
  assert.equal(admission.tryAcquire(false),null);first();first();second();
  const release=admission.tryAcquire(true);assert.ok(release);release();
  let unblock,entered=0,ready;
  const gate=new Promise(r=>unblock=r),both=new Promise(r=>ready=r);
  const handler=createApiHandler({
    analyticsAdmission:admission,
    verifyToken:async uid=>({uid,email_verified:true}),
    repository:{
      accountState:async()=>undefined,credentialRequired:async()=>false,
      schoolAccess:async(uid,schoolId,role)=>({school:{status:'active'},membership:{schoolId,role,status:'active'}}),
      attendanceAnalytics:async()=>{
        entered++;if(entered===2)ready();
        await gate;throw new Error('private injected error');
      },
      attendance:async()=>({status:'present'}),
    },
  });
  const call=async(path,body,uid='student')=>{
    const response={headers:{}};
    await handler({path,method:'POST',body,get:()=> 'Bearer '+uid},
      {set(k,v){response.headers[k]=v;},status(n){response.status=n;return this;},json(v){response.body=v;}});
    return response;
  };
  const report=()=>call(path+'/analytics/report',{role:'student',term});
  const one=report(),two=report();
  try{
    await both;
    const saturated=await report();
    assert.equal(saturated.status,503);assert.equal(saturated.body.error.code,'ANALYTICS_BUSY');
    assert.equal(saturated.headers['Retry-After'],'2');
    const scan=await call(path+'/attendance/check-in',{lessonId,qr:'qra1.'+'a'.repeat(32)+'.123.'+'b'.repeat(64),deviceId:'c'.repeat(64),...location});
    assert.equal(scan.status,200);assert.equal(scan.body.status,'present');
    assert.equal(entered,2);
  }finally{unblock();await Promise.all([one,two]);}
  assert.equal((await report()).status,500); // acquired, ran, failed; no leaked slot
  assert.equal(entered,3);
});

test('scale profiles use unique 5000-student cohorts on the same emulator without removing QR bounds',()=>{
  for(const [profile,cap] of [['5000',60],['10000',72],['20000',84],['50000',96]]){
    const cfg=scaleConfig({QR_SCALE_PROFILE:profile}),uids=new Set(),schools=new Set();
    assert.equal(cfg.cohorts*cfg.cohortConfig.students,Number(profile));assert.equal(cfg.cohortConfig.concurrency,cap);
    for(let i=0;i<cfg.cohorts;i++){
      const ns='scale-'+profile+'-c'+String(i+1).padStart(2,'0');
      const p=planTenants(cfg.cohortConfig,ns);
      for(const actor of p.actors){assert.ok(!uids.has(actor.uid));uids.add(actor.uid);}
      for(const school of p.schools){assert.ok(!schools.has(school.schoolId));schools.add(school.schoolId);}
    }
    assert.equal(uids.size,Number(profile)+cfg.cohorts*(cfg.cohortConfig.classes+1));
    assert.equal(schools.size,10*cfg.cohorts);
    assert.throws(()=>planTenants(cfg.cohortConfig));
    assert.throws(()=>planTenants({...cfg.cohortConfig,concurrency:999},'scale-'+profile+'-c01'));
  }
  assert.throws(()=>scaleConfig({QR_SCALE_PROFILE:'50001'}));
  assert.throws(()=>scaleConfig({QR_SCALE_PROFILE:'5000',QR_ADVANCED_PROFILE:'1000'}));
});
