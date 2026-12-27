'use strict';
const {scopeRef,scopeWeek,validWeekOffset,termArchived,assertTermWritable,independentId}=require('./class-scope.cjs');
const {accountOpen,controlRef}=require('./account-state.cjs');
const {AttendanceError,attendanceBounds,graceMinutes,active,millis}=require('./attendance.cjs');
const {validTimeZone}=require('./timetable.cjs');
const fail=(status,code,message)=>{throw new AttendanceError(status,code,message);};
const bad=()=>fail(400,'INVALID_RECORD_REQUEST','Invalid attendance records request.');
const forbidden=()=>fail(403,'NOT_ASSIGNED','You are not assigned to this lesson.');
const lessonIdPattern=/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/;
const uidPattern=/^[A-Za-z0-9_-]{1,128}$/;
const official=['present','late','absent','excused'];
const statuses=[...official,'pending','unrecorded'];
function parseRecords(action,body,schoolId) {
  if(!body||typeof body!=='object'||Array.isArray(body))bad();
  const allowed={
    'records-week':['role','weekOffset'],
    'records-lesson':['lessonId'],
    'records-correct':['lessonId','studentUid','status','reason','expectedRevision'],
    'records-history':['lessonId','studentUid'],
  }[action];
  if(!allowed||Object.keys(body).some(k=>!allowed.includes(k)))bad();
  if(action==='records-week'){
    if(!['student','lecturer'].includes(body.role)||!validWeekOffset(body.weekOffset,schoolId))bad();
    return {role:body.role,weekOffset:body.weekOffset};
  }
  if(typeof body.lessonId!=='string'||!lessonIdPattern.test(body.lessonId))bad();
  if(action==='records-lesson')return {lessonId:body.lessonId};
  if(typeof body.studentUid!=='string'||!uidPattern.test(body.studentUid))bad();
  if(action==='records-history')return {lessonId:body.lessonId,studentUid:body.studentUid};
  const {status,reason,expectedRevision}=body;
  if(!official.includes(status)||typeof reason!=='string'||reason.trim().length<3||reason.length>200||
    /[\x00-\x1f\x7f]/.test(reason)||!Number.isSafeInteger(expectedRevision)||expectedRevision<0||expectedRevision>=1000000)bad();
  return {lessonId:body.lessonId,studentUid:body.studentUid,status,reason:reason.trim(),expectedRevision};
}
function countStatuses(rows){
  const counts=Object.fromEntries(statuses.map(s=>[s,0]));
  for(const r of rows)if(statuses.includes(r.status))counts[r.status]++;
  return counts;
}
function rate(counts){
  const denominator=counts.present+counts.late+counts.absent;
  return denominator ? Math.round(100*(counts.present+counts.late)/denominator) : null;
}
// One lesson, not one QR round. Supplemental QR cannot turn an earlier absence
// into an on-time result; any regular on-time record remains on-time.
function aggregate({records,override,approvedLeave,hasRounds,finalized}){
  if(override&&official.includes(override.status)&&Number.isSafeInteger(override.revision)){
    return {status:override.status,method:'manual',revision:override.revision,
      reason:override.reason,recordedAt:new Date(millis(override.updatedAt)).toISOString()};
  }
  const valid=records.filter(r=>['present','late'].includes(r.status)&&Number.isFinite(millis(r.recordedAt)))
    .map(r=>({...r,effective:r.kind==='supplemental'?'late':r.status}));
  valid.sort((a,b)=>(a.effective==='present'?0:1)-(b.effective==='present'?0:1)||millis(a.recordedAt)-millis(b.recordedAt));
  if(valid.length)return {status:valid[0].effective,method:'qr',revision:0,
    recordedAt:new Date(millis(valid[0].recordedAt)).toISOString()};
  // An approved leave applies only when no actual check-in or explicit manual result exists.
  if(approvedLeave?.status==='approved'&&Number.isFinite(millis(approvedLeave.reviewedAt)))
    return {status:'excused',method:'leave',revision:0,
      recordedAt:new Date(millis(approvedLeave.reviewedAt)).toISOString()};
  return {status:!finalized?'pending':hasRounds?'absent':'unrecorded',method:'automatic',revision:0};
}
function meta(id,lesson){
  const start=millis(lesson.startAt),end=millis(lesson.endAt);
  if(!Number.isFinite(start)||!Number.isFinite(end)||end<=start)
    fail(409,'LESSON_UNAVAILABLE','Lesson needs administrator review.');
  return {lessonId:id,title:String(lesson.title||'').slice(0,180),
    room:String(lesson.room||'').slice(0,120),startAt:new Date(start).toISOString(),endAt:new Date(end).toISOString()};
}
function roster(lesson){
  if(!Array.isArray(lesson.studentUids)||lesson.studentUids.length>120||
    lesson.studentUids.some(uid=>typeof uid!=='string'||!uidPattern.test(uid))||
    new Set(lesson.studentUids).size!==lesson.studentUids.length)
    fail(409,'LESSON_UNAVAILABLE','Lesson roster needs administrator review.');
  return lesson.studentUids;
}
// One canonical evidence reader shared by records and the student timetable.
// Only the requested student document(s) are read unless the assigned lecturer
// is viewing the full roster.
async function readLessonResults(tx,school,schoolId,id,lesson,students,instant,grace,fullRoster=false){
  const rounds=school.collection('attendance_rounds');
  const roundDocs=(await tx.get(rounds.where('lessonId','==',id).limit(51))).docs;
  if(roundDocs.length>50)fail(409,'TOO_MANY_ROUNDS','Attendance needs administrator review.');
  const validRounds=roundDocs.filter(d=>d.data().lecturerUid===lesson.lecturerUid);
  const bounds=attendanceBounds(lesson,grace);
  const finalized=instant>=Date.parse(bounds.extensionUntil)&&!validRounds.some(d=>active(d.data(),instant));
  const evidence=new Map(students.map(s=>[s,[]]));
  const correctionRefs=students.map(s=>school.collection('attendance_corrections').doc(id).collection('students').doc(s));
  const leaveRefs=students.map(s=>school.collection('leave_requests').doc(id).collection('students').doc(s));
  function collect(round,docs){
    for(const record of docs){
      const value=record.data();
      if(value&&value.uid===record.id&&evidence.has(record.id))
        evidence.get(record.id).push({...value,kind:round.data().kind==='supplemental'?'supplemental':'regular'});
    }
  }
  let overrides=[],leaves=[];
  if(!fullRoster){
    // Private result: use one bounded batch for the requested identities'
    // evidence, corrections and leave. All current callers request one student.
    // Keep the batch bounded even if a future caller supplies more students.
    const refs=[...correctionRefs,...leaveRefs,...validRounds.flatMap(d=>
      students.map(s=>d.ref.collection('records').doc(s)))];
    const snapshots=[];
    for(let i=0;i<refs.length;i+=240)snapshots.push(...await tx.getAll(...refs.slice(i,i+240)));
    overrides=snapshots.slice(0,students.length);
    leaves=snapshots.slice(students.length,students.length*2);
    for(let i=0;i<validRounds.length;i++){
      const offset=(i+2)*students.length;
      collect(validRounds[i],snapshots.slice(offset,offset+students.length));
    }
  }else{
    // Roster queries still detect an over-limit/corrupt round; do not replace
    // them with a read of only the expected roster. Bound query fan-out.
    for(let i=0;i<validRounds.length;i+=5){
      await Promise.all(validRounds.slice(i,i+5).map(async d=>{
        const docs=(await tx.get(d.ref.collection('records').limit(121))).docs;
        if(docs.length>120)fail(409,'LESSON_UNAVAILABLE','Attendance records need administrator review.');
        collect(d,docs);
      }));
    }
    const refs=[...correctionRefs,...leaveRefs];
    const snapshots=refs.length?await tx.getAll(...refs):[];
    overrides=snapshots.slice(0,students.length);
    leaves=snapshots.slice(students.length);
  }
  const ownLeaves=students.map((student,i)=>{
    const leave=leaves[i]?.data();
    return leave?.schoolId===schoolId&&leave.lessonId===id&&leave.studentUid===student?leave:null;
  });
  const rows=students.map((student,i)=>({studentUid:student,...aggregate({
    records:evidence.get(student),override:overrides[i]?.data(),
    approvedLeave:ownLeaves[i],hasRounds:validRounds.length>0,finalized})}));
  const activeUntil=validRounds.reduce((max,d)=>active(d.data(),instant)?Math.max(max,millis(d.data().expiresAt)):max,-Infinity);
  return {rows,hasRounds:validRounds.length>0,activeUntil:Number.isFinite(activeUntil)?new Date(activeUntil).toISOString():null,
    leaveStatuses:ownLeaves.map(leave=>['pending','approved','rejected','withdrawn'].includes(leave?.status)?leave.status:null)};
}
function createAttendanceRecordsRepository(db,now=()=>new Date(),lookupNames=async()=>new Map()){
  return async(uid,schoolId,action,data)=>{
    const school=scopeRef(db,schoolId);
    const role=action==='records-week'?data.role:'lecturer';
    const member=db.collection('users').doc(uid).collection('memberships').doc(role+'__'+schoolId);
    const lessons=school.collection('timetable_sessions');
    const corrections=school.collection('attendance_corrections');
    const result=await db.runTransaction(async tx=>{
      const [control,schoolDoc,memberDoc,policyDoc,scheduleDoc]=await tx.getAll(controlRef(db,uid),school,member,
        school.collection('api_config').doc('attendance'),school.collection('api_config').doc('schedule'));
      if(!accountOpen(control.data()))fail(403,'ACCOUNT_RESTRICTED','Account access restricted.');
      const grant=memberDoc.data();
      if(!schoolDoc.exists||(schoolDoc.data().status!=null&&schoolDoc.data().status!=='active'))
        fail(404,'SCHOOL_UNAVAILABLE','School not available.');
      if(!grant||grant.status!=='active'||grant.schoolId!==schoolId||grant.role!==role)
        fail(403,'MEMBERSHIP_REQUIRED','Active school membership required.');
      if(independentId(schoolId)&&(schoolDoc.data().kind!=='independent'||grant.kind!=='independent'||
        (role==='lecturer'&&schoolDoc.data().ownerUid!==uid)))fail(404,'SCHOOL_UNAVAILABLE','School not available.');
      const config=scheduleDoc.data()||{};
      const timeZone=validTimeZone(config.timeZone)?config.timeZone:'UTC';
      const instant=now().getTime(),grace=graceMinutes(policyDoc.data());
      const correctionRef=(id,student)=>corrections.doc(id).collection('students').doc(student);
      async function readResults(id,lesson,students,fullRoster=false){
        return (await readLessonResults(tx,school,schoolId,id,lesson,students,instant,grace,fullRoster)).rows;
      }
      if(action==='records-week'){
        const window=scopeWeek(schoolDoc.data(),new Date(instant),timeZone,data.weekOffset);
        if(!['demo','manual'].includes(config.mode))return {schoolId,role,timeZone,
          weekStart:window.weekStart,weekEnd:window.weekEnd,source:'unconfigured',items:[],
          counts:countStatuses([]),rate:null,truncated:false};
        const view=school.collection('schedule_views').doc(uid).collection('roles').doc(role).collection('sessions');
        const docs=(await tx.get(view.where('startAt','>=',window.from).where('startAt','<',window.to)
          .orderBy('startAt').limit(51))).docs;
        const refs=docs.slice(0,50).map(d=>lessons.doc(d.id));
        const canonical=refs.length?await tx.getAll(...refs):[];
        const rows=await Promise.all(canonical.map(async d=>{
          const l=d.data();
          if(!l||l.schoolId!==schoolId|| (role==='lecturer'?l.lecturerUid!==uid:!roster(l).includes(uid)))return null;
          const info=meta(d.id,l);
          if(millis(l.startAt)<window.from.getTime()||millis(l.startAt)>=window.to.getTime())return null;
          // Cancelled occurrences do not contribute to attendance denominators.
          if(l.status==='cancelled')return null;
          if(role==='lecturer')return {...info,studentCount:roster(l).length};
          const [own]=await readResults(d.id,l,[uid]);
          // The student response need not expose any other identity.
          const {studentUid,...record}=own;
          return {...info,...record};
        }));
        const items=rows.filter(Boolean).sort((a,b)=>a.startAt.localeCompare(b.startAt));
        const counts=countStatuses(items);
        return {schoolId,role,timeZone,weekStart:window.weekStart,weekEnd:window.weekEnd,source:config.mode,
          items,counts,rate:role==='student'?rate(counts):null,truncated:docs.length>50};
      }
      const id=data.lessonId,lesson=(await tx.get(lessons.doc(id))).data();
      if(!lesson||lesson.schoolId!==schoolId||lesson.lecturerUid!==uid)forbidden();
      if(lesson.status==='cancelled')fail(409,'LESSON_CANCELLED','This lesson has been cancelled.');
      const students=roster(lesson),info=meta(id,lesson);
      if(action==='records-lesson'){
        const rows=await readResults(id,lesson,students,true);
        return {schoolId,...info,timeZone,canCorrect:!termArchived(schoolDoc.data(),instant)&&instant>=millis(lesson.startAt),
          students:rows,counts:countStatuses(rows)};
      }
      if(!students.includes(data.studentUid))forbidden();
      const ref=correctionRef(id,data.studentUid);
      if(action==='records-history'){
        const history=await tx.get(ref.collection('history').orderBy('revision','desc').limit(31));
        return {schoolId,lessonId:id,studentUid:data.studentUid,truncated:history.docs.length>30,
          items:history.docs.slice(0,30).map(d=>{
            const h=d.data();
            return {revision:h.revision,previousStatus:h.previousStatus,status:h.status,reason:h.reason,
              changedBy:h.changedBy,changedAt:new Date(millis(h.changedAt)).toISOString()};
          })};
      }
      assertTermWritable(schoolDoc.data(),instant);
      if(instant<millis(lesson.startAt))fail(409,'CORRECTION_TOO_EARLY','The lesson has not started.');
      const [old]=await readResults(id,lesson,[data.studentUid]);
      if(old.revision!==data.expectedRevision)fail(409,'RECORD_CHANGED','Reload the latest attendance record.');
      const revision=old.revision+1,updatedAt=new Date(instant);
      tx.set(ref,{status:data.status,reason:data.reason,revision,updatedAt,updatedBy:uid});
      tx.create(ref.collection('history').doc(String(revision)),{
        revision,previousStatus:old.status,status:data.status,reason:data.reason,changedBy:uid,changedAt:updatedAt});
      return {schoolId,lessonId:id,studentUid:data.studentUid,status:data.status,revision};
    },action==='records-correct'?undefined:{readOnly:true});
    if(action==='records-lesson'&&result.students.length){
      const names=await lookupNames(result.students.map(s=>s.studentUid));
      result.students=result.students.map(s=>({...s,
        name:typeof names.get(s.studentUid)==='string'?names.get(s.studentUid).slice(0,160):''}));
    }
    return result;
  };
}
module.exports={parseRecords,aggregate,countStatuses,rate,readLessonResults,createAttendanceRecordsRepository};
