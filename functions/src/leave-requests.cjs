'use strict';
const {scopeRef,scopeWeek,validWeekOffset,termArchived,assertTermWritable}=require('./class-scope.cjs');
const {AttendanceError,millis}=require('./attendance.cjs');
const {validTimeZone}=require('./timetable.cjs');
const {writeNotification}=require('./notifications.cjs');
const fail=(status,code,message)=>{throw new AttendanceError(status,code,message);};
const invalid=()=>fail(400,'INVALID_LEAVE','Invalid leave request.');
const forbidden=()=>fail(403,'NOT_ASSIGNED','You are not assigned to this lesson.');
const lessonPattern=/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/;
const uidPattern=/^[A-Za-z0-9_-]{1,128}$/;
const roles=['student','lecturer'];
const states=['pending','approved','rejected','withdrawn'];
const validString=(v,max,min=0)=>typeof v==='string'&&v.length<=max&&v.trim().length>=min&&
  !/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/.test(v);
function parseLeave(action,body,schoolId){
  if(!body||typeof body!=='object'||Array.isArray(body))invalid();
  const fields={week:['role','weekOffset'],lesson:['role','lessonId'],
    submit:['lessonId','reason'],withdraw:['lessonId'],
    review:['lessonId','studentUid','decision','reason']}[action];
  if(!fields||Object.keys(body).some(k=>!fields.includes(k)))invalid();
  if(action==='week'){
    if(!roles.includes(body.role)||!validWeekOffset(body.weekOffset,schoolId))invalid();
    return {role:body.role,weekOffset:body.weekOffset};
  }
  if(typeof body.lessonId!=='string'||!lessonPattern.test(body.lessonId))invalid();
  if(action==='lesson'){
    if(!roles.includes(body.role))invalid();
    return {role:body.role,lessonId:body.lessonId};
  }
  if(action==='submit'){
    if(!validString(body.reason,500,5))invalid();
    return {lessonId:body.lessonId,reason:body.reason.trim()};
  }
  if(action==='withdraw')return {lessonId:body.lessonId};
  if(typeof body.studentUid!=='string'||!uidPattern.test(body.studentUid)||
    !['approved','rejected'].includes(body.decision)||!validString(body.reason??'',200,body.decision==='rejected'?3:0))invalid();
  return {lessonId:body.lessonId,studentUid:body.studentUid,decision:body.decision,reason:(body.reason??'').trim()};
}
function leaveRole(action,data){
  return ['week','lesson'].includes(action)?data.role:action==='review'?'lecturer':'student';
}
function hours(policy){
  return Number.isInteger(policy?.postLessonRequestHours)&&policy.postLessonRequestHours>=0&&
    policy.postLessonRequestHours<=72?policy.postLessonRequestHours:24;
}
function info(id,lesson){
  const start=millis(lesson.startAt),end=millis(lesson.endAt);
  if(!Number.isFinite(start)||!Number.isFinite(end)||end<=start)
    fail(409,'LESSON_UNAVAILABLE','Lesson timing needs administrator review.');
  return {lessonId:id,title:String(lesson.title||'').slice(0,180),room:String(lesson.room||'').slice(0,120),
    startAt:new Date(start).toISOString(),endAt:new Date(end).toISOString()};
}
function roster(lesson){
  const rows=lesson.studentUids;
  if(!Array.isArray(rows)||rows.length>120||rows.some(s=>typeof s!=='string'||!uidPattern.test(s))||
    new Set(rows).size!==rows.length)fail(409,'LESSON_UNAVAILABLE','Lesson roster needs administrator review.');
  return rows;
}
function activeMember(doc,schoolId,role){
  const grant=doc.data();
  return grant&&grant.status==='active'&&grant.schoolId===schoolId&&grant.role===role;
}
function requestDto(value){
  if(!states.includes(value.status)||!Number.isFinite(millis(value.createdAt)))
    fail(409,'INVALID_LEAVE_RECORD','Leave request needs administrator review.');
  const dto={status:value.status,reason:value.reason,createdAt:new Date(millis(value.createdAt)).toISOString()};
  if(value.reviewedAt!=null){
    dto.reviewedAt=new Date(millis(value.reviewedAt)).toISOString();
    dto.reviewedBy=value.reviewedBy;
    dto.reviewReason=value.reviewReason||'';
  }
  if(value.withdrawnAt!=null)dto.withdrawnAt=new Date(millis(value.withdrawnAt)).toISOString();
  return dto;
}
function createLeaveRepository(db,now=()=>new Date(),lookupNames=async()=>new Map()){
  return async(uid,schoolId,action,data)=>{
    const school=scopeRef(db,schoolId),role=leaveRole(action,data);
    const membership=(who,r)=>db.collection('users').doc(who).collection('memberships').doc(r+'__'+schoolId);
    const lessons=school.collection('timetable_sessions');
    const requests=id=>school.collection('leave_requests').doc(id).collection('students');
    const result=await db.runTransaction(async tx=>{
      const [schoolDoc,memberDoc,configDoc,policyDoc]=await tx.getAll(school,membership(uid,role),
        school.collection('api_config').doc('schedule'),school.collection('api_config').doc('leave'));
      if(!schoolDoc.exists||(schoolDoc.data().status!=null&&schoolDoc.data().status!=='active'))
        fail(404,'SCHOOL_UNAVAILABLE','School not available.');
      if(!activeMember(memberDoc,schoolId,role))fail(403,'MEMBERSHIP_REQUIRED','Active school membership required.');
      const config=configDoc.data()||{},timeZone=validTimeZone(config.timeZone)?config.timeZone:'UTC';
      const instant=now().getTime(),grace=hours(policyDoc.data());
      const deadline=l=>millis(l.endAt)+grace*3600000;
      const assigned=l=>l&&l.schoolId===schoolId&&(role==='lecturer'?l.lecturerUid===uid:roster(l).includes(uid));
      const validRequest=(r,id,student)=>r&&r.lessonId===id&&r.studentUid===student&&r.schoolId===schoolId;
      function studentView(id,l,request){
        return {...info(id,l),canSubmit:!termArchived(schoolDoc.data(),instant)&&!request&&instant<=deadline(l),
          deadline:new Date(deadline(l)).toISOString(),request:request?requestDto(request):null};
      }
      if(action==='week'){
        const window=scopeWeek(schoolDoc.data(),new Date(instant),timeZone,data.weekOffset);
        const base={schoolId,role,timeZone,source:['demo','manual'].includes(config.mode)?config.mode:'unconfigured',
          weekStart:window.weekStart,weekEnd:window.weekEnd};
        if(base.source==='unconfigured')return {...base,items:[],truncated:false};
        const projection=school.collection('schedule_views').doc(uid).collection('roles').doc(role).collection('sessions');
        const docs=(await tx.get(projection.where('startAt','>=',window.from).where('startAt','<',window.to)
          .orderBy('startAt').limit(51))).docs;
        const refs=docs.slice(0,50).map(d=>lessons.doc(d.id));
        const canonical=refs.length?await tx.getAll(...refs):[];
        const rows=canonical.filter(d=>assigned(d.data())&&d.data().status!=='cancelled'&&millis(d.data().startAt)>=window.from.getTime()&&
          millis(d.data().startAt)<window.to.getTime());
        let items;
        if(role==='student'){
          const own=rows.length?await tx.getAll(...rows.map(d=>requests(d.id).doc(uid))):[];
          items=rows.map((d,i)=>{
            const request=own[i].data();
            if(request&&!validRequest(request,d.id,uid))fail(409,'INVALID_LEAVE_RECORD','Leave request needs administrator review.');
            return studentView(d.id,d.data(),request);
          });
        }else{
          items=await Promise.all(rows.map(async d=>{
            const students=new Set(roster(d.data()));
            const pending=(await tx.get(requests(d.id).where('status','==','pending').limit(121))).docs;
            if(pending.length>120)fail(409,'INVALID_LEAVE_RECORD','Leave requests need administrator review.');
            return {...info(d.id,d.data()),pendingCount:pending.filter(r=>students.has(r.id)&&validRequest(r.data(),d.id,r.id)).length};
          }));
        }
        items.sort((a,b)=>a.startAt.localeCompare(b.startAt));
        return {...base,items,truncated:docs.length>50};
      }
      const id=data.lessonId,l=(await tx.get(lessons.doc(id))).data();
      if(!assigned(l))forbidden();
      if(l.status==='cancelled')fail(409,'LESSON_CANCELLED','This lesson has been cancelled.');
      const students=roster(l);
      if(action==='lesson'){
        if(role==='student'){
          const r=(await tx.get(requests(id).doc(uid))).data();
          if(r&&!validRequest(r,id,uid))fail(409,'INVALID_LEAVE_RECORD','Leave request needs administrator review.');
          return {schoolId,role,timeZone,...studentView(id,l,r),archived:termArchived(schoolDoc.data(),instant)};
        }
        const docs=(await tx.get(requests(id).limit(121))).docs;
        if(docs.length>120)fail(409,'INVALID_LEAVE_RECORD','Leave requests need administrator review.');
        const items=docs.filter(d=>students.includes(d.id)&&validRequest(d.data(),id,d.id))
          .map(d=>({studentUid:d.id,...requestDto(d.data())}))
          .sort((a,b)=>Number(b.status==='pending')-Number(a.status==='pending')||b.createdAt.localeCompare(a.createdAt));
        return {schoolId,role,timeZone,...info(id,l),items,archived:termArchived(schoolDoc.data(),instant)};
      }
      assertTermWritable(schoolDoc.data(),instant);
      const student=role==='student'?uid:data.studentUid;
      if(!students.includes(student))forbidden();
      const ref=requests(id).doc(student),old=(await tx.get(ref)).data();
      if(old&&!validRequest(old,id,student))fail(409,'INVALID_LEAVE_RECORD','Leave request needs administrator review.');
      const stamp=new Date(instant);
      if(action==='submit'){
        if(old)fail(409,'LEAVE_EXISTS','A request already exists for this lesson.');
        if(instant>deadline(l))fail(409,'LEAVE_DEADLINE','The leave request deadline has passed.');
        const next={schoolId,lessonId:id,studentUid:uid,status:'pending',reason:data.reason,createdAt:stamp};
        const teacherActive=typeof l.lecturerUid==='string'&&uidPattern.test(l.lecturerUid)&&
          activeMember(await tx.get(membership(l.lecturerUid,'lecturer')),schoolId,'lecturer');
        tx.create(ref,next);
        if(teacherActive)writeNotification(tx,school,{schoolId,uid:l.lecturerUid,role:'lecturer',
          eventKey:'leave-submit:'+id+':'+uid,type:'leave_submitted',lessonId:id,lessonTitle:l.title,createdAt:stamp});
        tx.create(ref.collection('history').doc('1'),{status:'pending',changedAt:stamp,changedBy:uid});
        return {schoolId,lessonId:id,request:requestDto(next)};
      }
      if(!old||old.status!=='pending')fail(409,'LEAVE_CHANGED','The request has already been processed.');
      if(action==='withdraw'){
        const next={...old,status:'withdrawn',withdrawnAt:stamp};
        tx.update(ref,{status:'withdrawn',withdrawnAt:stamp});
        tx.create(ref.collection('history').doc('2'),{status:'withdrawn',changedAt:stamp,changedBy:uid});
        return {schoolId,lessonId:id,request:requestDto(next)};
      }
      // Reviewer comes from the authenticated assigned lecturer; no client actor.
      if(!activeMember(await tx.get(membership(student,'student')),schoolId,'student'))
        fail(403,'MEMBERSHIP_REQUIRED','Student membership is no longer active.');
      const update={status:data.decision,reviewedAt:stamp,reviewedBy:uid,reviewReason:data.reason};
      tx.update(ref,update);
      writeNotification(tx,school,{schoolId,uid:student,role:'student',eventKey:'leave-review:'+id,
        type:'leave_'+data.decision,lessonId:id,lessonTitle:l.title,createdAt:stamp});
      tx.create(ref.collection('history').doc('2'),{status:data.decision,changedAt:stamp,changedBy:uid,reason:data.reason});
      return {schoolId,lessonId:id,studentUid:student,request:requestDto({...old,...update})};
    });
    if(action==='lesson'&&role==='lecturer'&&result.items.length){
      const names=await lookupNames(result.items.map(r=>r.studentUid));
      result.items=result.items.map(r=>({...r,name:typeof names.get(r.studentUid)==='string'?names.get(r.studentUid).slice(0,160):''}));
    }
    return result;
  };
}
module.exports={parseLeave,leaveRole,createLeaveRepository};
