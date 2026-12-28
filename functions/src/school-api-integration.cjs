'use strict';
const {controlRef,accountOpen,accountClosing}=require('./account-state.cjs');
const {createHash,randomBytes}=require('node:crypto');
const {TimetableError,parseIso,validTimeZone,metadataDto}=require('./timetable.cjs');
const {millis}=require('./attendance.cjs');
const {independentId}=require('./class-scope.cjs');
const {readScheduleLock,touchScheduleLock}=require('./teaching-schedule.cjs');
const {writeNotification,activeRecipients}=require('./notifications.cjs');
const {parseOfficialProfile,authProviderOk}=require('./user-profiles.cjs');
const {timeoutMs,parseEndpoint,unavailable,failurePolicy,successPolicy,cooling,probeState,mapSchools,readJson}=require('./school-api-policy.cjs');
const provider='school_api',pendingPrefix='api-pending-';
const hash=s=>createHash('sha256').update(s).digest('hex');
const fail=(status,code,message)=>{throw new TimetableError(status,code,message);};
const invalid=()=>fail(400,'INVALID_SCHOOL_FEED','Invalid school API feed.');
const review=()=>fail(409,'SYNC_REVIEW_REQUIRED','School API data needs administrator review.');
const schoolIdOk=id=>typeof id==='string'&&/^[a-z0-9][a-z0-9-]{0,39}$/.test(id)&&!independentId(id);
const idOk=id=>typeof id==='string'&&/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/.test(id);
const uidOk=id=>typeof id==='string'&&/^[A-Za-z0-9_-]{1,128}$/.test(id)&&!id.startsWith(pendingPrefix);
const text=(s,max)=>typeof s==='string'&&s.trim().length>0&&s.length<=max&&!/[\x00-\x1f\x7f]/.test(s);
const fields=(v,keys)=>v&&typeof v==='object'&&!Array.isArray(v)&&Object.keys(v).every(k=>keys.includes(k));
const emailKey=email=>{
  if(typeof email!=='string'||email.length>254||!/^\S+@[^\s@]+\.[^\s@]+$/.test(email)||email.split('@').length!==2)return null;
  return hash(email.trim().toLowerCase());
};
const lessonId=id=>'api-'+hash(id).slice(0,40);
const pendingUid=(school,id)=>pendingPrefix+hash(school+':'+id).slice(0,40);
const stateRef=(db,id)=>db.collection('school_api_sync').doc(id);
const schoolRef=(db,id)=>db.collection('schools').doc(id);
const backfillJob=(db,schoolId,memberId)=>stateRef(db,schoolId).collection('backfill_jobs').doc(memberId);
const members=(school)=>school.collection('school_api_members');
const emailGrant=(db,key,id,role)=>db.collection('school_api_identity_index').doc(key).collection('grants').doc(id+'__'+role);
const memberGrant=(db,uid,id,role)=>db.collection('users').doc(uid).collection('memberships').doc(role+'__'+id);
const projection=(school,uid,role,id)=>school.collection('schedule_views').doc(uid).collection('roles').doc(role).collection('sessions').doc(id);
const iso=v=>Number.isFinite(millis(v))?new Date(millis(v)).toISOString():null;
const activeSchool=s=>s&&(s.status==null||s.status==='active');
function parseEvent(event){
  if(!fields(event,['sequence','type','data'])||!Number.isSafeInteger(event.sequence)||event.sequence<1)invalid();
  const {sequence,type,data}=event;
  if(type==='members'){
    if(!Array.isArray(data)||!data.length||data.length>80)invalid();
    const ids=new Set(),emails=new Set();
    const rows=data.map(m=>{
      if(!fields(m,['id','email','role','status','profile','ssoSubject'])||!idOk(m.id)||!['student','lecturer'].includes(m.role)||
        !['active','revoked'].includes(m.status)||!emailKey(m.email)||ids.has(m.id))invalid();
      const key=emailKey(m.email),identity=key+':'+m.role;
      if(emails.has(identity))invalid();ids.add(m.id);emails.add(identity);
      let profile;
      if(m.profile!==undefined){try{profile=parseOfficialProfile(m.profile,m.role);}catch(_){invalid();}}
      if(m.ssoSubject!==undefined&&!text(m.ssoSubject,256))invalid();
      return {id:m.id,emailHash:key,role:m.role,status:m.status,
        ...(profile!==undefined?{profile}:{}),...(m.ssoSubject!==undefined?{ssoSubjectHash:hash(m.ssoSubject)}:{})};
    });
    return {sequence,type,data:rows};
  }
  if(type==='lesson'){
    if(!fields(data,['id','title','courseCode','sectionCode','academicYear','semester','academicWeek','room','startAt','endAt','lecturerId','studentIds'])||
      !idOk(data.id)||!idOk(data.lecturerId)||!Array.isArray(data.studentIds)||data.studentIds.length>120||
      data.studentIds.some(id=>!idOk(id)||id===data.lecturerId)||new Set(data.studentIds).size!==data.studentIds.length||
      !text(data.title,180)||!text(data.room,120)||!text(data.courseCode,80)||!text(data.sectionCode,80)||
      !/^20\d\d-20\d\d$/.test(data.academicYear)||Number(data.academicYear.slice(5))!==Number(data.academicYear.slice(0,4))+1||
      !['1','2','3'].includes(data.semester)||(data.academicWeek!=null&&(!Number.isInteger(data.academicWeek)||data.academicWeek<1||data.academicWeek>60)))invalid();
    const startAt=parseIso(data.startAt),endAt=parseIso(data.endAt);
    if(!startAt||!endAt||endAt<=startAt||endAt-startAt>12*3600000)invalid();
    return {sequence,type,data:{id:data.id,lecturerId:data.lecturerId,studentIds:[...data.studentIds].sort(),fields:{
      title:data.title.trim(),room:data.room.trim(),courseCode:data.courseCode.trim(),sectionCode:data.sectionCode.trim(),
      academicYear:data.academicYear,semester:data.semester,startAt,endAt,
      ...(data.academicWeek!=null?{academicWeek:data.academicWeek}:{}),status:'scheduled'}}};
  }
  if(type==='cancel'){
    if(!fields(data,['id','reason'])||!idOk(data.id)||!text(data.reason,300))invalid();
    return {sequence,type,data:{id:data.id,reason:data.reason.trim()}};
  }
  invalid();
}
function parseFeed(raw,schoolId,after){
  if(!fields(raw,['version','schoolId','timeZone','events','hasMore'])||raw.version!==1||raw.schoolId!==schoolId||
    !validTimeZone(raw.timeZone)||!Array.isArray(raw.events)||raw.events.length>20||typeof raw.hasMore!=='boolean'||
    (raw.hasMore&&!raw.events.length))invalid();
  const events=raw.events.map(parseEvent);
  if(events.some((e,i)=>e.sequence!==after+i+1))invalid();
  return {timeZone:raw.timeZone,events,hasMore:raw.hasMore};
}
// Only deployment operators can configure URLs/tokens. Never accept a URL,
// credential, external ID or claimed email from a mobile/admin request.
function parseConfigs(raw){
  let input;try{input=JSON.parse(raw||'[]');}catch(_){return {configs:[],invalidCount:1};}
  if(!Array.isArray(input)||input.length>50)return {configs:[],invalidCount:1};
  const counts=new Map();for(const c of input)if(c&&schoolIdOk(c.schoolId))counts.set(c.schoolId,(counts.get(c.schoolId)||0)+1);
  const configs=[];let invalidCount=0;
  for(const c of input){
    try{
      if(!fields(c,['schoolId','url','token','timeoutMs','attendance'])||!schoolIdOk(c.schoolId)||counts.get(c.schoolId)!==1)throw Error();
      const inbound=parseEndpoint(c);
      // A bad optional outbound config must not disable a valid timetable feed.
      let attendance;
      if(c.attendance!==undefined){
        try{
          if(!fields(c.attendance,['url','token','timeoutMs']))throw Error();
          attendance=parseEndpoint(c.attendance);
        }catch(_){invalidCount++;}
      }
      configs.push({schoolId:c.schoolId,...inbound,...(attendance?{attendance}:{})});
    }catch(_){invalidCount++;}
  }
  return {configs,invalidCount};
}
async function fetchFeed(config,after,fetcher=globalThis.fetch){
  const url=new URL(config.url);url.searchParams.set('after',String(after));url.searchParams.set('limit','20');
  const signal=AbortSignal.timeout(timeoutMs(config.timeoutMs)??5000);
  let resp;try{resp=await fetcher(url,{method:'GET',headers:{Authorization:'Bearer '+config.token,Accept:'application/json'},
    redirect:'error',signal});}catch(_){throw unavailable();}
  return parseFeed(await readJson(resp,512*1024,invalid),config.schoolId,after);
}
function projectionFields(l){
  return {title:l.title,room:l.room,courseCode:l.courseCode,semester:l.semester,...metadataDto(l),
    startAt:new Date(millis(l.startAt)),endAt:new Date(millis(l.endAt)),status:l.status||'scheduled',
    ...(l.cancellationReason?{cancellationReason:l.cancellationReason}:{}),
    ...(l.makeupOf?{makeupOf:l.makeupOf}:{}),...(l.makeupLessonId?{makeupLessonId:l.makeupLessonId}:{})};
}
const managedGrant=(g,id,role,memberId)=>g?.source===provider&&g.schoolId===id&&g.role===role&&g.sourceMemberId===memberId;
async function applyMembers(tx,db,school,rows,stamp){
  const schoolId=school.id;
  const records=await tx.getAll(...rows.map(m=>members(school).doc(m.id)));
  const indexes=await tx.getAll(...rows.map(m=>emailGrant(db,m.emailHash,schoolId,m.role)));
  const plans=[];
  for(let i=0;i<rows.length;i++){
    const m=rows[i],old=records[i].data(),idx=indexes[i].data();
    if(old&&(old.emailHash!==m.emailHash||old.role!==m.role||old.ssoSubjectHash&&m.ssoSubjectHash&&old.ssoSubjectHash!==m.ssoSubjectHash))review();
    if(idx&&(idx.memberId!==m.id||idx.schoolId!==schoolId||idx.role!==m.role))review();
    const uid=old?.uid;
    if(uid!=null&&!uidOk(uid))review();
    const closed=uid&&accountClosing((await tx.get(controlRef(db,uid))).data());
    const grant=uid&&!closed?memberGrant(db,uid,schoolId,m.role):null,g=grant?(await tx.get(grant)).data():null;
    if(grant&&!managedGrant(g,schoolId,m.role,m.id))review();
    plans.push({m,old,uid,grant,g,index:indexes[i].ref,record:records[i].ref});
  }
  for(const {m,old,uid,grant,g,index,record} of plans){
    tx.set(record,{emailHash:m.emailHash,role:m.role,status:m.status,...(uid?{uid}:{}),
      ...(m.profile!==undefined?{profile:m.profile}:old?.profile?{profile:old.profile}:{}),
      ...(m.ssoSubjectHash?{ssoSubjectHash:m.ssoSubjectHash}:old?.ssoSubjectHash?{ssoSubjectHash:old.ssoSubjectHash}:{}),updatedAt:stamp});
    tx.set(index,{schoolId,memberId:m.id,role:m.role,status:m.status});
    if(grant&&g.adminBlock){
      tx.update(grant,{sourceStatus:m.status,sourceUpdatedAt:stamp});
      if(m.status==='revoked')tx.delete(backfillJob(db,schoolId,m.id));
    }else if(grant&&g.status!==m.status&&(m.status==='revoked'||old?.status==='revoked')){
      tx.update(grant,{status:m.status,sourceUpdatedAt:stamp});
      if(m.status==='revoked')tx.delete(backfillJob(db,schoolId,m.id));
      else tx.set(backfillJob(db,schoolId,m.id),{uid,emailHash:m.emailHash,schoolId,role:m.role,memberId:m.id});
    }
  }
}
async function applyLesson(tx,db,school,data,stamp){
  const schoolId=school.id,id=lessonId(data.id),ref=school.collection('timetable_sessions').doc(id),old=(await tx.get(ref)).data();
  const signature=hash(JSON.stringify(data));
  const link=stateRef(db,schoolId).collection('lesson_links').doc(id);
  if(old){
    if(old.schoolId!==schoolId||old.provider!==provider||old.externalHash!==signature)review();
    const existing=(await tx.get(link)).data();
    if(existing&&(existing.schoolId!==schoolId||existing.localLessonId!==id||existing.externalLessonId!==data.id))review();
    if(!existing)tx.create(link,{schoolId,localLessonId:id,externalLessonId:data.id});
    return 'unchanged';
  }
  if(data.fields.endAt<=stamp)return 'past';
  if(data.fields.startAt.getTime()>stamp.getTime()+370*86400000)review();
  const assigned=[{id:data.lecturerId,role:'lecturer'},...data.studentIds.map(id=>({id,role:'student'}))];
  const roster=await tx.getAll(...assigned.map(a=>members(school).doc(a.id)));
  const links=assigned.map((a,i)=>{
    const m=roster[i].data();
    if(!m||m.role!==a.role||m.status!=='active'||(m.uid!=null&&!uidOk(m.uid)))review();
    return {...a,uid:m.uid??null};
  });
  for(const l of links)if(l.uid&&accountClosing((await tx.get(controlRef(db,l.uid))).data())){
    l.uid=null;l.closed=true;
  }
  const linked=links.filter(l=>l.uid);
  if(new Set(linked.map(l=>l.uid)).size!==linked.length)review();
  const lecturerUid=links[0].uid??pendingUid(schoolId,data.lecturerId),studentUids=links.slice(1).filter(l=>l.uid).map(l=>l.uid);
  const lock=links[0].uid?await readScheduleLock(tx,db,lecturerUid):null;
  if((await tx.get(link)).exists)review();
  // The school is authoritative. Imported overlaps are retained for review in
  // the aggregate calendar; existing manual writes still check the shared lock.
  tx.create(link,{schoolId,localLessonId:id,externalLessonId:data.id});
  tx.create(ref,{...data.fields,schoolId,lecturerUid,studentUids,source:'manual',provider,externalHash:signature,importedAt:stamp});
  for(const l of links){
    if(l.uid)tx.create(projection(school,l.uid,l.role,id),data.fields);
    else if(!l.closed)tx.create(members(school).doc(l.id).collection('pending_lessons').doc(id),{startAt:data.fields.startAt});
  }
  if(lock)touchScheduleLock(tx,lock,stamp);
  return 'created';
}
async function cancelLesson(tx,db,school,data,stamp,sequence){
  const schoolId=school.id,id=lessonId(data.id),ref=school.collection('timetable_sessions').doc(id),l=(await tx.get(ref)).data();
  if(!l||l.schoolId!==schoolId||l.provider!==provider)review();
  if(l.status==='cancelled')return 'unchanged';
  if(millis(l.startAt)<=stamp.getTime()||l.makeupOf||l.makeupLessonId||!Array.isArray(l.studentUids)||l.studentUids.length>120)review();
  const rounds=(await tx.get(school.collection('attendance_rounds').where('lessonId','==',id).limit(1))).docs;
  const corrections=(await tx.get(school.collection('attendance_corrections').doc(id).collection('students').limit(1))).docs;
  if(rounds.length||corrections.length)review();
  const recipients=await activeRecipients(tx,db,schoolId,l.studentUids,'student');
  const teacher=uidOk(l.lecturerUid)?await activeRecipients(tx,db,schoolId,[l.lecturerUid],'lecturer'):[];
  const lock=uidOk(l.lecturerUid)?await readScheduleLock(tx,db,l.lecturerUid):null;
  const update={status:'cancelled',cancellationReason:data.reason,cancelledAt:stamp};
  tx.update(ref,{...update,cancelledBy:'school-api'});
  if(uidOk(l.lecturerUid))tx.update(projection(school,l.lecturerUid,'lecturer',id),update);
  for(const uid of l.studentUids)tx.update(projection(school,uid,'student',id),update);
  const eventId=hash(schoolId+':school-api:'+sequence).slice(0,32);
  tx.create(school.collection('lesson_change_audit').doc(eventId),{action:'cancel',actorUid:'school-api',reason:data.reason,createdAt:stamp,
    lesson:{lessonId:id,title:l.title,room:l.room,sectionCode:l.sectionCode,startAt:iso(l.startAt),endAt:iso(l.endAt),status:'cancelled'}});
  for(const [role,uids] of [['student',recipients],['lecturer',teacher]])for(const uid of uids)
    writeNotification(tx,school,{schoolId,uid,role,eventKey:'lesson-change:'+eventId,type:'lesson_cancelled',lessonId:id,
      lessonTitle:l.title,lessonStartAt:new Date(millis(l.startAt)),lessonSectionCode:l.sectionCode,lessonRoom:l.room,changeReason:data.reason,createdAt:stamp});
  if(lock)touchScheduleLock(tx,lock,stamp);
  return 'cancelled';
}
async function applyEvent(db,schoolId,lease,zone,event,now){
  const school=schoolRef(db,schoolId),state=stateRef(db,schoolId),config=school.collection('api_config').doc('schedule'),stamp=now();
  return db.runTransaction(async tx=>{
    const [status,root,cfg]=await tx.getAll(state,school,config),s=status.data(),c=cfg.data()||{};
    if(s?.lease!==lease||millis(s.leaseUntil)<=stamp.getTime())fail(409,'SYNC_LEASE_LOST','Sync lease lost.');
    if(!activeSchool(root.data()))fail(404,'SCHOOL_UNAVAILABLE','School not available.');
    if(s.cursor!==event.sequence-1)fail(409,'SYNC_CURSOR_CHANGED','Sync cursor changed.');
    if(c.provider!==provider){
      if((c.mode&&c.mode!=='unconfigured')||(await tx.get(school.collection('timetable_sessions').limit(1))).docs.length)
        fail(409,'SYNC_SOURCE_LOCKED','Existing timetable provider requires explicit migration.');
    }
    if(c.timeZone&&c.timeZone!==zone)review();
    let outcome='members';
    if(event.type==='members')await applyMembers(tx,db,school,event.data,stamp);
    else if(event.type==='lesson')outcome=await applyLesson(tx,db,school,event.data,stamp);
    else outcome=await cancelLesson(tx,db,school,event.data,stamp,event.sequence);
    tx.set(config,{mode:'manual',provider,timeZone:zone,lastChangedAt:stamp},{merge:true});
    tx.update(state,{cursor:event.sequence,lastAppliedAt:stamp,memberChanges:(s.memberChanges||0)+(event.type==='members'?event.data.length:0),
      lessonsCreated:(s.lessonsCreated||0)+(outcome==='created'?1:0),lessonsCancelled:(s.lessonsCancelled||0)+(outcome==='cancelled'?1:0),
      pastSkipped:(s.pastSkipped||0)+(outcome==='past'?1:0)});
    return outcome;
  });
}
async function claimOne(db,uid,emailHash,index,now,{batches=3,providerId,subjectHash}={}){
  const {schoolId,role,memberId}=index;
  if(!schoolIdOk(schoolId)||!['student','lecturer'].includes(role)||!idOk(memberId))review();
  const school=schoolRef(db,schoolId),member=members(school).doc(memberId),grant=memberGrant(db,uid,schoolId,role);
  const job=backfillJob(db,schoolId,memberId);
  const linked=await db.runTransaction(async tx=>{
    const [root,idx,m,g,cfg,c]=await tx.getAll(school,emailGrant(db,emailHash,schoolId,role),member,grant,school.collection('api_config').doc('schedule'),controlRef(db,uid));
    const i=idx.data(),r=m.data(),old=g.data();
    if(!accountOpen(c.data())||!activeSchool(root.data())||cfg.data()?.provider!==provider||i?.status!=='active'||i.memberId!==memberId||r?.status!=='active'||
      r.emailHash!==emailHash||r.role!==role||
      (providerId&&(root.data()?.authProviderId!==providerId||r.ssoSubjectHash!==subjectHash)))return false;
    if(r.uid&&r.uid!==uid)return false; // never reassign a bound school identity to a different Firebase UID
    if(old&&(old.status!=='active'||old.schoolId!==schoolId||old.role!==role||
      (old.source===provider&&!managedGrant(old,schoolId,role,memberId))))return false;
    const hasPending=(await tx.get(member.collection('pending_lessons').limit(1))).docs.length>0;
    if(!r.uid){
      tx.update(member,{uid,linkedAt:now()});
      tx.set(school.collection('identity_link_audit').doc(hash(memberId+':'+uid).slice(0,40)),{uid,role,action:'link',createdAt:now()});
    }
    if(!old||!managedGrant(old,schoolId,role,memberId)||old.status!=='active')
      tx.set(grant,{schoolId,role,status:'active',source:provider,sourceMemberId:memberId,sourceUpdatedAt:now()},{merge:true});
    if(hasPending)tx.set(job,{uid,emailHash,schoolId,role,memberId});
    else if(batches===1)tx.delete(job);
    return {hasPending};
  });
  if(!linked)return {linked:false,pending:false};
  if(!linked.hasPending)return {linked:true,pending:false,attached:0,schoolId,role};
  // Process pending pointers in small atomic batches; continue safely next
  // time if a large student timetable exceeds the request budget.
  let pending=false,attached=0;
  for(let batch=0;batch<batches;batch++){
    const result=await db.runTransaction(async tx=>{
      const [r,g,root,cfg,c]=await tx.getAll(member,grant,school,school.collection('api_config').doc('schedule'),controlRef(db,uid));
      if(!accountOpen(c.data())||!activeSchool(root.data())||cfg.data()?.provider!==provider||r.data()?.uid!==uid||r.data()?.status!=='active'||
        !managedGrant(g.data(),schoolId,role,memberId)||g.data().status!=='active'){tx.delete(job);return {count:0,more:false};}
      const docs=(await tx.get(member.collection('pending_lessons').orderBy('startAt').limit(41))).docs;
      if(!docs.length){tx.delete(job);return {count:0,more:false};}
      const originals=await tx.getAll(...docs.slice(0,40).map(d=>school.collection('timetable_sessions').doc(d.id)));
      const makeups=originals.filter(d=>d.data()?.makeupLessonId).map(d=>d.data().makeupLessonId);
      const makeupDocs=makeups.length?await tx.getAll(...makeups.map(id=>school.collection('timetable_sessions').doc(id))):[];
      const at=now(),plans=new Map();
      for(const d of [...originals,...makeupDocs]){
        const l=d.data();
        if(!l||l.schoolId!==schoolId||!Array.isArray(l.studentUids)||l.studentUids.length>120||
          !Number.isFinite(millis(l.startAt))||!Number.isFinite(millis(l.endAt))||millis(l.endAt)<=millis(l.startAt))review();
        if(millis(l.endAt)<=at.getTime())continue; // never manufacture historical attendance
        if(role==='lecturer'){
          if(l.lecturerUid===uid)continue;
          if(l.lecturerUid!==pendingUid(schoolId,memberId)||l.studentUids.includes(uid))review();
          plans.set(d.id,{d,l,update:{lecturerUid:uid}});
        }else{
          if(l.studentUids.includes(uid))continue;
          if(l.lecturerUid===uid||l.studentUids.length>=120)review();
          plans.set(d.id,{d,l,update:{studentUids:[...l.studentUids,uid]}});
        }
      }
      const lock=role==='lecturer'&&plans.size?await readScheduleLock(tx,db,uid):null;
      for(const [id,{d,l,update}] of plans){
        tx.update(d.ref,update);
        tx.set(projection(school,uid,role,id),projectionFields(l));
      }
      for(const d of docs.slice(0,40))tx.delete(d.ref);
      if(docs.length<=40)tx.delete(job);
      if(lock)touchScheduleLock(tx,lock,at);
      if(plans.size)tx.set(school.collection('api_config').doc('schedule'),{lastChangedAt:at},{merge:true});
      return {count:plans.size,more:docs.length>40};
    });
    attached+=result.count;pending=result.more;if(!pending)break;
  }
  return {linked:true,pending,attached,schoolId,role};
}
async function claimMemberships(db,uid,email,now=()=>new Date()){
  const key=emailKey(email);
  if(!uidOk(uid)||!key)return {linked:[],partial:false};
  const docs=(await db.collection('school_api_identity_index').doc(key).collection('grants').limit(21).get()).docs;
  const linked=[];let partial=docs.length>20;
  for(const d of docs.slice(0,20)){
    if(d.data()?.status!=='active')continue;
    try{
      const r=await claimOne(db,uid,key,d.data(),now);
      if(r.linked)linked.push(r);if(r.pending)partial=true;
    }catch(_){partial=true;}
  }
  return {linked,partial};
}
// The caller's provider subjects are from a verified Firebase token, not a
// submitted student number, email, password or arbitrary provider.
async function claimSchoolProvider(db,identity,schoolId,now=()=>new Date()){
  if(!schoolIdOk(schoolId))invalid();
  const school=schoolRef(db,schoolId),root=(await school.get()).data(),providerId=root?.authProviderId;
  if(!activeSchool(root)||!authProviderOk(providerId))fail(409,'SCHOOL_AUTH_UNAVAILABLE','School SSO is not configured.');
  const subjects=identity.firebase?.identities?.[providerId];
  if(!Array.isArray(subjects)||subjects.length!==1||!text(subjects[0],256))
    fail(403,'SCHOOL_VERIFICATION_REQUIRED','Verify your school identity first.');
  const subjectHash=hash(subjects[0]);
  const matches=(await members(school).where('ssoSubjectHash','==',subjectHash).limit(3).get()).docs;
  const result=[];
  for(const d of matches){
    const m=d.data();
    if(m.status!=='active'||!['student','lecturer'].includes(m.role))continue;
    // At most one official record per role may bind this provider subject.
    if(matches.filter(x=>x.data().role===m.role).length!==1)review();
    const value=await claimOne(db,identity.uid,m.emailHash,{schoolId,role:m.role,memberId:d.id},now,{providerId,subjectHash});
    if(value.linked)result.push(value);
  }
  if(!result.length)fail(409,'SCHOOL_LINK_UNAVAILABLE','School identity is unavailable or already linked. Contact the school.');
  return {linked:result,partial:result.some(r=>r.pending)};
}
function statusDto(id,s,stamp,attendance=null){
  return {schoolId:id,configured:s?.configured===true,status:s?.status||'unconfigured',cursor:s?.cursor||0,
    memberChanges:s?.memberChanges||0,lessonsCreated:s?.lessonsCreated||0,lessonsCancelled:s?.lessonsCancelled||0,pastSkipped:s?.pastSkipped||0,
    lastAttemptAt:iso(s?.lastAttemptAt),lastSuccessAt:iso(s?.lastSuccessAt),lastAppliedAt:iso(s?.lastAppliedAt),
    circuitState:s?.circuitState||'closed',consecutiveFailures:s?.failures||0,
    stale:s?.configured===true&&(!iso(s.lastSuccessAt)||stamp.getTime()-millis(s.lastSuccessAt)>15*60000||s.status==='error'||s.hasMore===true),
    ...(attendance?{attendance}:{}),
    requestedAt:iso(s?.requestedAt),requestPending:s?.requestPending===true,retryAt:iso(s?.retryAt),errorCode:s?.errorCode||null,hasMore:s?.hasMore===true};
}
function createSchoolApiAdmin(db,now=()=>new Date()){
  return async(uid,schoolId,action)=>{
    if(!schoolIdOk(schoolId))fail(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
    const ref=stateRef(db,schoolId);
    return db.runTransaction(async tx=>{
      const [root,g,l,s]=await tx.getAll(schoolRef(db,schoolId),db.collection('users').doc(uid).collection('school_admins').doc(schoolId),
        db.collection('admins').doc(uid),ref);
      const grant=g.data(),legacy=l.data(),old=s.data();
      if(!(grant?.role==='school_admin'&&grant.status==='active'&&grant.schoolId===schoolId)&&
        !(legacy?.role==='admin'&&legacy.schoolId===schoolId))fail(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
      if(!activeSchool(root.data()))fail(404,'SCHOOL_UNAVAILABLE','School not available.');
      const stamp=now(),setting=(await tx.get(ref.collection('settings').doc('attendance'))).data();
      let attendance=null;
      if(setting){
        const queue=ref.collection('attendance_outbox');
        const pending=(await tx.get(queue.where('state','==','pending').limit(1))).docs.length>0;
        const needsReview=(await tx.get(queue.where('state','==','dead_letter').limit(1))).docs.length>0;
        attendance={enabled:setting.enabled===true,status:setting.status||'unknown',circuitState:setting.circuitState||'closed',
          pending,needsReview,lastSuccessAt:iso(setting.lastSuccessAt),retryAt:iso(setting.retryAt)};
      }
      if(action==='status')return statusDto(schoolId,old,stamp,attendance);
      if(action!=='request'||old?.configured!==true)fail(409,'SYNC_NOT_CONFIGURED','School API not configured.');
      if(Number.isFinite(millis(old.requestedAt))&&stamp.getTime()-millis(old.requestedAt)<60000)
        return statusDto(schoolId,old,stamp,attendance);
      tx.update(ref,{requestedAt:stamp,requestedBy:uid,requestPending:true});
      return statusDto(schoolId,{...old,requestedAt:stamp,requestPending:true},stamp,attendance);
    });
  };
}
async function runSchoolSync(db,config,{now=()=>new Date(),fetcher=globalThis.fetch,maxPages=5}={}){
  const id=config.schoolId,ref=stateRef(db,id),lease=randomBytes(16).toString('hex'),start=now();
  const acquired=await db.runTransaction(async tx=>{
    const [s,root]=await tx.getAll(ref,schoolRef(db,id)),old=s.data()||{};
    if(!activeSchool(root.data()))return null;
    if(millis(old.leaseUntil)>start.getTime()||cooling(old,start))return null;
    tx.set(ref,{configured:true,status:'running',cursor:old.cursor||0,lease,leaseUntil:new Date(start.getTime()+5*60000),
      lastAttemptAt:start,requestPending:false,errorCode:null,circuitState:probeState(old)},{merge:true});
    return {cursor:old.cursor||0,failures:old.failures||0};
  });
  if(!acquired)return {schoolId:id,status:'skipped'};
  let cursor=acquired.cursor,hasMore=false,errorCode=null,retryAfter=null;
  try{
    for(let page=0;page<maxPages;page++){
      const data=await fetchFeed(config,cursor,fetcher);hasMore=data.hasMore;
      for(const event of data.events){await applyEvent(db,id,lease,data.timeZone,event,now);cursor=event.sequence;}
      if(!hasMore)break;
    }
  }catch(e){errorCode=e instanceof TimetableError?e.code:'SYNC_INTERNAL';retryAfter=e.retryAfter;}
  const finish=now();
  await db.runTransaction(async tx=>{
    const s=(await tx.get(ref)).data();
    if(s?.lease!==lease)return;
    tx.update(ref,{status:errorCode?'error':'success',lease:null,leaseUntil:finish,errorCode,hasMore,
      ...(errorCode?failurePolicy(id,acquired,finish,retryAfter):successPolicy()),
      ...(errorCode?{}:{lastSuccessAt:finish})});
  });
  return {schoolId:id,status:errorCode?'error':'success',cursor,errorCode};
}
// Continue large first-sign-in materializations independently of upstream
// outages. The queue contains only a server-verified, already bound identity.
async function drainSchoolClaims(db,schoolId,now=()=>new Date()){
  const docs=(await stateRef(db,schoolId).collection('backfill_jobs').limit(8).get()).docs;
  let failed=0;
  for(const d of docs){
    const job=d.data();
    try{
      if(!job||job.schoolId!==schoolId||job.memberId!==d.id||!uidOk(job.uid)||!/^[a-f0-9]{64}$/.test(job.emailHash))review();
      const result=await claimOne(db,job.uid,job.emailHash,job,now,{batches:1});
      if(!result.linked)await db.runTransaction(async tx=>{
        const old=(await tx.get(d.ref)).data();
        if(old?.uid===job.uid&&old?.emailHash===job.emailHash)tx.delete(d.ref);
      });
    }catch(_){failed++;}
  }
  return failed;
}
async function runSchoolSyncs(db,configs,options={}){
  return mapSchools(configs,async c=>{
    let result;
    try{result=await runSchoolSync(db,c,options);}catch(_){result={schoolId:c.schoolId,status:'error',errorCode:'SYNC_INTERNAL'};}
    try{result.backfillFailures=await drainSchoolClaims(db,c.schoolId,options.now);}catch(_){result.backfillFailures=1;}
    return result;
  });
}
module.exports={parseFeed,parseConfigs,fetchFeed,runSchoolSync,runSchoolSyncs,createSchoolApiAdmin,claimMemberships,claimSchoolProvider,emailKey,lessonId};
