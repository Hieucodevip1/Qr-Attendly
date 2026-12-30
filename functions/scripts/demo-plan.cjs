'use strict';
const {createHash}=require('node:crypto');
const {parseImport,assertNoConflicts,parseIso,weekWindow}=require('../src/timetable.cjs');

const projectId='demo-qr-attendly',password='DemoOnly123!';
const teacher='demo-api-lecturer',student='demo-api-student',schoolId='demo-api-school';
const users=[
  {uid:student,email:'student.demo@example.test',role:'student',name:'Demo Student'},
  {uid:teacher,email:'lecturer.demo@example.test',role:'lecturer',name:'Demo Lecturer'},
  {uid:'demo-api-outsider',email:'outsider.demo@example.test',role:null,name:'Demo Outsider'},
  {uid:'demo-api-admin',email:'admin.demo@example.test',role:null,access:'school_admin',name:'Demo School Representative'},
  {uid:'demo-api-platform',email:'platform.demo@example.test',role:null,access:'platform_admin',name:'Demo Platform Admin'},
];
const timeZone='Asia/Ho_Chi_Minh';
const hash=value=>createHash('sha256').update(JSON.stringify(value)).digest('hex');
const invalid=message=>{throw new Error('Invalid demo schedule: '+message);};
const only=(v,keys)=>v&&typeof v==='object'&&!Array.isArray(v)&&Object.keys(v).every(k=>keys.includes(k));
const textOk=(v,max)=>typeof v==='string'&&v.trim().length>0&&v.length<=max&&!/[\x00-\x1f\x7f]/.test(v);
const header=['sessionId','semester','courseCode','title','room','startAt','endAt','lecturerUid','studentUids','academicYear','sectionCode','classCode','groupCode','lecturerName','credits','periodStart','periodEnd','academicWeek'];
const csv=x=>'"'+String(x??'').replace(/"/g,'""')+'"';

function documents(id,name,accounts,sessions,now,{fingerprint,term,otherSchool=false}={}){
  const rows=[];
  const put=(path,data)=>rows.push({path,data});
  const root='schools/'+id;
  put(root,{code:id.toUpperCase(),name,countryCode:'VN',status:'active',...(fingerprint?{demoSeedFingerprint:fingerprint}:{}),...(term?{kind:'personal_demo',termStartAt:term.start,termEndAt:term.end,termWeeks:term.weeks}:{})});
  put(root+'/api_config/schedule',{mode:'demo',timeZone});
  for(const user of accounts){
    if(user.role)put('users/'+user.uid+'/memberships/'+user.role+'__'+id,{schoolId:id,role:user.role,status:'active',approvedBy:'demo-seed',approvedAt:now,
      ...(term?{kind:'personal_demo',className:name,schoolName:name,courseCode:'',sectionCode:'',academicYear:term.academicYear,semester:term.semester,
        termStartAt:term.start.toISOString(),termEndAt:term.end.toISOString(),termWeeks:term.weeks}:{})});
    if(user.access==='school_admin')put('users/'+user.uid+'/school_admins/'+id,{schoolId:id,role:'school_admin',status:'active',approvedBy:'demo-seed',approvedAt:now});
    if(user.access==='platform_admin')put('admins/'+user.uid,{role:'platform_admin'});
  }
  for(const {sessionId,lecturerUid,studentUids,...fields} of sessions){
    const record={...fields,status:'scheduled'};
    put(root+'/timetable_sessions/'+sessionId,{...record,schoolId:id,lecturerUid,studentUids,source:'demo',importedBy:'demo-seed'});
    for(const [uid,role] of [[lecturerUid,'lecturer'],...studentUids.map(uid=>[uid,'student'])]){
      put(root+'/schedule_views/'+uid+'/roles/'+role+'/sessions/'+sessionId,record);
    }
  }
  if(otherSchool)put('schools/demo-api-other',{code:'DEMO-OTHER',name:'Other Demo School',countryCode:'SG',status:'active'});
  if(new Set(rows.map(r=>r.path)).size!==rows.length)invalid('duplicate documents.');
  return rows;
}

// Stable synthetic attendance fixture, isolated from the user's personal timetable.
function buildSyntheticDemo(now=new Date(),{reminderDemo=false}={}){
  const instant=now.getTime();
  const date=new Intl.DateTimeFormat('sv-SE',{timeZone,year:'numeric',month:'2-digit',day:'2-digit'}).format(now);
  const midnight=new Date(date+'T00:00:00+07:00');
  const liveStart=new Date(instant-(reminderDemo?2*3600000:5*60000));
  const liveEnd=new Date(instant+(reminderDemo?-3600000:55*60000));
  let otherStart=new Date(midnight.getTime()+14*3600000);
  if(otherStart<liveEnd&&+otherStart+2*3600000>+liveStart)otherStart=new Date(+midnight+33*3600000);
  if(reminderDemo)otherStart=new Date(instant+9*60000);
  const sessions=[['demo-01','Demo — Software Engineering',liveStart,liveEnd],['demo-02','Demo — Database Systems',otherStart,new Date(+otherStart+2*3600000)]].map(([sessionId,title,startAt,endAt],i)=>({
    sessionId,title,room:'DEMO-A101',semester:'HK1',courseCode:sessionId.toUpperCase(),academicYear:'2026-2027',
    sectionCode:'DEMO-'+sessionId.slice(-2),classCode:'DEMO-IT01',groupCode:'01',lecturerName:'Demo Lecturer',credits:i?4:3,
    ...(i?{periodStart:7,periodEnd:8}:{}),startAt,endAt,lecturerUid:teacher,studentUids:[student]
  }));
  return {kind:'synthetic',schoolId,users,sessions,documents:documents(schoolId,'QR Attendly Demo School',users,sessions,now,{otherSchool:true})};
}

// Input is a private JSON file with explicit occurrence dates, not a student's
// real identity. Instructor numbers represent fictitious demo accounts only.
// Reuse the production timetable validator and reject cross-batch overlaps.
function buildScheduleDemo(raw,now=new Date()){
  const rootKeys=['version','schoolName','academicYear','semester','termStart','termWeeks','note','lessons'];
  if(!only(raw,rootKeys)||raw.version!==1||!textOk(raw.schoolName,120)||!textOk(raw.semester,80)||
    typeof raw.academicYear!=='string'||!/^20\d\d-20\d\d$/.test(raw.academicYear)||
    +raw.academicYear.slice(5)!==+raw.academicYear.slice(0,4)+1||
    (raw.note!=null&&!textOk(raw.note,500))||!Array.isArray(raw.lessons)||!raw.lessons.length||raw.lessons.length>1000)
    invalid('provide version 1, school, academic year, semester and 1–1000 explicit lessons.');
  const termStart=typeof raw.termStart==='string'?parseIso(raw.termStart+'T00:00:00+07:00'):null;
  if(!termStart||weekWindow(termStart,timeZone,0).weekStart!==raw.termStart||
    !Number.isInteger(raw.termWeeks)||raw.termWeeks<1||raw.termWeeks>24)
    invalid('provide a Monday termStart and termWeeks between 1 and 24.');
  const termEnd=new Date(+termStart+raw.termWeeks*7*86400000);
  const term={start:termStart,end:termEnd,weeks:raw.termWeeks,academicYear:raw.academicYear,semester:raw.semester};
  const id='demo-personal-school',personalStudent='demo-personal-student';
  const lessons=raw.lessons.map(v=>{
    if(!only(v,['title','courseCode','sectionCode','classCode','groupCode','lecturerNumber','lecturerName','credits','room','startAt','endAt','periodStart','periodEnd','academicWeek'])||
      !textOk(v.title,180)||!textOk(v.courseCode,80)||!textOk(v.sectionCode,80)||!textOk(v.classCode,80)||
      !Number.isInteger(v.lecturerNumber)||v.lecturerNumber<1||v.lecturerNumber>20||
      typeof v.startAt!=='string'||typeof v.endAt!=='string'||!textOk(v.room,120)||
      (v.groupCode!==undefined&&!textOk(v.groupCode,40))||(v.lecturerName!==undefined&&!textOk(v.lecturerName,160)))
      invalid('lesson metadata or lecturer number is invalid.');
    for(const key of ['credits','periodStart','periodEnd','academicWeek']){
      if(v[key]!==undefined&&typeof v[key]!=='number')invalid('numeric fields must be numbers.');
    }
    const start=parseIso(v.startAt),end=parseIso(v.endAt);
    if(!start||!end||start<termStart||end>termEnd||end<=start)invalid('invalid occurrence or outside the academic term.');
    const week=Math.floor((+start-+termStart)/(7*86400000))+1;
    if(v.academicWeek!==undefined&&v.academicWeek!==week)invalid('academicWeek does not match the confirmed termStart.');
    const n=String(v.lecturerNumber).padStart(2,'0'),uid='demo-personal-lecturer-'+n;
    return {sessionId:'personal-'+hash([v.sectionCode,v.startAt]).slice(0,30),
      semester:raw.semester,courseCode:v.courseCode,title:v.title,room:v.room,startAt:v.startAt,endAt:v.endAt,
      lecturerUid:uid,studentUids:personalStudent,academicYear:raw.academicYear,sectionCode:v.sectionCode,classCode:v.classCode,
      groupCode:v.groupCode,lecturerName:v.lecturerName||'Giảng viên demo '+n,credits:v.credits,periodStart:v.periodStart,periodEnd:v.periodEnd,academicWeek:week};
  });
  const sessions=[];
  for(let i=0;i<lessons.length;i+=20){
    const chunk=lessons.slice(i,i+20);
    const table=[header.join(','),...chunk.map(r=>header.map(k=>csv(r[k])).join(','))].join('\n');
    sessions.push(...parseImport({csv:table,timeZone}).sessions);
  }
  if(new Set(sessions.map(r=>r.sessionId)).size!==sessions.length)invalid('duplicate lesson.');
  assertNoConflicts(sessions,[]);
  sessions.sort((a,b)=>a.startAt-b.startAt||a.sessionId.localeCompare(b.sessionId));
  const teacherIds=[...new Set(sessions.map(s=>s.lecturerUid))].sort();
  const accounts=[
    {uid:personalStudent,email:'student.schedule@example.test',role:'student',name:'Sinh viên demo'},
    ...teacherIds.map(uid=>{const n=uid.slice(-2);return {uid,email:'teacher'+n+'.schedule@example.test',role:'lecturer',name:'Giảng viên demo '+n};}),
    {uid:'demo-personal-representative',email:'representative.schedule@example.test',role:null,access:'school_admin',name:'Đại diện trường demo'},
    {uid:'demo-personal-platform',email:'platform.schedule@example.test',role:null,access:'platform_admin',name:'Admin hệ thống demo'},
  ];
  const fingerprint=hash([raw.schoolName,raw.academicYear,raw.semester,raw.termStart,raw.termWeeks,sessions]);
  return {kind:'personal',schoolId:id,users:accounts,sessions,fingerprint,
    documents:documents(id,raw.schoolName+' (Demo)',accounts,sessions,now,{fingerprint,term})};
}

module.exports={projectId,password,users,schoolId,buildSyntheticDemo,buildScheduleDemo,documents};
