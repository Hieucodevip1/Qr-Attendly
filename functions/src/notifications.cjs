'use strict';
const {createHash,randomBytes}=require('node:crypto');
const {AttendanceError,millis,active}=require('./attendance.cjs');
const roles=['student','lecturer'];
const kinds=['attendance_open','leave_submitted','leave_approved','leave_rejected','lesson_reminder'];
const uidPattern=/^[A-Za-z0-9_-]{1,128}$/;
const idPattern=/^[a-f0-9]{64}$/;
const operationPattern=/^[a-f0-9]{32}$/;
const bulkLimit=200;
const lessonPattern=/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/;
const invalid=()=>{throw new AttendanceError(400,'INVALID_NOTIFICATION','Invalid notification request.');};
const denied=()=>{throw new AttendanceError(403,'MEMBERSHIP_REQUIRED','Active school membership required.');};
const hash=value=>createHash('sha256').update(value).digest('hex');
const memberRef=(db,uid,schoolId,role)=>db.collection('users').doc(uid).collection('memberships').doc(role+'__'+schoolId);
const schoolRef=(db,id)=>db.collection('schools').doc(id);
const inbox=(school,uid,role)=>school.collection('notification_inboxes').doc(role+'__'+uid).collection('items');
const pref=(school,uid)=>school.collection('notification_preferences').doc(uid);
const policy=school=>school.collection('api_config').doc('notifications');
const isMember=(snap,schoolId,role)=>{
  const d=snap.data();
  return d?.schoolId===schoolId&&d.role===role&&d.status==='active';
};
const isSchool=snap=>snap.exists&&(snap.data()?.status==null||snap.data().status==='active');
const enabled=snap=>snap.data()?.remindersEnabled!==false;
const reminderOn=snap=>snap.data()?.remindersEnabled===true;
const iso=value=>new Date(millis(value)).toISOString();

function parseNotifications(action,body){
  if(!body||typeof body!=='object'||Array.isArray(body)||!roles.includes(body.role))invalid();
  const allowed={list:['role'],read:['role','id'],hide:['role','id'],
    'read-all':['role'],'hide-read':['role'],restore:['role','ids','operationId'],
    preferences:['role','remindersEnabled']}[action];
  if(!allowed||Object.keys(body).some(k=>!allowed.includes(k)))invalid();
  if(['read','hide'].includes(action)&&(typeof body.id!=='string'||!idPattern.test(body.id)))invalid();
  if(action==='restore'&&(
    typeof body.operationId!=='string'||!operationPattern.test(body.operationId)||
    !Array.isArray(body.ids)||body.ids.length<1||body.ids.length>bulkLimit||
    body.ids.some(id=>typeof id!=='string'||!idPattern.test(id))||
    new Set(body.ids).size!==body.ids.length))invalid();
  if(action==='preferences'&&(body.role!=='lecturer'||typeof body.remindersEnabled!=='boolean'))invalid();
  return body;
}
function parsePushDevice(body){
  if(!body||typeof body!=='object'||Array.isArray(body)||
    !['register','remove'].includes(body.action)||
    typeof body.token!=='string'||body.token.length<20||body.token.length>4096||!/^\S+$/.test(body.token)||
    Object.keys(body).some(k=>!['action','token','language'].includes(k))||
    (body.action==='register'&&!['vi','en'].includes(body.language))||
    (body.action==='remove'&&body.language!=null))invalid();
  return body;
}

// All events are created by trusted business transactions, never client payloads.
function eventRef(school,uid,role,eventKey){
  return inbox(school,uid,role).doc(hash(eventKey));
}
function writeNotification(tx,school,{schoolId,uid,role,eventKey,type,lessonId,lessonTitle,createdAt,roundId,expiresAt}){
  if(typeof uid!=='string'||!uidPattern.test(uid)||!roles.includes(role)||!kinds.includes(type)||!lessonPattern.test(lessonId))return;
  tx.create(eventRef(school,uid,role,eventKey),{
    schoolId,uid,role,type,lessonId,lessonTitle:String(lessonTitle||'').slice(0,180),
    createdAt,readAt:null,...(roundId?{roundId}:{}),...(expiresAt?{expiresAt}:{}),
  });
}
async function activeRecipients(tx,db,schoolId,uids,role){
  // Canonical rosters are bounded at 120. No notification to an inactive member.
  const candidates=[...new Set((Array.isArray(uids)?uids:[]).filter(u=>typeof u==='string'&&uidPattern.test(u)))].slice(0,120);
  const docs=await Promise.all(candidates.map(uid=>tx.get(memberRef(db,uid,schoolId,role))));
  return candidates.filter((_,i)=>isMember(docs[i],schoolId,role));
}
function matches(d,uid,schoolId,role){
  return d?.uid===uid&&d.schoolId===schoolId&&d.role===role&&!d.hidden&&kinds.includes(d.type)&&
    typeof d.lessonId==='string'&&lessonPattern.test(d.lessonId)&&Number.isFinite(millis(d.createdAt));
}
// Preserve the deterministic event document and all business data. Moving
// only the inbox sort/read timestamps into hidden removes it from the
// existing indexed queries (also works for records created before this feature).
function hideNotice(tx,ref,data,operationId,stamp){
  const {createdAt,readAt,...original}=data;
  tx.set(ref,{...original,hidden:{createdAt,readAt:readAt??null,deletedAt:stamp,operationId}});
}
function restorable(data,uid,schoolId,role,operationId){
  if(!data?.hidden||data.hidden.operationId!==operationId)return false;
  const {hidden,...original}=data;
  return matches({...original,createdAt:hidden.createdAt},uid,schoolId,role);
}
function reminderDue(lesson,now){
  const start=millis(lesson?.startAt),end=millis(lesson?.endAt);
  return Number.isFinite(start)&&Number.isFinite(end)&&now>=start&&now-start<=10*60_000&&now<end;
}
async function createReminder(db,schoolId,lessonId,now=()=>new Date(),expectedUid){
  if(!lessonPattern.test(lessonId))return false;
  const school=schoolRef(db,schoolId);
  return db.runTransaction(async tx=>{
    const [s,l,p,lock]=await Promise.all([tx.get(school),
      tx.get(school.collection('timetable_sessions').doc(lessonId)),tx.get(policy(school)),
      tx.get(school.collection('attendance_locks').doc(lessonId))]);
    const lesson=l.data(),stamp=now(),uid=lesson?.lecturerUid;
    if(!isSchool(s)||!enabled(p)||lesson?.schoolId!==schoolId||!uidPattern.test(uid||'')||
      (expectedUid&&uid!==expectedUid)||!reminderDue(lesson,stamp.getTime())||lock.exists)return false;
    const key='reminder:'+lessonId+':'+millis(lesson.startAt);
    const [m,personal,existing]=await Promise.all([tx.get(memberRef(db,uid,schoolId,'lecturer')),
      tx.get(pref(school,uid)),tx.get(eventRef(school,uid,'lecturer',key))]);
    if(!isMember(m,schoolId,'lecturer')||!reminderOn(personal)||existing.exists)return false;
    writeNotification(tx,school,{schoolId,uid,role:'lecturer',eventKey:key,type:'lesson_reminder',
      lessonId,lessonTitle:lesson.title,createdAt:stamp});
    return true;
  });
}
// Scheduler is bounded. Window overlaps successive runs; deterministic event keys deduplicate.
async function runReminders(db,now=()=>new Date()){
  const stamp=now();
  let cursor,processed=0,created=0;
  for(let page=0;page<5;page++){
    let q=db.collectionGroup('timetable_sessions').where('startAt','>=',new Date(stamp.getTime()-10*60_000))
      .where('startAt','<=',stamp).orderBy('startAt').limit(200);
    if(cursor)q=q.startAfter(cursor);
    const docs=(await q.get()).docs;
    for(let i=0;i<docs.length;i+=10){
      const results=await Promise.all(docs.slice(i,i+10).map(doc=>{
        const parts=doc.ref.path.split('/');
        if(parts.length!==4||parts[0]!=='schools'||parts[2]!=='timetable_sessions')return false;
        return createReminder(db,parts[1],doc.id,now);
      }));
      created+=results.filter(Boolean).length;
    }
    processed+=docs.length;
    if(docs.length<200)return {processed,created,truncated:false};
    cursor=docs.at(-1);
  }
  return {processed,created,truncated:true};
}

function createNotificationRepository(db,now=()=>new Date(),{local=false}={}){
  return async(uid,schoolId,action,data)=>{
    const school=schoolRef(db,schoolId),role=data.role,items=inbox(school,uid,role);
    const check=async tx=>{
      const [s,m]=await Promise.all([tx.get(school),tx.get(memberRef(db,uid,schoolId,role))]);
      if(!isSchool(s)||!isMember(m,schoolId,role))denied();
    };
    if(action==='list'&&local&&role==='lecturer'){
      // Emulator has no automatic scheduler. Materialize due reminders when
      // the lecturer refreshes the inbox; same policy and deterministic ID.
      const allow=await db.runTransaction(async tx=>{
        await check(tx);
        return enabled(await tx.get(policy(school)))&&reminderOn(await tx.get(pref(school,uid)));
      });
      if(allow){
        const stamp=now(),projection=school.collection('schedule_views').doc(uid)
          .collection('roles').doc(role).collection('sessions');
        const rows=(await projection.where('startAt','>=',new Date(stamp.getTime()-10*60_000))
          .where('startAt','<=',stamp).orderBy('startAt').limit(50).get()).docs;
        for(const row of rows)await createReminder(db,schoolId,row.id,now,uid);
      }
    }
    return db.runTransaction(async tx=>{
      await check(tx);
      const p=await tx.get(policy(school)),personal=role==='lecturer'?await tx.get(pref(school,uid)):null;
      const settings={schoolRemindersEnabled:enabled(p),remindersEnabled:personal?reminderOn(personal):false};
      if(action==='preferences'){
        tx.set(pref(school,uid),{remindersEnabled:data.remindersEnabled,updatedAt:now()},{merge:true});
        return {schoolId,role,...settings,remindersEnabled:data.remindersEnabled};
      }
      if(action==='read'){
        const ref=items.doc(data.id),doc=await tx.get(ref),d=doc.data();
        if(!matches(d,uid,schoolId,role))throw new AttendanceError(404,'NOTIFICATION_NOT_FOUND','Notification not found.');
        if(!d.readAt)tx.update(ref,{readAt:now()});
        return {schoolId,role,id:data.id,read:true};
      }
      if(action==='hide'){
        const ref=items.doc(data.id),d=(await tx.get(ref)).data();
        if(!matches(d,uid,schoolId,role))throw new AttendanceError(404,'NOTIFICATION_NOT_FOUND','Notification not found.');
        const operationId=randomBytes(16).toString('hex');
        hideNotice(tx,ref,d,operationId,now());
        return {schoolId,role,count:1,hasMore:false,operationId,ids:[data.id]};
      }
      if(action==='read-all'||action==='hide-read'){
        // Indexed, bounded bulk changes across the entire personal inbox,
        // not just the 50 rows returned by list. Hidden docs omit readAt.
        const query=action==='read-all'?items.where('readAt','==',null):
          items.where('readAt','>=',new Date(1)).orderBy('readAt','desc');
        const docs=(await tx.get(query.limit(bulkLimit+1))).docs;
        const selected=docs.slice(0,bulkLimit).filter(doc=>matches(doc.data(),uid,schoolId,role)&&
          (action==='read-all'?doc.data().readAt==null:Number.isFinite(millis(doc.data().readAt))));
        const stamp=now(),hasMore=docs.length>bulkLimit;
        if(action==='read-all'){
          for(const doc of selected)tx.update(doc.ref,{readAt:stamp});
          return {schoolId,role,count:selected.length,hasMore};
        }
        const operationId=randomBytes(16).toString('hex');
        for(const doc of selected)hideNotice(tx,doc.ref,doc.data(),operationId,stamp);
        return {schoolId,role,count:selected.length,hasMore,operationId,ids:selected.map(doc=>doc.id)};
      }
      if(action==='restore'){
        // An old undo cannot restore a newer deletion on another device.
        const docs=await Promise.all(data.ids.map(id=>tx.get(items.doc(id))));
        const selected=docs.filter(doc=>restorable(doc.data(),uid,schoolId,role,data.operationId));
        for(const doc of selected){
          const {hidden,...original}=doc.data();
          tx.set(doc.ref,{...original,createdAt:hidden.createdAt,readAt:hidden.readAt??null});
        }
        return {schoolId,role,count:selected.length,hasMore:false};
      }
      const rows=(await tx.get(items.orderBy('createdAt','desc').limit(51))).docs;
      const instant=now().getTime();
      const result=await Promise.all(rows.slice(0,50).filter(doc=>matches(doc.data(),uid,schoolId,role)).map(async doc=>{
        const d=doc.data();
        let canScan=false;
        if(d.type==='attendance_open'&&role==='student'&&typeof d.roundId==='string'&&/^[a-f0-9]{32}$/.test(d.roundId)&&millis(d.expiresAt)>instant){
          const roundRef=school.collection('attendance_rounds').doc(d.roundId);
          const round=(await tx.get(roundRef)).data();
          if(round?.lessonId===d.lessonId&&active(round,instant)){
            const receipt=await tx.get(roundRef.collection('records').doc(uid));
            canScan=!receipt.exists;
          }
        }
        return {id:doc.id,type:d.type,lessonId:d.lessonId,lessonTitle:d.lessonTitle,
          createdAt:iso(d.createdAt),read:d.readAt!=null,canScan,
          ...(Number.isFinite(millis(d.expiresAt))?{expiresAt:iso(d.expiresAt)}:{})};
      }));
      return {schoolId,role,...settings,items:result,unread:result.filter(d=>!d.read).length,truncated:rows.length>50};
    });
  };
}
function createPushDeviceRepository(db,now=()=>new Date()){
  return async(uid,data)=>{
    const collection=db.collection('push_devices'),ref=collection.doc(hash(data.token));
    return db.runTransaction(async tx=>{
      const current=await tx.get(ref);
      if(data.action==='remove'){
        if(current.data()?.uid===uid)tx.delete(ref);
      }else{
        // Limit old tokens per account; the token hash is globally unique
        // so registering the same installation for a new account moves it.
        const own=(await tx.get(collection.where('uid','==',uid).limit(21))).docs;
        const others=own.filter(d=>d.id!==ref.id).sort((a,b)=>millis(a.data().updatedAt)-millis(b.data().updatedAt));
        for(const old of others.slice(0,Math.max(0,others.length-9)))tx.delete(old.ref);
        const stamp=now();
        tx.set(ref,{uid,token:data.token,language:data.language,updatedAt:stamp,expiresAt:new Date(stamp.getTime()+45*86400000)});
      }
      return {registered:data.action==='register'};
    });
  };
}

// No course, student, leave reason, QR, location, or school data in OS payloads.
// The authenticated inbox is the source of truth. FCM is best-effort only.
function pushMessage(language,token,id){
  return {token,notification:language==='vi'?{title:'QR Attendly',body:'Bạn có thông báo mới. Mở ứng dụng để xem.'}:
    {title:'QR Attendly',body:'You have a new notification. Open the app to view it.'},
    data:{type:'qr_inbox'},android:{ttl:120000,notification:{tag:id}},
    apns:{headers:{'apns-expiration':String(Math.floor(Date.now()/1000)+120),'apns-collapse-id':id}}};
}
async function deliverNotification(db,send,ref,{now=()=>new Date()}={}){
  const parts=ref.path.split('/');
  if(parts.length!==6||parts[0]!=='schools'||parts[2]!=='notification_inboxes'||parts[4]!=='items')return;
  const schoolId=parts[1],school=schoolRef(db,schoolId);
  const claim=await db.runTransaction(async tx=>{
    const d=(await tx.get(ref)).data(),stamp=now();
    if(!d||!uidPattern.test(d.uid||'')||!roles.includes(d.role)||!matches(d,d.uid,schoolId,d.role)||
      parts[3]!==d.role+'__'+d.uid||d.pushAttemptedAt||stamp.getTime()-millis(d.createdAt)>10*60_000)return null;
    const [s,m,l]=await Promise.all([tx.get(school),tx.get(memberRef(db,d.uid,schoolId,d.role)),
      tx.get(school.collection('timetable_sessions').doc(d.lessonId))]);
    const lesson=l.data();
    if(!isSchool(s)||!isMember(m,schoolId,d.role)||lesson?.schoolId!==schoolId||
      (d.role==='lecturer'?lesson.lecturerUid!==d.uid:(!Array.isArray(lesson.studentUids)||!lesson.studentUids.includes(d.uid))))return null;
    if(d.type==='lesson_reminder'&&(!enabled(await tx.get(policy(school)))||
      !reminderOn(await tx.get(pref(school,d.uid)))||!reminderDue(lesson,stamp.getTime())||
      (await tx.get(school.collection('attendance_locks').doc(d.lessonId))).exists))return null;
    if(d.type==='attendance_open'){
      if(typeof d.roundId!=='string'||!/^[a-f0-9]{32}$/.test(d.roundId))return null;
      const round=(await tx.get(school.collection('attendance_rounds').doc(d.roundId))).data();
      if(round?.lessonId!==d.lessonId||!active(round,stamp.getTime()))return null;
    }
    const tokens=(await tx.get(db.collection('push_devices').where('uid','==',d.uid).limit(11))).docs
      .filter(v=>typeof v.data().token==='string'&&millis(v.data().expiresAt)>stamp.getTime());
    // Claim before network delivery. A failed push never rolls back the
    // attendance/leave operation or deletes the durable inbox item.
    tx.update(ref,{pushAttemptedAt:stamp});
    return {uid:d.uid,tokens};
  });
  if(!claim)return;
  await Promise.all(claim.tokens.map(async doc=>{
    const row=doc.data();
    try{
      // Recheck the token owner just before delivery (account switch).
      const [deviceSnap,eventSnap]=await Promise.all([doc.ref.get(),ref.get()]);
      const latest=deviceSnap.data();
      if(latest?.uid!==claim.uid||latest.token!==row.token||eventSnap.data()?.hidden)return;
      await send(pushMessage(row.language,row.token,ref.id));
    }catch(e){
      if(['messaging/registration-token-not-registered','messaging/invalid-registration-token'].includes(e?.code)){
        await db.runTransaction(async tx=>{
          const latest=(await tx.get(doc.ref)).data();
          if(latest?.uid===claim.uid&&latest.token===row.token)tx.delete(doc.ref);
        });
      }
    }
  }));
}
module.exports={parseNotifications,parsePushDevice,writeNotification,activeRecipients,createReminder,runReminders,
  createNotificationRepository,createPushDeviceRepository,deliverNotification,pushMessage,reminderDue};
