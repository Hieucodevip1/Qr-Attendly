'use strict';
const {scopeRef,independentId}=require('./class-scope.cjs');
const {accountOpen,controlRef}=require('./account-state.cjs');
const {randomBytes}=require('node:crypto');
const {AttendanceError,millis,graceMinutes}=require('./attendance.cjs');
const {countStatuses,readLessonResults}=require('./attendance-records.cjs');
const {validTimeZone}=require('./timetable.cjs');
const fail=(status,code,message)=>{throw new AttendanceError(status,code,message);};
const invalid=()=>fail(400,'INVALID_ANALYTICS_REQUEST','Invalid analytics request.');
const roles=['student','lecturer','school_admin'];
const idPattern=/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/;
const uidPattern=/^[A-Za-z0-9_-]{1,128}$/;
const text=(v,max)=>typeof v==='string'&&v.trim().length>0&&v.length<=max&&!/[\x00-\x1f\x7f]/.test(v);
const safe=(v,max)=>text(v,max)?v.trim():'';
const termPage=150,studentPage=16,staffPage=4,minCounted=3;
const countKeys=['present','late','absent','excused','pending','unrecorded'];
const warningPercent=policy=>Number.isInteger(policy?.analyticsWarningPercent)&&
  policy.analyticsWarningPercent>=50&&policy.analyticsWarningPercent<=100?policy.analyticsWarningPercent:80;
function parseAnalytics(action,body){
  if(!body||typeof body!=='object'||Array.isArray(body)||!roles.includes(body.role))invalid();
  const fields={meta:['role'],terms:['role','cursor'],report:['role','term','cursor','version','groupId'],policy:['role','warningPercent']}[action];
  if(!fields||Object.keys(body).some(key=>!fields.includes(key)))invalid();
  if(action==='policy'){
    if(body.role!=='school_admin'||!Number.isInteger(body.warningPercent)||body.warningPercent<50||body.warningPercent>100)invalid();
    return {role:body.role,warningPercent:body.warningPercent};
  }
  if(body.cursor!==undefined&&(typeof body.cursor!=='string'||!idPattern.test(body.cursor)))invalid();
  const base={role:body.role,...(body.cursor?{cursor:body.cursor}:{})};
  if(action==='terms'||action==='meta')return base;
  const t=body.term;
  if(!t||typeof t!=='object'||Array.isArray(t)||Object.keys(t).some(k=>!['semester','academicYear','legacyYear'].includes(k))||
    !text(t.semester,80)||typeof t.academicYear!=='string'||(t.academicYear!==''&&!text(t.academicYear,30))||
    (t.academicYear!==''?t.legacyYear!==null:!Number.isInteger(t.legacyYear)||t.legacyYear<2000||t.legacyYear>2100))invalid();
  if((body.cursor&&typeof body.version!=='string')||
    (body.version!==undefined&&(typeof body.version!=='string'||!/^[0-9:]{1,150}$/.test(body.version))))invalid();
  if(body.groupId!==undefined&&(typeof body.groupId!=='string'||body.groupId.length<1||body.groupId.length>400))invalid();
  return {...base,term:{semester:t.semester.trim(),academicYear:t.academicYear.trim(),legacyYear:t.legacyYear},
    ...(body.version?{version:body.version}:{}),...(body.groupId?{groupId:body.groupId}:{})};
}
const keyOfTerm=t=>JSON.stringify([t.academicYear,t.semester,t.legacyYear]);
function termOf(lesson,zone){
  const semester=safe(lesson.semester,80),academicYear=safe(lesson.academicYear,30);
  if(!semester)return null;
  const start=millis(lesson.startAt);
  if(!Number.isFinite(start))return null;
  const legacyYear=academicYear?null:Number(new Intl.DateTimeFormat('en-US',{timeZone:zone,year:'numeric'}).format(new Date(start)));
  if(legacyYear!==null&&(!Number.isInteger(legacyYear)||legacyYear<2000||legacyYear>2100))return null;
  return {semester,academicYear,legacyYear};
}
function groupInfo(id,lesson,role){
  const courseCode=safe(lesson.courseCode,80),sectionCode=safe(lesson.sectionCode,80);
  // A course code is enough for the student's personal course summary. For
  // staff, never infer a class from room/title/lecturer or an ambiguous code.
  const stable=Boolean(courseCode&&(role==='student'||sectionCode));
  const groupId=JSON.stringify(stable?
    (role==='student'?['course',courseCode]:['section',courseCode,sectionCode]):['occurrence',id]);
  return {groupId,courseCode,sectionCode:role==='student'?'':sectionCode,
    title:safe(lesson.title,180),occurrenceId:stable?'':id};
}
function roster(lesson){
  const rows=lesson?.studentUids;
  if(!Array.isArray(rows)||rows.length>120||new Set(rows).size!==rows.length||
    rows.some(uid=>typeof uid!=='string'||!uidPattern.test(uid)))
    fail(409,'LESSON_UNAVAILABLE','Lesson roster needs review.');
  return rows;
}
function isMember(snap,schoolId,role){
  const d=snap.data();return d?.status==='active'&&d.schoolId===schoolId&&d.role===role;
}
function isSchoolAdmin(grant,legacy,schoolId){
  const g=grant.data(),l=legacy.data();
  return (g?.role==='school_admin'&&g.status==='active'&&g.schoolId===schoolId)||
    (l?.role==='admin'&&l.schoolId===schoolId);
}
const addCounts=(a,b)=>{for(const key of countKeys)a[key]+=b[key];};
const lessonTotals=()=>({counts:countStatuses([]),lessons:0,cancelled:0,makeups:0,unavailable:0});
function addTotals(a,b){
  addCounts(a.counts,b.counts);
  for(const k of ['lessons','cancelled','makeups','unavailable'])a[k]+=b[k];
}
function versionOf(config,policy){
  // Update times are server timestamps; the fallback also works with emulator
  // fixtures. A timetable publication/cancellation invalidates an ongoing report.
  const cv=config.updateTime,pv=policy.updateTime;
  const m=v=>Number.isFinite(millis(v))?Math.max(0,millis(v)):0;
  return [cv?.seconds??0,cv?.nanoseconds??0,pv?.seconds??0,pv?.nanoseconds??0,
    m(config.data()?.lastImportedAt),m(config.data()?.lastChangedAt),warningPercent(policy.data())].join(':');
}
function createAttendanceAnalyticsRepository(db,now=()=>new Date(),lookupNames=async()=>new Map()){
  return async(uid,schoolId,action,data)=>{
    const school=scopeRef(db,schoolId),canonical=school.collection('timetable_sessions');
    const config=school.collection('api_config').doc('schedule'),policy=school.collection('api_config').doc('attendance');
    const account=db.collection('users').doc(uid),role=data.role;
    const view=role==='school_admin'?canonical:school.collection('schedule_views').doc(uid).collection('roles')
      .doc(role).collection('sessions');
    const result=await db.runTransaction(async tx=>{
      const admin=role==='school_admin';
      if(admin&&independentId(schoolId))fail(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
      const grantRef=admin?account.collection('school_admins').doc(schoolId):
        account.collection('memberships').doc(role+'__'+schoolId);
      // One strongly consistent snapshot for control, scope, policy and grant.
      const [control,s,c,p,grant,legacy]=await tx.getAll(controlRef(db,uid),school,config,policy,grantRef,
        ...(admin?[db.collection('admins').doc(uid)]:[]));
      if(!accountOpen(control.data()))fail(403,'ACCOUNT_RESTRICTED','Account access restricted.');
      if(!s.exists||(s.data().status!=null&&s.data().status!=='active'))fail(404,'SCHOOL_UNAVAILABLE','School not available.');
      if(admin){
        if(!isSchoolAdmin(grant,legacy,schoolId))fail(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
      }else{
        if(!isMember(grant,schoolId,role))fail(403,'MEMBERSHIP_REQUIRED','Active school membership required.');
        if(independentId(schoolId)&&(s.data().kind!=='independent'||grant.data().kind!=='independent'||
          (role==='lecturer'&&s.data().ownerUid!==uid)))fail(404,'SCHOOL_UNAVAILABLE','School not available.');
      }
      const percent=warningPercent(p.data()),stamp=now(),cfg=c.data()||{};
      if(action==='policy'){
        if(role!=='school_admin')fail(403,'SCHOOL_ADMIN_REQUIRED','School administrator required.');
        if(data.warningPercent!==percent){
          tx.set(policy,{analyticsWarningPercent:data.warningPercent,analyticsPolicyUpdatedAt:stamp,
            analyticsPolicyUpdatedBy:uid},{merge:true});
          tx.create(school.collection('analytics_policy_audit').doc(randomBytes(16).toString('hex')),
            {actorUid:uid,previous:percent,warningPercent:data.warningPercent,createdAt:stamp});
        }
        return {schoolId,role,warningPercent:data.warningPercent,minCounted};
      }
      const source=['demo','manual'].includes(cfg.mode)?cfg.mode:'unconfigured';
      const zone=validTimeZone(cfg.timeZone)?cfg.timeZone:'UTC',version=versionOf(c,p);
      const base={schoolId,role,source,timeZone:zone,version,warningPercent:percent,minCounted,generatedAt:stamp.toISOString()};
      if(action==='meta')return base;
      if(action==='report'&&data.version&&data.version!==version)
        fail(409,'ANALYTICS_CHANGED','Timetable or policy changed. Reload the report.');
      if(source==='unconfigured')return action==='terms'?{...base,terms:[],nextCursor:null}:
        {...base,term:data.term,groups:[],totals:lessonTotals(),scanned:0,nextCursor:null};
      const page=action==='terms'?termPage:role==='student'?studentPage:staffPage;
      let q;
      if(action==='terms')q=view.orderBy('startAt','desc');
      else{
        q=view.where('semester','==',data.term.semester);
        if(data.term.academicYear)q=q.where('academicYear','==',data.term.academicYear);
        q=q.orderBy('startAt','asc');
      }
      if(data.cursor){
        const cursor=await tx.get(view.doc(data.cursor));
        if(!cursor.exists||(action==='report'&&(cursor.data().semester!==data.term.semester||
          (data.term.academicYear&&cursor.data().academicYear!==data.term.academicYear))))
          fail(409,'ANALYTICS_CHANGED','Report cursor is no longer valid.');
        q=q.startAfter(cursor);
      }
      const docs=(await tx.get(q.limit(page+1))).docs,rows=docs.slice(0,page);
      const nextCursor=docs.length>page?rows.at(-1).id:null;
      const authoritative=role==='school_admin'?rows:rows.length?
        await tx.getAll(...rows.map(doc=>canonical.doc(doc.id))):[];
      const assigned=authoritative.filter(doc=>{
        const l=doc.data();
        return l?.schoolId===schoolId&&(role==='school_admin'||(role==='lecturer'?l.lecturerUid===uid:
          Array.isArray(l.studentUids)&&l.studentUids.includes(uid)));
      });
      const originalIds=[...new Set(assigned.map(doc=>doc.data().makeupOf).filter(id=>typeof id==='string'&&idPattern.test(id)))];
      const originals=new Map(originalIds.length?(await tx.getAll(...originalIds.map(id=>canonical.doc(id))))
        .map(doc=>[doc.id,doc.data()]):[]);
      function context(doc){
        const lesson=doc.data(),originalId=lesson.makeupOf;
        if(originalId){
          const original=originals.get(originalId);
          if(!original||original.schoolId!==schoolId||original.status!=='cancelled'||original.lecturerUid!==lesson.lecturerUid||
            (lesson.status!=='cancelled'&&original.makeupLessonId!==doc.id)){
            fail(409,'ANALYTICS_LINK_INVALID','Makeup linkage needs school review.');
          }
          return {id:originalId,metadata:original,lesson};
        }
        return {id:doc.id,metadata:lesson,lesson};
      }
      if(action==='terms'){
        const terms=new Map();
        for(const doc of assigned){
          const t=termOf(context(doc).metadata,zone);
          if(t)terms.set(keyOfTerm(t),t);
        }
        return {...base,terms:[...terms.values()],nextCursor};
      }
      const groups=new Map(),totals=lessonTotals();
      for(const doc of assigned){
        const {id,metadata,lesson}=context(doc),t=termOf(metadata,zone);
        if(!t||keyOfTerm(t)!==keyOfTerm(data.term))continue;
        const info=groupInfo(id,metadata,role);
        if(data.groupId&&info.groupId!==data.groupId)continue;
        let group=groups.get(info.groupId);
        if(!group){
          group={...info,...lessonTotals(),...(role==='lecturer'?{students:new Map()}:{})};
          groups.set(info.groupId,group);
        }
        const local=lessonTotals();
        if(lesson.status==='cancelled'){
          local.cancelled=1;
        }else{
          local.lessons=1;local.makeups=lesson.makeupOf?1:0;
          try{
            const students=role==='student'?[uid]:roster(lesson);
            const rows=(await readLessonResults(tx,school,schoolId,doc.id,lesson,students,
              stamp.getTime(),graceMinutes(p.data()),role!=='student')).rows;
            local.counts=countStatuses(rows);
            if(role==='lecturer')for(const row of rows){
              let existing=group.students.get(row.studentUid);
              if(!existing){existing={uid:row.studentUid,counts:countStatuses([])};group.students.set(row.studentUid,existing);}
              addCounts(existing.counts,countStatuses([row]));
            }
          }catch(e){
            if(!(e instanceof AttendanceError)||!['LESSON_UNAVAILABLE','TOO_MANY_ROUNDS'].includes(e.code))throw e;
            local.unavailable=1;
          }
        }
        addTotals(group,local);addTotals(totals,local);
      }
      return {...base,term:data.term,groups:[...groups.values()].map(g=>role==='lecturer'?
        {...g,students:[...g.students.values()]}:g),totals,scanned:rows.length,nextCursor};
    },action==='policy'?undefined:{readOnly:true});
    // Display names only in the assigned lecturer's report. No reasons,
    // coordinates, QR secrets, contact information, or other identities.
    if(action==='report'&&role==='lecturer'){
      const uids=[...new Set(result.groups.flatMap(g=>g.students.map(s=>s.uid)))];
      if(uids.length){
        let names=new Map();
        try{names=await lookupNames(uids);}catch(_){}
        result.groups=result.groups.map(g=>({...g,students:g.students.map(s=>({...s,
          name:safe(names.get(s.uid),160)}))}));
      }
    }
    return result;
  };
}
function createPlatformAnalyticsRepository(db,now=()=>new Date()){
  return async uid=>{
    const admin=db.collection('admins').doc(uid);
    const check=async()=>{
      if((await admin.get()).data()?.role!=='platform_admin')fail(403,'PLATFORM_ADMIN_REQUIRED','Platform administrator required.');
    };
    await check();
    const to=now(),from=new Date(to.getTime()-30*86400000);
    const count=async q=>{
      const n=(await q.count().get()).data().count;
      if(!Number.isSafeInteger(n)||n<0)fail(503,'ANALYTICS_UNAVAILABLE','Metrics are unavailable.');
      return n;
    };
    const recent=(group,field)=>db.collectionGroup(group).where(field,'>=',from).where(field,'<',to);
    const schools=db.collection('schools');
    const [registeredSchools,activeSchools,scheduledOccurrences,qrRounds,lessonChanges]=await Promise.all([
      count(schools),count(schools.where('status','==','active')),
      count(recent('timetable_sessions','startAt')),count(recent('attendance_rounds','openedAt')),
      count(recent('lesson_change_audit','createdAt')),
    ]);
    await check();
    return {scope:'platform',from:from.toISOString(),to:to.toISOString(),registeredSchools,activeSchools,
      scheduledOccurrences,qrRounds,lessonChanges};
  };
}
module.exports={parseAnalytics,createAttendanceAnalyticsRepository,createPlatformAnalyticsRepository,termOf,groupInfo};
