'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {parseNotifications,parsePushDevice,writeNotification,createReminder,createNotificationRepository,
  createPushDeviceRepository,deliverNotification,pushMessage,reminderDue}=require('../src/notifications.cjs');
const {createApiHandler}=require('../src/api.cjs');
const schoolId='school-a',base='schools/'+schoolId,teacher='teacher',student='student',lessonId='lesson-1';
const when=Date.parse('2026-12-27T02:00:00Z'),clock=()=>new Date(when);
const lesson={schoolId,lecturerUid:teacher,studentUids:[student],title:'Course',startAt:new Date(when-60000),endAt:new Date(when+3600000)};
const member=(uid,role)=>['users/'+uid+'/memberships/'+role+'__'+schoolId,{schoolId,role,status:'active'}];
const token='device-token-abcdefghijklmnopqrstuvwxyz';
function fixture(){
  const docs=new Map([[base,{status:'active'}],[base+'/timetable_sessions/'+lessonId,lesson],
    member(teacher,'lecturer'),member(student,'student'),member('outsider','student')]);
  function ref(path){return {path,id:path.split('/').at(-1),
    collection:n=>query(path+'/'+n),doc:n=>ref(path+'/'+n),get:async()=>get(ref(path))};}
  function query(path,filters=[],sort=null,size=Infinity){
    return {...ref(path),kind:'query',filters,sort,size,
      where:(key,op,v)=>query(path,[...filters,[key,op,v]],sort,size),
      orderBy:(key,dir='asc')=>query(path,filters,[key,dir],size),
      limit:n=>query(path,filters,sort,n),get:async()=>get(query(path,filters,sort,size))};
  }
  function snap(path){return {id:path.split('/').at(-1),ref:ref(path),exists:docs.has(path),data:()=>docs.get(path)};}
  function get(r){
    if(r.kind!=='query')return snap(r.path);
    let rows=[...docs.keys()].filter(p=>p.startsWith(r.path+'/')&&p.split('/').length===r.path.split('/').length+1)
      .map(snap).filter(d=>r.filters.every(([k,op,v])=>op==='=='?d.data()[k]===v:d.data()[k]!=null&&(op==='>='?d.data()[k]>=v:d.data()[k]<=v)));
    if(r.sort){const [k,dir]=r.sort;rows=rows.filter(d=>d.data()[k]!==undefined);rows.sort((a,b)=>(a.data()[k]-b.data()[k])*(dir==='desc'?-1:1));}
    return {docs:rows.slice(0,r.size)};
  }
  const db={collection:query,runTransaction:async fn=>{
    const changes=[];
    const result=await fn({get:async r=>get(r),
      create:(r,d)=>{assert.equal(docs.has(r.path),false);changes.push(()=>docs.set(r.path,d));},
      set:(r,d,opts)=>changes.push(()=>docs.set(r.path,opts?.merge?{...docs.get(r.path),...d}:d)),
      update:(r,d)=>changes.push(()=>docs.set(r.path,{...docs.get(r.path),...d})),
      delete:r=>changes.push(()=>docs.delete(r.path)),
    });
    changes.forEach(fn=>fn());return result;
  }};
  const events=()=>[...docs.entries()].filter(([p])=>p.includes('/notification_inboxes/'));
  const add=async(type,uid,role,extra={})=>db.runTransaction(async tx=>writeNotification(tx,ref(base),
    {schoolId,uid,role,eventKey:type+':'+uid,type,lessonId,lessonTitle:'Course',createdAt:clock(),...extra}));
  return {db,docs,ref,events,add,run:createNotificationRepository(db,clock),device:createPushDeviceRepository(db,clock)};
}
test('strict client input rejects forged recipient, role, type and arbitrary push payload',()=>{
  assert.throws(()=>parseNotifications('list',{role:'student',uid:student}));
  assert.throws(()=>parseNotifications('read',{role:'student',id:'../private'}));
  assert.throws(()=>parseNotifications('preferences',{role:'student',remindersEnabled:true}));
  assert.throws(()=>parsePushDevice({action:'register',token,language:'vi',uid:teacher}));
  assert.throws(()=>parsePushDevice({action:'register',token,language:'other'}));
});
test('own inbox, mark read, and current round only; no sensitive data exposed',async()=>{
  const {run,add,docs}=fixture();
  const roundId='a'.repeat(32),expiresAt=new Date(when+60000);
  docs.set(base+'/attendance_rounds/'+roundId,{lessonId,state:'open',expiresAt,secret:'secret'});
  await add('attendance_open',student,'student',{roundId,expiresAt});
  const a=await run(student,schoolId,'list',{role:'student'});
  assert.equal(a.unread,1);assert.equal(a.items[0].canScan,true);
  assert.equal(a.items[0].roundId,undefined);assert.equal(a.items[0].secret,undefined);
  assert.equal((await run('outsider',schoolId,'list',{role:'student'})).unread,0);
  await assert.rejects(run('outsider',schoolId,'read',{role:'student',id:a.items[0].id}),e=>e.code==='NOTIFICATION_NOT_FOUND');
  await run(student,schoolId,'read',{role:'student',id:a.items[0].id});
  docs.set(base+'/attendance_rounds/'+roundId,{lessonId,state:'closed',expiresAt});
  const b=await run(student,schoolId,'list',{role:'student'});
  assert.equal(b.unread,0);assert.equal(b.items[0].canScan,false);
  docs.delete('users/'+student+'/memberships/student__'+schoolId);
  await assert.rejects(run(student,schoolId,'list',{role:'student'}),e=>e.code==='MEMBERSHIP_REQUIRED');
});
test('reminder defaults off, school policy overrides, deduplicated, does not open QR',async()=>{
  const {db,events,run,docs}=fixture();
  assert.equal(reminderDue(lesson,when),true);
  assert.equal(reminderDue(lesson,when+11*60000),false);
  assert.equal(await createReminder(db,schoolId,lessonId,clock),false);
  await run(teacher,schoolId,'preferences',{role:'lecturer',remindersEnabled:true});
  docs.set(base+'/api_config/notifications',{remindersEnabled:false});
  assert.equal(await createReminder(db,schoolId,lessonId,clock),false);
  docs.set(base+'/api_config/notifications',{remindersEnabled:true});
  assert.equal(await createReminder(db,schoolId,lessonId,clock),true);
  assert.equal(await createReminder(db,schoolId,lessonId,clock),false);
  assert.equal(events().length,1);assert.equal(events()[0][1].type,'lesson_reminder');
  assert.equal([...docs.keys()].some(p=>p.includes('/attendance_rounds/')),false);
  await run(teacher,schoolId,'preferences',{role:'lecturer',remindersEnabled:false});
  assert.equal((await run(teacher,schoolId,'list',{role:'lecturer'})).remindersEnabled,false);
});
test('FCM token ownership moves on account switch; another user cannot remove it',async()=>{
  const {device,docs}=fixture();
  await device(student,{action:'register',token,language:'vi'});
  await device(teacher,{action:'register',token,language:'en'});
  await device(student,{action:'remove',token});
  const rows=()=>[...docs.entries()].filter(([p])=>p.startsWith('push_devices/'));
  assert.equal(rows().length,1);assert.equal(rows()[0][1].uid,teacher);
  await device(teacher,{action:'remove',token});
  assert.equal(rows().length,0);
});
test('FCM only sends generic payload and does not resend a claimed event',async()=>{
  const {db,device,add,events,ref}=fixture();
  await device(student,{action:'register',token,language:'vi'});
  await add('leave_approved',student,'student');
  const target=ref(events()[0][0]),sent=[];
  await deliverNotification(db,async m=>sent.push(m),target,{now:clock});
  await deliverNotification(db,async m=>sent.push(m),target,{now:clock});
  assert.equal(sent.length,1);assert.deepEqual(sent[0].data,{type:'qr_inbox'});
  assert.equal(JSON.stringify(sent[0]).includes('Course'),false);
  assert.equal(JSON.stringify(sent[0]).includes(schoolId),false);
  assert.equal(pushMessage('en',token,'a'.repeat(64)).notification.title,'QR Attendly');
});
test('revoked membership blocks FCM; invalid token is cleaned up without removing inbox',async()=>{
  const {db,device,add,docs,events,ref}=fixture();
  await device(student,{action:'register',token,language:'vi'});
  await add('leave_approved',student,'student');
  docs.delete('users/'+student+'/memberships/student__'+schoolId);
  let sent=0;
  const target=ref(events()[0][0]);
  await deliverNotification(db,async()=>sent++,target,{now:clock});
  assert.equal(sent,0);
  docs.set(...member(student,'student'));
  await deliverNotification(db,async()=>{throw Object.assign(Error('invalid'),{code:'messaging/registration-token-not-registered'});},target,{now:clock});
  assert.equal([...docs.keys()].some(p=>p.startsWith('push_devices/')),false);
  assert.equal(events().length,1);
});
test('notification REST uses verified identity, role and tenant; token endpoint is self only',async()=>{
  const calls=[];
  const handler=createApiHandler({verifyToken:async t=>({uid:t,email_verified:t!=='unverified'}),
    repository:{school:async()=>({status:'active'}),membership:async(uid,id,role)=>
      uid===student&&id===schoolId&&role==='student'?{schoolId:id,role,status:'active'}:null,
      notifications:async(...args)=>{calls.push(args);return {schoolId};},
      pushDevice:async(...args)=>{calls.push(args);return {registered:true};}}});
  async function send(uid,path,body){
    const out={};await handler({method:'POST',path,body,get:()=>uid?'Bearer '+uid:''},
      {set(){},status(n){out.status=n;return this;},json(v){out.body=v;}});
    return out;
  }
  const path='/v1/schools/'+schoolId+'/notifications/list';
  assert.equal((await send(student,path,{role:'lecturer'})).status,403);
  assert.equal((await send(student,path.replace(schoolId,'school-b'),{role:'student'})).status,403);
  assert.equal((await send('unverified',path,{role:'student'})).status,403);
  assert.equal((await send(student,path,{role:'student',uid:teacher})).status,400);
  assert.equal((await send(student,path,{role:'student'})).status,200);
  assert.equal((await send(student,'/v1/me/push-device',{action:'register',token,language:'vi'})).status,200);
  assert.equal(calls.length,2);assert.equal(calls[1][0],student);
  const hide=path.replace('/list','/hide'),bulk=path.replace('/list','/hide-read');
  const id='a'.repeat(64);
  assert.equal((await send(student,hide,{role:'student',id,uid:teacher})).status,400);
  assert.equal((await send(student,bulk,{role:'lecturer'})).status,403);
  assert.equal((await send(student,hide,{role:'student',id})).status,200);
  assert.equal(calls.at(-1)[0],student);
  assert.equal(calls.at(-1)[2],'hide');
  assert.equal((await send(student,bulk,{role:'student'})).status,200);
  assert.equal(calls.at(-1)[2],'hide-read');
});

test('personal soft delete, no hidden push, safe undo and no cross-role or cross-user changes',async()=>{
  const {db,device,add,docs,events,ref,run}=fixture();
  docs.set(...member(student,'lecturer'));
  await device(student,{action:'register',token,language:'vi'});
  await add('leave_approved',student,'student');
  await add('leave_submitted',student,'lecturer');
  await add('leave_approved','outsider','student');
  const scope={role:'student'};
  const original=(await run(student,schoolId,'list',scope)).items[0];
  const path=events().find(([p])=>p.includes('student__'+student+'/'))[0];
  const snapshot={...docs.get(path)};
  const out=await run(student,schoolId,'hide',{...scope,id:original.id});
  assert.equal(out.count,1);
  assert.equal((await run(student,schoolId,'list',scope)).unread,0);
  assert.equal((await run(student,schoolId,'list',scope)).items.length,0);
  assert.equal(docs.get(path).createdAt,undefined);
  assert.equal(docs.get(path).hidden.createdAt,snapshot.createdAt);
  assert.equal(docs.get(path).hidden.readAt,null);
  assert.equal(docs.get(path).lessonTitle,snapshot.lessonTitle);
  assert.equal(events().length,3);
  let sent=0;
  await deliverNotification(db,async()=>sent++,ref(path),{now:clock});
  assert.equal(sent,0);
  const receipt={...scope,ids:out.ids,operationId:out.operationId};
  assert.equal((await run('outsider',schoolId,'restore',receipt)).count,0);
  assert.equal((await run(student,schoolId,'restore',{...receipt,role:'lecturer'})).count,0);
  await assert.rejects(run(student,'school-b','restore',receipt),e=>e.code==='MEMBERSHIP_REQUIRED');
  await assert.rejects(run('outsider',schoolId,'hide',{...scope,id:original.id}),e=>e.code==='NOTIFICATION_NOT_FOUND');
  await assert.rejects(run(student,schoolId,'read',{...scope,id:original.id}),e=>e.code==='NOTIFICATION_NOT_FOUND');
  assert.equal((await run(student,schoolId,'restore',receipt)).count,1);
  assert.deepEqual(docs.get(path),snapshot);
  assert.equal((await run(student,schoolId,'list',scope)).unread,1);
  await run(student,schoolId,'read',{...scope,id:original.id});
  const second=await run(student,schoolId,'hide',{...scope,id:original.id});
  assert.equal((await run(student,schoolId,'restore',receipt)).count,0);
  assert.equal((await run(student,schoolId,'restore',{...scope,ids:second.ids,operationId:second.operationId})).count,1);
  assert.equal((await run(student,schoolId,'list',scope)).items[0].read,true);
  assert.equal((await run(student,schoolId,'list',{role:'lecturer'})).unread,1);
  assert.equal((await run('outsider',schoolId,'list',scope)).unread,1);
});
test('bulk actions affect whole own inbox, limit 200, hide read only and undo a batch',async()=>{
  const {add,run,events}=fixture(),scope={role:'student'};
  await add('leave_submitted',teacher,'lecturer');
  for(let i=0;i<205;i++)await add('leave_approved',student,'student',{
    eventKey:'bulk:'+i,createdAt:new Date(when+i)});
  const first=(await run(student,schoolId,'list',scope)).items[0];
  await run(student,schoolId,'read',{...scope,id:first.id});
  const single=await run(student,schoolId,'hide-read',scope);
  assert.equal(single.count,1);
  assert.equal(single.hasMore,false);
  assert.equal((await run(student,schoolId,'list',scope)).unread,50);
  assert.equal((await run(student,schoolId,'restore',{...scope,ids:single.ids,operationId:single.operationId})).count,1);
  const batch=await run(student,schoolId,'read-all',scope);
  assert.equal(batch.count,200);assert.equal(batch.hasMore,true);
  const rest=await run(student,schoolId,'read-all',scope);
  assert.equal(rest.count,4);assert.equal(rest.hasMore,false);
  const deleted=await run(student,schoolId,'hide-read',scope);
  assert.equal(deleted.count,200);assert.equal(deleted.hasMore,true);
  assert.equal((await run(student,schoolId,'list',scope)).items.length,5);
  const last=await run(student,schoolId,'hide-read',scope);
  assert.equal(last.count,5);assert.equal(last.hasMore,false);
  assert.equal((await run(student,schoolId,'list',scope)).items.length,0);
  assert.equal(events().length,206);
  assert.equal((await run(student,schoolId,'read-all',scope)).count,0);
  assert.equal((await run(student,schoolId,'hide-read',scope)).count,0);
  assert.equal((await run(student,schoolId,'restore',{...scope,ids:deleted.ids,operationId:deleted.operationId})).count,200);
  const restored=await run(student,schoolId,'list',scope);
  assert.equal(restored.unread,0);assert.equal(restored.items.length,50);assert.equal(restored.truncated,true);
  assert.equal((await run(teacher,schoolId,'list',{role:'lecturer'})).unread,1);
});
test('hidden teaching reminder stays deduplicated and malformed mutation inputs are rejected',async()=>{
  const {db,run,events}=fixture(),scope={role:'lecturer'};
  await run(teacher,schoolId,'preferences',{...scope,remindersEnabled:true});
  assert.equal(await createReminder(db,schoolId,lessonId,clock),true);
  const id=(await run(teacher,schoolId,'list',scope)).items[0].id;
  const removed=await run(teacher,schoolId,'hide',{...scope,id});
  assert.equal(await createReminder(db,schoolId,lessonId,clock),false);
  assert.equal(events().length,1);
  assert.equal((await run(teacher,schoolId,'list',scope)).items.length,0);
  assert.throws(()=>parseNotifications('restore',{...scope,ids:[id,id],operationId:removed.operationId}));
  assert.throws(()=>parseNotifications('restore',{...scope,ids:[id],operationId:'wrong'}));
  assert.throws(()=>parseNotifications('restore',{...scope,ids:[],operationId:removed.operationId}));
  assert.throws(()=>parseNotifications('hide',{...scope,id,uid:student}));
  assert.throws(()=>parseNotifications('read-all',{...scope,schoolId}));
  assert.deepEqual(parseNotifications('restore',{...scope,ids:[id],operationId:removed.operationId}),
    {...scope,ids:[id],operationId:removed.operationId});
});
