'use strict';
const {createHash}=require('node:crypto');
const {parseImport,assertNoConflicts,parseIso,weekWindow}=require('../src/timetable.cjs');
const {parseOfficialProfile,localAliasKey,demoPasswordDigest}=require('../src/user-profiles.cjs');
const schoolId='demo-k46-school',timeZone='Asia/Ho_Chi_Minh';
const hash=value=>createHash('sha256').update(JSON.stringify(value)).digest('hex');
const check=(condition,message='Invalid local demo bundle.')=>{if(!condition)throw Error(message);};
const text=(v,n=120)=>typeof v==='string'&&v.trim().length>0&&v.length<=n&&!/[\x00-\x1f\x7f]/.test(v);
const only=(o,keys)=>o&&typeof o==='object'&&!Array.isArray(o)&&Object.keys(o).every(k=>keys.includes(k));
const codeOk=v=>typeof v==='string'&&/^[A-Za-z0-9_-]{1,80}$/.test(v);
const csv=v=>'"'+String(v??'').replace(/"/g,'""')+'"';
const header=['sessionId','semester','courseCode','title','room','startAt','endAt','lecturerUid','studentUids','academicYear','sectionCode','classCode','groupCode','lecturerName','credits','periodStart','periodEnd','academicWeek'];

function buildK46Demo(raw,now=new Date()){
  check(raw?.schema==='qr-attendly.private-demo-staging'&&raw.version===2&&raw.localOnly===true&&
    raw.school?.demoSchoolId===schoolId&&raw.school.timeZone===timeZone&&text(raw.school.name)&&
    /^20\d\d-20\d\d$/.test(raw.school.academicYear||'')&&text(raw.school.semester,80)&&
    Array.isArray(raw.classes)&&raw.classes.length>=1&&raw.classes.length<=20&&
    Array.isArray(raw.accounts)&&raw.accounts.length>=4&&raw.accounts.length<=80&&
    Array.isArray(raw.courses)&&raw.courses.length>=1&&raw.courses.length<=200&&
    Array.isArray(raw.sessions)&&raw.sessions.length>=1&&raw.sessions.length<=3000);
  const start=parseIso(raw.school.termStart+'T00:00:00+07:00'),weeks=raw.school.termWeeks;
  check(start&&weekWindow(start,timeZone,0).weekStart===raw.school.termStart&&Number.isInteger(weeks)&&weeks>=1&&weeks<=24);
  const termEnd=new Date(+start+weeks*7*86400000),{academicYear,semester}=raw.school;
  const classes=new Map();
  for(const c of raw.classes){check(codeOk(c.classCode)&&text(c.major)&&!classes.has(c.classCode));classes.set(c.classCode,c);}
  const people=new Map(),identifiers=new Set(),emails=new Set();
  for(const a of raw.accounts){
    check(typeof a?.id==='string'&&/^k46-[a-z0-9-]{1,65}$/.test(a.id)&&!people.has(a.id)&&text(a.name)&&
      ['student','lecturer','school_admin','platform_admin'].includes(a.role)&&text(a.identifier,120)&&
      typeof a.authEmail==='string'&&/^[a-z0-9-]{1,90}@example\.test$/.test(a.authEmail)&&!emails.has(a.authEmail)&&!identifiers.has(a.identifier)&&
      typeof a.initialPassword==='string'&&a.initialPassword.length>=6&&a.initialPassword.length<=128&&!/[\x00-\x1f\x7f]/.test(a.initialPassword)&&a.mustChangePassword===true);
    if(['student','lecturer'].includes(a.role))check(/^\d{10}$/.test(a.identifier));
    if(a.role==='student')check(a.initialPassword===a.identifier&&classes.has(a.profile?.classCode));
    else if(a.role==='lecturer')check(a.initialPassword===a.identifier||a.initialPassword.length>=12);
    else check(a.initialPassword!==a.identifier&&a.initialPassword.length>=12);
    if(['school_admin','platform_admin'].includes(a.role))check(a.identifier===a.authEmail);
    const uid='demo-'+a.id;people.set(a.id,{...a,uid,email:a.authEmail});
    identifiers.add(a.identifier);emails.add(a.authEmail);
  }
  for(const role of ['student','lecturer','school_admin','platform_admin'])check([...people.values()].some(p=>p.role===role));
  const classStudents=new Map([...classes.keys()].map(c=>[c,[...people.values()].filter(p=>p.role==='student'&&p.profile.classCode===c).map(p=>p.id).sort()]));
  for(const ids of classStudents.values())check(ids.length>0);
  const courses=new Map(),sections=new Map();
  for(const c of raw.courses){
    check(classes.has(c.classCode)&&codeOk(c.sectionCode)&&codeOk(c.courseCode)&&text(c.title,180)&&text(c.lecturerName,160)&&
      people.get(c.lecturerId)?.role==='lecturer'&&Number.isInteger(c.credits)&&c.credits>0&&c.credits<=30&&
      ['has_schedule','pending_missing_time'].includes(c.scheduleStatus));
    check((people.get(c.lecturerId).displayName||people.get(c.lecturerId).name)===c.lecturerName);
    const k=c.classCode+'__'+c.sectionCode;check(!courses.has(k));courses.set(k,c);
    const same=sections.get(c.sectionCode);
    if(same)check(same.title===c.title&&same.lecturerId===c.lecturerId&&same.courseCode===c.courseCode);else sections.set(c.sectionCode,c);
  }
  const sessions=[],seen=new Set(),logicalIds=new Set(),expectedEnrollment=[];
  for(const r of raw.sessions){
    check(codeOk(r.sessionId)&&!seen.has(r.sessionId)&&codeOk(r.sectionCode)&&codeOk(r.courseCode)&&text(r.title,180)&&text(r.room,120)&&
      people.get(r.lecturerId)?.role==='lecturer'&&Array.isArray(r.classCodes)&&r.classCodes.length>=1&&
      new Set(r.classCodes).size===r.classCodes.length&&Array.isArray(r.studentIds)&&
      ['ready','pending_review'].includes(r.importStatus));
    seen.add(r.sessionId);
    for(const c of r.classCodes){const t=courses.get(c+'__'+r.sectionCode);check(t&&t.scheduleStatus==='has_schedule'&&t.title===r.title&&t.lecturerId===r.lecturerId&&t.credits===r.credits&&t.courseCode===r.courseCode);}
    const expected=[...new Set(r.classCodes.flatMap(c=>classStudents.get(c)))].sort();
    check(expected.length>0&&JSON.stringify([...r.studentIds].sort())===JSON.stringify(expected));
    const a=parseIso(r.startAt),b=parseIso(r.endAt);check(a&&b&&a>=start&&b<=termEnd&&a<b&&r.academicWeek===Math.floor((+a-+start)/(7*86400000))+1&&
      Number.isInteger(r.periodStart)&&Number.isInteger(r.periodEnd)&&r.periodStart>=1&&r.periodEnd>=r.periodStart&&r.periodEnd<=20);
    const logical=JSON.stringify([r.sectionCode,+a,+b,r.room]);check(!logicalIds.has(logical));logicalIds.add(logical);
    // The normal timetable validator is used for all occurrences, including held ones.
    sessions.push({sessionId:r.sessionId,semester,courseCode:r.courseCode,title:r.title,room:r.room,startAt:r.startAt,endAt:r.endAt,
      lecturerUid:people.get(r.lecturerId).uid,studentUids:expected.map(id=>people.get(id).uid).join('|'),academicYear,sectionCode:r.sectionCode,
      classCode:r.classCodes.join('+'),lecturerName:r.lecturerName,credits:r.credits,periodStart:r.periodStart,periodEnd:r.periodEnd,
      academicWeek:r.academicWeek,importStatus:r.importStatus,classCodes:r.classCodes});
  }
  // parseImport rejects within-chunk overlaps. Held occurrences are each
  // validated individually; ready chunks use the full production validator.
  const parseRow=r=>parseImport({csv:[header.join(','),header.map(k=>csv(r[k])).join(',')].join('\n'),timeZone}).sessions[0];
  const parsed=sessions.map(r=>({...parseRow(r),importStatus:r.importStatus,classCodes:r.classCodes}));
  const ready=parsed.filter(s=>s.importStatus==='ready'),held=parsed.filter(s=>s.importStatus==='pending_review');
  assertNoConflicts(ready,[]);
  // Derive conflict flags independently from all source records. No conflict
  // can be published; nonconflicting records may not be silently withheld.
  const by=new Map(),conflicting=new Set();
  for(const s of parsed)for(const key of ['lecturer:'+s.lecturerUid,'room:'+s.room,...s.classCodes.map(c=>'class:'+c)]){
    if(!by.has(key))by.set(key,[]);by.get(key).push(s);
  }
  for(const list of by.values()){
    list.sort((a,b)=>a.startAt-b.startAt);
    for(let i=0;i<list.length;i++)for(let j=i+1;j<list.length&&list[j].startAt<list[i].endAt;j++){
      conflicting.add(list[i].sessionId);conflicting.add(list[j].sessionId);
    }
  }
  check(parsed.every(s=>conflicting.has(s.sessionId)===(s.importStatus==='pending_review')),'Review flags do not match actual timetable conflicts.');
  for(const c of courses.values())check((c.scheduleStatus==='has_schedule')===parsed.some(s=>s.sectionCode===c.sectionCode&&s.classCodes.includes(c.classCode)));
  const fingerprint=hash(raw),root='schools/'+schoolId,docs=[],guards=[];
  const put=(path,data)=>docs.push({path,data});
  const term={kind:'personal_demo',termStartAt:start,termEndAt:termEnd,termWeeks:weeks};
  const rootDoc={code:schoolId,name:raw.school.name+' (Demo)',countryCode:'VN',status:'active',demoSeedFingerprint:fingerprint,...term,authMode:'demo_school'};
  put(root,rootDoc);put(root+'/api_config/schedule',{mode:'demo',timeZone});
  for(const p of people.values()){
    const u='users/'+p.uid;
    guards.push({path:'demo_credentials/'+p.uid,data:{mustChange:true,initialDigest:demoPasswordDigest(p.uid,p.initialPassword),identifier:p.identifier,
      deferEligible:['student','lecturer'].includes(p.role)}});
    if(['student','lecturer'].includes(p.role)){
      put(u+'/memberships/'+p.role+'__'+schoolId,{schoolId,role:p.role,status:'active',source:'k46_demo',kind:'personal_demo',
        className:raw.school.name,schoolName:raw.school.name,courseCode:'',sectionCode:'',academicYear,semester,
        termStartAt:start.toISOString(),termEndAt:termEnd.toISOString(),termWeeks:weeks,approvedBy:'demo-seed',approvedAt:now});
      const own=[...courses.values()].filter(c=>p.role==='student'?p.profile.classCode===c.classCode:c.lecturerId===p.id);
      const sectionsBy=new Map();
      for(const c of own){
        const same=sectionsBy.get(c.sectionCode);
        const records=parsed.filter(s=>s.sectionCode===c.sectionCode&&s.classCodes.includes(c.classCode));
        const info={sectionCode:c.sectionCode,title:c.title,credits:c.credits,classCodes:[c.classCode],
          scheduleStatus:c.scheduleStatus==='pending_missing_time'?'not_scheduled':records.some(s=>s.importStatus==='pending_review')?'pending_review':'scheduled'};
        if(same){same.classCodes.push(c.classCode);if(info.scheduleStatus==='pending_review')same.scheduleStatus='pending_review';}
        else sectionsBy.set(c.sectionCode,info);
      }
      const profile=parseOfficialProfile({displayName:p.name,memberCode:p.identifier,
        ...(p.role==='student'?{faculty:p.profile.faculty||'',major:p.profile.major||'',classCode:p.profile.classCode,cohort:p.profile.cohort||'',trainingMode:p.profile.trainingMode||''}:
          {degree:p.profile?.degree||'',academicRank:p.profile?.academicRank||''})},p.role);
      put(u+'/school_profiles/'+schoolId+'__'+p.role,{profile,courses:[...sectionsBy.values()]});
      // Contacts from the supplied demo profiles are merely display fields;
      // synthetic Auth aliases are not verified recovery email addresses.
      const contact=p.role==='student'?{...(p.profile.schoolEmail?{contactEmail:p.profile.schoolEmail}:{}),...(p.profile.phone?{contactPhone:p.profile.phone}:{})}:{};
      put(u+'/profile/current',{displayName:p.name,onboardingComplete:true,...contact,updatedAt:now});
      put('demo_login_index/'+localAliasKey(schoolId,p.identifier),{schoolId,email:p.email});
    }else if(p.role==='school_admin')put(u+'/school_admins/'+schoolId,{schoolId,role:'school_admin',status:'active',approvedBy:'demo-seed',approvedAt:now});
    else put('admins/'+p.uid,{role:'platform_admin'});
  }
  for(const {sessionId,lecturerUid,studentUids,importStatus,classCodes,...fields} of parsed){
    const record={...fields,classCodes,status:importStatus==='ready'?'scheduled':'pending_review'};
    if(importStatus==='ready'){
      put(root+'/timetable_sessions/'+sessionId,{...record,schoolId,lecturerUid,studentUids,source:'demo',importedBy:'demo-seed'});
      for(const [uid,role] of [[lecturerUid,'lecturer'],...studentUids.map(uid=>[uid,'student'])])
        put(root+'/schedule_views/'+uid+'/roles/'+role+'/sessions/'+sessionId,record);
    }else{
      // Quarantined data is not in operational lesson or reminder collections.
      put(root+'/review_sessions/'+sessionId,{...record,schoolId,lecturerUid,studentUids,reason:'TIMETABLE_CONFLICT'});
      for(const [uid,role] of [[lecturerUid,'lecturer'],...studentUids.map(uid=>[uid,'student'])])
        put(root+'/review_views/'+uid+'/roles/'+role+'/sessions/'+sessionId,{...record,reason:'TIMETABLE_CONFLICT'});
    }
  }
  for(const c of courses.values())if(c.scheduleStatus==='pending_missing_time')
    put(root+'/unassigned_courses/'+c.classCode+'__'+c.sectionCode,{classCode:c.classCode,sectionCode:c.sectionCode,title:c.title,credits:c.credits,
      status:'not_scheduled',lecturerUid:people.get(c.lecturerId).uid});
  check(new Set([...docs,...guards].map(d=>d.path)).size===docs.length+guards.length);
  return {kind:'k46',schoolId,users:[...people.values()],sessions:ready,held,documents:docs,guards,fingerprint};
}
module.exports={buildK46Demo};
