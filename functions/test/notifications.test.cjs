'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {parseNotifications,parsePushDevice,writeNotification,createReminder,createNotificationRepository,
  createPushDeviceRepository,deliverNotification,pushMessage,reminderDue,createDueReminders,scheduleDue,reminderScope,runReminders}=require('../src/notifications.cjs');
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
  function query(path,filters=[],sort=null,size=Infinity,group=false){
    return {...ref(path),kind:'query',filters,sort,size,group,
      where:(key,op,v)=>query(path,[...filters,[key,op,v]],sort,size,group),
      orderBy:(key,dir='asc')=>query(path,filters,[key,dir],size,group),
      limit:n=>query(path,filters,sort,n,group),get:async()=>get(query(path,filters,sort,size,group))};
  }
  function snap(path){return {id:path.split('/').at(-1),ref:ref(path),exists:docs.has(path),data:()=>docs.get(path)};}
  function get(r){
    if(r.kind!=='query')return snap(r.path);
    let rows=[...docs.keys()].filter(p=>r.group?p.split('/').at(-2)===r.path:p.startsWith(r.path+'/')&&p.split('/').length===r.path.split('/').length+1)
      .map(snap).filter(d=>r.filters.every(([k,op,v])=>op==='=='?d.data()[k]===v:d.data()[k]!=null&&(op==='>='?d.data()[k]>=v:d.data()[k]<=v)));
    if(r.sort){const [k,dir]=r.sort;rows=rows.filter(d=>d.data()[k]!==undefined);rows.sort((a,b)=>(a.data()[k]-b.data()[k])*(dir==='desc'?-1:1));}
    return {docs:rows.slice(0,r.size)};
  }
  const transactionOptions=[];
  const db={collection:query,collectionGroup:n=>query(n,[],null,Infinity,true),runTransaction:async(fn,options)=>{
    transactionOptions.push(options);
    const changes=[];
    const result=await fn({get:async r=>get(r),
      create:(r,d)=>{assert.equal(docs.has(r.path),false);changes.push(()=>docs.set(r.path,d));},
      set:(r,d,opts)=>changes.push(()=>docs.set(r.path,opts?.merge?{...docs.get(r.path),...d}:d)),
      update:(r,d)=>changes.push(()=>docs.set(r.path,{...docs.get(r.path),...d})),
      delete:r=>changes.push(()=>docs.delete(r.path)),
    });
    if(options?.readOnly)assert.equal(changes.length,0,'read-only transaction attempted a write');
    changes.forEach(fn=>fn());return result;
  }};
  const events=()=>[...docs.entries()].filter(([p])=>p.includes('/notification_inboxes/'));
  const add=async(type,uid,role,extra={})=>db.runTransaction(async tx=>writeNotification(tx,ref(base),
    {schoolId,uid,role,eventKey:type+':'+uid,type,lessonId,lessonTitle:'Course',createdAt:clock(),...extra}));
  return {db,docs,ref,events,add,transactionOptions,run:createNotificationRepository(db,clock),device:createPushDeviceRepository(db,clock)};
}
test('strict client input rejects forged recipient, role, type and arbitrary push payload',()=>{
  assert.throws(()=>parseNotifications('list',{role:'student',uid:student}));
  assert.throws(()=>parseNotifications('read',{role:'student',id:'../private'}));
  assert.deepEqual(parseNotifications('preferences',{role:'student',remindersEnabled:true}),{role:'student',remindersEnabled:true});
  assert.throws(()=>parseNotifications('preferences',{role:'student',openReminderEnabled:true}));
  assert.throws(()=>parseNotifications('preferences',{role:'lecturer',reminderMinutes:7}));
  assert.throws(()=>parseNotifications('preferences',{role:'student'}));
  assert.throws(()=>parseNotifications('lesson-settings',{role:'student',lessonId:'../wrong'}));
  assert.throws(()=>parseNotifications('lesson-settings',{role:'student',lessonId,enabled:true,classKey:'forged'}));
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
  const settings=path.replace('/list','/lesson-settings');
  assert.equal((await send(student,settings,{role:'student',lessonId,enabled:false})).status,200);
  assert.equal(calls.at(-1)[2],'lesson-settings');
  assert.equal((await send(student,settings,{role:'lecturer',lessonId,enabled:true})).status,403);
  assert.equal((await send(student,settings,{role:'student',lessonId,uid:teacher})).status,400);
  assert.equal((await send(student,path.replace('/list','/preferences'),{role:'student',reminderMinutes:30})).status,200);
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

const upcoming={...lesson,academicYear:'2026-2027',semester:'HK1',courseCode:'CS101',sectionCode:'CS101-01',
  startAt:new Date(when+9*60000),endAt:new Date(when+69*60000)};
const lessonPath=id=>base+'/timetable_sessions/'+id;
test('role scoped preferences preserve legacy lecturer setting, default off for students and partial updates',async()=>{
  const {docs,run}=fixture();
  docs.set(...member(teacher,'student'));
  docs.set(base+'/notification_preferences/'+teacher,{remindersEnabled:true});
  const lecturer=await run(teacher,schoolId,'list',{role:'lecturer'});
  assert.equal(lecturer.remindersEnabled,true);
  assert.equal(lecturer.openReminderEnabled,true);
  assert.equal((await run(teacher,schoolId,'list',{role:'student'})).remindersEnabled,false);
  await run(teacher,schoolId,'preferences',{role:'lecturer',reminderMinutes:15,openReminderEnabled:false});
  await run(teacher,schoolId,'preferences',{role:'student',remindersEnabled:true,reminderMinutes:5});
  const l=await run(teacher,schoolId,'list',{role:'lecturer'});
  assert.equal(l.remindersEnabled,true);
  assert.equal(l.reminderMinutes,15);
  assert.equal(l.openReminderEnabled,false);
  assert.equal((await run(teacher,schoolId,'list',{role:'student'})).reminderMinutes,5);
  await run(teacher,schoolId,'preferences',{role:'lecturer',remindersEnabled:false});
  assert.equal((await run(teacher,schoolId,'list',{role:'lecturer'})).remindersEnabled,false);
  assert.equal((await run(teacher,schoolId,'list',{role:'student'})).remindersEnabled,true);
});
test('class setting uses canonical assigned section across occurrences, never title or another school/role',async()=>{
  const {run,docs}=fixture();
  docs.set(lessonPath(lessonId),upcoming);
  docs.set(lessonPath('same-section'),{...upcoming,title:'Renamed course'});
  docs.set(lessonPath('different-section'),{...upcoming,sectionCode:'CS101-02'});
  docs.set(lessonPath('next-year'),{...upcoming,academicYear:'2027-2028'});
  docs.set(lessonPath('old-1'),lesson);
  docs.set(lessonPath('old-2'),lesson);
  const set=(uid,role,id,enabled)=>run(uid,schoolId,'lesson-settings',{role,lessonId:id,...(enabled===undefined?{}:{enabled})});
  assert.equal((await set(student,'student',lessonId,false)).classScoped,true);
  assert.equal((await set(student,'student','same-section')).classEnabled,false);
  assert.equal((await set(student,'student','different-section')).classEnabled,true);
  assert.equal((await set(student,'student','next-year')).classEnabled,true);
  assert.equal((await set(teacher,'lecturer',lessonId)).classEnabled,true);
  await assert.rejects(set('outsider','student',lessonId,false),e=>e.code==='LESSON_NOT_FOUND');
  await assert.rejects(run(student,'school-b','lesson-settings',{role:'student',lessonId,enabled:false}),e=>e.code==='MEMBERSHIP_REQUIRED');
  assert.equal((await set(student,'student','old-1',false)).classScoped,false);
  assert.equal((await set(student,'student','old-2')).classEnabled,true);
  await run(student,schoolId,'preferences',{role:'student',remindersEnabled:true});
  await run(student,schoolId,'preferences',{role:'student',remindersEnabled:false});
  await run(student,schoolId,'preferences',{role:'student',remindersEnabled:true});
  assert.equal((await set(student,'student','same-section')).classEnabled,false);
  assert.notEqual(reminderScope(upcoming,lessonId).key,reminderScope({...upcoming,sectionCode:'CS101-02'},lessonId).key);
});
test('due reminders check master, class, lead, roster and membership; one event per role and occurrence',async()=>{
  const {db,docs,events,run}=fixture();
  docs.set(lessonPath(lessonId),{...upcoming,studentUids:[student,'revoked',student]});
  docs.set('users/revoked/memberships/student__'+schoolId,{schoolId,role:'student',status:'revoked'});
  await run(student,schoolId,'preferences',{role:'student',remindersEnabled:true});
  await run(teacher,schoolId,'preferences',{role:'lecturer',remindersEnabled:true,reminderMinutes:5});
  assert.equal(scheduleDue(upcoming,when,10),true);
  assert.equal(scheduleDue(upcoming,when,5),false);
  assert.equal(scheduleDue(upcoming,when+9*60000,10),false);
  assert.equal(await createDueReminders(db,schoolId,lessonId,clock),1);
  assert.equal(await createDueReminders(db,schoolId,lessonId,clock),0);
  assert.equal(events()[0][1].role,'student');
  assert.equal(events()[0][1].type,'schedule_reminder');
  const row=(await run(student,schoolId,'list',{role:'student'})).items[0];
  assert.equal(row.lessonStartAt,upcoming.startAt.toISOString());
  assert.equal(row.lessonSectionCode,'CS101-01');
  const later=()=>new Date(when+4*60000);
  assert.equal(await createDueReminders(db,schoolId,lessonId,later),1);
  assert.equal(events().length,2);
  // Next lesson same section is muted for student; teaching remains on.
  docs.set(lessonPath('other'),upcoming);
  await run(student,schoolId,'lesson-settings',{role:'student',lessonId,enabled:false});
  await run(teacher,schoolId,'preferences',{role:'lecturer',reminderMinutes:10});
  assert.equal(await createDueReminders(db,schoolId,'other',clock),1);
  assert.equal(events().filter(([,d])=>d.role==='student').length,1);
  docs.set(base+'/api_config/notifications',{remindersEnabled:false});
  docs.set(lessonPath('blocked'),upcoming);
  assert.equal(await createDueReminders(db,schoolId,'blocked',clock),0);
});
test('scheduler processes upcoming classes and isolated failed lessons; no QR writes',async()=>{
  const {db,docs,events,run}=fixture();
  docs.set(lessonPath(lessonId),upcoming);
  docs.set(lessonPath('broken'),upcoming);
  await run(student,schoolId,'preferences',{role:'student',remindersEnabled:true});
  const original=db.runTransaction;
  db.runTransaction=async fn=>original(tx=>fn({...tx,get:async r=>{
    if(r.path===lessonPath('broken'))throw new Error('temporary read failure');
    return tx.get(r);
  }}));
  const result=await runReminders(db,clock);
  assert.deepEqual(result,{processed:2,created:1,failed:1,truncated:false});
  assert.equal(events().length,1);
  assert.equal([...docs.keys()].some(p=>p.includes('/attendance_rounds/')),false);
});
test('switching off a class or master suppresses queued push without touching other event types',async()=>{
  const {db,docs,device,add,events,ref,run}=fixture();
  docs.set(lessonPath(lessonId),upcoming);
  await device(student,{action:'register',token,language:'vi'});
  await run(student,schoolId,'preferences',{role:'student',remindersEnabled:true});
  assert.equal(await createDueReminders(db,schoolId,lessonId,clock),1);
  const reminder=ref(events()[0][0]);
  await run(student,schoolId,'lesson-settings',{role:'student',lessonId,enabled:false});
  const sent=[];
  await deliverNotification(db,m=>sent.push(m),reminder,{now:clock});
  assert.equal(sent.length,0);
  await run(student,schoolId,'preferences',{role:'student',remindersEnabled:false});
  await add('leave_approved',student,'student');
  const leave=ref(events().find(([,d])=>d.type==='leave_approved')[0]);
  await deliverNotification(db,m=>sent.push(m),leave,{now:clock});
  assert.equal(sent.length,1);
  assert.equal(events().length,2);
});
test('lecturer can disable opening reminder independently; rescheduled or started lesson suppresses stale pre-class push',async()=>{
  const {db,docs,device,events,ref,run}=fixture();
  docs.set(lessonPath(lessonId),upcoming);
  await device(teacher,{action:'register',token,language:'en'});
  await run(teacher,schoolId,'preferences',{role:'lecturer',remindersEnabled:true,openReminderEnabled:false});
  assert.equal(await createDueReminders(db,schoolId,lessonId,clock),1);
  let sent=0;
  const target=ref(events()[0][0]);
  docs.set(lessonPath(lessonId),{...upcoming,startAt:new Date(when+8*60000)});
  await deliverNotification(db,async()=>sent++,target,{now:clock});
  assert.equal(sent,0);
  docs.set(lessonPath(lessonId),upcoming);
  await deliverNotification(db,async()=>sent++,target,{now:()=>new Date(when+9*60000)});
  assert.equal(sent,0);
  assert.equal(await createReminder(db,schoolId,lessonId,()=>new Date(when+9*60000)),false);
  await run(teacher,schoolId,'preferences',{role:'lecturer',openReminderEnabled:true});
  assert.equal(await createReminder(db,schoolId,lessonId,()=>new Date(when+9*60000)),true);
});
test('due schedule push is useful but does not expose class details and is sent at most once',async()=>{
  const {db,docs,device,events,ref,run}=fixture();
  docs.set(lessonPath(lessonId),upcoming);
  await device(student,{action:'register',token,language:'en'});
  await run(student,schoolId,'preferences',{role:'student',remindersEnabled:true});
  assert.equal(await createDueReminders(db,schoolId,lessonId,clock),1);
  const target=ref(events()[0][0]),sent=[];
  await deliverNotification(db,async message=>sent.push(message),target,{now:clock});
  await deliverNotification(db,async message=>sent.push(message),target,{now:clock});
  assert.equal(sent.length,1);
  assert.match(sent[0].notification.body,/upcoming lesson/);
  assert.equal(JSON.stringify(sent[0]).includes(upcoming.sectionCode),false);
  assert.equal(JSON.stringify(sent[0]).includes(upcoming.title),false);
});

test('device sound setting accepts only default or silent and does not leak private settings',async()=>{
  const {device,docs}=fixture();
  assert.throws(()=>parsePushDevice({action:'register',token,language:'vi',sound:'custom.mp3'}));
  assert.throws(()=>parsePushDevice({action:'remove',token,sound:'silent'}));
  assert.deepEqual(parsePushDevice({action:'register',token,language:'vi',sound:'silent'}),
    {action:'register',token,language:'vi',sound:'silent'});
  await device(student,{action:'register',token,language:'vi',sound:'silent'});
  const row=()=>[...docs.entries()].find(([path])=>path.startsWith('push_devices/'))[1];
  assert.equal(row().sound,'silent');
  await device(teacher,{action:'register',token,language:'en',sound:'default'});
  assert.equal(row().uid,teacher);
  assert.equal(row().sound,'default');
  await device(teacher,{action:'register',token,language:'en'});
  assert.equal(row().sound,undefined); // Legacy client keeps its former payload.
});
test('default and silent device payloads preserve the same alert and differ only in sound routing',async()=>{
  const {db,device,add,events,ref}=fixture();
  const silentToken=token+'-silent';
  await device(student,{action:'register',token,language:'en',sound:'default'});
  await device(student,{action:'register',token:silentToken,language:'en',sound:'silent'});
  await add('leave_approved',student,'student');
  const sent=[];
  await deliverNotification(db,async m=>sent.push(m),ref(events()[0][0]),{now:clock});
  assert.equal(sent.length,2);
  const audible=sent.find(m=>m.token===token),silent=sent.find(m=>m.token===silentToken);
  assert.deepEqual(audible.notification,silent.notification);
  assert.deepEqual(audible.data,silent.data);
  assert.equal(audible.android.notification.channelId,'qr_account_v2_default_v1');
  assert.equal(audible.android.notification.sound,'default');
  assert.equal(audible.apns.payload.aps.sound,'default');
  assert.equal(silent.android.notification.channelId,'qr_account_v2_silent_v1');
  assert.equal(silent.android.notification.defaultSound,false);
  assert.equal(silent.android.notification.sound,undefined);
  assert.equal(silent.apns.payload.aps.sound,undefined);
  const legacy=pushMessage('en',token,'a'.repeat(64));
  assert.equal(legacy.android.notification.channelId,undefined);
  assert.equal(legacy.apns.payload,undefined);
});

test('notification consent enables only an unset reminder master and preserves explicit choices',async()=>{
  const {run,docs}=fixture();
  const settings={role:'student'};
  assert.equal((await run(student,schoolId,'enable-defaults',settings)).remindersEnabled,true);
  assert.equal((await run(student,schoolId,'enable-defaults',settings)).reminderMinutes,10);
  await run(student,schoolId,'preferences',{...settings,remindersEnabled:false,reminderMinutes:15});
  const again=await run(student,schoolId,'enable-defaults',settings);
  assert.equal(again.remindersEnabled,false);
  assert.equal(again.reminderMinutes,15);
  // Lecturer migration and explicit role preference remain unchanged.
  docs.set(base+'/notification_preferences/'+teacher,{remindersEnabled:false});
  const saved=await run(teacher,schoolId,'enable-defaults',{role:'lecturer'});
  assert.equal(saved.remindersEnabled,false);
  docs.delete(base+'/notification_preferences/'+teacher);
  await run(teacher,schoolId,'preferences',{role:'lecturer',openReminderEnabled:false,reminderMinutes:30});
  const teacherInitial=await run(teacher,schoolId,'enable-defaults',{role:'lecturer'});
  assert.equal(teacherInitial.remindersEnabled,true);
  assert.equal(teacherInitial.openReminderEnabled,false);
  assert.equal(teacherInitial.reminderMinutes,30);
  docs.delete('users/'+student+'/memberships/student__'+schoolId);
  await assert.rejects(run(student,schoolId,'enable-defaults',settings),e=>e.code==='MEMBERSHIP_REQUIRED');
  assert.throws(()=>parseNotifications('enable-defaults',{role:'student',uid:teacher}));
  assert.throws(()=>parseNotifications('enable-defaults',{role:'admin'}));
  assert.deepEqual(parseNotifications('enable-defaults',settings),settings);
});

test('local default-off inbox uses one read-only snapshot; writes and account restrictions remain enforced',async()=>{
  const {db,docs,transactionOptions,add}=fixture();
  await add('attendance_open',student,'student',{expiresAt:new Date(when+60000)});
  const run=createNotificationRepository(db,clock,{local:true});
  const before=transactionOptions.length;
  const result=await run(student,schoolId,'list',{role:'student'});
  assert.equal(transactionOptions.length,before+1);
  assert.deepEqual(transactionOptions.at(-1),{readOnly:true});
  assert.equal(result.items.length,1);assert.equal(result.remindersEnabled,false);
  await run(student,schoolId,'read',{role:'student',id:result.items[0].id});
  assert.equal(transactionOptions.at(-1),undefined);
  docs.set('account_controls/'+student,{status:'suspended'});
  await assert.rejects(run(student,schoolId,'list',{role:'student'}),e=>e.code==='ACCOUNT_RESTRICTED');
});
