'use strict';
const {assertAccountOpen}=require('./account-state.cjs');
const {assertLecturerAvailability,readScheduleLock,touchScheduleLock}=require('./teaching-schedule.cjs');
const {scopeRef,independentId,fixedTermId,assertTermWritable}=require('./class-scope.cjs');
const {randomBytes}=require('node:crypto');
const {TimetableError,parseIso,assertNoConflicts,metadataDto}=require('./timetable.cjs');
const {millis}=require('./attendance.cjs');
const {writeNotification,activeRecipients}=require('./notifications.cjs');
const fail=(status,code,message)=>{throw new TimetableError(status,code,message);};
const bad=()=>fail(400,'INVALID_LESSON_CHANGE','Invalid lesson change.');
const lessonId=/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/;
const uidPattern=/^[A-Za-z0-9_-]{1,128}$/;
const auditId=/^[a-f0-9]{32}$/;
const clean=(v,max,min=1)=>typeof v==='string'&&v.length<=max&&v.trim().length>=min&&!/[\x00-\x1f\x7f]/.test(v);
const cancelled=l=>l?.status==='cancelled';
function parseLessonChange(action,body){
  if(!body||typeof body!=='object'||Array.isArray(body))bad();
  const fields={cancel:['lessonId','reason'],makeup:['lessonId','reason','startAt','room'],audit:['cursor']}[action];
  if(!fields||Object.keys(body).some(k=>!fields.includes(k)))bad();
  if(action==='audit'){
    if(body.cursor!==undefined&&(typeof body.cursor!=='string'||!auditId.test(body.cursor)))bad();
    return body.cursor?{cursor:body.cursor}:{};
  }
  if(typeof body.lessonId!=='string'||!lessonId.test(body.lessonId)||!clean(body.reason,300,3))bad();
  const data={lessonId:body.lessonId,reason:body.reason.trim()};
  if(action==='cancel')return data;
  const start=parseIso(body.startAt);
  if(!start||!clean(body.room,120))bad();
  return {...data,startAt:start,room:body.room.trim()};
}
function students(l){
  const rows=l.studentUids;
  if(!Array.isArray(rows)||rows.length>120||rows.some(uid=>typeof uid!=='string'||!uidPattern.test(uid))||
    new Set(rows).size!==rows.length||rows.includes(l.lecturerUid))
    fail(409,'LESSON_UNAVAILABLE','Lesson roster needs administrator review.');
  return rows;
}
function timing(l){
  const start=millis(l.startAt),end=millis(l.endAt);
  if(!Number.isFinite(start)||!Number.isFinite(end)||end<=start||end-start>12*3600000)
    fail(409,'LESSON_UNAVAILABLE','Lesson timing needs administrator review.');
  return {start,end};
}
function summary(id,l){
  const {start,end}=timing(l);
  return {lessonId:id,title:String(l.title||'').slice(0,180),room:String(l.room||'').slice(0,120),sectionCode:String(l.sectionCode||'').slice(0,80),
    startAt:new Date(start).toISOString(),endAt:new Date(end).toISOString(),
    status:cancelled(l)?'cancelled':'scheduled',...(l.makeupOf?{makeupOf:l.makeupOf}:{}),
    ...(l.makeupLessonId?{makeupLessonId:l.makeupLessonId}:{})};
}
function createLessonChangesRepository(db,now=()=>new Date(),lookupNames=async()=>new Map()){
  return async(uid,schoolId,action,data)=>{
    const school=scopeRef(db,schoolId);
    const canonical=school.collection('timetable_sessions');
    const config=school.collection('api_config').doc('schedule');
    const audit=school.collection('lesson_change_audit');
    const membership=(who,role)=>db.collection('users').doc(who).collection('memberships').doc(role+'__'+schoolId);
    const projection=(who,role,id)=>school.collection('schedule_views').doc(who)
      .collection('roles').doc(role).collection('sessions').doc(id);
    function project(tx,id,lesson,fields,create=false){
      for(const {who,role} of [{who:lesson.lecturerUid,role:'lecturer'},
        ...students(lesson).map(who=>({who,role:'student'}))]){
        const ref=projection(who,role,id);
        if(create)tx.create(ref,fields);else tx.update(ref,fields);
      }
    }
    const result=await db.runTransaction(async tx=>{
      await assertAccountOpen(tx,db,uid);
      const schoolDoc=await tx.get(school);
      if(!schoolDoc.exists||(schoolDoc.data().status!=null&&schoolDoc.data().status!=='active'))
        fail(404,'SCHOOL_UNAVAILABLE','School not available.');
      if(action==='audit'){
        if(independentId(schoolId))fail(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
        const [grant,legacy]=await tx.getAll(db.collection('users').doc(uid).collection('school_admins').doc(schoolId),
          db.collection('admins').doc(uid));
        const g=grant.data(),l=legacy.data();
        if(!(g?.role==='school_admin'&&g.status==='active'&&g.schoolId===schoolId)&&
          !(l?.role==='admin'&&l.schoolId===schoolId))
          fail(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
        let q=audit.orderBy('createdAt','desc').limit(51);
        if(data.cursor){
          const cursor=await tx.get(audit.doc(data.cursor));
          if(!cursor.exists)bad();
          q=q.startAfter(cursor);
        }
        const docs=(await tx.get(q)).docs;
        return {schoolId,items:docs.slice(0,50).map(doc=>{
          const d=doc.data();
          return {id:doc.id,action:d.action,actorUid:d.actorUid,reason:d.reason,lesson:d.lesson,
            ...(d.originalLesson?{originalLesson:d.originalLesson}:{}),createdAt:new Date(millis(d.createdAt)).toISOString()};
        }),nextCursor:docs.length>50?docs[49].id:null};
      }
      const [member,conf,sourceDoc]=await tx.getAll(membership(uid,'lecturer'),config,canonical.doc(data.lessonId));
      const grant=member.data(),cfg=conf.data(),source=sourceDoc.data();
      if(grant?.status!=='active'||grant.schoolId!==schoolId||grant.role!=='lecturer')
        fail(403,'MEMBERSHIP_REQUIRED','Active lecturer membership required.');
      if(!source||source.schoolId!==schoolId||source.lecturerUid!==uid)
        fail(403,'NOT_ASSIGNED','Only the assigned lecturer may change this lesson.');
      if(!['demo','manual'].includes(cfg?.mode))
        fail(409,'SOURCE_LOCKED','School timetable is not editable.');
      const roster=students(source),{start,end}=timing(source),stamp=now(),instant=stamp.getTime();
      assertTermWritable(schoolDoc.data(),instant);
      const lock=await readScheduleLock(tx,db,uid);
      const eventId=randomBytes(16).toString('hex');
      if(action==='cancel'){
        if(cancelled(source))fail(409,'LESSON_CHANGED','Lesson is already cancelled.');
        if(instant>=end)fail(409,'LESSON_ENDED','An ended lesson cannot be cancelled.');
        // All reads precede writes. Attendance transactions also read the
        // canonical lesson, so a simultaneous open/check-in conflicts.
        const rounds=(await tx.get(school.collection('attendance_rounds').where('lessonId','==',data.lessonId).limit(51))).docs;
        if(rounds.length>50)fail(409,'ATTENDANCE_EXISTS','Attendance needs administrator review.');
        const correction=(await tx.get(school.collection('attendance_corrections').doc(data.lessonId)
          .collection('students').limit(1))).docs;
        const evidence=await Promise.all(rounds.map(r=>tx.get(r.ref.collection('records').limit(1))));
        if(correction.length||evidence.some(s=>s.docs.length))
          fail(409,'ATTENDANCE_EXISTS','Cancel only before attendance has been recorded.');
        let original=null;
        if(source.makeupOf){
          original=(await tx.get(canonical.doc(source.makeupOf))).data();
          if(!original||!cancelled(original)||original.schoolId!==schoolId||original.lecturerUid!==uid||
            original.makeupLessonId!==data.lessonId)
            fail(409,'LESSON_CHANGED','The original lesson linkage needs review.');
          students(original);
        }
        const recipients=await activeRecipients(tx,db,schoolId,roster,'student');
        const update={status:'cancelled',cancellationReason:data.reason,cancelledAt:stamp};
        touchScheduleLock(tx,lock,stamp);
        tx.update(sourceDoc.ref,{...update,cancelledBy:uid});
        project(tx,data.lessonId,source,update);
        if(original){
          // Keep the historical makeup and free the original for a new one.
          tx.update(canonical.doc(source.makeupOf),{makeupLessonId:null});
          project(tx,source.makeupOf,original,{makeupLessonId:null});
        }
        for(const round of rounds)if(round.data().state==='open')
          tx.update(round.ref,{state:'closed',closedAt:stamp});
        const lesson={...source,...update};
        tx.create(audit.doc(eventId),{action:'cancel',actorUid:uid,reason:data.reason,
          lesson:summary(data.lessonId,lesson),...(original?{originalLesson:summary(source.makeupOf,original)}:{}),createdAt:stamp});
        for(const student of recipients)writeNotification(tx,school,{schoolId,uid:student,role:'student',
          eventKey:'lesson-change:'+eventId,type:'lesson_cancelled',lessonId:data.lessonId,lessonTitle:source.title,
          lessonStartAt:new Date(start),lessonSectionCode:source.sectionCode,lessonRoom:source.room,changeReason:data.reason,createdAt:stamp});
        tx.set(config,{lastChangedAt:stamp},{merge:true});
        return {schoolId,...summary(data.lessonId,lesson)};
      }
      if(!cancelled(source)||source.makeupOf||source.makeupLessonId)
        fail(409,'MAKEUP_NOT_AVAILABLE','Choose a cancelled original lesson without an active makeup.');
      // Keep the original teaching duration and inherited roster. The client
      // cannot change class, lecturer, school, or end time.
      const startAt=data.startAt,endAt=new Date(startAt.getTime()+end-start);
      if(startAt.getTime()<=instant||startAt.getTime()<end||
        startAt.getTime()>instant+84*86400000)
        fail(400,'INVALID_MAKEUP_TIME','Choose a future time after the original lesson, within 12 weeks.');
      if(fixedTermId(schoolId)&&endAt.getTime()>millis(schoolDoc.data().termEndAt))
        fail(400,'INVALID_MAKEUP_TIME','Choose a makeup within the academic term.');
      const makeupRoster=independentId(schoolId)?students({studentUids:schoolDoc.data().studentUids,lecturerUid:uid}):roster;
      const nearby=(await tx.get(canonical.where('startAt','>=',new Date(startAt.getTime()-12*3600000))
        .where('startAt','<',endAt).orderBy('startAt').limit(501))).docs;
      if(nearby.length>500)fail(409,'IMPORT_WINDOW_TOO_LARGE','Timetable is too dense for safe automatic validation.');
      const existing=nearby.filter(d=>!cancelled(d.data())).map(doc=>{
        const l=doc.data(),t=timing(l);
        if(typeof l.room!=='string'||typeof l.lecturerUid!=='string'||l.schoolId!==schoolId)
          fail(409,'LESSON_UNAVAILABLE','Existing timetable needs administrator review.');
        return {...l,sessionId:doc.id,startAt:new Date(t.start),endAt:new Date(t.end),studentUids:students(l)};
      });
      const id='makeup-'+eventId;
      const meta=metadataDto(source);
      // Period and academic week describe the old time, not the replacement.
      delete meta.periodStart;delete meta.periodEnd;delete meta.academicWeek;
      const fields={...meta,semester:String(source.semester||'').slice(0,80),courseCode:String(source.courseCode||'').slice(0,80),title:String(source.title||'').slice(0,180),
        room:data.room,startAt,endAt,status:'scheduled',makeupOf:data.lessonId};
      const next={...fields,schoolId,lecturerUid:uid,studentUids:makeupRoster,source:cfg.mode,createdBy:uid,createdAt:stamp};
      assertNoConflicts([{...next,sessionId:id}],existing);
      await assertLecturerAvailability(tx,db,uid,[next],{excludeScopeId:schoolId});
      const recipients=await activeRecipients(tx,db,schoolId,makeupRoster,'student');
      touchScheduleLock(tx,lock,stamp);
      tx.create(canonical.doc(id),next);
      project(tx,id,next,fields,true);
      tx.update(sourceDoc.ref,{makeupLessonId:id});
      project(tx,data.lessonId,source,{makeupLessonId:id});
      tx.create(audit.doc(eventId),{action:'makeup',actorUid:uid,reason:data.reason,
        lesson:summary(id,next),originalLesson:summary(data.lessonId,source),createdAt:stamp});
      for(const student of recipients)writeNotification(tx,school,{schoolId,uid:student,role:'student',
        eventKey:'lesson-change:'+eventId,type:'makeup_scheduled',lessonId:id,lessonTitle:source.title,
        lessonStartAt:startAt,lessonSectionCode:source.sectionCode,lessonRoom:data.room,changeReason:data.reason,createdAt:stamp});
      // Serialize all edits and imports against the same per-school config.
      tx.set(config,{lastChangedAt:stamp},{merge:true});
      return {schoolId,...summary(id,next)};
    });
    if(action==='audit'&&result.items.length){
      try{
        const names=await lookupNames([...new Set(result.items.map(r=>r.actorUid))]);
        result.items=result.items.map(r=>({...r,actorName:typeof names.get(r.actorUid)==='string'?names.get(r.actorUid).slice(0,160):''}));
      }catch(_){/* The audit remains visible with actor UID if names are unavailable. */}
    }
    return result;
  };
}
module.exports={parseLessonChange,createLessonChangesRepository};
