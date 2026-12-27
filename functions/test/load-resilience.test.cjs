'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {loadConfig,boundedMap,LoadMeter}=require('./helpers/load-runner.cjs');
const {createMemoryFirestore}=require('./helpers/memory-firestore.cjs');
const {activeRecipients,writeNotification,createPushDeviceRepository,deliverNotification}=require('../src/notifications.cjs');
const {createApiHandler}=require('../src/api.cjs');

test('load runner bounds profiles, concurrent operations, drains failures and computes nearest-rank metrics',async()=>{
  assert.deepEqual(loadConfig({}),{students:120,concurrency:24});
  assert.deepEqual(loadConfig({QR_LOAD_STUDENTS:'60',QR_LOAD_CONCURRENCY:'15'}),{students:60,concurrency:15});
  for(const env of [{QR_LOAD_STUDENTS:'121'},{QR_LOAD_STUDENTS:'1'},{QR_LOAD_CONCURRENCY:'31'},{QR_LOAD_CONCURRENCY:'1.5'}])
    assert.throws(()=>loadConfig(env));
  let inFlight=0,max=0,completed=0;
  const work=async n=>{
    inFlight++;
    max=Math.max(max,inFlight);
    try{await new Promise(resolve=>setImmediate(resolve));return n*2;}
    finally{inFlight--;completed++;}
  };
  assert.deepEqual(await boundedMap([1,2,3,4,5],2,work),[2,4,6,8,10]);
  assert.equal(max,2);
  await assert.rejects(boundedMap([1,2,3],2,async n=>{await work(n);if(n===2)throw Error('synthetic failure');}),/synthetic failure/);
  assert.equal(completed,8);
  assert.equal(inFlight,0);
  const meter=new LoadMeter();
  for(let i=1;i<=100;i++)meter.record('check-in',i,i===100?409:200);
  assert.deepEqual(meter.summary()['check-in'],{requests:100,statuses:{200:99,409:1},p50Ms:50,p95Ms:95,p99Ms:99,maxMs:100});
});

test('120-person recipient fan-out uses one ordered batch read, excludes suspended and unassigned accounts',async()=>{
  const school='synthetic-load',role='student',uids=Array.from({length:125},(_,i)=>'load-'+i);
  const {db,docs}=createMemoryFirestore();
  for(const uid of uids)docs.set('users/'+uid+'/memberships/student__'+school,{schoolId:school,role,status:'active'});
  docs.set('users/'+uids[1]+'/memberships/student__'+school,{schoolId:school,role,status:'suspended'});
  docs.set('account_controls/'+uids[2],{status:'suspended'});
  docs.delete('users/'+uids[3]+'/memberships/student__'+school);
  const calls=[];
  await db.runTransaction(async tx=>{
    const actual=tx.getAll;
    tx.getAll=async(...refs)=>{calls.push(refs.map(r=>r.path));return actual(...refs);};
    tx.get=()=>{throw Error('Unexpected individual read');};
    assert.deepEqual(await activeRecipients(tx,db,school,[uids[0],uids[0],'../invalid',...uids.slice(1)],role),
      uids.slice(0,120).filter((_,i)=>![1,2,3].includes(i)));
    assert.deepEqual(await activeRecipients(tx,db,school,[],role),[]);
  });
  assert.equal(calls.length,1);
  assert.equal(calls[0].length,240);
  assert.deepEqual(calls[0].slice(0,2),['users/load-0/memberships/student__synthetic-load','account_controls/load-0']);
});

test('failed invalid-device cleanup never aborts push fan-out or loses the durable notice',async()=>{
  const school='synthetic-load',uid='load-student',lesson='load-lesson',base='schools/'+school;
  const stamp=new Date('2026-01-01T12:00:00Z'),now=()=>stamp;
  const {db,docs}=createMemoryFirestore(new Map([
    [base,{status:'active'}],[base+'/timetable_sessions/'+lesson,{schoolId:school,lecturerUid:'teacher',studentUids:[uid],
      startAt:new Date(+stamp-60000),endAt:new Date(+stamp+3600000)}],
    ['users/'+uid+'/memberships/student__'+school,{schoolId:school,role:'student',status:'active'}],
  ]));
  const device=createPushDeviceRepository(db,now);
  const bad='synthetic-invalid-device-token',good='synthetic-good-device-token';
  for(const token of [bad,good])await device(uid,{action:'register',token,language:'vi'});
  await db.runTransaction(async tx=>writeNotification(tx,db.doc(base),{schoolId:school,uid,role:'student',
    type:'leave_approved',eventKey:'synthetic-1',lessonId:lesson,lessonTitle:'Synthetic',createdAt:stamp}));
  const noticePath=[...docs.keys()].find(path=>path.includes('/notification_inboxes/'));
  const actual=db.runTransaction;
  let cleanupUnavailable=true;
  db.runTransaction=fn=>actual(tx=>fn({...tx,delete:ref=>{
    if(cleanupUnavailable&&ref.path.startsWith('push_devices/'))throw Error('synthetic cleanup outage');
    return tx.delete(ref);
  }}));
  const sent=[];
  const send=async push=>{
    if(push.token===bad)throw Object.assign(Error('synthetic provider failure'),{code:'messaging/registration-token-not-registered'});
    sent.push(push.token);
  };
  assert.deepEqual(await deliverNotification(db,send,db.doc(noticePath),{now}),{attempted:2,failed:1});
  assert.deepEqual(sent,[good]);assert.ok(docs.get(noticePath).pushAttemptedAt);
  assert.deepEqual(await deliverNotification(db,send,db.doc(noticePath),{now}),{attempted:0,failed:0});
  assert.equal([...docs.keys()].filter(path=>path.startsWith('push_devices/')).length,2);
  cleanupUnavailable=false;
  const stamp2=()=>new Date(+stamp+60000);
  await db.runTransaction(async tx=>writeNotification(tx,db.doc(base),{schoolId:school,uid,role:'student',
    type:'leave_approved',eventKey:'synthetic-2',lessonId:lesson,lessonTitle:'Synthetic',createdAt:stamp2()}));
  const notice2=[...docs.keys()].find(path=>path.includes('/notification_inboxes/')&&path!==noticePath);
  assert.deepEqual(await deliverNotification(db,send,db.doc(notice2),{now:stamp2}),{attempted:2,failed:1});
  assert.equal([...docs.keys()].filter(path=>path.startsWith('push_devices/')).length,1);
  assert.ok(docs.has(noticePath)&&docs.has(notice2));
});

test('one failing schedule request does not corrupt another school; shared authorization failure is fail-closed',async()=>{
  let authorizationUnavailable=false,reads=0,errors=0;
  const api=createApiHandler({verifyToken:async token=>({uid:token,email_verified:true}),onError:()=>errors++,
    repository:{accountState:async()=>{if(authorizationUnavailable)throw Error('synthetic authorization outage');return {status:'active'};},
      membership:async(uid,schoolId,role)=>({schoolId,role,status:'active'}),school:async()=>({status:'active'}),
      schedule:async(uid,schoolId)=>{reads++;if(schoolId==='broken-school')throw Error('private connector detail');
        return {source:'demo',items:[{id:'synthetic-lesson'}]};}}});
  async function request(path){
    const response={};
    await api({path,method:'GET',query:{role:'student'},get:()=> 'Bearer synthetic-student'},
      {set(){return this;},status(n){response.status=n;return this;},json(value){response.body=value;return this;}});
    return response;
  }
  const [broken,healthy]=await Promise.all([request('/v1/schools/broken-school/schedule'),request('/v1/schools/healthy-school/schedule')]);
  assert.equal(broken.status,500);assert.equal(broken.body.error.code,'INTERNAL');assert.ok(!JSON.stringify(broken).includes('private'));
  assert.equal(healthy.status,200);assert.equal(healthy.body.items.length,1);assert.equal(reads,2);
  authorizationUnavailable=true;
  assert.equal((await request('/v1/schools/healthy-school/schedule')).status,500);assert.equal(reads,2);
  assert.equal((await request('/v1/health')).status,200); // process liveness, not database readiness
  authorizationUnavailable=false;
  assert.equal((await request('/v1/schools/healthy-school/schedule')).status,200);assert.equal(reads,3);
  assert.equal(errors,2);
});
