'use strict';
// Synthetic timetable density/shape, not a transformation or upload of any
// supplied private roster, identifier, contact, school or source timetable.
const {createHash}=require('node:crypto');
const {parseImport,assertNoConflicts,weekWindow}=require('../src/timetable.cjs');
const {documents}=require('./demo-plan.cjs');
const id='demo-k46-school', zone='Asia/Ho_Chi_Minh', day=86400000;
const groups=['A','D','E','F'];
const titles=['Kiến trúc phần mềm','Lập trình hướng đối tượng','Kiểm thử tự động',
  'Thiết kế hệ thống','Kỹ thuật phần mềm hiện đại','Cơ sở dữ liệu','Thực hành chuyên ngành','Lập trình Game 1'];
const periods=[[1,2,'07:00','08:40'],[3,5,'09:00','11:30'],[6,7,'13:00','14:40']];
const header=['sessionId','semester','courseCode','title','room','startAt','endAt','lecturerUid','studentUids','academicYear',
  'sectionCode','classCode','groupCode','lecturerName','credits','periodStart','periodEnd','academicWeek'];
const N=n=>String(n).padStart(2,'0');
const csv=v=>'"'+String(v).replaceAll('"','""')+'"';
const dateInZone=d=>new Intl.DateTimeFormat('sv-SE',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit'}).format(d);
const uid=(role,n)=>n===1?'stg-'+role:'stg-'+role+'-'+N(n);
function createStageSemester(base,now=new Date()){
  // Initial QA period mirrors the semester bounds, but all rows are invented.
  // Later fresh seeds use a live rolling semester rather than an expired one.
  const fixedStart=new Date('2026-08-24T00:00:00+07:00'),fixedUntil=new Date('2027-01-21T00:00:00+07:00');
  const initial=now>=fixedStart&&now<fixedUntil;
  const start=initial?fixedStart:new Date(weekWindow(now,zone,-4).weekStart+'T00:00:00+07:00');
  const end=new Date(+start+22*7*day),last=initial?fixedUntil:new Date(+end-4*day);
  const baseYear=Number(dateInZone(start).slice(0,4)),academicYear=baseYear+'-'+(baseYear+1),semester='HK01';
  const term={start,end,weeks:22,academicYear,semester};
  const all=new Map(base.users.map(u=>[u.uid,u])),accounts=[];
  function actor(role,n){
    const u=all.get(uid(role,n))||{uid:uid(role,n),role,email:role+N(n)+'.stage@example.test',name:(role==='student'?'Sinh viên QA ':'Giảng viên QA ')+N(n)};
    all.set(u.uid,u);accounts.push(u);return u;
  }
  const students=Array.from({length:8},(_,i)=>actor('student',i+1));
  const teachers=Array.from({length:25},(_,i)=>actor('lecturer',i+1));
  accounts.push(all.get('stg-admin')); // existing representative; platform access is global.
  const rows=[],courseMap=new Map();
  for(let t=+start;t<+last;t+=day){
    const week=Math.floor((t-+start)/(7*day))+1,dow=Math.floor((t-+start)/day)%7,d=dateInZone(new Date(t));
    for(let g=0;g<groups.length;g++)for(let slot=0;slot<periods.length;slot++){
      const [periodStart,periodEnd,s,e]=periods[slot];
      let course=(dow*3+slot)%7;
      if(g===1&&dow===6&&slot===2)course=7;
      const teacher=teachers[course===7?24:g*6+course%6];
      const group=groups[g],sectionCode='QA-'+group+'-'+N(course+1),classCode='QA-CNTT-'+group;
      const courseCode='QA-SW-'+N(course+1);
      const studentUids=students.slice(g*2,g*2+2).map(u=>u.uid);
      rows.push({sessionId:'qa-'+group.toLowerCase()+'-'+d.replaceAll('-','')+'-'+slot,semester,courseCode,
        title:titles[course]+' (Demo)',room:'QA-'+group+'-10'+(slot+1),
        startAt:d+'T'+s+':00+07:00',endAt:d+'T'+e+':00+07:00',lecturerUid:teacher.uid,studentUids,
        academicYear,sectionCode,classCode,groupCode:group,lecturerName:teacher.name,credits:3,periodStart,periodEnd,academicWeek:week});
      for(const member of [teacher.uid,...studentUids]){
        if(!courseMap.has(member))courseMap.set(member,new Map());
        courseMap.get(member).set(sectionCode,{sectionCode,title:titles[course]+' (Demo)',credits:3,classCodes:[classCode],scheduleStatus:'scheduled'});
      }
    }
  }
  const sessions=[];
  for(let i=0;i<rows.length;i+=20){
    const chunk=rows.slice(i,i+20);
    const table=[header.join(','),...chunk.map(r=>header.map(k=>csv(k==='studentUids'?r[k].join('|'):r[k])).join(','))].join('\n');
    sessions.push(...parseImport({csv:table,timeZone:zone}).sessions);
  }
  assertNoConflicts(sessions,[]);
  const name='QR Attendly K46 (Staging)';
  const fingerprint=createHash('sha256').update(JSON.stringify(sessions)).digest('hex');
  const stageDocs=documents(id,name,accounts,sessions,now,{fingerprint,term});
  for(const a of [...students,...teachers]){
    const g=students.indexOf(a);
    const profile={displayName:a.name,memberCode:'QA-'+a.uid.toUpperCase(),
      ...(g>=0?{classCode:'QA-CNTT-'+groups[Math.floor(g/2)],major:'Công nghệ thông tin (Demo)',cohort:'K46 Demo'}:{degree:'',academicRank:''})};
    stageDocs.push({path:'users/'+a.uid+'/school_profiles/'+id+'__'+a.role,data:{profile,courses:[...(courseMap.get(a.uid)?.values()||[])]}});
  }
  const docs=[...base.documents,...stageDocs];
  if(new Set(docs.map(d=>d.path)).size!==docs.length||docs.length>10000)throw Error('Invalid semester seed size.');
  return {users:[...all.values()],documents:docs,semesterSessions:sessions.length,termWeeks:22};
}
module.exports={createStageSemester};
