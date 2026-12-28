'use strict';
// Real Auth, Functions and Firestore EMULATORS; synthetic tenants only.
// This is not a network load tool: endpoints are fixed to loopback.
const assert=require('node:assert/strict');
const {performance}=require('node:perf_hooks');
const {createHash}=require('node:crypto');
const fs=require('node:fs');
const {initializeApp,getApps}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {getAuth}=require('firebase-admin/auth');
const {assertLocal,projectId}=require('../scripts/seed-demo.cjs');
const {weekWindow}=require('../src/timetable.cjs');
const {LoadMeter}=require('./helpers/load-runner.cjs');
const {loadApiBase,directMode}=require('./helpers/direct-api-host.cjs');
const {multiSchoolConfig,capacityConfig,planTenants,splitStudents,interleave,measuredPool}=require('./helpers/multi-school-load.cjs');

function newReport(){return {environment:'Local strict Firebase Account V2 Emulator; synthetic only',result:'failed',
  stages:[],checks:{isolation:0,duplicateOpenRejected:0,postCloseRejected:0,qrRotationRetries:0},
  faults:{},schools:{}};}
let report,http,logical,timing,schoolMetrics,successHttp;
let capacityStage=null,lastScale=null;
const location={latitude:13,longitude:109,accuracy:5,mocked:false};
const password='Synthetic-Multi-School-Only-2026!';
const deviceFor=uid=>createHash('sha256').update('synthetic-multi-school:'+uid).digest('hex');
const rnd=n=>Math.round(n*100)/100;
const delay=ms=>new Promise(resolve=>setTimeout(resolve,ms));
let inFlightHttp=0,peakHttp=0;
function schoolMeter(id){
  if(!id)return null;
  if(!schoolMetrics.has(id))schoolMetrics.set(id,{http:new LoadMeter(),logical:new LoadMeter(),timing:new LoadMeter()});
  return schoolMetrics.get(id);
}
function record(kind,id,label,ms,status){
  ({http,logical,timing})[kind].record(label,ms,status);
  schoolMeter(id)?.[kind].record(label,ms,status);
  if(kind==='http'){
    if(status===200)successHttp.record(label,ms,status);
    if(capacityStage){
      capacityStage.http.record(label,ms,status);
      if(status===200)capacityStage.successHttp.record(label,ms,status);
    }
  }
}
async function stage(name,items,concurrency,work){
  const start=performance.now();
  let peakInFlight=0,peakActiveSchools=0;
  const stats=report.config?.profile?{queue:new LoadMeter(),http:new LoadMeter(),successHttp:new LoadMeter()}:null;
  capacityStage=stats;
  const extra=()=>stats?{harnessQueue:stats.queue.summary().queue,http:stats.http.summary(),
    successfulHttp:stats.successHttp.summary()}:{};
  try{
    const outcome=await measuredPool(items,concurrency,(item,index)=>{
      if(stats)stats.queue.record('queue',performance.now()-start,200);
      return work(item,index);
    },s=>{
      peakInFlight=Math.max(peakInFlight,s.inFlight);
      peakActiveSchools=Math.max(peakActiveSchools,s.activeSchools);
    });
    const durationMs=rnd(performance.now()-start);
    const result={stage:name,items:items.length,limit:concurrency,peakInFlight,peakActiveSchools,durationMs,
      logicalOperationsPerSecond:durationMs?rnd(items.length*1000/durationMs):null,result:'passed',...extra()};
    report.stages.push(result);
    console.log('PASS multi-school stage:',JSON.stringify(result));
    return outcome.results;
  }catch(e){
    report.stages.push({stage:name,items:items.length,limit:concurrency,peakInFlight,peakActiveSchools,
      durationMs:rnd(performance.now()-start),result:'failed',...extra()});
    throw e;
  }finally{capacityStage=null;}
}

async function main({config:overrideConfig,namespace='',fresh=true}={}){
  assertLocal();
  assert.equal(process.env.GCLOUD_PROJECT,projectId,'Explicit demo project required');
  assert.match(process.env.FIRESTORE_EMULATOR_HOST,/^(127\.0\.0\.1|localhost):8188$/);
  assert.match(process.env.FIREBASE_AUTH_EMULATOR_HOST,/^(127\.0\.0\.1|localhost):9099$/);
  const config=overrideConfig??(process.env.QR_ADVANCED_PROFILE===undefined?multiSchoolConfig():capacityConfig());
  report.config=config;
  const plan=planTenants(config,namespace),{schools,classes,actors,sharedLecturer}=plan;
  if(!getApps().length)initializeApp({projectId});
  assert.ok(getApps().every(app=>app.options.projectId===projectId),'Non-demo Firebase app refused');
  const db=getFirestore(),auth=getAuth();
  // Require empty roots and zero accounts, not just absence of our own IDs.
  // Never delete, import, or overwrite an existing emulator/private demo.
  if(fresh){
    const [roots,existingUsers]=await Promise.all([db.listCollections(),auth.listUsers(1)]);
    assert.equal(roots.length,0,'Fresh empty Firestore emulator required');
    assert.equal(existingUsers.users.length,0,'Fresh empty Auth emulator required');
  }else assert.ok(config.scaleProfile&&namespace,'Non-fresh data permitted only within the same sequential scale ladder');
  const apiBase=loadApiBase();
  report.runtime=process.env.QR_LOAD_API_MODE===directMode?directMode:'firebase-functions-emulator';
  if(report.runtime===directMode)report.environment='Persistent local HTTP API using production Firebase handler; strict Auth and Firestore emulators; no background triggers';
  const authBase='http://'+process.env.FIREBASE_AUTH_EMULATOR_HOST+'/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key';
  const firestoreBase='http://'+process.env.FIRESTORE_EMULATOR_HOST+'/v1/projects/'+projectId+'/databases/(default)/documents/';
  const tokens=new Map(),classMap=new Map(classes.map(c=>[c.schoolId+'/'+c.lessonId,c]));
  for(const s of schools)report.schools[s.schoolId]={classes:s.classes.length,expectedStudents:s.classes.length*config.studentsPerClass,
    recordedStudents:0,devices:0,notifications:0,rosterRows:0,qrRotationRetries:0};
  const scoped=c=>'/v1/schools/'+c.schoolId;
  const root=c=>'schools/'+c.schoolId;
  function forStudent(u){
    const c=classMap.get(u.schoolId+'/'+u.lessonId);
    assert.ok(c,'Synthetic student must have one exact class');return c;
  }
  async function request(label,schoolId,url,body,token){
    const start=performance.now();
    let res,recorded=false;
    inFlightHttp++;peakHttp=Math.max(peakHttp,inFlightHttp);
    try{
      res=await fetch(url,{method:body===undefined?'GET':'POST',
        headers:{...(token?{authorization:'Bearer '+token}:{}),...(body!==undefined?{'content-type':'application/json'}:{})},
        ...(body!==undefined?{body:JSON.stringify(body)}:{}),signal:AbortSignal.timeout(35000)});
      const data=await res.json(),elapsed=performance.now()-start;
      record('http',schoolId,label,elapsed,res.status);recorded=true;
      if(res.status===200){
        const phases={};
        for(const part of (res.headers.get('server-timing')||'').split(',')){
          const m=/^\s*(auth|access|repository|handler);dur=([0-9]+(?:\.[0-9]+)?)\s*$/.exec(part);
          if(m)phases[m[1]]=Number(m[2]);
        }
        for(const [phase,ms] of Object.entries(phases))record('timing',schoolId,label+':'+phase,ms,res.status);
        if(phases.handler!==undefined)record('timing',schoolId,label+':outside-handler',Math.max(0,elapsed-phases.handler),res.status);
      }
      return {status:res.status,body:data};
    }catch(_){
      if(!recorded)record('http',schoolId,label,performance.now()-start,res?.status??'network-error');
      throw Error(label+' transport/response failure (no retry)');
    }finally{inFlightHttp--;}
  }
  function token(uid){assert.ok(tokens.has(uid),'Unknown synthetic actor');return tokens.get(uid);}
  const api=(label,schoolId,path,actor,body)=>request(label,schoolId,apiBase+path,body,token(actor));
  const attendance=(label,c,action,actor,body)=>api(label,c.schoolId,scoped(c)+'/attendance/'+action,actor,body);
  const read=(label,c,path,actor)=>request(label,c.schoolId,firestoreBase+path,undefined,token(actor));
  function expect(response,status,code,label){
    assert.equal(response.status,status,label+' ('+(response.body?.error?.code||'')+')');
    if(code)assert.equal(response.body?.error?.code,code,label);
    return response.body;
  }
  const ok=(r,label)=>expect(r,200,null,label);
  function deny(r,status,code,label){expect(r,status,code,label);report.checks.isolation++;}
  const login=async user=>{
    const data=ok(await request('auth-login',user.schoolId,authBase,{
      email:user.email,password,returnSecureToken:true,
    }), 'Synthetic login');
    assert.equal(typeof data.idToken,'string');tokens.set(user.uid,data.idToken);
  };
  await stage('provision-synthetic-actors',actors,Math.min(config.concurrency,10),user=>
    auth.createUser({uid:user.uid,email:user.email,password,emailVerified:true,displayName:'Synthetic '+user.role}));
  await stage('login-synthetic-actors',actors,Math.min(config.concurrency,16),login);

  const now=Date.now(),week=weekWindow(new Date(now),'Asia/Ho_Chi_Minh',0);
  // One user with genuine lecturer grants across all tenants, separate
  // non-overlapping lessons in the same academic week. Live classes below
  // are assigned to distinct lecturers and may intentionally overlap.
  for(const [i,s] of schools.entries()){
    const b=db.batch(),r=root(s);
    b.create(db.doc(r),{code:'MS-'+(i+1),name:s.name,countryCode:'VN',status:'active'});
    b.create(db.doc(r+'/api_config/schedule'),{mode:'demo',timeZone:'Asia/Ho_Chi_Minh'});
    const slot=new Date(week.from.getTime()+(8+i*2)*3600000);
    const row={title:'Synthetic shared lecturer '+s.name,room:'MS-SHARED',courseCode:'MS-SHARED',
      sectionCode:'MS-SHARED',semester:'HK1',startAt:slot,endAt:new Date(slot.getTime()+3600000),status:'scheduled'};
    b.create(db.doc('users/'+sharedLecturer.uid+'/memberships/lecturer__'+s.schoolId),
      {schoolId:s.schoolId,role:'lecturer',status:'active',approvedBy:'synthetic-ms'});
    b.create(db.doc(r+'/timetable_sessions/ms-shared'),{...row,schoolId:s.schoolId,lecturerUid:sharedLecturer.uid,studentUids:[],source:'demo'});
    b.create(db.doc(r+'/schedule_views/'+sharedLecturer.uid+'/roles/lecturer/sessions/ms-shared'),row);
    await b.commit();
  }
  await stage('seed-canonical-live-classes',classes,Math.min(config.concurrency,4),async c=>{
    const r=root(c),b=db.batch();
    const row={title:'Synthetic '+c.schoolId+' '+c.lessonId,room:'SYNTHETIC-'+c.lessonId,semester:'HK1',
      courseCode:c.lessonId,sectionCode:c.lessonId,academicYear:'2026-2027',classCode:c.lessonId,groupCode:'01',
      lecturerName:'Synthetic Lecturer',credits:3,startAt:new Date(now-5*60000),endAt:new Date(now+45*60000),status:'scheduled'};
    b.create(db.doc(r+'/timetable_sessions/'+c.lessonId),{...row,schoolId:c.schoolId,lecturerUid:c.teacher.uid,
      studentUids:c.students.map(s=>s.uid),source:'demo'});
    for(const a of [c.teacher,...c.students]){
      b.create(db.doc('users/'+a.uid+'/memberships/'+a.role+'__'+c.schoolId),
        {schoolId:c.schoolId,role:a.role,status:'active',approvedBy:'synthetic-ms'});
      b.create(db.doc(r+'/schedule_views/'+a.uid+'/roles/'+a.role+'/sessions/'+c.lessonId),row);
    }
    await b.commit();
    c.title=row.title;
  });
  const combined=async(unavailableId=null)=>{
    const data=ok(await api('combined-teaching-schedule',null,
      '/v1/me/teaching-schedule?weekStart='+week.weekStart,sharedLecturer.uid),'Combined teaching schedule');
    const expected=schools.filter(s=>s.schoolId!==unavailableId).map(s=>s.schoolId).sort();
    assert.equal(data.partial,!!unavailableId);
    assert.equal(data.unavailableCount,unavailableId?1:0);
    assert.equal(data.conflictCount,0);
    assert.equal(data.schools.length,expected.length);
    assert.deepEqual(data.items.map(i=>i.scopeId).sort(),expected);
    assert.ok(data.items.every(i=>i.id==='ms-shared'&&i.studentUids===undefined&&i.lecturerUid===undefined));
    return expected.length;
  };
  report.checks.combinedTeachingBefore=await combined();

  // All lecturers have independently assigned classes. Open rounds across
  // tenants together; then verify a re-open cannot create an extra round.
  const openSettings=c=>({lessonId:c.lessonId,radius:50,durationMinutes:10,lateAfterMinutes:10,...location});
  await stage('simultaneous-lecture-openings',classes,Math.min(config.concurrency,classes.length),async c=>{
    c.current=ok(await attendance('open-qr',c,'open',c.teacher.uid,openSettings(c)),'Open own lecture');
    assert.equal(c.current.active,true);
    assert.match(c.current.sessionId,/^[a-f0-9]{32}$/);
    c.roundId=c.current.sessionId;
  });
  assert.equal(new Set(classes.map(c=>c.roundId)).size,classes.length);
  await stage('duplicate-open-denials',classes,Math.min(config.concurrency,classes.length),async c=>{
    expect(await attendance('duplicate-open',c,'open',c.teacher.uid,openSettings(c)),409,'SESSION_ALREADY_OPEN','Refuse duplicate round');
    report.checks.duplicateOpenRejected++;
  });
  report.checks.openRounds=classes.length;

  async function qr(c,rejected){
    if(c.current?.active&&c.current.qr!==rejected&&Date.parse(c.current.qrExpiresAt)-Date.now()>3000)return c.current.qr;
    if(!c.refresh){
      c.refresh=(async()=>{
        for(let i=0;i<3;i++){
          c.current=ok(await attendance('qr-refresh',c,'status',c.teacher.uid,{lessonId:c.lessonId}),'Refresh actual QR');
          assert.equal(c.current.active,true);
          assert.equal(c.current.sessionId,c.roundId);
          if(Date.parse(c.current.qrExpiresAt)-Date.now()>2500)return c.current.qr;
          await delay(Math.min(3000,Math.max(100,Date.parse(c.current.qrExpiresAt)-Date.now()+100)));
        }
        return c.current.qr;
      })().finally(()=>{c.refresh=null;});
    }
    return c.refresh;
  }
  const scanBody=(c,u,qrValue)=>({lessonId:c.lessonId,qr:qrValue,deviceId:deviceFor(u.uid),...location});
  async function checkIn(u){
    const c=forStudent(u),start=performance.now();
    let status='failed',rejected;
    try{
      for(let i=0;i<4;i++){
        const value=await qr(c,rejected);
        const r=await attendance('check-in',c,'check-in',u.uid,scanBody(c,u,value));
        if(r.status===409&&r.body?.error?.code==='QR_EXPIRED'){
          report.checks.qrRotationRetries++;report.schools[c.schoolId].qrRotationRetries++;
          rejected=value;continue;
        }
        const receipt=ok(r,'Assigned synthetic student check-in');
        assert.equal(receipt.schoolId,c.schoolId);
        assert.equal(receipt.lessonId,c.lessonId);
        assert.equal(receipt.sessionId,c.roundId);
        assert.equal(receipt.status,'present');
        assert.equal(receipt.alreadyRecorded,false);
        status=200;return;
      }
      throw Error('Bounded QR refresh retries exhausted');
    }finally{record('logical',c.schoolId,'complete-check-in',performance.now()-start,status);}
  }

  // Attempt cross-tenant access with real emulator ID tokens. Same lesson IDs
  // across schools intentionally make a missing tenant qualifier detectable.
  await stage('cross-school-and-class-isolation',schools,Math.min(config.concurrency,schools.length),async(s,index)=>{
    const c=s.classes[0],foreign=schools[(index+1)%schools.length].classes[0];
    const u=c.students[0],other=foreign.students[0];
    deny(await api('cross-school-schedule',c.schoolId,scoped(c)+'/schedule?role=student',other.uid),403,'MEMBERSHIP_REQUIRED','Foreign schedule');
    deny(await api('cross-school-inbox',c.schoolId,scoped(c)+'/notifications/list',other.uid,{role:'student'}),403,'MEMBERSHIP_REQUIRED','Foreign notification inbox');
    deny(await attendance('cross-school-roster',c,'records-lesson',foreign.teacher.uid,{lessonId:c.lessonId}),403,'MEMBERSHIP_REQUIRED','Foreign lecturer roster');
    deny(await attendance('cross-school-qr',c,'check-in',other.uid,scanBody(c,other,c.current.qr)),403,'MEMBERSHIP_REQUIRED','Foreign QR target');
    deny(await attendance('foreign-qr-home-path',c,'check-in',u.uid,scanBody(c,u,foreign.current.qr)),404,'SESSION_UNAVAILABLE','QR from different tenant using own path');
    if(s.classes.length>1){
      const wrong=s.classes[1];
      deny(await attendance('wrong-class-qr',wrong,'check-in',u.uid,scanBody(wrong,u,wrong.current.qr)),403,'NOT_ASSIGNED','Wrong class within member school');
    }
    ok(await read('own-membership-rule',c,'users/'+u.uid+'/memberships/student__'+c.schoolId,u.uid),'Own membership direct rule');
    deny(await read('cross-school-membership-rule',c,'users/'+u.uid+'/memberships/student__'+c.schoolId,other.uid),403,null,'Foreign membership direct rule');
  });
  const waves=splitStudents(classes);
  let drainMixed=async()=>{};
  await stage('ramp-all-schools',waves.ramp,Math.min(config.concurrency,18),checkIn);
  if(!config.profile)await stage('peak-all-schools',waves.peak,config.concurrency,checkIn);
  else{
    // During live scans, already-recorded students open the timetable, inbox
    // and actual assistant analytics, and lecturers open class analytics.
    // The tasks share one bounded pool; no hidden background request burst.
    const term={semester:'HK1',academicYear:'2026-2027',legacyYear:null};
    const mixedReads=waves.ramp.slice(0,Math.ceil(waves.peak.length/2))
      .map((u,i)=>({...u,kind:['schedule','inbox','student-report'][i%3]}));
    const teacherReports=classes.map(c=>({...c.students[0],kind:'lecturer-report'}));
    const mixed=interleave([waves.peak.map(u=>({...u,kind:'scan'})),interleave([mixedReads,teacherReports])]);
    const completed={scan:0,schedule:0,inbox:0,'student-report':0,'lecturer-report':0};
    const deferred=[];
    let draining=false;
    const busy=(r,item)=>{
      if(r.status!==503||r.body?.error?.code!=='ANALYTICS_BUSY')return false;
      assert.equal(draining,false,'Admission still overloaded in bounded deferred drill');
      deferred.push(item);return true;
    };
    const mixedWork=async item=>{
      const c=forStudent(item),prefix=scoped(c);
      if(item.kind==='scan')await checkIn(item);
      else if(item.kind==='schedule'){
        const data=ok(await api('mixed-schedule',c.schoolId,prefix+'/schedule?role=student',item.uid),'Mixed own schedule');
        assert.equal(data.items.find(r=>r.id===c.lessonId)?.studentAttendance?.status,'present');
      }else if(item.kind==='inbox'){
        const data=ok(await api('mixed-inbox',c.schoolId,prefix+'/notifications/list',item.uid,{role:'student'}),'Mixed own inbox');
        assert.equal(data.items.filter(r=>r.lessonId===c.lessonId&&r.type==='attendance_open').length,1);
      }else if(item.kind==='student-report'){
        const catalogResponse=await api('mixed-assistant-terms',c.schoolId,prefix+'/analytics/terms',item.uid,{role:'student'});
        if(busy(catalogResponse,item))return;
        const terms=ok(catalogResponse,'Assistant terms');
        assert.ok(terms.terms.some(t=>t.semester===term.semester&&t.academicYear===term.academicYear));
        const response=await api('mixed-assistant-report',c.schoolId,prefix+'/analytics/report',item.uid,{role:'student',term});
        if(busy(response,item))return;
        const data=ok(response,'Assistant official report');
        assert.equal(data.schoolId,c.schoolId);
        assert.equal(data.role,'student');assert.equal(data.totals.counts.present,1);
        assert.ok(data.groups.every(g=>g.students===undefined));
        assert.equal(data.nextCursor,null);
      }else{
        assert.equal(item.kind,'lecturer-report');
        const response=await api('mixed-lecturer-report',c.schoolId,prefix+'/analytics/report',c.teacher.uid,{role:'lecturer',term});
        if(busy(response,item))return;
        const data=ok(response,'Assigned lecturer analytics');
        assert.deepEqual(data.groups.flatMap(g=>g.students.map(s=>s.uid)).sort(),c.students.map(s=>s.uid).sort());
        assert.equal(Object.values(data.totals.counts).reduce((n,v)=>n+v,0),c.students.length);
      }
      completed[item.kind]++;
    };
    await stage('mixed-peak-check-in-and-reads',mixed,config.concurrency,mixedWork);
    report.checks.mixedDeferred=deferred.length;
    drainMixed=async()=>{
      // Report explicit 503 counts during the mixed stage. Only these reads
      // get one separate post-scan attempt, no writes or unexplained failures.
      draining=true;
      if(deferred.length)await stage('deferred-analytics-after-qr',deferred,4,mixedWork);
      for(const kind of Object.keys(completed))assert.equal(completed[kind],mixed.filter(task=>task.kind===kind).length);
      report.checks.mixedOperations=completed;
    };
  }
  // The last wave simulates ONE tenant administratively unavailable. It is
  // deliberately not a regional Firebase outage. Other schools keep taking
  // check-ins and the shared lecturer receives a partial, scoped schedule.
  const disabled=schools[0],held=waves.fault.filter(u=>u.schoolId===disabled.schoolId);
  const healthy=waves.fault.filter(u=>u.schoolId!==disabled.schoolId);
  const disabledClass=disabled.classes[0],disabledUser=held[0];
  const schoolDoc=db.doc(root(disabled));
  const disabledState=(await schoolDoc.get()).data().status;
  assert.equal(disabledState,'active');
  await schoolDoc.update({status:'suspended'});
  try{
    const tasks=[
      {schoolId:disabled.schoolId,kind:'disabled-scan'},
      {schoolId:disabled.schoolId,kind:'disabled-schedule'},
      {schoolId:disabled.schoolId,kind:'disabled-inbox'},
      {schoolId:null,kind:'partial-teaching'},
      ...schools.slice(1).map(s=>({...s.classes[0].students[0],kind:'healthy-schedule'})),
      ...healthy.map(u=>({...u,kind:'check-in'})),
    ];
    await stage('tenant-unavailable-healthy-schools-continue',tasks,config.concurrency,async task=>{
      if(task.kind==='check-in')return checkIn(task);
      if(task.kind==='healthy-schedule'){
        const c=forStudent(task);
        const schedule=ok(await api('healthy-school-during-unavailability',c.schoolId,scoped(c)+'/schedule?role=student',task.uid),'Healthy school timetable during isolation');
        assert.equal(schedule.items.find(i=>i.id===c.lessonId)?.studentAttendance?.status,'present');
        report.faults.healthySchedules=(report.faults.healthySchedules||0)+1;
        return;
      }
      if(task.kind==='disabled-scan'){
        deny(await attendance('suspended-school-check-in',disabledClass,'check-in',disabledUser.uid,
          scanBody(disabledClass,disabledUser,disabledClass.current.qr)),404,'SCHOOL_UNAVAILABLE','Unavailable school fails closed');
      }else if(task.kind==='disabled-schedule'){
        deny(await api('suspended-school-schedule',disabled.schoolId,scoped(disabledClass)+'/schedule?role=student',disabledUser.uid),
          404,'SCHOOL_UNAVAILABLE','Unavailable school timetable');
      }else if(task.kind==='disabled-inbox'){
        deny(await api('suspended-school-inbox',disabled.schoolId,scoped(disabledClass)+'/notifications/list',disabledUser.uid,{role:'student'}),
          404,'SCHOOL_UNAVAILABLE','Unavailable school inbox');
      }else report.faults.partialCombinedSchools=await combined(disabled.schoolId);
    });
    const heldRecord=await db.doc(root(disabledClass)+'/attendance_rounds/'+disabledClass.roundId+'/records/'+disabledUser.uid).get();
    assert.equal(heldRecord.exists,false,'Denied check-in must leave no record');
    assert.equal(report.faults.healthySchedules,schools.length-1);
    report.faults.healthyStudentsDuringUnavailability=healthy.length;
    report.faults.deniedStudentOperations=3;
  }finally{
    await schoolDoc.update({status:disabledState});
  }
  await stage('restored-tenant-check-ins',held,config.concurrency,checkIn);
  report.faults.restoredStudents=held.length;
  await drainMixed();
  report.checks.combinedTeachingAfter=await combined();

  const allStudents=[...waves.ramp,...waves.peak,...waves.fault];
  await stage('all-schools-schedule-and-inbox',allStudents,config.concurrency,async u=>{
    const c=forStudent(u),start=performance.now();
    const data=ok(await api('schedule-read',c.schoolId,scoped(c)+'/schedule?role=student',u.uid),'Own timetable');
    assert.equal(data.schoolId,c.schoolId);
    const row=data.items.find(i=>i.id===c.lessonId);
    assert.equal(row?.title,c.title);
    assert.equal(row?.studentAttendance?.status,'present');
    assert.equal(row.studentUids,undefined);
    assert.equal(row.lecturerUid,undefined);
    assert.equal(data.items.length,1,'Only the assigned live class may appear');
    const inbox=ok(await api('inbox-read',c.schoolId,scoped(c)+'/notifications/list',u.uid,{role:'student'}),'Own inbox');
    const messages=inbox.items.filter(n=>n.type==='attendance_open');
    assert.equal(messages.length,1);
    assert.equal(messages[0].lessonId,c.lessonId);
    assert.equal(messages[0].canScan,false);
    assert.equal(messages[0].roundId,undefined);
    record('logical',c.schoolId,'schedule-and-inbox',performance.now()-start,200);
  });

  await stage('close-all-rounds',classes,Math.min(config.concurrency,classes.length),async c=>{
    ok(await attendance('close-qr',c,'close',c.teacher.uid,{lessonId:c.lessonId,sessionId:c.roundId}),'Close own class');
    const u=c.students[0];
    expect(await attendance('after-close-check-in',c,'check-in',u.uid,scanBody(c,u,c.current.qr)),
      409,'SESSION_CLOSED','Closed round rejects scanning');
    report.checks.postCloseRejected++;
  });

  // Reconcile actual canonical storage, notifications and lecturer roster.
  // Assert exact UID sets; totals alone could hide cross-tenant contamination.
  await stage('reconcile-canonical-rounds',classes,Math.min(config.concurrency,6),async c=>{
    const r=root(c),roundRef=db.doc(r+'/attendance_rounds/'+c.roundId);
    const [canonical,lock,rounds,records,devices,notices]=await Promise.all([
      roundRef.get(),db.doc(r+'/attendance_locks/'+c.lessonId).get(),
      db.collection(r+'/attendance_rounds').where('lessonId','==',c.lessonId).get(),
      roundRef.collection('records').get(),roundRef.collection('devices').get(),
      db.collectionGroup('items').where('roundId','==',c.roundId).get(),
    ]);
    assert.equal(rounds.size,1);
    assert.equal(lock.data()?.sessionId,c.roundId);
    assert.equal(canonical.data()?.lecturerUid,c.teacher.uid);
    assert.equal(canonical.data()?.state,'closed');
    const expected=c.students.map(u=>u.uid).sort();
    assert.equal(records.size,expected.length);assert.equal(devices.size,expected.length);assert.equal(notices.size,expected.length);
    assert.deepEqual(records.docs.map(d=>d.id).sort(),expected);
    assert.deepEqual(devices.docs.map(d=>d.data().uid).sort(),expected);
    assert.deepEqual(notices.docs.map(d=>d.data().uid).sort(),expected);
    assert.ok(records.docs.every(d=>d.data().uid===d.id&&d.data().status==='present'&&
      d.data().latitude===undefined&&d.data().longitude===undefined&&d.data().deviceId===undefined));
    assert.ok(notices.docs.every(d=>d.ref.path.startsWith(r+'/notification_inboxes/')&&d.data().schoolId===c.schoolId&&d.data().lessonId===c.lessonId));
    const roster=ok(await attendance('lecturer-roster',c,'records-lesson',c.teacher.uid,{lessonId:c.lessonId}),'Own lecturer roster');
    assert.deepEqual(roster.students.map(s=>s.studentUid).sort(),expected);
    assert.ok(roster.students.every(s=>s.status==='present'));
    const s=report.schools[c.schoolId];
    s.recordedStudents+=records.size;s.devices+=devices.size;s.notifications+=notices.size;s.rosterRows+=roster.students.length;
    const other=schools.find(s=>s.schoolId!==c.schoolId).classes[0].students[0];
    deny(await read('cross-school-record-rule',c,r+'/attendance_rounds/'+c.roundId+'/records/'+c.students[0].uid,other.uid),
      403,null,'Foreign direct attendance record');
  });
  for(const s of schools){
    const counts=report.schools[s.schoolId];
    for(const key of ['recordedStudents','devices','notifications','rosterRows'])assert.equal(counts[key],counts.expectedStudents);
    assert.equal((await db.doc(root(s)).get()).data().status,'active','Restore every school');
  }
  report.checks.studentsRecorded=Object.values(report.schools).reduce((n,s)=>n+s.recordedStudents,0);
  report.checks.notifications=Object.values(report.schools).reduce((n,s)=>n+s.notifications,0);
  assert.equal(report.checks.studentsRecorded,config.students);
  assert.equal(report.checks.notifications,config.students);
  assert.equal(logical.summary()['complete-check-in'].statuses['200'],config.students);
  assert.equal(http.summary()['schedule-read'].statuses['200'],config.students);
  assert.equal(http.summary()['inbox-read'].statuses['200'],config.students);
  assert.ok(peakHttp<=config.concurrency,'HTTP concurrency exceeded configured bound');
  assert.equal(inFlightHttp,0);
  if(process.env.QR_PERF_TIMING==='1'){
    for(const label of ['check-in','schedule-read']){
      for(const phase of ['auth','access','repository','handler','outside-handler']){
        assert.equal(timing.summary()[label+':'+phase]?.requests,http.summary()[label]?.statuses['200'],
          label+':'+phase+' aggregate timing missing');
        for(const s of schools){
          const m=schoolMeter(s.schoolId);
          assert.equal(m.timing.summary()[label+':'+phase]?.requests,m.http.summary()[label]?.statuses['200'],
            label+':'+phase+' school timing missing');
        }
      }
    }
  }
  report.result='passed';
  console.log('PASS multi-school reconciliation:',JSON.stringify({checks:report.checks,faults:report.faults}));
}

async function runMultiSchool(options={}){
  // No caller can opt out of freshness without a previously successful
  // cohort of this exact scale target in the same process.
  if(options.namespace){
    const profile=options.config?.scaleProfile;
    const index=Number(options.namespace.slice(-2));
    assert.ok(profile&&options.namespace.startsWith('scale-'+profile+'-c'));
    if(options.fresh===false)assert.ok(lastScale?.profile===profile&&lastScale.index===index-1,'Previous scale cohort must pass first');
    else assert.equal(index,1,'First cohort requires a fresh emulator');
  }else assert.notEqual(options.fresh,false,'Fresh emulator required');
  lastScale=null;
  report=newReport();http=new LoadMeter();logical=new LoadMeter();timing=new LoadMeter();
  schoolMetrics=new Map();successHttp=new LoadMeter();capacityStage=null;inFlightHttp=0;peakHttp=0;
  await main(options).catch(e=>{
  report.result='failed';
  // Only synthetic identifiers and assertion labels enter this report;
  // suppress raw tokens, stack traces and upstream response bodies.
  console.error('Multi-school drill failed:',String(e?.message||'Unknown failure').slice(0,400));
  report.error=String(e?.message||'Unknown failure').slice(0,400);
}).finally(()=>{
  report.peakHttpInFlight=peakHttp;
  report.http=http.summary();
  if(report.config?.profile){
    report.successfulHttp=successHttp.summary();
    // The Flutter HTTP client times out at 15 seconds. Keep slower successful
    // emulator responses visible; they are not equivalent to client success.
    report.successfulHttpAtOrAboveClientDeadline=successHttp.countsAtOrAbove(15000);
  }
  report.logical=logical.summary();
  report.backendTiming=timing.summary();
  report.bySchool=Object.fromEntries([...schoolMetrics].map(([id,m])=>[id,{
    http:m.http.summary(),logical:m.logical.summary(),backendTiming:m.timing.summary(),
  }]));
  const output=options.reportPath??process.env.QR_MULTI_REPORT_PATH;
  if(output)fs.writeFileSync(output,JSON.stringify(report,null,2)+'\n',{mode:0o600});
  if(report.config?.profile){
    const labels=['open-qr','check-in','schedule-read','inbox-read','mixed-schedule','mixed-inbox',
      'mixed-assistant-terms','mixed-assistant-report','mixed-lecturer-report'];
    console.log('CAPACITY_KEY_METRICS '+JSON.stringify({profile:report.config.profile,
      scaleProfile:report.config.scaleProfile,namespace:options.namespace,runtime:report.runtime,result:report.result,
      recorded:report.checks.studentsRecorded??null,peakHttpInFlight:peakHttp,error:report.error,
      deferred:report.checks.mixedDeferred??0,qrRetries:report.checks.qrRotationRetries,
      successfulHttpP95Ms:Object.fromEntries(labels.filter(k=>report.successfulHttp[k]).map(k=>[k,report.successfulHttp[k].p95Ms])),
      checkInLogicalP95Ms:report.logical['complete-check-in']?.p95Ms,
      clientDeadline:report.successfulHttpAtOrAboveClientDeadline,
      responseStatuses:Object.fromEntries(labels.filter(k=>report.http[k]).map(k=>[k,report.http[k].statuses]))}));
    console.log('CAPACITY_SUMMARY '+JSON.stringify({profile:report.config.profile,result:report.result,
      students:report.config.students,peakHttpInFlight:report.peakHttpInFlight,recorded:report.checks.studentsRecorded??null,
      mixedOperations:report.checks.mixedOperations??null,mixedDeferred:report.checks.mixedDeferred??0,qrRotationRetries:report.checks.qrRotationRetries,
      http:Object.fromEntries(labels.filter(k=>report.http[k]).map(k=>[k,report.http[k]])),
      successfulHttp:Object.fromEntries(labels.filter(k=>report.successfulHttp[k]).map(k=>[k,report.successfulHttp[k]])),
      successfulHttpAtOrAboveClientDeadline:report.successfulHttpAtOrAboveClientDeadline,
      logical:report.logical,backendTiming:report.backendTiming,
      stages:report.stages.map(s=>({stage:s.stage,result:s.result,items:s.items,peakInFlight:s.peakInFlight,
        durationMs:s.durationMs,logicalOperationsPerSecond:s.logicalOperationsPerSecond,harnessQueue:s.harnessQueue}))}));
  }
  if(!options.namespace)console.log('MULTI_SCHOOL_LOAD_REPORT '+JSON.stringify(report));
  });
  if(options.namespace&&report.result==='passed')lastScale={profile:options.config.scaleProfile,index:Number(options.namespace.slice(-2))};
  return report;
}
if(require.main===module)runMultiSchool().then(r=>{if(r.result!=='passed')process.exitCode=1;}).catch(()=>{console.error('Capacity report could not complete.');process.exitCode=1;});
module.exports={runMultiSchool};
