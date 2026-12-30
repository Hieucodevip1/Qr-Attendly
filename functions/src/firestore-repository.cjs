'use strict';
const {TimetableError,assertNoConflicts,validTimeZone,weekWindow,metadataDto} = require('./timetable.cjs');

const {AttendanceError,active,graceMinutes,attendanceBounds,millis}=require('./attendance.cjs');
const {createAttendanceRepository}=require('./attendance-repository.cjs');
const {createAttendanceRecordsRepository,readLessonResults}=require('./attendance-records.cjs');
const {createLeaveRepository}=require('./leave-requests.cjs');
const {createLessonChangesRepository}=require('./lesson-changes.cjs');
const {createPersonalExamRepository}=require('./personal-exams.cjs');
const {createExamRepository}=require('./exam-calendar.cjs');
const {createAnnouncementRepository}=require('./school-announcements.cjs');
const {createAttendanceAnalyticsRepository,createPlatformAnalyticsRepository}=require('./attendance-analytics.cjs');
const {createPlatformAdminRepository}=require('./platform-admin.cjs');

const {createNotificationRepository,createPushDeviceRepository}=require('./notifications.cjs');
const {scopeRef,independentId,fixedTermId,scopeWeek,termArchived,assertTermWritable}=require('./class-scope.cjs');
const {createIndependentRepository}=require('./independent-classes.cjs');
const {createSmartTimetableRepository}=require('./smart-timetable-import.cjs');
const {createSchoolApiAdmin,claimMemberships,claimSchoolProvider}=require('./school-api-integration.cjs');
const {createSchoolMembers,createAccountSelf,createPlatformAccounts}=require('./account-lifecycle.cjs');
const {controlRef,accountOpen}=require('./account-state.cjs');
const {createOperationsRepository}=require('./operations.cjs');
const {createProfileRepository}=require('./user-profiles.cjs');
const {createTeachingScheduleRepository,assertLecturerAvailability,readScheduleLock,touchScheduleLock}=require('./teaching-schedule.cjs');
const {loadHeldWeek,peerTitles}=require('./timetable-conflicts.cjs');

function isoDate(value) {
  const date = value && typeof value.toDate === 'function' ? value.toDate() : null;
  return date instanceof Date && Number.isFinite(date.getTime()) ? date.toISOString() : null;
}

// Whitelist public DTO fields; raw Firestore documents are never returned.
function sessionDto(id, data) {
  const startAt = isoDate(data.startAt);
  const endAt = isoDate(data.endAt);
  if (!startAt || !endAt || endAt <= startAt || typeof data.title !== 'string' ||
      !data.title.trim() || data.title.length > 180 ||
      typeof data.room !== 'string' || data.room.length > 120) return null;
  return {id, title:data.title, room:data.room, startAt, endAt,
    ...(typeof data.courseCode==='string' ? {courseCode:data.courseCode.slice(0,80)} : {}),
    ...(typeof data.semester==='string' ? {semester:data.semester.slice(0,80)} : {}),
    ...metadataDto(data),...(['cancelled','scheduled'].includes(data.status)?{status:data.status}:{}),
    ...(typeof data.cancellationReason==='string'?{cancellationReason:data.cancellationReason.slice(0,300)}:{}),
    ...(typeof data.makeupOf==='string'?{makeupOf:data.makeupOf}:{}),
    ...(typeof data.makeupLessonId==='string'?{makeupLessonId:data.makeupLessonId}:{})};
}

function createFirestoreRepository(db, now = () => new Date(), lookupNames=async()=>new Map(), {local=false,profileDemo=local,reviewDemo=profileDemo,reviewStage=false,profileDefer=false,authDirectory,documentId}={}) {
  const schoolRef = id => scopeRef(db,id);
  const userRef = uid => db.collection('users').doc(uid);
  const memberRef = (uid,schoolId,role) => userRef(uid).collection('memberships').doc(role+'__'+schoolId);
  const adminRef = (uid,schoolId) => userRef(uid).collection('school_admins').doc(schoolId);
  const overrideRef = uid => db.collection('admins').doc(uid);
  function isAdmin(grant,legacy,schoolId) {
    return (grant?.role==='school_admin' && grant.status==='active' && grant.schoolId===schoolId) ||
      (legacy?.role==='admin' && legacy.schoolId===schoolId);
  }
  const forbidden = () => new TimetableError(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
  const profiles=createProfileRepository(db,now,{local:profileDemo,allowDefer:profileDefer,authDirectory});
  return {
    ...profiles,
    accountState:async uid=>(await controlRef(db,uid).get()).data(),
    accountSelf:createAccountSelf(db,now),
    operationsStatus:createOperationsRepository(db,now),
    schoolMembers:createSchoolMembers(db,now,lookupNames,documentId),
    platformAccounts:createPlatformAccounts(db,now,authDirectory),
    platformAdmin:createPlatformAdminRepository(db,now,documentId),
    independentClasses:createIndependentRepository(db,now),
    schoolApiAdmin:createSchoolApiAdmin(db,now),
    claimSchoolApi:(uid,email)=>claimMemberships(db,uid,email,now),
    claimSchoolProvider:(identity,id)=>claimSchoolProvider(db,identity,id,now),
    smartTimetable:createSmartTimetableRepository(db,now),
    teachingSchedule:createTeachingScheduleRepository(db,now,sessionDto,{reviewDemo,reviewStage}),
    notifications:createNotificationRepository(db,now,{local}),
    pushDevice:createPushDeviceRepository(db,now),
    attendance:createAttendanceRepository(db,now),
    attendanceRecords:createAttendanceRecordsRepository(db,now,lookupNames),
    leave:createLeaveRepository(db,now,lookupNames),
    lessonChanges:createLessonChangesRepository(db,now,lookupNames),
    announcements:createAnnouncementRepository(db,now),
    exams:createExamRepository(db,now),
    personalExams:createPersonalExamRepository(db,now),
    attendanceAnalytics:createAttendanceAnalyticsRepository(db,now,lookupNames),
    platformAnalytics:createPlatformAnalyticsRepository(db,now),
    async schoolAdmin(uid,schoolId) {
      if(independentId(schoolId))return false;
      const [grant,legacy]=await Promise.all([adminRef(uid,schoolId).get(),overrideRef(uid).get()]);
      return isAdmin(grant.data(),legacy.data(),schoolId);
    },
    async timetableReview(uid,schoolId,role) {
      const school=schoolRef(schoolId),root=(await school.get()).data();
      if(!root||root.status&&root.status!=='active')throw new TimetableError(404,'SCHOOL_UNAVAILABLE','School not available.');
      const query=role==='school_admin'?school.collection('review_sessions'):
        school.collection('review_views').doc(uid).collection('roles').doc(role).collection('sessions');
      const held=await query.orderBy('startAt').limit(101).get();
      const unassigned=role==='school_admin'?await school.collection('unassigned_courses').limit(101).get():null;
      const raw=held.docs.slice(0,100).map(doc=>({id:doc.id,data:doc.data()}));
      return {schoolId,role,items:raw.flatMap(row=>{
        const item=sessionDto(row.id,row.data);
        return item?[{...item,status:'pending_review',reason:'TIMETABLE_CONFLICT',
          conflictTitles:peerTitles(row,raw,{schoolWide:role==='school_admin'})}]:[];
      }),unassigned:unassigned?unassigned.docs.slice(0,100).map(doc=>{
        const c=doc.data();return {sectionCode:c.sectionCode,title:c.title,classCode:c.classCode,status:'not_scheduled'};
      }):[],truncated:held.docs.length>100||(unassigned?.docs.length||0)>100};
    },
    async roster(schoolId) {
      const snap=await db.collectionGroup('memberships').where('schoolId','==',schoolId).limit(201).get();
      const members=snap.docs.slice(0,200).flatMap(doc=>{
        const p=doc.ref.path.split('/'), d=doc.data();
        if(p.length!==4||p[0]!=='users'||p[2]!=='memberships'||d.schoolId!==schoolId||
          d.status!=='active'||!['student','lecturer'].includes(d.role)||
          doc.id!==d.role+'__'+schoolId)return [];
        return [{uid:p[1],role:d.role}];
      });
      return {schoolId,members,truncated:snap.docs.length>200};
    },
    async applyTimetable(uid,schoolId,{timeZone,sessions},publish) {
      if(independentId(schoolId))throw forbidden();
      const school=schoolRef(schoolId);
      const config=school.collection('api_config').doc('schedule');
      const canonical=school.collection('timetable_sessions');
      return db.runTransaction(async tx=>{
        // Recheck trusted permission inside the same transaction as writes.
        const grant=await tx.get(adminRef(uid,schoolId));
        const legacy=await tx.get(overrideRef(uid));
        if(!isAdmin(grant.data(),legacy.data(),schoolId))throw forbidden();
        const schoolDoc=await tx.get(school);
        if(!schoolDoc.exists||(schoolDoc.data().status!=null&&schoolDoc.data().status!=='active')){
          throw new TimetableError(404,'SCHOOL_UNAVAILABLE','School not available.');
        }
        if(schoolDoc.data().kind==='personal_demo'){
          const term=schoolDoc.data(),from=millis(term.termStartAt),to=millis(term.termEndAt);
          assertTermWritable(term,now().getTime());
          if(!Number.isFinite(from)||!Number.isFinite(to)||sessions.some(row=>row.startAt.getTime()<from||row.endAt.getTime()>to))
            throw new TimetableError(400,'INVALID_WEEK','Choose lessons within the demo academic term.');
        }
        const conf=await tx.get(config);
        const current=conf.data()||{};
        if(current.provider==='school_api'||(current.mode && !['demo','manual','unconfigured'].includes(current.mode))){
          throw new TimetableError(409,'SOURCE_LOCKED','School uses a different provider.');
        }
        if(current.timeZone && current.timeZone!==timeZone){
          throw new TimetableError(409,'TIME_ZONE_LOCKED','Use the existing school time zone: '+current.timeZone);
        }
        const required=new Map();
        for(const row of sessions){
          required.set('lecturer:'+row.lecturerUid,{uid:row.lecturerUid,role:'lecturer'});
          for(const student of row.studentUids)required.set('student:'+student,{uid:student,role:'student'});
        }
        const expectations=[...required.values()];
        const grants=await tx.getAll(...expectations.map(g=>memberRef(g.uid,schoolId,g.role)));
        for(let i=0;i<grants.length;i++){
          const d=grants[i].data(), expected=expectations[i];
          if(!d||d.status!=='active'||d.schoolId!==schoolId||d.role!==expected.role){
            throw new TimetableError(400,'INVALID_MEMBER','An assigned lecturer or student lacks active membership in this school.');
          }
        }
        const refs=sessions.map(s=>canonical.doc(s.sessionId));
        const duplicates=await tx.getAll(...refs);
        if(duplicates.some(d=>d.exists))throw new TimetableError(409,'DUPLICATE_SESSION','A session ID already exists. No rows were written.');
        const lower=new Date(Math.min(...sessions.map(s=>s.startAt.getTime()))-12*3600000);
        const upper=new Date(Math.max(...sessions.map(s=>s.endAt.getTime())));
        const nearby=await tx.get(canonical.where('startAt','>=',lower).where('startAt','<',upper).orderBy('startAt').limit(501));
        if(nearby.docs.length>500)throw new TimetableError(409,'IMPORT_WINDOW_TOO_LARGE','Split the import into smaller date ranges.');
        const existing=nearby.docs.filter(doc=>doc.data().status!=='cancelled').map(doc=>{
          const d=doc.data(), startAt=d.startAt?.toDate(), endAt=d.endAt?.toDate();
          if(!startAt||!endAt||typeof d.room!=='string'||typeof d.lecturerUid!=='string'||!Array.isArray(d.studentUids)){
            throw new TimetableError(409,'INVALID_EXISTING_SESSION','Existing timetable needs administrator review.');
          }
          return {...d,sessionId:doc.id,startAt,endAt};
        });
        assertNoConflicts(sessions,existing);
        const locks=[];
        for(const lecturer of new Set(sessions.map(s=>s.lecturerUid))){
          locks.push(await readScheduleLock(tx,db,lecturer));
          await assertLecturerAvailability(tx,db,lecturer,sessions.filter(s=>s.lecturerUid===lecturer),{excludeScopeId:schoolId});
        }
        const source=current.mode==='demo'?'demo':'manual';
        if(publish){
          // No projection can be published without its canonical record.
          // Updating the shared config serializes concurrent imports.
          for(const session of sessions){
            const {sessionId,studentUids,lecturerUid,...schedule}=session;
            tx.create(canonical.doc(sessionId),{...schedule,schoolId,lecturerUid,studentUids,
              source,importedBy:uid,importedAt:now()});
            for(const assignment of [{uid:lecturerUid,role:'lecturer'},...studentUids.map(uid=>({uid,role:'student'}))]){
              const projection=school.collection('schedule_views').doc(assignment.uid)
                .collection('roles').doc(assignment.role).collection('sessions').doc(sessionId);
              tx.create(projection,schedule);
            }
          }
          tx.set(config,{mode:source,timeZone,lastImportedAt:now()},{merge:true});
          for(const lock of locks)touchScheduleLock(tx,lock,now());
        }
        return {schoolId,source,timeZone,published:publish,count:sessions.length,
          sessions:sessions.map(s=>({id:s.sessionId,title:s.title,room:s.room,courseCode:s.courseCode,
            semester:s.semester,startAt:s.startAt.toISOString(),endAt:s.endAt.toISOString(),
            studentCount:s.studentUids.length,...metadataDto(s)}))};
      });
    },
    async schoolAccess(uid,schoolId,role){
      const [member,school]=await db.getAll(memberRef(uid,schoolId,role),schoolRef(schoolId));
      return {membership:member.data()||null,school:school.data()||null};
    },
    async membership(uid, schoolId, role) {
      const snap = await db.collection('users').doc(uid).collection('memberships')
          .doc(role + '__' + schoolId).get();
      return snap.exists ? snap.data() : null;
    },
    async school(schoolId) {
      const snap = await schoolRef(schoolId).get();
      return snap.exists ? snap.data() : null;
    },
    async schedule(uid, schoolId, role, weekOffset) {
      // The provider is server-configured; accepting a client-provided source
      // would allow trial data to masquerade as an official timetable.
      const school = schoolRef(schoolId);
      const config = await school.collection('api_config').doc('schedule').get();
      if (!config.exists || !['demo','manual'].includes(config.data().mode)) {
        return {source:'unconfigured', items:[]};
      }
      // Per-identity, per-role projection in the authorized tenant. Only
      // trusted backend jobs will populate real timetable projections.
      const instant = now().getTime();
      const timeZone=validTimeZone(config.data().timeZone)?config.data().timeZone:'UTC';
      const scope=fixedTermId(schoolId)?(await school.get()).data():null;
      const window=scope?scopeWeek(scope,now(),timeZone,weekOffset):weekOffset===undefined?null:weekWindow(now(),timeZone,weekOffset);
      const from = window?.from || new Date(instant - 24 * 60 * 60 * 1000);
      const to = window?.to || new Date(instant + 30 * 24 * 60 * 60 * 1000);
      const result = await school.collection('schedule_views').doc(uid)
          .collection('roles').doc(role).collection('sessions')
          .where('startAt', '>=', from).where('startAt', '<', to)
          .orderBy('startAt').limit(51).get();
      let items=result.docs.slice(0,50).map(doc=>sessionDto(doc.id,doc.data())).filter(Boolean);
      const serverInstant=now().getTime();
      if(role==='lecturer'&&items.length&&!termArchived(scope,serverInstant)){
        // Only non-secret availability metadata, never QR material, is sent with a timetable.
        const policy=(await school.collection('api_config').doc('attendance').get()).data();
        const grace=graceMinutes(policy);
        const locks=await db.getAll(...items.map(item=>school.collection('attendance_locks').doc(item.id)));
        const locked=new Map(locks.map(doc=>[doc.id,doc.data()?.sessionId]));
        const ids=[...new Set([...locked.values()].filter(id=>typeof id==='string'&&/^[a-f0-9]{32}$/.test(id)))];
        const docs=ids.length?await db.getAll(...ids.map(id=>school.collection('attendance_rounds').doc(id))):[];
        const rounds=new Map(docs.map(doc=>[doc.id,doc.data()]));
        for(const item of items){
          if(item.status==='cancelled')continue;
          const bounds=attendanceBounds({startAt:new Date(item.startAt),endAt:new Date(item.endAt)},grace);
          const round=rounds.get(locked.get(item.id));
          item.attendance={...bounds,
            ...(round?.lessonId===item.id&&round.lecturerUid===uid&&active(round,serverInstant)
              ?{activeUntil:new Date(millis(round.expiresAt)).toISOString()}:{}),
          };
        }
      }
      if(role==='student'&&items.length){
        // Recheck the canonical assignment and membership before exposing
        // only this student's aggregate and non-secret QR availability.
        items=await db.runTransaction(async tx=>{
          const [control,schoolDoc,grant,policyDoc,...canonical]=await tx.getAll(
            controlRef(db,uid),school,memberRef(uid,schoolId,'student'),
            school.collection('api_config').doc('attendance'),
            ...items.map(item=>school.collection('timetable_sessions').doc(item.id)));
          if(!accountOpen(control.data()))throw new AttendanceError(403,'ACCOUNT_RESTRICTED','Account access restricted.');
          if(!schoolDoc.exists||(schoolDoc.data().status!=null&&schoolDoc.data().status!=='active')||
            grant.data()?.schoolId!==schoolId||grant.data()?.role!=='student'||grant.data()?.status!=='active'||
            (independentId(schoolId)&&(schoolDoc.data().kind!=='independent'||grant.data()?.kind!=='independent')))
            throw new AttendanceError(403,'MEMBERSHIP_REQUIRED','Active school membership required.');
          const grace=graceMinutes(policyDoc.data());
          const output=[];
          // Bound simultaneous queries; avoid one unbounded Promise.all per week.
          for(let start=0;start<canonical.length;start+=5){
            const batch=await Promise.all(canonical.slice(start,start+5).map(async(doc)=>{
              const lesson=doc.data();
              if(!lesson||lesson.schoolId!==schoolId||!Array.isArray(lesson.studentUids)||
                !lesson.studentUids.includes(uid))return null;
              const item=sessionDto(doc.id,lesson);
              if(!item||Date.parse(item.startAt)<from.getTime()||Date.parse(item.startAt)>=to.getTime())return null;
              if(lesson.status==='cancelled')return item;
              try{
                const result=await readLessonResults(tx,school,schoolId,doc.id,lesson,[uid],serverInstant,grace);
                // Do not expose names, reasons, other students, round IDs, QR or coordinates.
                item.studentAttendance={status:result.rows[0].status,hasRounds:result.hasRounds,
                  ...(result.activeUntil?{activeUntil:result.activeUntil}:{}),
                  ...(result.leaveStatuses[0]?{leaveStatus:result.leaveStatuses[0]}:{})};
              }catch(e){
                // An over-limit lesson needs administrator review; keep its
                // timetable visible with an unavailable status, not a false absence.
                if(!(e instanceof AttendanceError)||e.code!=='TOO_MANY_ROUNDS')throw e;
              }
              return item;
            }));
            output.push(...batch.filter(Boolean));
          }
          return output.sort((a,b)=>a.startAt.localeCompare(b.startAt));
        // Strongly consistent current snapshot, no historical readTime, and
        // no read-write transaction locks for a timetable display.
        },{readOnly:true});
      }
      const held=await loadHeldWeek(db,uid,schoolId,role,from,to,{enabled:reviewDemo&&config.data().mode==='demo',staging:reviewStage});
      const reviewItems=held.rows.flatMap(row=>{
        const item=sessionDto(row.id,row.data);
        return item?[{...item,status:'pending_review',reason:'TIMETABLE_CONFLICT'}]:[];
      });
      // Connector health is display metadata, not authorization. If telemetry
      // is unavailable, keep the already authorized cached timetable visible.
      let schoolSyncStale=false;
      if(config.data().provider==='school_api'){
        try{
          const state=(await db.collection('school_api_sync').doc(schoolId).get()).data();
          const last=millis(state?.lastSuccessAt);
          schoolSyncStale=!Number.isFinite(last)||serverInstant-last>15*60000||state?.status==='error'||state?.hasMore===true;
        }catch(_){schoolSyncStale=true;}
      }
      return {source:config.data().mode,items,
        ...(schoolSyncStale?{schoolSyncStale:true}:{}),
        ...(reviewItems.length?{reviewItems}:{}),
        ...(held.truncated?{reviewTruncated:true}:{}),
        ...(held.unavailable?{reviewUnavailable:true}:{}),
        serverNow:new Date(serverInstant).toISOString(),
        // A configured timetable has a school time zone even for the
        // rolling (non-week) query. Never let clients infer the school day
        // from the machine/device time zone near midnight.
        timeZone,
        ...(window?{weekStart:window.weekStart,weekEnd:window.weekEnd}:{}),
        ...(scope?{termWeeks:window.termWeeks,termWeek:window.termWeek,currentTermWeek:window.currentTermWeek,archived:window.archived}:{}),
        ...(result.docs.length>50?{truncated:true}:{})};
    },
  };
}

module.exports = {createFirestoreRepository, sessionDto};
