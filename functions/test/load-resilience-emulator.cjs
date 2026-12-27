'use strict';
// Bounded synthetic load and fault drill. Refuses a cloud project, nonlocal
// emulator or any emulator already containing accounts/schools (including K46).
const assert=require('node:assert/strict');
const {performance}=require('node:perf_hooks');
const {createHash}=require('node:crypto');
const fs=require('node:fs');
const {initializeApp,getApps}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {getAuth}=require('firebase-admin/auth');
const {seed,assertLocal,projectId,password,users}=require('../scripts/seed-demo.cjs');
const {loadConfig,boundedMap,LoadMeter}=require('./helpers/load-runner.cjs');
const {deliverNotification}=require('../src/notifications.cjs');
const {monitorWorker}=require('../src/operations.cjs');
const {runSchoolSync,runSchoolSyncs}=require('../src/school-api-integration.cjs');

const report={environment:'Firebase Emulator, synthetic only',result:'failed',stages:[],faults:{},checks:{}};
const meter=new LoadMeter(),backendTiming=new LoadMeter();
const location={latitude:13,longitude:109,accuracy:5,mocked:false};
const deviceFor=uid=>createHash('sha256').update('synthetic-load:'+uid).digest('hex');
const round=n=>Math.round(n*100)/100;
const delay=ms=>new Promise(resolve=>setTimeout(resolve,ms));
async function stage(label,items,concurrency,work){
  const start=performance.now();
  try{
    const values=await boundedMap(items,concurrency,work);
    const durationMs=round(performance.now()-start);
    const result={stage:label,items:items.length,concurrency:Math.min(concurrency,items.length),durationMs,
      logicalOperationsPerSecond:durationMs?round(items.length*1000/durationMs):null,result:'passed'};
    report.stages.push(result);
    console.log('PASS load stage:',JSON.stringify(result));
    return values;
  }catch(e){
    report.stages.push({stage:label,items:items.length,concurrency:Math.min(concurrency,items.length),
      durationMs:round(performance.now()-start),result:'failed'});
    throw e;
  }
}

async function main(){
  assertLocal();
  assert.equal(process.env.GCLOUD_PROJECT,projectId,'Explicit demo project required');
  assert.match(process.env.FIRESTORE_EMULATOR_HOST,/^(127\.0\.0\.1|localhost):8188$/);
  assert.match(process.env.FIREBASE_AUTH_EMULATOR_HOST,/^(127\.0\.0\.1|localhost):9099$/);
  const config=loadConfig();
  report.config=config;
  if(!getApps().length)initializeApp({projectId});
  assert.ok(getApps().every(app=>app.options.projectId===projectId),'Non-demo Firebase app refused');
  const db=getFirestore(),auth=getAuth();
  const [existingSchools,existingUsers]=await Promise.all([db.collection('schools').limit(1).get(),auth.listUsers(1)]);
  assert.equal(existingSchools.empty,true,'Fresh emulator required; existing school data must not be modified');
  assert.equal(existingUsers.users.length,0,'Fresh emulator required; existing accounts must not be modified');
  const seeded=await seed();
  assert.equal(seeded.kind,'synthetic');
  const schoolId='demo-load-school',lessonId='load-live-lesson',teacher='demo-api-lecturer';
  const healthyStudent='demo-api-student',outsider='demo-api-outsider';
  const students=Array.from({length:config.students},(_,i)=>({
    uid:'demo-load-student-'+String(i+1).padStart(3,'0'),
    email:'demo-load-student-'+String(i+1).padStart(3,'0')+'@example.test',
  }));
  const root='schools/'+schoolId,school=db.doc(root);
  const apiBase='http://127.0.0.1:5001/'+projectId+'/asia-southeast1/qrApi';
  const authBase='http://'+process.env.FIREBASE_AUTH_EMULATOR_HOST+'/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key';
  const tokens=new Map();
  async function request(label,url,body,token){
    const start=performance.now();
    let r;
    try{
      r=await fetch(url,{method:body===undefined?'GET':'POST',
        headers:{...(token?{authorization:'Bearer '+token}:{}),...(body!==undefined?{'content-type':'application/json'}:{})},
        ...(body!==undefined?{body:JSON.stringify(body)}:{}),signal:AbortSignal.timeout(35000)});
      const data=await r.json(),elapsed=performance.now()-start;
      meter.record(label,elapsed,r.status);
      if(r.status===200){
        const phases={};
        for(const part of (r.headers.get('server-timing')||'').split(',')){
          const match=/^\s*(auth|access|repository|handler);dur=([0-9]+(?:\.[0-9]+)?)\s*$/.exec(part);
          if(match)phases[match[1]]=Number(match[2]);
        }
        for(const [phase,ms] of Object.entries(phases))backendTiming.record(label+':'+phase,ms,r.status);
        if(phases.handler!==undefined)backendTiming.record(label+':outside-handler',Math.max(0,elapsed-phases.handler),r.status);
      }
      return {status:r.status,body:data};
    }catch(_){
      meter.record(label,performance.now()-start,r?.status??'network-error');
      throw Error(label+' transport/response failure');
    }
  }
  const api=(label,path,actor,body)=>request(label,apiBase+path,body,tokens.get(actor));
  const ok=(response,label)=>{assert.equal(response.status,200,label+' ('+(response.body?.error?.code||'')+')');return response.body;};
  const login=async user=>{
    const data=ok(await request('auth-login',authBase,{email:user.email,password,returnSecureToken:true}), 'Synthetic login');
    assert.equal(typeof data.idToken,'string');
    tokens.set(user.uid,data.idToken);
  };
  await stage('provision-synthetic-students',students,8,async user=>auth.createUser({...user,password,emailVerified:true,displayName:'Synthetic Load Student'}));
  await stage('login-synthetic-accounts',[...students,...users.filter(u=>[teacher,healthyStudent,outsider].includes(u.uid))],12,login);
  const stamp=Date.now(),lesson={
    title:'Synthetic load lesson',room:'TEST-LOAD',semester:'HK1',courseCode:'LOAD-101',sectionCode:'LOAD-101-A',
    academicYear:'2026-2027',classCode:'LOAD-CLASS',groupCode:'01',lecturerName:'Synthetic Lecturer',credits:3,
    startAt:new Date(stamp-5*60000),endAt:new Date(stamp+45*60000),status:'scheduled',
  };
  const batch=db.batch();
  batch.set(school,{code:'DEMO-LOAD',name:'Synthetic Load School',countryCode:'VN',status:'active'});
  batch.set(db.doc(root+'/api_config/schedule'),{mode:'demo',timeZone:'Asia/Ho_Chi_Minh'});
  batch.set(db.doc(root+'/timetable_sessions/'+lessonId),{...lesson,schoolId,lecturerUid:teacher,studentUids:students.map(s=>s.uid),source:'demo'});
  for(const [uid,role] of [[teacher,'lecturer'],...students.map(u=>[u.uid,'student'])]){
    batch.set(db.doc('users/'+uid+'/memberships/'+role+'__'+schoolId),{schoolId,role,status:'active',approvedBy:'synthetic-load'});
    batch.set(db.doc(root+'/schedule_views/'+uid+'/roles/'+role+'/sessions/'+lessonId),lesson);
  }
  for(const id of ['demo-load-feed-broken','demo-load-feed-healthy'])batch.set(db.doc('schools/'+id),{code:id,name:'Synthetic feed school',countryCode:'VN',status:'active'});
  await batch.commit();
  const prefix='/v1/schools/'+schoolId;
  const attendance=(label,action,actor,body)=>api(label,prefix+'/attendance/'+action,actor,body);
  ok(await api('warmup-workspace',prefix+'/workspace?role=lecturer',teacher),'Lecturer workspace');
  ok(await api('warmup-schedule','/v1/schools/'+seeded.schoolId+'/schedule?role=student',healthyStudent),'Other school schedule');

  // Concurrent lesson openings must serialize on the canonical lock. An
  // already-open response is an expected business conflict, not a server error.
  const settings={lessonId,radius:50,durationMinutes:10,lateAfterMinutes:10,...location};
  const opened=await stage('competing-qr-opens',[0,1],2,()=>attendance('open-qr','open',teacher,settings));
  const successful=opened.filter(r=>r.status===200),conflicts=opened.filter(r=>r.status===409&&r.body?.error?.code==='SESSION_ALREADY_OPEN');
  assert.equal(successful.length,1,'Exactly one open must succeed');
  assert.equal(conflicts.length,1,'One competing open must be rejected');
  let current=successful[0].body;
  const roundId=current.sessionId;
  assert.equal(current.active,true);
  assert.match(roundId,/^[a-f0-9]{32}$/);
  const rounds=(await db.collection(root+'/attendance_rounds').where('lessonId','==',lessonId).get()).docs;
  assert.equal(rounds.length,1);
  const notifications=(await db.collectionGroup('items').where('roundId','==',roundId).get()).docs;
  assert.equal(notifications.length,students.length,'Exactly one durable inbox item per student');
  assert.equal(new Set(notifications.map(d=>d.data().uid)).size,students.length);
  report.checks.openRounds=rounds.length;
  report.checks.openNotifications=notifications.length;
  console.log('PASS canonical open lock and complete durable inbox fan-out');

  // Refresh the genuine rotating QR from the lecturer endpoint. Share the
  // in-flight refresh and only retry a policy-confirmed QR_EXPIRED response.
  // Never retry transport errors/5xx or silently ignore a lost check-in.
  let refresh,qrExpired=0;
  async function qr(rejected){
    if(current?.active&&current.qr!==rejected&&Date.parse(current.qrExpiresAt)-Date.now()>3000)return current.qr;
    if(!refresh){
      refresh=(async()=>{
        for(let i=0;i<3;i++){
          current=ok(await attendance('qr-refresh','status',teacher,{lessonId}),'Refresh active QR');
          assert.equal(current.active,true);
          if(Date.parse(current.qrExpiresAt)-Date.now()>2500)return current.qr;
          await delay(Math.min(3000,Math.max(100,Date.parse(current.qrExpiresAt)-Date.now()+100)));
        }
        return current.qr;
      })().finally(()=>{refresh=null;});
    }
    return refresh;
  }
  async function scan(uid,deviceId=deviceFor(uid),label='check-in'){
    let rejected;
    for(let i=0;i<4;i++){
      const token=await qr(rejected);
      const result=await attendance(label,'check-in',uid,{qr:token,lessonId,deviceId,...location});
      if(result.status===409&&result.body?.error?.code==='QR_EXPIRED'){qrExpired++;rejected=token;continue;}
      return result;
    }
    throw Error('QR rotation retries exhausted; check-in not confirmed');
  }
  const blocked=await scan(outsider,deviceFor(outsider),'unauthorized-check-in');
  assert.equal(blocked.status,403);

  // Real Firestore state + production worker logic, but injected transports:
  // NEVER send FCM, call external school endpoints, or use real credentials.
  const recipient=students[0].uid;
  const target=notifications.find(d=>d.data().uid===recipient).ref;
  const goodDevice='synthetic-load-fcm-ok-token',badDevice='synthetic-load-fcm-fail-token';
  for(const token of [goodDevice,badDevice])ok(await api('register-synthetic-device','/v1/me/push-device',recipient,
    {action:'register',token,language:'vi'}),'Register fake device');
  async function pushDrill(){
    let delivered=0;
    const send=async message=>{
      if(message.token===badDevice)throw Object.assign(Error('synthetic FCM outage'),{code:'messaging/server-unavailable'});
      assert.equal(message.token,goodDevice);delivered++;
    };
    const result=await monitorWorker(db,'notification-push',()=>deliverNotification(db,send,target),{summarize:r=>r});
    assert.deepEqual(result,{attempted:2,failed:1});
    assert.equal(delivered,1);
    assert.equal((await target.get()).exists,true);
    assert.equal((await db.doc('system_health/notification-push').get()).data().status,'degraded');
    assert.deepEqual(await deliverNotification(db,send,target),{attempted:0,failed:0});
    report.faults.push={providerFailures:1,healthyDelivery:1,inboxPreserved:true,duplicateSend:0,status:'degraded'};
    console.log('PASS injected FCM failure, independent delivery and durable inbox');
  }
  async function feedDrill(){
    const brokenId='demo-load-feed-broken',healthyId='demo-load-feed-healthy';
    const configs=[{schoolId:brokenId,url:'https://broken.example.test/feed',token:'synthetic-load-placeholder-only'},
      {schoolId:healthyId,url:'https://healthy.example.test/feed',token:'synthetic-load-placeholder-only'}];
    let recover=false,brokenCalls=0;
    const fetcher=async url=>{
      const u=new URL(url),broken=u.hostname==='broken.example.test';
      assert.ok(broken||u.hostname==='healthy.example.test','No unexpected upstream host');
      if(broken){brokenCalls++;if(!recover)throw Error('synthetic upstream outage');}
      const id=broken?brokenId:healthyId,after=Number(u.searchParams.get('after'));
      assert.ok([0,1].includes(after));
      const events=after===0?[{sequence:1,type:'members',data:[{id:'load-member-1',email:'synthetic-'+id+'@example.test',role:'student',status:'active'}]}]:[];
      return new Response(JSON.stringify({version:1,schoolId:id,timeZone:'Asia/Ho_Chi_Minh',events,hasMore:false}),
        {status:200,headers:{'content-type':'application/json'}});
    };
    const fixed=new Date(),now=()=>fixed;
    const outcomes=await runSchoolSyncs(db,configs,{fetcher,now,maxPages:1});
    assert.equal(outcomes[0].status,'error');
    assert.equal(outcomes[0].errorCode,'SCHOOL_API_UNAVAILABLE');
    assert.equal(outcomes[1].status,'success');
    assert.equal(outcomes[1].cursor,1);
    assert.equal((await db.doc('schools/'+healthyId+'/school_api_members/load-member-1').get()).exists,true);
    const failed=(await db.doc('school_api_sync/'+brokenId).get()).data();
    assert.equal(failed.cursor,0);
    assert.ok(failed.retryAt.toMillis()>fixed.getTime(),'Backoff required');
    const calls=brokenCalls;
    assert.equal((await runSchoolSync(db,configs[0],{fetcher,now,maxPages:1})).status,'skipped');
    assert.equal(brokenCalls,calls,'Backoff must avoid an upstream retry');
    recover=true;
    const later=()=>new Date(failed.retryAt.toMillis()+1000);
    const recovered=await runSchoolSync(db,configs[0],{fetcher,now:later,maxPages:1});
    assert.equal(recovered.status,'success');assert.equal(recovered.cursor,1);
    const state=(await db.doc('school_api_sync/'+brokenId).get()).data();
    assert.equal(state.failures,0);assert.equal(state.retryAt,null);
    assert.equal((await db.doc('schools/'+brokenId+'/school_api_members/load-member-1').get()).exists,true);
    report.faults.schoolFeed={failedTenant:'error',otherTenant:'success',backoff:'enforced',recoveredTenant:'success',recoveredCursor:1};
    console.log('PASS injected school-feed outage, healthy tenant, backoff and cursor recovery');
  }
  // Launch faulted/healthy workers alongside real QR check-ins. Attach
  // rejection handlers immediately so a failed drill cannot escape unhandled.
  const drills=Promise.allSettled([pushDrill(),feedDrill(),(async()=>{
    const data=ok(await api('other-school-during-outage','/v1/schools/'+seeded.schoolId+'/schedule?role=student',healthyStudent),'Other school during worker fault');
    assert.ok(data.items.length>0);
    report.faults.otherSchoolSchedule=true;
  })()]);
  let workError;
  try{
    const same=await stage('duplicate-requests-same-student',Array.from({length:6},(_,i)=>i),6,
      ()=>scan(recipient,deviceFor(recipient),'duplicate-check-in'));
    for(const result of same)ok(result,'Same-student concurrent receipt');
    assert.equal(same.filter(r=>r.body.alreadyRecorded===false).length,1);
    assert.equal(same.filter(r=>r.body.alreadyRecorded===true).length,5);
    report.checks.sameStudentConcurrent={accepted:6,uniqueRecords:1,replays:5};
    const shared=deviceFor('shared-synthetic-device'),pair=students.slice(1,3);
    const race=await stage('competing-accounts-same-device',pair,2,u=>scan(u.uid,shared,'shared-device-check-in'));
    const winners=race.map((r,i)=>({r,i})).filter(x=>x.r.status===200);
    const losers=race.map((r,i)=>({r,i})).filter(x=>x.r.status===409&&x.r.body?.error?.code==='DEVICE_USED');
    assert.equal(winners.length,1);assert.equal(losers.length,1);
    const correct=ok(await scan(pair[losers[0].i].uid,deviceFor(pair[losers[0].i].uid),'correct-device-check-in'),'Correct installation after conflict');
    assert.equal(correct.alreadyRecorded,false);
    report.checks.sharedDevice={accepted:1,denied:1,correctInstallationAccepted:true};

    const pending=students.slice(3);
    const waveSizes=[Math.min(17,pending.length),Math.min(40,Math.max(0,pending.length-17))];
    waveSizes.push(pending.length-waveSizes[0]-waveSizes[1]);
    let offset=0;
    for(const [index,count] of waveSizes.entries()){
      if(!count)continue;
      const members=pending.slice(offset,offset+count);offset+=count;
      const concurrency=Math.min(config.concurrency,[8,16,24][index]);
      await stage('unique-check-ins-wave-'+(index+1),members,concurrency,async user=>{
        const receipt=ok(await scan(user.uid),'Assigned student check-in');
        assert.equal(receipt.alreadyRecorded,false);
        assert.equal(receipt.status,'present');
      });
    }
    await stage('concurrent-schedule-and-inbox-reads',students,config.concurrency,async user=>{
      const schedule=ok(await api('schedule-read',prefix+'/schedule?role=student',user.uid),'Schedule read');
      const row=schedule.items.find(item=>item.id===lessonId);
      assert.equal(row?.studentAttendance?.status,'present');
      assert.equal(row.studentUids,undefined);
      const inbox=ok(await api('inbox-read',prefix+'/notifications/list',user.uid,{role:'student'}),'Inbox read');
      const item=inbox.items.find(n=>n.lessonId===lessonId&&n.type==='attendance_open');
      assert.ok(item);assert.equal(item.canScan,false);
      assert.equal(item.roundId,undefined);
    });
  }catch(e){workError=e;}
  const dr=await drills;
  const drillError=dr.find(x=>x.status==='rejected');
  if(workError)throw workError;
  if(drillError)throw drillError.reason;

  ok(await attendance('close-qr','close',teacher,{lessonId,sessionId:roundId}),'Close QR');
  const after=await attendance('closed-round-check-in','check-in',recipient,{lessonId,qr:current.qr,deviceId:deviceFor(recipient),...location});
  assert.equal(after.status,409);assert.equal(after.body?.error?.code,'SESSION_CLOSED');
  const roundRef=db.doc(root+'/attendance_rounds/'+roundId);
  const [records,devices]=await Promise.all([roundRef.collection('records').get(),roundRef.collection('devices').get()]);
  assert.equal(records.size,students.length,'One stored attendance record per assigned student');
  assert.equal(devices.size,students.length,'One occupied device per recorded student');
  const expected=new Set(students.map(s=>s.uid));
  assert.ok(records.docs.every(d=>expected.has(d.id)&&d.data().uid===d.id&&d.data().status==='present'&&
    d.data().latitude===undefined&&d.data().longitude===undefined&&d.data().deviceId===undefined));
  assert.equal(new Set(devices.docs.map(d=>d.data().uid)).size,students.length);
  const roster=ok(await attendance('lecturer-roster','records-lesson',teacher,{lessonId}),'Lecturer full roster');
  assert.equal(roster.students.length,students.length);
  assert.ok(roster.students.every(s=>s.status==='present'));
  report.checks.studentsRecorded=records.size;
  report.checks.uniqueDevices=devices.size;
  report.checks.rosterRows=roster.students.length;
  report.checks.qrRotationRetries=qrExpired;
  report.checks.postCloseRejected=true;
  if(process.env.QR_PERF_TIMING==='1'){
    const endToEnd=meter.summary(),phases=backendTiming.summary();
    for(const label of ['check-in','schedule-read']){
      for(const phase of ['auth','access','repository','handler','outside-handler'])
        assert.equal(phases[label+':'+phase]?.requests,endToEnd[label]?.statuses['200'],
          label+':'+phase+' opt-in emulator phase timing was missing');
    }
  }
  report.result='passed';
  console.log('PASS reconciliation:',JSON.stringify(report.checks));
}

main().catch(e=>{
  report.result='failed';
  console.error('Load/resilience drill failed:',String(e?.message||'Unknown failure').slice(0,300));
  process.exitCode=1;
}).finally(()=>{
  report.http=meter.summary();
  report.backendTiming=backendTiming.summary();
  console.log('LOAD_RESILIENCE_REPORT '+JSON.stringify(report));
  if(process.env.QR_LOAD_REPORT_PATH)fs.writeFileSync(process.env.QR_LOAD_REPORT_PATH,JSON.stringify(report,null,2)+'\n',{mode:0o600});
});
