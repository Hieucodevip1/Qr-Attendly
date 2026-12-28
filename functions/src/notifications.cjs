'use strict';
const {createHash,randomBytes}=require('node:crypto');
const {AttendanceError,millis,active}=require('./attendance.cjs');
const {controlRef,accountOpen,assertAccountOpen}=require('./account-state.cjs');
const roles=['student','lecturer'];
const kinds=['attendance_open','leave_submitted','leave_approved','leave_rejected','lesson_reminder','schedule_reminder','lesson_cancelled','makeup_scheduled'];
const uidPattern=/^[A-Za-z0-9_-]{1,128}$/;
const idPattern=/^[a-f0-9]{64}$/;
const operationPattern=/^[a-f0-9]{32}$/;
const bulkLimit=200;
const leadOptions=[5,10,15,30];
const minute=60_000;
const lessonPattern=/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/;
const invalid=()=>{throw new AttendanceError(400,'INVALID_NOTIFICATION','Invalid notification request.');};
const denied=()=>{throw new AttendanceError(403,'MEMBERSHIP_REQUIRED','Active school membership required.');};
const hash=value=>createHash('sha256').update(value).digest('hex');
const memberRef=(db,uid,schoolId,role)=>db.collection('users').doc(uid).collection('memberships').doc(role+'__'+schoolId);
const {scopeRef:schoolRef,scopeCollection,termArchived,independentId}=require('./class-scope.cjs');
const inbox=(school,uid,role)=>school.collection('notification_inboxes').doc(role+'__'+uid).collection('items');
const pref=(school,uid)=>school.collection('notification_preferences').doc(uid);
// Keep the old lecturer preference as a read-only migration fallback. Role
// documents are nested under the exact UID, so dual-role settings never alias.
const rolePref=(school,uid,role)=>pref(school,uid).collection('roles').doc(role);
const classPref=(school,uid,role,key)=>rolePref(school,uid,role).collection('classes').doc(key);
const policy=school=>school.collection('api_config').doc('notifications');
const isMember=(snap,schoolId,role)=>{
  const d=snap.data();
  return d?.schoolId===schoolId&&d.role===role&&d.status==='active';
};
const isSchool=snap=>snap.exists&&(snap.data()?.status==null||snap.data().status==='active');
const enabled=snap=>snap.data()?.remindersEnabled!==false;
async function readSettings(tx,school,uid,role){
  const data=(await tx.get(rolePref(school,uid,role))).data()||{};
  const legacy=role==='lecturer'&&typeof data.remindersEnabled!=='boolean'
    ?(await tx.get(pref(school,uid))).data():null;
  return {
    remindersEnabled:(data.remindersEnabled??legacy?.remindersEnabled)===true,
    reminderMinutes:leadOptions.includes(data.reminderMinutes)?data.reminderMinutes:10,
    openReminderEnabled:role==='lecturer'&&data.openReminderEnabled!==false,
  };
}
// School is already the enclosing tenant. Require stable academic metadata
// rather than guessing from titles, room, roster, or lecturer. Older imports
// without these identifiers receive a per-occurrence preference.
function reminderScope(lesson,lessonId){
  const fields=['academicYear','semester','courseCode','sectionCode'];
  const stable=fields.every(key=>typeof lesson?.[key]==='string'&&lesson[key].trim().length>0&&
    lesson[key].length<=80);
  return {classScoped:stable,key:hash(JSON.stringify(stable
    ?['section',...fields.map(key=>lesson[key].trim())]:['lesson',lesson.makeupOf||lessonId]))};
}
const assigned=(lesson,uid,role,schoolId)=>lesson?.schoolId===schoolId&&
  (role==='lecturer'?lesson.lecturerUid===uid:
    Array.isArray(lesson.studentUids)&&lesson.studentUids.length<=120&&lesson.studentUids.includes(uid));
async function classEnabled(tx,school,uid,role,scope){
  return (await tx.get(classPref(school,uid,role,scope.key))).data()?.enabled!==false;
}
const iso=value=>new Date(millis(value)).toISOString();

function parseNotifications(action,body){
  if(!body||typeof body!=='object'||Array.isArray(body)||!roles.includes(body.role))invalid();
  const allowed={list:['role'],read:['role','id'],hide:['role','id'],
    'read-all':['role'],'hide-read':['role'],restore:['role','ids','operationId'],
    preferences:['role','remindersEnabled','reminderMinutes','openReminderEnabled'],
    'enable-defaults':['role'],
    'lesson-settings':['role','lessonId','enabled']}[action];
  if(!allowed||Object.keys(body).some(k=>!allowed.includes(k)))invalid();
  if(['read','hide'].includes(action)&&(typeof body.id!=='string'||!idPattern.test(body.id)))invalid();
  if(action==='restore'&&(
    typeof body.operationId!=='string'||!operationPattern.test(body.operationId)||
    !Array.isArray(body.ids)||body.ids.length<1||body.ids.length>bulkLimit||
    body.ids.some(id=>typeof id!=='string'||!idPattern.test(id))||
    new Set(body.ids).size!==body.ids.length))invalid();
  if(action==='preferences'&&(
    Object.keys(body).length<2||
    ('remindersEnabled' in body&&typeof body.remindersEnabled!=='boolean')||
    ('reminderMinutes' in body&&!leadOptions.includes(body.reminderMinutes))||
    ('openReminderEnabled' in body&&(body.role!=='lecturer'||typeof body.openReminderEnabled!=='boolean'))))invalid();
  if(action==='lesson-settings'&&(typeof body.lessonId!=='string'||!lessonPattern.test(body.lessonId)||
    ('enabled' in body&&typeof body.enabled!=='boolean')))invalid();
  return body;
}
function parsePushDevice(body){
  if(!body||typeof body!=='object'||Array.isArray(body)||
    !['register','remove'].includes(body.action)||
    typeof body.token!=='string'||body.token.length<20||body.token.length>4096||!/^\S+$/.test(body.token)||
    Object.keys(body).some(k=>!['action','token','language','sound'].includes(k))||
    (body.action==='register'&&!['vi','en'].includes(body.language))||
    (body.action==='register'&&'sound' in body&&!['default','silent'].includes(body.sound))||
    (body.action==='remove'&&('sound' in body||body.language!=null)))invalid();
  return body;
}

// All events are created by trusted business transactions, never client payloads.
function eventRef(school,uid,role,eventKey){
  return inbox(school,uid,role).doc(hash(eventKey));
}
function writeNotification(tx,school,{schoolId,uid,role,eventKey,type,lessonId,lessonTitle,createdAt,roundId,expiresAt,lessonStartAt,lessonSectionCode,lessonRoom,changeReason}){
  if(typeof uid!=='string'||!uidPattern.test(uid)||!roles.includes(role)||!kinds.includes(type)||!lessonPattern.test(lessonId))return;
  tx.create(eventRef(school,uid,role,eventKey),{
    schoolId,uid,role,type,lessonId,lessonTitle:String(lessonTitle||'').slice(0,180),
    createdAt,readAt:null,...(typeof lessonRoom==='string'?{lessonRoom:lessonRoom.slice(0,120)}:{}),
    ...(typeof changeReason==='string'?{changeReason:changeReason.slice(0,300)}:{}),...(lessonStartAt?{lessonStartAt}:{}),...(lessonSectionCode?{lessonSectionCode:String(lessonSectionCode).slice(0,80)}:{}),...(roundId?{roundId}:{}),...(expiresAt?{expiresAt}:{}),
  });
}
async function activeRecipients(tx,db,schoolId,uids,role){
  // Canonical rosters are bounded at 120. No notification to an inactive member.
  const candidates=[...new Set((Array.isArray(uids)?uids:[]).filter(u=>typeof u==='string'&&uidPattern.test(u)))].slice(0,120);
  if(!candidates.length)return [];
  // Batch point reads in the same transaction instead of issuing up to 240
  // independent RPCs when a 120-student lesson opens or changes. The Admin
  // SDK preserves the reference order, including non-existent documents.
  const refs=candidates.flatMap(uid=>[memberRef(db,uid,schoolId,role),controlRef(db,uid)]);
  const docs=await tx.getAll(...refs);
  return candidates.filter((_,i)=>isMember(docs[2*i],schoolId,role)&&accountOpen(docs[2*i+1].data()));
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
// A two-minute scheduler overlaps a four-minute due window. Never send
// a pre-class reminder after the lesson starts or long after its chosen lead.
function scheduleDue(lesson,now,minutes){
  const start=millis(lesson?.startAt),end=millis(lesson?.endAt);
  const due=start-minutes*minute;
  return leadOptions.includes(minutes)&&Number.isFinite(start)&&Number.isFinite(end)&&end>start&&
    now>=due&&now<=due+4*minute&&now<start;
}
async function createDueReminders(db,schoolId,lessonId,now=()=>new Date(),{uid:onlyUid,role:onlyRole,openOnly=false}={}){
  if(!lessonPattern.test(lessonId))return 0;
  const school=schoolRef(db,schoolId);
  return db.runTransaction(async tx=>{
    const [s,l,p]=await Promise.all([tx.get(school),
      tx.get(school.collection('timetable_sessions').doc(lessonId)),tx.get(policy(school))]);
    const lesson=l.data(),stamp=now(),instant=stamp.getTime();
    if(!isSchool(s)||termArchived(s.data(),instant)||!enabled(p)||lesson?.schoolId!==schoolId||lesson.status==='cancelled')return 0;
    const starting=reminderDue(lesson,instant);
    const upcoming=!openOnly&&leadOptions.some(minutes=>scheduleDue(lesson,instant,minutes));
    if(!starting&&!upcoming)return 0;
    if(starting&&(await tx.get(school.collection('attendance_locks').doc(lessonId))).exists)return 0;
    const candidates=[{uid:lesson.lecturerUid,role:'lecturer'}];
    if(upcoming&&Array.isArray(lesson.studentUids)&&lesson.studentUids.length<=120){
      candidates.push(...[...new Set(lesson.studentUids)].map(uid=>({uid,role:'student'})));
    }
    const scope=reminderScope(lesson,lessonId);
    const eligible=candidates.filter(({uid,role})=>typeof uid==='string'&&uidPattern.test(uid)&&
      (!onlyUid||uid===onlyUid)&&(!onlyRole||role===onlyRole)&&(!starting||role==='lecturer'));
    // Read all preferences, canonical assignments and active memberships
    // before writing. Maximum 121 recipients in one lesson transaction.
    const ready=await Promise.all(eligible.map(async({uid,role})=>{
      const settings=await readSettings(tx,school,uid,role);
      if(!settings.remindersEnabled||
        (starting?!settings.openReminderEnabled:!scheduleDue(lesson,instant,settings.reminderMinutes)))return null;
      const key=(starting?'reminder:':'schedule-reminder:')+lessonId+':'+millis(lesson.startAt);
      const [m,on,existing,c]=await Promise.all([tx.get(memberRef(db,uid,schoolId,role)),
        classEnabled(tx,school,uid,role,scope),tx.get(eventRef(school,uid,role,key)),tx.get(controlRef(db,uid))]);
      if(!isMember(m,schoolId,role)||!on||existing.exists||!accountOpen(c.data()))return null;
      return {uid,role,key};
    }));
    const recipients=ready.filter(Boolean);
    for(const {uid,role,key} of recipients)writeNotification(tx,school,{schoolId,uid,role,eventKey:key,
      type:starting?'lesson_reminder':'schedule_reminder',lessonId,lessonTitle:lesson.title,
      lessonStartAt:new Date(millis(lesson.startAt)),lessonSectionCode:lesson.sectionCode,createdAt:stamp});
    return recipients.length;
  });
}
// Backward-compatible open-attendance reminder entry point.
async function createReminder(db,schoolId,lessonId,now=()=>new Date(),expectedUid){
  return (await createDueReminders(db,schoolId,lessonId,now,{uid:expectedUid,role:'lecturer',openOnly:true}))>0;
}
// Keep the worker bounded, independent from QR/leave requests. One failed
// lesson does not block the other lessons; overlapping runs can retry it.
async function runReminders(db,now=()=>new Date()){
  const stamp=now();
  let cursor,processed=0,created=0,failed=0;
  for(let page=0;page<5;page++){
    let q=db.collectionGroup('timetable_sessions').where('startAt','>=',new Date(stamp.getTime()-10*minute))
      .where('startAt','<=',new Date(stamp.getTime()+30*minute)).orderBy('startAt').limit(200);
    if(cursor)q=q.startAfter(cursor);
    const docs=(await q.get()).docs;
    for(let i=0;i<docs.length;i+=5){
      const results=await Promise.allSettled(docs.slice(i,i+5).map(async doc=>{
        const parts=doc.ref.path.split('/');
        if(parts.length!==4||parts[0]!==scopeCollection(parts[1])||parts[2]!=='timetable_sessions')return 0;
        return createDueReminders(db,parts[1],doc.id,now);
      }));
      for(const r of results){if(r.status==='fulfilled')created+=r.value;else failed++;}
    }
    processed+=docs.length;
    if(docs.length<200)return {processed,created,failed,truncated:false};
    cursor=docs.at(-1);
  }
  return {processed,created,failed,truncated:true};
}

function createNotificationRepository(db,now=()=>new Date(),{local=false}={}){
  return async(uid,schoolId,action,data)=>{
    const school=schoolRef(db,schoolId),role=data.role,items=inbox(school,uid,role);
    const check=async tx=>{
      const refs=[controlRef(db,uid),school,memberRef(db,uid,schoolId,role)];
      const [control,s,m]=await (tx.getAll?tx.getAll(...refs):Promise.all(refs.map(r=>tx.get(r))));
      if(!accountOpen(control.data()))throw new AttendanceError(403,'ACCOUNT_RESTRICTED','Account access restricted.');
      if(!isSchool(s)||!isMember(m,schoolId,role)||
        (independentId(schoolId)&&(s.data().kind!=='independent'||m.data().kind!=='independent'||
          (role==='lecturer'&&s.data().ownerUid!==uid))))denied();
    };
    const perform=()=>db.runTransaction(async tx=>{
      await check(tx);
      const [p,personal]=await Promise.all([tx.get(policy(school)),readSettings(tx,school,uid,role)]);
      const settings={schoolRemindersEnabled:enabled(p),...personal};
      if(action==='enable-defaults'){
        // Explicit consent initializes only a previously unset master flag.
        // A saved false (including the old lecturer preference) is not overridden.
        const existing=(await tx.get(rolePref(school,uid,role))).data()||{};
        const legacy=role==='lecturer'&&typeof existing.remindersEnabled!=='boolean'
          ?(await tx.get(pref(school,uid))).data():null;
        if(typeof existing.remindersEnabled==='boolean'||typeof legacy?.remindersEnabled==='boolean')
          return {schoolId,role,...settings};
        tx.set(rolePref(school,uid,role),{remindersEnabled:true,updatedAt:now()},{merge:true});
        return {schoolId,role,...settings,remindersEnabled:true};
      }
      if(action==='preferences'){
        const updates=Object.fromEntries(['remindersEnabled','reminderMinutes','openReminderEnabled']
          .filter(key=>key in data).map(key=>[key,data[key]]));
        tx.set(rolePref(school,uid,role),{...updates,updatedAt:now()},{merge:true});
        return {schoolId,role,...settings,...updates};
      }
      if(action==='lesson-settings'){
        const lesson=(await tx.get(school.collection('timetable_sessions').doc(data.lessonId))).data();
        if(!assigned(lesson,uid,role,schoolId))throw new AttendanceError(404,'LESSON_NOT_FOUND','Lesson not found.');
        const scope=reminderScope(lesson,data.lessonId);
        const on=await classEnabled(tx,school,uid,role,scope);
        if('enabled' in data)tx.set(classPref(school,uid,role,scope.key),{enabled:data.enabled,updatedAt:now()});
        return {schoolId,role,lessonId:data.lessonId,...settings,classScoped:scope.classScoped,
          classEnabled:data.enabled??on};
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
        // Old delivered reminders are historical, not actionable guidance.
        if(['lesson_reminder','schedule_reminder'].includes(d.type)){
          const lesson=(await tx.get(school.collection('timetable_sessions').doc(d.lessonId))).data();
          if(lesson?.status==='cancelled')return null;
        }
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
          ...(typeof d.lessonRoom==='string'?{lessonRoom:d.lessonRoom.slice(0,120)}:{}),
          ...(typeof d.changeReason==='string'?{changeReason:d.changeReason.slice(0,300)}:{}),
          ...(typeof d.lessonSectionCode==='string'?{lessonSectionCode:d.lessonSectionCode.slice(0,80)}:{}),
          ...(Number.isFinite(millis(d.lessonStartAt))?{lessonStartAt:iso(d.lessonStartAt)}:{}),
          ...(Number.isFinite(millis(d.expiresAt))?{expiresAt:iso(d.expiresAt)}:{})};
      }));
      const visible=result.filter(Boolean);
      return {schoolId,role,...settings,items:visible,unread:visible.filter(d=>!d.read).length,truncated:rows.length>50};
    },action==='list'||(action==='lesson-settings'&&!('enabled' in data))?{readOnly:true}:undefined);
    const result=await perform();
    if(action!=='list'||!local||!result.schoolRemindersEnabled||!result.remindersEnabled)return result;
    // In local emulators only, generate due reminders for an opted-in user's
    // own lessons. Default-off users now need just the one inbox snapshot,
    // not a redundant permission/settings transaction. Re-read for consented
    // users after reminder processing so scope is checked again.
    try{
      const stamp=now(),projection=school.collection('schedule_views').doc(uid)
        .collection('roles').doc(role).collection('sessions');
      const rows=(await projection.where('startAt','>=',new Date(stamp.getTime()-10*minute))
        .where('startAt','<=',new Date(stamp.getTime()+30*minute)).orderBy('startAt').limit(50).get()).docs;
      for(const row of rows)await createDueReminders(db,schoolId,row.id,now,{uid,role}).catch(()=>{});
    }catch(_){ /* Keep the existing inbox usable if reminder generation fails. */ }
    return perform();
  };
}
function createPushDeviceRepository(db,now=()=>new Date()){
  return async(uid,data)=>{
    const collection=db.collection('push_devices'),ref=collection.doc(hash(data.token));
    return db.runTransaction(async tx=>{
      if(data.action==='register')await assertAccountOpen(tx,db,uid);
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
        tx.set(ref,{uid,token:data.token,language:data.language,...(data.sound?{sound:data.sound}:{}),updatedAt:stamp,expiresAt:new Date(stamp.getTime()+45*86400000)});
      }
      return {registered:data.action==='register'};
    });
  };
}

// No course, student, leave reason, QR, location, or school data in OS payloads.
// The authenticated inbox is the source of truth. FCM is best-effort only.
// Older installations do not advertise a sound mode and keep the old
// payload. New installations provision these fixed Android channels before registration.
function pushMessage(language,token,id,type,sound){
  const configured=['default','silent'].includes(sound),audible=sound==='default';
  return {token,notification:language==='vi'?{title:'QR Attendly',body:type==='schedule_reminder'?
    'Bạn có lịch sắp bắt đầu. Mở ứng dụng để xem.':'Bạn có thông báo mới. Mở ứng dụng để xem.'}:
    {title:'QR Attendly',body:type==='schedule_reminder'?
    'You have an upcoming lesson. Open the app to view it.':'You have a new notification. Open the app to view it.'},
    data:{type:'qr_inbox'},android:{ttl:120000,notification:{tag:id,
      ...(configured?{channelId:audible?'qr_account_v2_default_v1':'qr_account_v2_silent_v1',
        ...(audible?{sound:'default'}:{defaultSound:false})}:{})}},
    apns:{headers:{'apns-expiration':String(Math.floor(Date.now()/1000)+120),'apns-collapse-id':id},
      ...(configured?{payload:{aps:audible?{sound:'default'}:{}}}:{})}};
}
async function deliverNotification(db,send,ref,{now=()=>new Date()}={}){
  const parts=ref.path.split('/');
  if(parts.length!==6||parts[0]!==scopeCollection(parts[1])||parts[2]!=='notification_inboxes'||parts[4]!=='items')return;
  const schoolId=parts[1],school=schoolRef(db,schoolId);
  const claim=await db.runTransaction(async tx=>{
    const d=(await tx.get(ref)).data(),stamp=now();
    if(!d||!uidPattern.test(d.uid||'')||!roles.includes(d.role)||!matches(d,d.uid,schoolId,d.role)||
      parts[3]!==d.role+'__'+d.uid||d.pushAttemptedAt||stamp.getTime()-millis(d.createdAt)>10*60_000)return null;
    const [s,m,l,c]=await Promise.all([tx.get(school),tx.get(memberRef(db,d.uid,schoolId,d.role)),
      tx.get(school.collection('timetable_sessions').doc(d.lessonId)),tx.get(controlRef(db,d.uid))]);
    const lesson=l.data();
    if(!accountOpen(c.data())||!isSchool(s)||termArchived(s.data(),stamp.getTime())||!isMember(m,schoolId,d.role)||lesson?.schoolId!==schoolId||
      (d.role==='lecturer'?lesson.lecturerUid!==d.uid:(!Array.isArray(lesson.studentUids)||!lesson.studentUids.includes(d.uid))))return null;
    if(lesson.status==='cancelled'&&['lesson_reminder','schedule_reminder','attendance_open','makeup_scheduled'].includes(d.type))return null;
    if(['lesson_reminder','schedule_reminder'].includes(d.type)){
      const settings=await readSettings(tx,school,d.uid,d.role);
      const scope=reminderScope(lesson,d.lessonId);
      if(!enabled(await tx.get(policy(school)))||!settings.remindersEnabled||
        !await classEnabled(tx,school,d.uid,d.role,scope)||
        (d.lessonStartAt&&millis(d.lessonStartAt)!==millis(lesson.startAt)))return null;
      if(d.type==='lesson_reminder'){
        if(d.role!=='lecturer'||!settings.openReminderEnabled||!reminderDue(lesson,stamp.getTime())||
          (await tx.get(school.collection('attendance_locks').doc(d.lessonId))).exists)return null;
      }else if(!scheduleDue(lesson,stamp.getTime(),settings.reminderMinutes))return null;
    }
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
    return {uid:d.uid,tokens,type:d.type};
  });
  if(!claim)return {attempted:0,failed:0};
  let attempted=0,failed=0;
  await Promise.all(claim.tokens.map(async doc=>{
    const row=doc.data();
    try{
      // Recheck the token owner just before delivery (account switch).
      const [deviceSnap,eventSnap,control]=await Promise.all([doc.ref.get(),ref.get(),controlRef(db,claim.uid).get()]);
      const latest=deviceSnap.data();
      if(!accountOpen(control.data())||latest?.uid!==claim.uid||latest.token!==row.token||eventSnap.data()?.hidden)return;
      attempted++;
      await send(pushMessage(latest.language,latest.token,ref.id,claim.type,latest.sound));
    }catch(e){
      failed++;
      if(['messaging/registration-token-not-registered','messaging/invalid-registration-token'].includes(e?.code)){
        // Token cleanup is best-effort. Its own temporary failure must
        // not reject the entire fan-out, mask the delivery counters, or
        // interrupt other installations. A later event can retry cleanup.
        try{
          await db.runTransaction(async tx=>{
            const latest=(await tx.get(doc.ref)).data();
            if(latest?.uid===claim.uid&&latest.token===row.token)tx.delete(doc.ref);
          });
        }catch(_){ /* Keep the durable inbox and the failed delivery count. */ }
      }
    }
  }));
  return {attempted,failed};
}
module.exports={parseNotifications,parsePushDevice,writeNotification,activeRecipients,createReminder,runReminders,
  createNotificationRepository,createPushDeviceRepository,deliverNotification,pushMessage,reminderDue,scheduleDue,reminderScope,createDueReminders};
