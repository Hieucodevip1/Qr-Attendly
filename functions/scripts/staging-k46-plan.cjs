'use strict';
// Only the timetable shape enters cloud staging, not the private roster,
// personal profile, source identifiers, real rooms or school credentials.
const {buildK46Demo}=require('./k46-demo-plan.cjs');
const schema='qr-attendly.staging-k46-v1';
const check=(ok)=>{if(!ok)throw Error('Invalid anonymized K46 timetable.');};
const keys=(o,k)=>o&&typeof o==='object'&&!Array.isArray(o)&&Object.keys(o).length===k.length&&k.every(x=>Object.hasOwn(o,x));
const exact=(pattern,x)=>typeof x==='string'&&pattern.exec(x)?.[0]===x;
const n=(x)=>String(x).padStart(3,'0');
const titleOk=x=>typeof x==='string'&&x.length>0&&x.length<=180&&!/[@\x00-\x1f\x7f]|\d{6}/.test(x);
const groupOk=x=>exact(/^QA-CNTT-[A-Z]$/,x);
const sectionOk=x=>exact(/^QA-SEC-\d{3}$/,x);
const courseOk=x=>exact(/^QA-COURSE-\d{3}$/,x);
const roomOk=x=>exact(/^QA-ROOM-\d{3}$/,x);
const actorOk=x=>exact(/^k46-(?:student-[a-z]|lecturer|school-admin|platform-admin)-\d{3}$/,x);
function sanitizeK46(raw){
  buildK46Demo(raw); // validate all source occurrences and review flags locally
  const classes=new Map(raw.classes.map(c=>{
    const group=/^CNTT46([A-Z])$/.exec(c.classCode);
    check(group);
    return [c.classCode,'QA-CNTT-'+group[1]];
  }));
  const ids=new Map(),counter=new Map();
  const accounts=raw.accounts.map(a=>{
    const classCode=a.role==='student'?classes.get(a.profile.classCode):'';
    const stem=a.role==='student'?'student-'+classCode.slice(-1).toLowerCase():a.role.replaceAll('_','-');
    const count=(counter.get(stem)||0)+1;counter.set(stem,count);
    const id='k46-'+stem+'-'+n(count);ids.set(a.id,id);
    return {id,role:a.role,...(classCode?{classCode}:{})};
  });
  const sections=new Map(),courses=new Map(),rooms=new Map();
  const alias=(map,source,prefix)=>{if(!map.has(source))map.set(source,prefix+n(map.size+1));return map.get(source);};
  function metadata(c){return {
    sectionCode:alias(sections,c.sectionCode,'QA-SEC-'),
    courseCode:alias(courses,c.courseCode,'QA-COURSE-'),
    title:c.title,credits:c.credits,lecturerId:ids.get(c.lecturerId),
  };}
  const safe={
    schema,term:{academicYear:raw.school.academicYear,semester:raw.school.semester,
      termStart:raw.school.termStart,termWeeks:raw.school.termWeeks},
    classes:[...classes.values()],accounts,
    courses:raw.courses.map(c=>({...metadata(c),classCode:classes.get(c.classCode),scheduleStatus:c.scheduleStatus})),
    sessions:raw.sessions.map((r,i)=>({...metadata(r),room:alias(rooms,r.room,'QA-ROOM-'),
      sessionId:'qa-lesson-'+String(i+1).padStart(6,'0'),classCodes:r.classCodes.map(c=>classes.get(c)),
      studentIds:r.studentIds.map(id=>ids.get(id)),startAt:r.startAt,endAt:r.endAt,
      academicWeek:r.academicWeek,periodStart:r.periodStart,periodEnd:r.periodEnd,importStatus:r.importStatus})),
  };
  buildStagingK46Plan(safe);
  return safe;
}
function buildStagingK46Plan(safe,now=new Date()){
  check(keys(safe,['schema','term','classes','accounts','courses','sessions'])&&safe.schema===schema);
  const {term,classes,accounts,courses,sessions}=safe;
  check(keys(term,['academicYear','semester','termStart','termWeeks'])&&exact(/^20\d\d-20\d\d$/,term.academicYear)&&
    exact(/^HK0?[1-3]$/,term.semester)&&exact(/^20\d\d-\d\d-\d\d$/,term.termStart)&&Number.isInteger(term.termWeeks));
  check(Array.isArray(classes)&&classes.every(groupOk)&&Array.isArray(accounts)&&accounts.length<=80&&
    Array.isArray(courses)&&courses.length<=200&&Array.isArray(sessions)&&sessions.length<=3000);
  const names=new Map();
  const people=accounts.map((a,i)=>{
    const student=a.role==='student',lecturer=a.role==='lecturer';
    check(keys(a,student?['id','role','classCode']:['id','role'])&&actorOk(a.id)&&
      ['student','lecturer','school_admin','platform_admin'].includes(a.role)&&
      (student?groupOk(a.classCode)&&a.id.startsWith('k46-student-'+a.classCode.slice(-1).toLowerCase()+'-'):
        a.id.startsWith('k46-'+a.role.replaceAll('_','-')+'-')));
    const name=student?'Sinh viên demo '+a.classCode.slice(-1)+' '+a.id.slice(-3):
      lecturer?'Giảng viên demo '+a.id.slice(-3):a.role==='school_admin'?'Đại diện trường demo':'Admin demo';
    names.set(a.id,name);
    const email=a.id+'@example.test';
    // Only synthetic placeholders for the local timetable validator; never
    // sent to Auth or included in the returned staging plan.
    const member='990000'+String(i+1).padStart(4,'0');
    return {id:a.id,role:a.role,name,identifier:student||lecturer?member:email,authEmail:email,
      initialPassword:student||lecturer?member:'OfflineValidationOnly!123',mustChangePassword:true,
      profile:student?{classCode:a.classCode,major:'Công nghệ thông tin (Demo)',cohort:'K46 Demo'}:{}};
  });
  const metadata=['sectionCode','courseCode','title','credits','lecturerId'];
  function validate(c){check(sectionOk(c.sectionCode)&&courseOk(c.courseCode)&&titleOk(c.title)&&actorOk(c.lecturerId));return {...c,lecturerName:names.get(c.lecturerId)};}
  const synthetic={
    schema:'qr-attendly.private-demo-staging',version:2,localOnly:true,
    school:{demoSchoolId:'demo-k46-school',timeZone:'Asia/Ho_Chi_Minh',name:'Trường Đại học Quy Nhơn - K46',...term},
    classes:classes.map(classCode=>({classCode,major:'Công nghệ thông tin (Demo)'})),accounts:people,
    courses:courses.map(c=>{check(keys(c,[...metadata,'classCode','scheduleStatus'])&&groupOk(c.classCode));return validate(c);}),
    sessions:sessions.map(r=>{
      check(keys(r,[...metadata,'room','sessionId','classCodes','studentIds','startAt','endAt','academicWeek','periodStart','periodEnd','importStatus'])&&
        roomOk(r.room)&&exact(/^qa-lesson-\d{6}$/,r.sessionId)&&Array.isArray(r.classCodes)&&r.classCodes.every(groupOk)&&
        Array.isArray(r.studentIds)&&r.studentIds.every(actorOk));
      return validate(r);
    }),
  };
  const plan=buildK46Demo(synthetic,now);
  const uids=new Map(plan.users.map(u=>[u.uid,'stg-'+u.id]));
  function rewrite(value){
    if(typeof value==='string')return uids.get(value)||value;
    if(Array.isArray(value))return value.map(rewrite);
    if(value&&Object.getPrototypeOf(value)===Object.prototype)return Object.fromEntries(Object.entries(value).map(([k,v])=>[k,rewrite(v)]));
    return value;
  }
  const documents=plan.documents.filter(d=>!d.path.startsWith('demo_login_index/')).map(d=>{
    const data=rewrite(d.data);
    if(d.path==='schools/demo-k46-school'){delete data.authMode;data.reviewMode='staging_k46';}
    if(d.path.includes('/school_profiles/'))data.profile.memberCode='QA-'+d.path.split('/')[1].replace('demo-','').toUpperCase();
    return {path:d.path.split('/').map(rewrite).join('/'),data};
  });
  check(documents.length<=12000&&new Set(documents.map(d=>d.path)).size===documents.length);
  return {
    users:[...plan.users.map(u=>({uid:uids.get(u.uid),email:u.email,role:u.role,name:u.name})),
      {uid:'stg-k46-outsider',email:'k46-outsider@example.test',role:null,name:'Người dùng demo ngoài trường'}],
    documents,semesterSessions:plan.sessions.length,reviewSessions:plan.held.length,termWeeks:term.termWeeks,
  };
}
module.exports={sanitizeK46,buildStagingK46Plan};
