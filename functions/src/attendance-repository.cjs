'use strict';
const {accountOpen,controlRef}=require('./account-state.cjs');
const {scopeRef,independentId,assertTermWritable,termArchived}=require('./class-scope.cjs');
const {AttendanceError,newRound,roundView,active,verifyQr,verifyLocation,deviceKey,recordStatus,millis,graceMinutes,attendanceBounds}=require('./attendance.cjs');
const {writeNotification,activeRecipients}=require('./notifications.cjs');
const error=(status,code,message)=>{throw new AttendanceError(status,code,message);};

function createAttendanceRepository(db,now=()=>new Date()) {
  return async (uid,schoolId,action,data)=>{
    const school=scopeRef(db,schoolId);
    const role=action==='check-in'?'student':'lecturer';
    const membership=db.collection('users').doc(uid).collection('memberships').doc(role+'__'+schoolId);
    const lessons=school.collection('timetable_sessions');
    const rounds=school.collection('attendance_rounds');
    const locks=school.collection('attendance_locks');
    const checkIn=action==='check-in';
    const roundRef=checkIn&&data.token?.sessionId?rounds.doc(data.token.sessionId):null;
    const targetRef=checkIn?roundRef:lessons.doc(data.lessonId);
    // A non-transactional hint discovers the paths of dependent documents,
    // not their authorization or validity. Re-read the round inside the
    // write transaction and discard the hint if either locator changed.
    // This trades one extra round read for a shorter locked critical section.
    const hint=roundRef?(await roundRef.get()).data():null;
    const hintValid=typeof hint?.lessonId==='string'&&/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/.test(hint.lessonId)&&
      typeof hint.secret==='string'&&!!hint.secret;
    const hintRefs=hintValid?[lessons.doc(hint.lessonId),roundRef.collection('records').doc(uid),
      roundRef.collection('devices').doc(deviceKey(hint.secret,data.deviceId))]:[];
    return db.runTransaction(async tx=>{
      // Batch the independent authoritative reads within the SAME transaction.
      // A membership/round/lesson change must still serialize with check-in;
      // never cache security decisions or use a previously issued QR as a grant.
      const [control,schoolDoc,memberDoc,target,...hintDocs]=await tx.getAll(
        controlRef(db,uid),school,membership,...(targetRef?[targetRef]:[]),...hintRefs);
      if(!accountOpen(control.data()))error(403,'ACCOUNT_RESTRICTED','Account access restricted.');
      const root=schoolDoc.data(),member=memberDoc.data();
      if(!schoolDoc.exists||(root.status!=null&&root.status!=='active'))
        error(404,'SCHOOL_UNAVAILABLE','School not available.');
      if(!member||member.status!=='active'||member.schoolId!==schoolId||member.role!==role)
        error(403,'MEMBERSHIP_REQUIRED','Active school membership required.');
      if(independentId(schoolId)&&(root.kind!=='independent'||member.kind!=='independent'||
        (role==='lecturer'&&root.ownerUid!==uid)))error(404,'SCHOOL_UNAVAILABLE','School not available.');
      if(action!=='status'&&action!=='close')assertTermWritable(root,now().getTime());
      if(checkIn){
        const round=target?.data();
        if(!round||typeof round.lessonId!=='string')error(404,'SESSION_UNAVAILABLE','Attendance session not available.');
        if(data.lessonId&&data.lessonId!==round.lessonId)error(403,'WRONG_LESSON','QR code belongs to a different lesson.');
        const recordRef=roundRef.collection('records').doc(uid);
        const deviceRef=typeof round.secret==='string'&&round.secret?
          roundRef.collection('devices').doc(deviceKey(round.secret,data.deviceId)):null;
        const useHint=hintValid&&round.lessonId===hint.lessonId&&round.secret===hint.secret;
        const [lessonDoc,recordDoc,deviceDoc]=useHint?hintDocs:
          await tx.getAll(lessons.doc(round.lessonId),recordRef,...(deviceRef?[deviceRef]:[]));
        const lesson=lessonDoc.data();
        if(!lesson||lesson.schoolId!==schoolId||lesson.lecturerUid!==round.lecturerUid||
          !Array.isArray(lesson.studentUids)||!lesson.studentUids.includes(uid))
          error(403,'NOT_ASSIGNED','You are not assigned to this lesson.');
        if(lesson.status==='cancelled')error(409,'LESSON_CANCELLED','This lesson has been cancelled.');
        const old=recordDoc.data();
        const device=deviceDoc?.data();
        const instant=now().getTime();
        const kind=round.kind==='supplemental'?'supplemental':'regular';
        // Corrupt legacy rounds must still respect cancellation and assignment
        // error precedence and never be accepted as a valid QR.
        if(!deviceRef){
          if(!active(round,instant))error(409,'SESSION_CLOSED','Attendance session is closed or expired.');
          error(400,'INVALID_QR','Invalid QR code.');
        }
        verifyQr(schoolId,round,data.token,instant);
        if(old)return {schoolId,lessonId:round.lessonId,lessonTitle:String(lesson.title||''),
          sessionId:data.token.sessionId,kind,status:old.status,recordedAt:new Date(millis(old.recordedAt)).toISOString(),alreadyRecorded:true};
        if(device)error(409,'DEVICE_USED','This installation already checked in for another account in this session.');
        const distance=verifyLocation(round,data);
        const status=recordStatus(round,instant);
        const recordedAt=new Date(instant);
        // No exact student coordinates or raw device IDs are retained.
        tx.create(recordRef,{uid,status,kind,recordedAt,distanceMeters:distance,
          accuracyMeters:Math.round(data.accuracy),method:'qr_gps'});
        tx.create(deviceRef,{uid});
        return {schoolId,lessonId:round.lessonId,lessonTitle:String(lesson.title||''),
          sessionId:data.token.sessionId,kind,status,recordedAt:recordedAt.toISOString(),alreadyRecorded:false};
      }
      const lesson=target.data();
      if(!lesson||lesson.schoolId!==schoolId||lesson.lecturerUid!==uid)
        error(403,'NOT_ASSIGNED','Only the assigned lecturer may manage this lesson.');
      if(lesson.status==='cancelled')error(409,'LESSON_CANCELLED','This lesson has been cancelled.');
      const lockRef=locks.doc(data.lessonId);
      const [lockDoc,policyDoc]=await tx.getAll(lockRef,school.collection('api_config').doc('attendance'));
      const id=lockDoc.data()?.sessionId;
      const current=id?(await tx.get(rounds.doc(id))).data():null;
      if(current&&(current.lessonId!==data.lessonId||current.lecturerUid!==uid))
        error(409,'INVALID_SESSION','Attendance session needs administrator review.');
      const policy=policyDoc.data();
      const grace=graceMinutes(policy);
      const bounds=attendanceBounds(lesson,grace);
      const instant=now().getTime();
      const view=(sessionId,round)=>({...roundView(schoolId,data.lessonId,sessionId,round,instant),...bounds,
        ...(active(round,instant)?{activeUntil:new Date(millis(round.expiresAt)).toISOString()}:{}),});
      if(action==='status')return view(id,termArchived(schoolDoc.data(),instant)&&current?{...current,state:'closed'}:current);
      if(action==='close'){
        if(!current||data.sessionId!==id)error(409,'SESSION_CHANGED','Reload the current attendance session.');
        if(active(current,instant)){
          tx.update(rounds.doc(id),{state:'closed',closedAt:new Date(instant)});
        }
        return view(id,{...current,state:'closed'});
      }
      if(active(current,instant))error(409,'SESSION_ALREADY_OPEN','An attendance session is already open.');
      const created=newRound(lesson,uid,data,instant,grace);
      const recipients=await activeRecipients(tx,db,schoolId,lesson.studentUids,'student');
      tx.create(rounds.doc(created.id),created.record);
      for(const student of recipients)writeNotification(tx,school,{schoolId,uid:student,role:'student',
        eventKey:'attendance:'+created.id,type:'attendance_open',lessonId:data.lessonId,lessonTitle:lesson.title,
        createdAt:new Date(instant),roundId:created.id,expiresAt:created.record.expiresAt});
      // A single shared lock serializes competing opens for this lesson.
      tx.set(lockRef,{sessionId:created.id});
      return view(created.id,created.record);
    },action==='status'?{readOnly:true}:undefined);
  };
}
module.exports={createAttendanceRepository};
