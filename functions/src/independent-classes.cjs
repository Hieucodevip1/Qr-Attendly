'use strict';
const {assertAccountOpen}=require('./account-state.cjs');
const {assertLecturerAvailability,readScheduleLock,touchScheduleLock}=require('./teaching-schedule.cjs');
const {randomBytes,createHash}=require('node:crypto');
const {TimetableError,parseIso,weekWindow}=require('./timetable.cjs');
const {millis}=require('./attendance.cjs');
const {independentId,scopeRef,zone,weekMs,termArchived,assertTermWritable}=require('./class-scope.cjs');
const fail=(status,code,message)=>{throw new TimetableError(status,code,message);};
const bad=()=>fail(400,'INVALID_CLASS','Invalid independent class request.');
const hash=v=>createHash('sha256').update(v).digest('hex');
const codePattern=/^qrc1\.[a-f0-9]{32}$/;
const cap=120,day=86400000;
const clean=(v,max,min=1)=>typeof v==='string'&&v.length<=max&&v.trim().length>=min&&!/[\x00-\x1f\x7f]/.test(v);
function parseIndependent(action,body){
  if(!body||typeof body!=='object'||Array.isArray(body))bad();
  const allowed={create:['requestId','schoolName','title','courseCode','sectionCode','academicYear','semester','weeks','meetings'],
    join:['code','expectedClassId'],'join-preview':['code'],invite:['classId'],rotate:['classId']}[action];
  if(!allowed||Object.keys(body).some(k=>!allowed.includes(k)))bad();
  if(action==='join'||action==='join-preview'){
    if(typeof body.code!=='string'||!codePattern.test(body.code.trim().toLowerCase()))bad();
    if(body.expectedClassId!==undefined&&!independentId(body.expectedClassId))bad();
    return {code:body.code.trim().toLowerCase(),...(body.expectedClassId?{expectedClassId:body.expectedClassId}:{})};
  }
  if(action!=='create'){
    if(!independentId(body.classId))bad();
    return {classId:body.classId};
  }
  const {requestId,schoolName,title,courseCode,sectionCode,academicYear,semester,weeks,meetings}=body;
  if(typeof requestId!=='string'||!/^[a-f0-9]{32}$/.test(requestId)||
    !clean(schoolName,120,0)||!clean(title,180)||!clean(courseCode,80)||!clean(sectionCode,80)||
    typeof academicYear!=='string'||!/^20\d\d-20\d\d$/.test(academicYear)||
    Number(academicYear.slice(5))!==Number(academicYear.slice(0,4))+1||
    !['1','2','3'].includes(semester)||!Number.isInteger(weeks)||weeks<1||weeks>24||
    !Array.isArray(meetings)||meetings.length<1||meetings.length>3)bad();
  const slots=meetings.map(m=>{
    if(!m||typeof m!=='object'||Array.isArray(m)||Object.keys(m).some(k=>!['startAt','endAt','room'].includes(k))||
      !clean(m.room,120))bad();
    const startAt=parseIso(m.startAt),endAt=parseIso(m.endAt);
    if(!startAt||!endAt||endAt<=startAt||endAt-startAt>12*3600000)bad();
    return {startAt,endAt,room:m.room.trim()};
  }).sort((a,b)=>a.startAt-b.startAt);
  const first=weekWindow(slots[0].startAt,zone,0);
  if(slots.some(s=>s.startAt<first.from||s.endAt>first.to||
    new Date(s.startAt.getTime()+7*3600000).toISOString().slice(0,10)!==
    new Date((s.endAt.getTime()-1)+7*3600000).toISOString().slice(0,10)))bad();
  for(let i=1;i<slots.length;i++)if(slots[i].startAt<slots[i-1].endAt)bad();
  return {requestId,schoolName:schoolName.trim(),title:title.trim(),courseCode:courseCode.trim(),sectionCode:sectionCode.trim(),
    academicYear,semester,weeks,meetings:slots,termStartAt:first.from,termEndAt:new Date(first.from.getTime()+weeks*weekMs)};
}
function classDto(id,scope,stamp){
  return {classId:id,title:scope.title,schoolName:scope.schoolName,courseCode:scope.courseCode,sectionCode:scope.sectionCode,
    academicYear:scope.academicYear,semester:scope.semester,termWeeks:scope.termWeeks,
    termStartAt:new Date(millis(scope.termStartAt)).toISOString(),termEndAt:new Date(millis(scope.termEndAt)).toISOString(),
    archived:termArchived(scope,stamp.getTime()),studentCount:scope.studentCount};
}
function grantFor(id,scope,role,stamp){
  const d=classDto(id,scope,stamp);
  return {schoolId:id,role,status:'active',kind:'independent',className:d.title,schoolName:d.schoolName,
    courseCode:d.courseCode,sectionCode:d.sectionCode,academicYear:d.academicYear,semester:d.semester,
    termWeeks:d.termWeeks,termStartAt:d.termStartAt,termEndAt:d.termEndAt,joinedAt:stamp};
}
function occurrences(data,uid,schoolId){
  return Array.from({length:data.weeks},(_,week)=>data.meetings.map((s,i)=>{
    const fields={title:data.title,courseCode:data.courseCode,sectionCode:data.sectionCode,academicYear:data.academicYear,
      semester:data.semester,academicWeek:week+1,room:s.room,startAt:new Date(s.startAt.getTime()+week*weekMs),
      endAt:new Date(s.endAt.getTime()+week*weekMs),status:'scheduled'};
    return {id:'week-'+(week+1)+'-'+(i+1),fields,canonical:{...fields,schoolId,lecturerUid:uid,studentUids:[],source:'manual'}};
  })).flat();
}
function issueIndependentInvite(tx,db,scope,stamp,termEnd,previous){
  const invites=db.collection('independent_invites');
  const code='qrc1.'+randomBytes(16).toString('hex'),digest=hash(code);
  const expiresAt=new Date(Math.min(termEnd,stamp.getTime()+7*day));
  if(previous?.digest)tx.delete(invites.doc(previous.digest));
  tx.create(invites.doc(digest),{classId:scope.id,expiresAt});
  tx.set(scope.collection('private').doc('invite'),{code,digest,expiresAt});
  return {code,expiresAt:expiresAt.toISOString()};
}
function createIndependentRepository(db,now=()=>new Date()){
  const membership=(uid,id,role)=>db.collection('users').doc(uid).collection('memberships').doc(role+'__'+id);
  const invites=db.collection('independent_invites');
  const view=(scope,uid,role,id)=>scope.collection('schedule_views').doc(uid).collection('roles').doc(role).collection('sessions').doc(id);
  const privateInvite=scope=>scope.collection('private').doc('invite');
  const issue=(tx,scope,stamp,termEnd,previous)=>issueIndependentInvite(tx,db,scope,stamp,termEnd,previous);
  return async(uid,action,data)=>{
    const stamp=now();
    if(action==='create'){
      const id='self-'+hash(uid+':'+data.requestId).slice(0,32),scope=scopeRef(db,id);
      return db.runTransaction(async tx=>{
      await assertAccountOpen(tx,db,uid);
        const current=(await tx.get(scope)).data();
        if(current){
          if(current.kind!=='independent'||current.ownerUid!==uid)fail(409,'CLASS_UNAVAILABLE','Class unavailable.');
          return classDto(id,current,stamp);
        }
        if(data.meetings.some(s=>s.startAt<=stamp)||data.termStartAt.getTime()>stamp.getTime()+365*day)
          fail(400,'INVALID_CLASS_TIME','Choose future lessons within the next year.');
        // Serialize creations for this account and bound the number of classes created in a day.
        const usage=db.collection('independent_usage').doc(uid);
        const old=(await tx.get(usage)).data()||{},date=stamp.toISOString().slice(0,10);
        const count=old.date===date?old.count:0;
        if(!Number.isInteger(count)||count>=10)fail(429,'CLASS_LIMIT','Daily class creation limit reached.');
        const record={kind:'independent',status:'active',ownerUid:uid,name:data.title,title:data.title,schoolName:data.schoolName,
          courseCode:data.courseCode,sectionCode:data.sectionCode,academicYear:data.academicYear,semester:data.semester,
          termStartAt:data.termStartAt,termEndAt:data.termEndAt,termWeeks:data.weeks,studentCount:0,studentUids:[],createdAt:stamp};
        const lock=await readScheduleLock(tx,db,uid);
        const rows=occurrences(data,uid,id);
        await assertLecturerAvailability(tx,db,uid,rows.map(r=>r.canonical));
        touchScheduleLock(tx,lock,stamp);
        tx.create(scope,record);
        tx.set(usage,{date,count:count+1});
        tx.create(membership(uid,id,'lecturer'),grantFor(id,record,'lecturer',stamp));
        tx.create(scope.collection('api_config').doc('schedule'),{mode:'manual',timeZone:zone});
        for(const row of rows){
          tx.create(scope.collection('timetable_sessions').doc(row.id),row.canonical);
          tx.create(view(scope,uid,'lecturer',row.id),row.fields);
        }
        issue(tx,scope,stamp,data.termEndAt.getTime());
        return classDto(id,record,stamp);
      });
    }
    if(action==='join'||action==='join-preview'){
      const digest=hash(data.code);
      return db.runTransaction(async tx=>{
      await assertAccountOpen(tx,db,uid);
        const invite=(await tx.get(invites.doc(digest))).data();
        if(!invite||!independentId(invite.classId)||millis(invite.expiresAt)<=stamp.getTime())
          fail(404,'INVITE_UNAVAILABLE','Invalid or expired class invite.');
        const id=invite.classId,scope=scopeRef(db,id);
        if(data.expectedClassId&&data.expectedClassId!==id)fail(409,'INVITE_CHANGED','The invitation does not match the confirmed class.');
        const [s,g,secret]=await tx.getAll(scope,membership(uid,id,'student'),privateInvite(scope));
        const record=s.data();
        if(record?.kind!=='independent'||record.status!=='active'||secret.data()?.digest!==digest)
          fail(404,'INVITE_UNAVAILABLE','Invalid or expired class invite.');
        if(record.ownerUid===uid)fail(409,'OWN_CLASS','Cannot join your own class as a student.');
        if(g.exists&&g.data()?.status==='active'&&g.data()?.kind==='independent')
          return {...classDto(id,record,stamp),alreadyJoined:true};
        if(g.exists)fail(403,'MEMBERSHIP_REQUIRED','Membership unavailable.');
        assertTermWritable(record,stamp.getTime());
        if(!Number.isInteger(record.studentCount)||record.studentCount>=cap||!Array.isArray(record.studentUids)||record.studentUids.length!==record.studentCount||record.studentUids.includes(uid))
          fail(409,'CLASS_FULL','Class capacity reached.');
        const sessions=(await tx.get(scope.collection('timetable_sessions').where('startAt','>',stamp)
          .orderBy('startAt').limit(151))).docs;
        if(sessions.length>150)fail(409,'CLASS_LIMIT','Too many future lessons.');
        const future=sessions.filter(d=>d.data().status!=='cancelled');
        if(!future.length)fail(409,'CLASS_ENDED','No future lessons remain.');
        if(action==='join-preview')return {...classDto(id,record,stamp),alreadyJoined:false,
          upcomingCount:future.length,upcoming:future.slice(0,6).map(d=>({startAt:new Date(millis(d.data().startAt)).toISOString(),
            endAt:new Date(millis(d.data().endAt)).toISOString(),room:String(d.data().room||'').slice(0,120)}))};
        for(const doc of future){
          const lesson=doc.data(),{studentUids,lecturerUid,schoolId,source,...fields}=lesson;
          if(schoolId!==id||lecturerUid!==record.ownerUid||!Array.isArray(studentUids)||studentUids.length>=cap||studentUids.includes(uid))
            fail(409,'CLASS_UNAVAILABLE','Class roster unavailable.');
        }
        // Membership and every future projection are committed atomically.
        // No attendance for past lessons is backfilled for a late enrollee.
        tx.create(membership(uid,id,'student'),grantFor(id,record,'student',stamp));
        tx.update(scope,{studentCount:record.studentCount+1,studentUids:[...record.studentUids,uid]});
        tx.set(scope.collection('api_config').doc('schedule'),{lastChangedAt:stamp},{merge:true});
        for(const doc of future){
          const {studentUids,lecturerUid,schoolId,source,createdBy,createdAt,...fields}=doc.data();
          tx.update(doc.ref,{studentUids:[...studentUids,uid]});
          tx.create(view(scope,uid,'student',doc.id),fields);
        }
        return {...classDto(id,{...record,studentCount:record.studentCount+1},stamp),alreadyJoined:false};
      });
    }
    const id=data.classId,scope=scopeRef(db,id);
    return db.runTransaction(async tx=>{
      await assertAccountOpen(tx,db,uid);
      const [s,g,secret]=await tx.getAll(scope,membership(uid,id,'lecturer'),privateInvite(scope));
      const record=s.data(),grant=g.data(),previous=secret.data();
      if(record?.kind!=='independent'||record.status!=='active'||record.ownerUid!==uid||
        grant?.kind!=='independent'||grant.status!=='active'||grant.role!=='lecturer')
        fail(403,'NOT_ASSIGNED','Only the class owner may manage invitations.');
      const dto=classDto(id,record,stamp);
      if(dto.archived){
        if(action==='rotate')assertTermWritable(record,stamp.getTime());
        return {...dto,code:null,expiresAt:null};
      }
      if(action==='rotate')return {...dto,...issue(tx,scope,stamp,millis(record.termEndAt),previous)};
      return {...dto,code:previous&&millis(previous.expiresAt)>stamp.getTime()?previous.code:null,
        expiresAt:previous?new Date(millis(previous.expiresAt)).toISOString():null};
    });
  };
}
module.exports={parseIndependent,createIndependentRepository,occurrences,classDto,grantFor,issueIndependentInvite};
