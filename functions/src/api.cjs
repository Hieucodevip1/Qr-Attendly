'use strict';
const {TimetableError, parseImport} = require('./timetable.cjs');
const {performance}=require('node:perf_hooks');
const {AttendanceError,parseAttendance}=require('./attendance.cjs');
const {parseRecords}=require('./attendance-records.cjs');
const {parseLeave,leaveRole}=require('./leave-requests.cjs');

const {parseNotifications,parsePushDevice}=require('./notifications.cjs');
const {parseLessonChange}=require('./lesson-changes.cjs');
const {parsePersonalExam}=require('./personal-exams.cjs');
const {parseExam}=require('./exam-calendar.cjs');
const {parseAnnouncement}=require('./school-announcements.cjs');
const {parseAnalytics}=require('./attendance-analytics.cjs');
const {parseIndependent}=require('./independent-classes.cjs');
const {parseSmartImport}=require('./smart-timetable-import.cjs');
const {parseTeachingWeek}=require('./teaching-schedule.cjs');
const {parseAccountRequest}=require('./account-lifecycle.cjs');
const {parsePlatformRead}=require('./platform-admin.cjs');
const {accountOpen}=require('./account-state.cjs');
const {independentId,validWeekOffset}=require('./class-scope.cjs');

// Pure HTTP contract; Firebase and the source adapter are injected.
class ApiError extends Error {
  constructor(status, code, message) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

const unauthorized = () => new ApiError(401, 'UNAUTHENTICATED', 'Sign in again.');
const forbidden = () => new ApiError(403, 'MEMBERSHIP_REQUIRED', 'Active school membership required.');
const roles = new Set(['student', 'lecturer']);

function createApiHandler({verifyToken, repository, onError = () => {}, performanceTiming=false}) {
  async function authenticate(req,withIdentity=false,allowRestricted=false,allowPasswordChange=false) {
    const authorization = req.get('authorization') || '';
    const token = /^Bearer (\S{1,8192})$/i.exec(authorization)?.[1];
    if (!token) throw unauthorized();
    let identity;
    try {
      identity = await verifyToken(token);
    } catch (_) {
      throw unauthorized();
    }
    if (typeof identity?.uid !== 'string' || !identity.uid) throw unauthorized();
    if (identity.email_verified !== true) {
      throw new ApiError(403, 'EMAIL_UNVERIFIED', 'Verify your email.');
    }
    if(!allowRestricted&&repository.accountState&&!accountOpen(await repository.accountState(identity.uid)))
      throw new ApiError(403,'ACCOUNT_RESTRICTED','Account access restricted.');
    if(!allowPasswordChange&&repository.credentialRequired&&await repository.credentialRequired(identity.uid,identity))
      throw new ApiError(403,'PASSWORD_CHANGE_REQUIRED','Change the initial demo password first.');
    return withIdentity?identity:identity.uid;
  }

  async function authorizeSchool(uid, schoolId, role) {
    if (typeof role !== 'string' || !roles.has(role)) {
      throw new ApiError(400, 'INVALID_ROLE', 'Specify student or lecturer.');
    }
    // Firebase can batch the two independent access checks in one request.
    // Keep the adapter fallback and the exact membership-first error order.
    const access=repository.schoolAccess?await repository.schoolAccess(uid,schoolId,role):null;
    const membership = access?access.membership:await repository.membership(uid, schoolId, role);
    if (!membership || membership.status !== 'active' ||
        membership.schoolId !== schoolId || membership.role !== role) throw forbidden();

    const school = access?access.school:await repository.school(schoolId);
    if (!school || (school.status != null && school.status !== 'active') ||
      (independentId(schoolId) && (school.kind !== 'independent' || membership.kind !== 'independent' ||
        (role==='lecturer' && school.ownerUid!==uid)))) {
      throw new ApiError(404, 'SCHOOL_UNAVAILABLE', 'School not available.');
    }
    return school;
  }

  return async (req, res) => {
    res.set('Cache-Control', 'no-store');
    res.set('X-Content-Type-Options', 'nosniff');
    // Opt-in emulator diagnostics: durations only, never identities, paths,
    // tokens, secret data or production headers.
    const timings=performanceTiming?{}:null;
    const start=timings?performance.now():0;
    const timed=async (phase,work)=>{
      if(!timings)return work();
      const before=performance.now();
      try{return await work();}finally{timings[phase]=performance.now()-before;}
    };
    const measuredSuccess=value=>{
      if(timings){
        timings.handler=performance.now()-start;
        res.set('Server-Timing',Object.entries(timings).map(([k,v])=>k+';dur='+v.toFixed(2)).join(', '));
      }
      return res.status(200).json(value);
    };
    try {
      const path = req.path;
      if(path==='/v1/demo-school/resolve-id'){
        if(req.method!=='POST'||Object.keys(req.query||{}).length)throw new ApiError(400,'INVALID_REQUEST','Invalid request.');
        return res.status(200).json(await repository.resolveDemoLogin(req.body));
      }
      if(path==='/v1/me/profile'){
        if(!['GET','POST'].includes(req.method)){res.set('Allow','GET, POST');throw new ApiError(405,'METHOD_NOT_ALLOWED','Unsupported method.');}
        if(Object.keys(req.query||{}).length)throw new ApiError(400,'INVALID_REQUEST','Invalid query.');
        const identity=await authenticate(req,true,false,req.method==='GET');
        return res.status(200).json(req.method==='GET'?await repository.getProfile(identity):await repository.updateProfile(identity,req.body));
      }
      if(path==='/v1/me/demo-password/change'){
        if(req.method!=='POST'||Object.keys(req.query||{}).length)throw new ApiError(400,'INVALID_REQUEST','Invalid request.');
        const identity=await authenticate(req,true,false,true);
        return res.status(200).json(await repository.changeDemoPassword(identity,req.body));
      }
      if(path==='/v1/me/demo-password/defer'){
        if(req.method!=='POST'||Object.keys(req.query||{}).length)throw new ApiError(400,'INVALID_REQUEST','Invalid request.');
        const identity=await authenticate(req,true,false,true);
        return res.status(200).json(await repository.deferDemoPassword(identity,req.body));
      }
      const selfAccount=/^\/v1\/me\/account\/(status|request-deletion|cancel-deletion)$/.exec(path);
      if(selfAccount){
        const action=selfAccount[1],method=action==='status'?'GET':'POST';
        if(req.method!==method){res.set('Allow',method);throw new ApiError(405,'METHOD_NOT_ALLOWED','Unsupported method.');}
        const identity=await authenticate(req,true,true,action==='status');
        if(method==='POST'&&Object.keys(req.query||{}).length)throw new ApiError(400,'INVALID_REQUEST','Invalid query.');
        parseAccountRequest('self',action,method==='GET'?req.query||{}:req.body);
        return res.status(200).json(await repository.accountSelf(identity.uid,action,identity.auth_time));
      }
      const schoolMembers=/^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/members\/(list|suspend|revoke|restore|audit)$/.exec(path);
      if(schoolMembers){
        const [,id,action]=schoolMembers,method=['list','audit'].includes(action)?'GET':'POST';
        if(req.method!==method){res.set('Allow',method);throw new ApiError(405,'METHOD_NOT_ALLOWED','Unsupported method.');}
        const uid=await authenticate(req);
        if(independentId(id)||!await repository.schoolAdmin(uid,id))throw new ApiError(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
        if(method==='POST'&&Object.keys(req.query||{}).length)throw new ApiError(400,'INVALID_REQUEST','Invalid query.');
        return res.status(200).json(await repository.schoolMembers(uid,id,action,parseAccountRequest('school',action,method==='GET'?req.query||{}:req.body)));
      }
      if(path==='/v1/admin/operations/status'){
        if(req.method!=='GET'){res.set('Allow','GET');throw new ApiError(405,'METHOD_NOT_ALLOWED','Only GET is supported.');}
        const uid=await authenticate(req);
        if(Object.keys(req.query||{}).length)throw new ApiError(400,'INVALID_REQUEST','Invalid query.');
        return res.status(200).json(await repository.operationsStatus(uid));
      }
      const platformRead=/^\/v1\/admin\/directory\/(schools|account-audit|school-audit)$/.exec(path);
      if(platformRead){
        if(req.method!=='GET'){res.set('Allow','GET');throw new ApiError(405,'METHOD_NOT_ALLOWED','Only GET is supported.');}
        const uid=await authenticate(req),action=platformRead[1];
        return res.status(200).json(await repository.platformAdmin(uid,action,parsePlatformRead(action,req.query||{})));
      }
      const platformAccounts=/^\/v1\/admin\/accounts\/(list|deletion-list|suspend|restore|approve-deletion|reject-deletion)$/.exec(path);
      if(platformAccounts){
        const action=platformAccounts[1],method=['list','deletion-list'].includes(action)?'GET':'POST';
        if(req.method!==method){res.set('Allow',method);throw new ApiError(405,'METHOD_NOT_ALLOWED','Unsupported method.');}
        const uid=await authenticate(req);
        if(method==='POST'&&Object.keys(req.query||{}).length)throw new ApiError(400,'INVALID_REQUEST','Invalid query.');
        return res.status(200).json(await repository.platformAccounts(uid,action,parseAccountRequest('platform',action,method==='GET'?req.query||{}:req.body)));
      }
      const independentMatch=/^\/v1\/independent-classes\/(create|join|join-preview|invite|rotate)$/.exec(path);
      if(independentMatch){
        if(req.method!=='POST'){
          res.set('Allow','POST');
          throw new ApiError(405,'METHOD_NOT_ALLOWED','Only POST is supported.');
        }
        const uid=await authenticate(req);
        const action=independentMatch[1];
        return res.status(200).json(await repository.independentClasses(uid,action,parseIndependent(action,req.body)));
      }
      const smartMatch=/^\/v1\/independent-timetable\/(preview|publish)$/.exec(path);
      if(smartMatch){
        if(req.method!=='POST'){
          res.set('Allow','POST');
          throw new ApiError(405,'METHOD_NOT_ALLOWED','Only POST is supported.');
        }
        const uid=await authenticate(req),action=smartMatch[1];
        return res.status(200).json(await repository.smartTimetable(uid,action,parseSmartImport(action,req.body)));
      }
      if(path==='/v1/me/teaching-schedule'){
        if(req.method!=='GET'){res.set('Allow','GET');throw new ApiError(405,'METHOD_NOT_ALLOWED','Only GET is supported.');}
        const uid=await authenticate(req);
        return res.status(200).json(await repository.teachingSchedule(uid,parseTeachingWeek(req.query||{})));
      }
      const schoolLink=/^\/v1\/me\/school-link\/([a-z0-9][a-z0-9-]{0,39})$/.exec(path);
      if(schoolLink){
        if(req.method!=='POST'||Object.keys(req.query||{}).length||!req.body||typeof req.body!=='object'||Array.isArray(req.body)||Object.keys(req.body).length)
          throw new ApiError(400,'INVALID_REQUEST','No identity fields may be supplied.');
        const identity=await authenticate(req,true);
        return res.status(200).json(await repository.claimSchoolProvider(identity,schoolLink[1]));
      }
      if(path==='/v1/me/school-api/claim'){
        if(req.method!=='POST'){res.set('Allow','POST');throw new ApiError(405,'METHOD_NOT_ALLOWED','Only POST is supported.');}
        const identity=await authenticate(req,true);
        if(!req.body||typeof req.body!=='object'||Array.isArray(req.body)||Object.keys(req.body).length)
          throw new ApiError(400,'INVALID_REQUEST','No identity fields may be supplied.');
        return res.status(200).json(await repository.claimSchoolApi(identity.uid,identity.email));
      }
      const schoolApiMatch=/^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/school-api\/(status|request)$/.exec(path);
      if(schoolApiMatch){
        const [,id,action]=schoolApiMatch,method=action==='status'?'GET':'POST';
        if(req.method!==method){res.set('Allow',method);throw new ApiError(405,'METHOD_NOT_ALLOWED','Unsupported method.');}
        const uid=await authenticate(req);
        if(independentId(id)||!await repository.schoolAdmin(uid,id))throw new ApiError(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
        if(Object.keys(req.query||{}).length||(action==='request'&&(!req.body||typeof req.body!=='object'||Array.isArray(req.body)||Object.keys(req.body).length)))
          throw new ApiError(400,'INVALID_REQUEST','No connection or identity fields may be supplied.');
        return res.status(200).json(await repository.schoolApiAdmin(uid,id,action));
      }
      if(path==='/v1/me/push-device'){
        if(req.method!=='POST'){
          res.set('Allow','POST');
          throw new ApiError(405,'METHOD_NOT_ALLOWED','Only POST is supported.');
        }
        const uid=await authenticate(req);
        return res.status(200).json(await repository.pushDevice(uid,parsePushDevice(req.body)));
      }
      const notificationMatch=/^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/notifications\/(list|read|preferences|enable-defaults|lesson-settings|hide|restore|read-all|hide-read)$/.exec(path);
      if(notificationMatch){
        if(req.method!=='POST'){
          res.set('Allow','POST');
          throw new ApiError(405,'METHOD_NOT_ALLOWED','Only POST is supported.');
        }
        const [,schoolId,action]=notificationMatch;
        const uid=await authenticate(req);
        const data=parseNotifications(action,req.body);
        await authorizeSchool(uid,schoolId,data.role);
        return res.status(200).json(await repository.notifications(uid,schoolId,action,data));
      }
      const leaveMatch=/^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/leave\/(week|lesson|submit|withdraw|review)$/.exec(path);
      if(leaveMatch){
        if(req.method!=='POST'){
          res.set('Allow','POST');
          throw new ApiError(405,'METHOD_NOT_ALLOWED','Only POST is supported.');
        }
        const [,schoolId,action]=leaveMatch;
        const uid=await authenticate(req);
        const data=parseLeave(action,req.body,schoolId);
        await authorizeSchool(uid,schoolId,leaveRole(action,data));
        return res.status(200).json(await repository.leave(uid,schoolId,action,data));
      }
      const attendanceMatch=/^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/attendance\/(open|status|close|check-in|records-week|records-lesson|records-correct|records-history)$/.exec(path);
      if(attendanceMatch){
        if(req.method!=='POST'){
          res.set('Allow','POST');
          throw new ApiError(405,'METHOD_NOT_ALLOWED','Only POST is supported.');
        }
        const [,schoolId,action]=attendanceMatch;
        const uid=await timed('auth',()=>authenticate(req));
        if(action.startsWith('records-')){
          const data=parseRecords(action,req.body,schoolId);
          await timed('access',()=>authorizeSchool(uid,schoolId,action==='records-week'?data.role:'lecturer'));
          return measuredSuccess(await timed('repository',()=>repository.attendanceRecords(uid,schoolId,action,data)));
        }
        await timed('access',()=>authorizeSchool(uid,schoolId,action==='check-in'?'student':'lecturer'));
        const data=parseAttendance(action,req.body);
        return measuredSuccess(await timed('repository',()=>repository.attendance(uid,schoolId,action,data)));
      }
      if(path==='/v1/admin/analytics'){
        if(req.method!=='POST'){
          res.set('Allow','POST');
          throw new ApiError(405,'METHOD_NOT_ALLOWED','Only POST is supported.');
        }
        const uid=await authenticate(req);
        if(!req.body||typeof req.body!=='object'||Array.isArray(req.body)||Object.keys(req.body).length)
          throw new ApiError(400,'INVALID_ANALYTICS_REQUEST','Invalid platform analytics request.');
        return res.status(200).json(await repository.platformAnalytics(uid));
      }
      const personalExam=/^\/v1\/me\/personal-exams\/(list|save|delete)$/.exec(path);
      if(personalExam){
        if(req.method!=='POST'||Object.keys(req.query||{}).length)throw new ApiError(400,'INVALID_PERSONAL_EXAM','Invalid request.');
        const uid=await authenticate(req),action=personalExam[1],data=parsePersonalExam(action,req.body);
        return res.status(200).json(await repository.personalExams(uid,action,data));
      }
      const examMatch=/^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/exams\/(list|targets|preview|publish|cancel|import-preview|import-publish)$/.exec(path);
      if(examMatch){
        if(req.method!=='POST'||Object.keys(req.query||{}).length)
          throw new ApiError(400,'INVALID_EXAM','Invalid exam request.');
        const [,schoolId,action]=examMatch,uid=await authenticate(req),data=parseExam(action,req.body);
        if(data.role==='school_admin'){
          if(independentId(schoolId)||!await repository.schoolAdmin(uid,schoolId))
            throw new ApiError(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
        }else await authorizeSchool(uid,schoolId,data.role);
        return res.status(200).json(await repository.exams(uid,schoolId,action,data));
      }
      const announcementMatch=/^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/announcements\/(list|targets|publish|retract)$/.exec(path);
      if(announcementMatch){
        if(req.method!=='POST'){res.set('Allow','POST');throw new ApiError(405,'METHOD_NOT_ALLOWED','Only POST is supported.');}
        const [,schoolId,action]=announcementMatch,uid=await authenticate(req),data=parseAnnouncement(action,req.body);
        if(data.role==='school_admin'){
          if(independentId(schoolId)||!await repository.schoolAdmin(uid,schoolId))
            throw new ApiError(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
        }else await authorizeSchool(uid,schoolId,data.role);
        return res.status(200).json(await repository.announcements(uid,schoolId,action,data));
      }
      const analyticsMatch=/^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/analytics\/(meta|terms|report|policy|school-day|school-day-detail|school-classes)$/.exec(path);
      if(analyticsMatch){
        if(req.method!=='POST'){
          res.set('Allow','POST');
          throw new ApiError(405,'METHOD_NOT_ALLOWED','Only POST is supported.');
        }
        const [,schoolId,action]=analyticsMatch;
        const uid=await authenticate(req),data=parseAnalytics(action,req.body);
        if(data.role==='school_admin'){
          if(independentId(schoolId)||!await repository.schoolAdmin(uid,schoolId))
            throw new ApiError(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
        }else await authorizeSchool(uid,schoolId,data.role);
        return res.status(200).json(await repository.attendanceAnalytics(uid,schoolId,action,data));
      }
      const changeMatch=/^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/lesson-changes\/(cancel|makeup|audit)$/.exec(path);
      if(changeMatch){
        if(req.method!=='POST'){
          res.set('Allow','POST');
          throw new ApiError(405,'METHOD_NOT_ALLOWED','Only POST is supported.');
        }
        const [,schoolId,action]=changeMatch;
        const uid=await authenticate(req);
        const data=parseLessonChange(action,req.body);
        if(action==='audit'){
          if(independentId(schoolId)||!await repository.schoolAdmin(uid,schoolId))
            throw new ApiError(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
        }else await authorizeSchool(uid,schoolId,'lecturer');
        return res.status(200).json(await repository.lessonChanges(uid,schoolId,action,data));
      }
      const timetableReview=/^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/timetable\/review$/.exec(path);
      if(timetableReview){
        if(req.method!=='GET'){res.set('Allow','GET');throw new ApiError(405,'METHOD_NOT_ALLOWED','Only GET is supported.');}
        const uid=await authenticate(req),id=timetableReview[1],role=req.query.role;
        if(Object.keys(req.query||{}).some(k=>k!=='role'))throw new ApiError(400,'INVALID_REQUEST','Invalid query.');
        if(role==='school_admin'){
          if(independentId(id)||!await repository.schoolAdmin(uid,id))throw new ApiError(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
        }else await authorizeSchool(uid,id,role);
        return res.status(200).json(await repository.timetableReview(uid,id,role));
      }
      const adminMatch = /^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/timetable\/(roster|preview|import)$/.exec(path);
      if (adminMatch) {
        const [,schoolId,action] = adminMatch;
        const expected = action === 'roster' ? 'GET' : 'POST';
        if (req.method !== expected) {
          res.set('Allow', expected);
          throw new ApiError(405, 'METHOD_NOT_ALLOWED', 'Unsupported method.');
        }
        const uid = await authenticate(req);
        if (independentId(schoolId)||!await repository.schoolAdmin(uid,schoolId)) {
          throw new ApiError(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
        }
        const school = await repository.school(schoolId);
        if (!school || (school.status != null && school.status !== 'active')) {
          throw new ApiError(404,'SCHOOL_UNAVAILABLE','School not available.');
        }
        if(action === 'roster') return res.status(200).json(await repository.roster(schoolId));
        const data = parseImport(req.body);
        const result = await repository.applyTimetable(uid,schoolId,data,action === 'import');
        return res.status(200).json(result);
      }
      if (req.method !== 'GET') {
        res.set('Allow', 'GET');
        throw new ApiError(405, 'METHOD_NOT_ALLOWED', 'Only GET is supported.');
      }
      if (path === '/v1/health') return res.status(200).json({status:'ok', version:'v1'});
      if (path === '/v1/me') {
        const uid = await authenticate(req);
        return res.status(200).json({uid, emailVerified: true});
      }
      const match = /^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/(workspace|schedule)$/.exec(path);
      if (!match) throw new ApiError(404, 'NOT_FOUND', 'Endpoint not found.');
      const uid = await timed('auth',()=>authenticate(req));
      const [, schoolId, action] = match;
      const role = req.query.role;
      const school = await timed('access',()=>authorizeSchool(uid,schoolId,role));
      if (action === 'workspace') {
        return res.status(200).json({
          school: {id:schoolId, name: String(school.name || schoolId),
            countryCode: String(school.countryCode || '')},
          membership: {schoolId, role, status:'active'},
        });
      }
      const rawOffset=req.query.weekOffset;
      if(rawOffset!==undefined && (typeof rawOffset!=='string' || !/^-?\d{1,2}$/.test(rawOffset) ||
        !validWeekOffset(Number(rawOffset),schoolId))){
        throw new ApiError(400,'INVALID_WEEK','Invalid week for this workspace.');
      }
      const schedule = await timed('repository',()=>repository.schedule(uid,schoolId,role,rawOffset===undefined?undefined:Number(rawOffset)));
      return measuredSuccess({schoolId, role, source:schedule.source, items:schedule.items,
        ...(schedule.reviewItems?.length?{reviewItems:schedule.reviewItems}:{}),
        ...(schedule.reviewTruncated?{reviewTruncated:true}:{}),
        ...(schedule.reviewUnavailable?{reviewUnavailable:true}:{}),
        ...(schedule.schoolSyncStale?{schoolSyncStale:true}:{}),
        ...(schedule.timeZone ? {timeZone:schedule.timeZone,weekStart:schedule.weekStart,weekEnd:schedule.weekEnd} : {}),
        ...(schedule.truncated ? {truncated:true} : {}),
        ...(schedule.serverNow ? {serverNow:schedule.serverNow} : {}),
        ...(schedule.termWeeks!=null?{termWeeks:schedule.termWeeks,termWeek:schedule.termWeek,currentTermWeek:schedule.currentTermWeek,archived:schedule.archived}:{})});
    } catch (error) {
      if (error instanceof ApiError || error instanceof TimetableError || error instanceof AttendanceError) {
        return res.status(error.status).json({error:{code:error.code, message:error.message}});
      }
      // Never log request headers, identity tokens, student data or raw errors.
      onError();
      return res.status(500).json({error:{code:'INTERNAL', message:'Service unavailable.'}});
    }
  };
}

module.exports = {createApiHandler, ApiError};
