'use strict';
const {createHash}=require('node:crypto');
const {AttendanceError,millis}=require('./attendance.cjs');
const {scopeRef,independentId,termArchived}=require('./class-scope.cjs');
const {controlRef,accountOpen}=require('./account-state.cjs');
const {validTimeZone,parseDelimitedRows,parseIso}=require('./timetable.cjs');

const day=86400000,roles=['student','lecturer','school_admin'];
const hash=value=>createHash('sha256').update(value).digest('hex');
const identifier=/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/;
const examId=/^[a-f0-9]{64}$/;
const requestId=/^[a-f0-9]{32}$/;
const fail=(status,code,message)=>{throw new AttendanceError(status,code,message);};
const bad=()=>fail(400,'INVALID_EXAM','Invalid exam calendar request.');
const forbidden=()=>fail(403,'EXAM_FORBIDDEN','Exam calendar access denied.');
const changed=()=>fail(409,'EXAM_CHANGED','Exam or course assignment changed. Reload and preview again.');
const text=(v,n)=>typeof v==='string'&&v.trim().length>0&&v.trim()===v&&v.length<=n&&!/[\x00-\x1f\x7f]/.test(v);
const instant=v=>{
  if(typeof v!=='string'||!/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{3})?Z$/.test(v))bad();
  const d=new Date(v);
  if(!Number.isFinite(d.getTime())||d.getUTCFullYear()<2020||d.getUTCFullYear()>2100||
    d.toISOString().slice(0,19)!==v.slice(0,19))bad();
  return d;
};
const meta=l=>['academicYear','semester','courseCode','sectionCode'].map(k=>l?.[k]);
const stable=(l,id)=>l?.schoolId===id&&meta(l).every(v=>text(v,80))&&text(l.title,180)&&
  typeof l.lecturerUid==='string'&&Array.isArray(l.studentUids)&&l.studentUids.length<=120&&
  new Set(l.studentUids).size===l.studentUids.length&&l.studentUids.every(v=>typeof v==='string'&&/^[A-Za-z0-9_-]{1,128}$/.test(v));
const matching=(a,b)=>JSON.stringify(meta(a))===JSON.stringify(meta(b));
const dto=(id,d)=>({id,lessonId:d.lessonId,academicYear:d.academicYear,semester:d.semester,courseCode:d.courseCode,
  sectionCode:d.sectionCode,title:d.title,room:d.room,mode:d.mode,status:d.status,revision:d.revision,
  startAt:new Date(millis(d.startAt)).toISOString(),endAt:new Date(millis(d.endAt)).toISOString(),
  updatedAt:new Date(millis(d.updatedAt)).toISOString()});

function parseExam(action,d){
  if(!d||typeof d!=='object'||Array.isArray(d)||!roles.includes(d.role))bad();
  const keys={list:['role','from','until','cursor','academicYear','semester'],targets:['role','from','until','cursor'],
    preview:['role','lessonId','requestId','id','revision','startAt','endAt','room','mode'],
    publish:['role','lessonId','requestId','id','revision','startAt','endAt','room','mode','previewHash'],
    cancel:['role','id','revision'], 'import-preview':['role','csv'], 'import-publish':['role','csv','previewHash']}[action];
  if(!keys||Object.keys(d).some(k=>!keys.includes(k))||(action!=='list'&&d.role!=='school_admin'))bad();
  if(action==='import-preview'||action==='import-publish'){
    if(action==='import-publish'&&(typeof d.previewHash!=='string'||!examId.test(d.previewHash)))bad();
    const rows=parseDelimitedRows(d.csv);
    const header=['examKey','lessonId','startAt','endAt','room','mode'];
    if(rows.length<2||rows.length>101||JSON.stringify(rows[0])!==JSON.stringify(header))bad();
    const seen=new Set(),entries=rows.slice(1).map(row=>{
      if(row.length!==6)bad();
      const [key,lessonId,start,end,room,mode]=row;
      if(!identifier.test(key)||seen.has(key)||!identifier.test(lessonId))bad();
      seen.add(key);
      const a=parseIso(start),b=parseIso(end);
      if(!a||!b)bad();
      const draft=parseExam('preview',{role:'school_admin',lessonId,requestId:hash(key).slice(0,32),
        startAt:a.toISOString(),endAt:b.toISOString(),room,mode});
      return {key,...draft};
    });
    return {...d,entries};
  }
  if(action==='list'||action==='targets'){
    if(d.cursor!==undefined&&(typeof d.cursor!=='string'||!(action==='list'?examId:identifier).test(d.cursor)))bad();
    if(action==='list'&&(d.academicYear!==undefined||d.semester!==undefined)){
      if(!text(d.academicYear,80)||!text(d.semester,80)||d.from!==undefined||d.until!==undefined)bad();
      return d;
    }
    const from=instant(d.from),until=instant(d.until);
    if(until<=from||until-from>(action==='targets'?8:32)*day)bad();
    return {...d,from,until};
  }
  if(action==='cancel'){
    if(!examId.test(d.id)||!Number.isSafeInteger(d.revision)||d.revision<1)bad();
    return d;
  }
  if(typeof d.lessonId!=='string'||!identifier.test(d.lessonId)||!text(d.room,120)||
    !['in_person','online','other'].includes(d.mode))bad();
  if(d.id!==undefined){
    if(typeof d.id!=='string'||!examId.test(d.id)||!Number.isSafeInteger(d.revision)||d.revision<1||d.requestId!==undefined)bad();
  }else if(typeof d.requestId!=='string'||!requestId.test(d.requestId)||d.revision!==undefined)bad();
  if(action==='publish'&&(typeof d.previewHash!=='string'||!examId.test(d.previewHash)))bad();
  const startAt=instant(d.startAt),endAt=instant(d.endAt);
  if(endAt<=startAt||endAt-startAt>day)bad();
  return {...d,startAt,endAt};
}

function createExamRepository(db,now=()=>new Date()){
  return async(uid,schoolId,action,d)=>{
    const school=scopeRef(db,schoolId),user=db.collection('users').doc(uid),items=school.collection('exam_calendar'),
      canonical=school.collection('timetable_sessions'),role=d.role,stamp=now();
    return db.runTransaction(async tx=>{
      const [root,control,config]=await tx.getAll(school,controlRef(db,uid),school.collection('api_config').doc('schedule'));
      if(!root.exists||root.data().status&&root.data().status!=='active'||!accountOpen(control.data()))forbidden();
      if(role==='school_admin'){
        if(independentId(schoolId))forbidden();
        const [g,l]=await tx.getAll(user.collection('school_admins').doc(schoolId),db.collection('admins').doc(uid));
        const a=g.data(),b=l.data();
        if(!((a?.role==='school_admin'&&a.status==='active'&&a.schoolId===schoolId)||(b?.role==='admin'&&b.schoolId===schoolId)))forbidden();
      }else{
        const grant=(await tx.get(user.collection('memberships').doc(role+'__'+schoolId))).data();
        if(grant?.status!=='active'||grant.schoolId!==schoolId||grant.role!==role||
          independentId(schoolId)&&(grant.kind!=='independent'||root.data().kind!=='independent'||role==='lecturer'&&root.data().ownerUid!==uid))forbidden();
      }
      const tz=config.data()?.timeZone;
      const response={schoolId,role,timeZone:validTimeZone(tz)?tz:'Asia/Ho_Chi_Minh'};
      if(action==='targets'){
        let query=canonical.where('startAt','>=',d.from).where('startAt','<',d.until).orderBy('startAt');
        if(d.cursor){
          const after=await tx.get(canonical.doc(d.cursor)),l=after.data();
          if(l?.schoolId!==schoolId||millis(l.startAt)<+d.from||millis(l.startAt)>=+d.until)changed();
          query=query.startAfter(after);
        }
        const rows=(await tx.get(query.limit(201))).docs;
        const found=new Map();
        for(const doc of rows.slice(0,200)){
          const l=doc.data();
          if(!stable(l,schoolId)||l.status==='cancelled')continue;
          const key=JSON.stringify(meta(l));
          if(!found.has(key))found.set(key,{lessonId:doc.id,title:l.title,academicYear:l.academicYear,
            semester:l.semester,courseCode:l.courseCode,sectionCode:l.sectionCode,studentCount:l.studentUids.length});
        }
        return {...response,targets:[...found.values()],truncated:rows.length>200,nextCursor:rows.length>200?rows[199].id:null};
      }
      if(action==='list'){
        const term=typeof d.academicYear==='string';
        let query=term?items.where('academicYear','==',d.academicYear).where('semester','==',d.semester):
          items.where('startAt','>=',d.from).where('startAt','<',d.until);
        if(role==='student')query=query.where('studentUids','array-contains',uid);
        if(role==='lecturer')query=query.where('lecturerUid','==',uid);
        query=query.orderBy('startAt');
        if(d.cursor){
          const after=await tx.get(items.doc(d.cursor)),e=after.data();
          if(e?.schoolId!==schoolId||(term?e.academicYear!==d.academicYear||e.semester!==d.semester:millis(e.startAt)<+d.from||millis(e.startAt)>=+d.until)||
             role==='student'&&!e.studentUids?.includes(uid)||role==='lecturer'&&e.lecturerUid!==uid)changed();
          query=query.startAfter(after);
        }
        const rows=(await tx.get(query.limit(101))).docs;
        const valid=rows.slice(0,100).filter(doc=>{
          const e=doc.data();return e.schoolId===schoolId&&identifier.test(e.lessonId)&&['scheduled','cancelled'].includes(e.status);
        });
        const ids=[...new Set(valid.map(doc=>doc.data().lessonId))];
        const lessons=ids.length?await tx.getAll(...ids.map(id=>canonical.doc(id))):[];
        const index=new Map(lessons.map(doc=>[doc.id,doc.data()]));
        const visible=valid.filter(doc=>{
          const e=doc.data(),l=index.get(e.lessonId);
          if(role==='school_admin')return true;
          // Validate current membership in the original class section on every read.
          return stable(l,schoolId)&&matching(e,l)&&(role==='student'?l.studentUids.includes(uid):l.lecturerUid===uid);
        });
        return {...response,items:visible.map(doc=>dto(doc.id,doc.data())),truncated:rows.length>100,nextCursor:rows.length>100?rows[99].id:null};
      }
      if(termArchived(root.data(),stamp.getTime()))fail(409,'TERM_ARCHIVED','This term is read-only.');
      if(action==='import-preview'||action==='import-publish'){
        const keys=[...new Set(d.entries.map(e=>e.lessonId))];
        const lessons=await tx.getAll(...keys.map(k=>canonical.doc(k)));
        const byId=new Map(lessons.map(l=>[l.id,l.data()]));
        const rows=d.entries.map(e=>{
          const l=byId.get(e.lessonId);
          if(!stable(l,schoolId)||l.status==='cancelled')changed();
          const id=hash('school-import:'+schoolId+':'+e.key);
          const next={schoolId,lessonId:e.lessonId,title:l.title,academicYear:l.academicYear,semester:l.semester,
            courseCode:l.courseCode,sectionCode:l.sectionCode,studentUids:[...l.studentUids].sort(),lecturerUid:l.lecturerUid,
            room:e.room,mode:e.mode,startAt:e.startAt,endAt:e.endAt,status:'scheduled',revision:1,updatedAt:stamp};
          const fingerprint=hash(JSON.stringify({...next,updatedAt:undefined,id}));
          return {id,next,fingerprint};
        });
        const existing=await tx.getAll(...rows.map(r=>items.doc(r.id)));
        for(let i=0;i<rows.length;i++){
          const prior=existing[i].data(),r=rows[i];
          if(prior&&(prior.fingerprint!==r.fingerprint||prior.revision!==1||prior.status!=='scheduled'))changed();
        }
        const previewHash=hash(JSON.stringify(rows.map(r=>r.fingerprint)));
        if(action==='import-publish'&&previewHash!==d.previewHash)changed();
        if(action==='import-publish'){
          for(let i=0;i<rows.length;i++){
            const r=rows[i];
            if(existing[i].exists)continue;
            tx.create(items.doc(r.id),{...r.next,fingerprint:r.fingerprint});
            tx.create(school.collection('exam_calendar_audit').doc(hash(r.id+':1')),
              {schoolId,examId:r.id,revision:1,actorUid:uid,action:'import',at:stamp});
          }
        }
        return {...response,previewHash,published:action==='import-publish',count:rows.length,
          items:rows.map(r=>({...dto(r.id,r.next),studentCount:r.next.studentUids.length}))};
      }
      const id=d.id??hash(uid+':'+d.requestId),doc=items.doc(id),prior=(await tx.get(doc)).data();
      if(action==='cancel'){
        if(!prior||prior.schoolId!==schoolId||prior.revision!==d.revision)changed();
        const next={...prior,status:'cancelled',revision:prior.revision+1,updatedAt:stamp};
        const audit=school.collection('exam_calendar_audit').doc(hash(id+':'+next.revision));
        tx.set(doc,next);tx.create(audit,{schoolId,examId:id,revision:next.revision,actorUid:uid,action:'cancel',at:stamp});
        return {...response,item:dto(id,next)};
      }
      const lesson=(await tx.get(canonical.doc(d.lessonId))).data();
      if(!stable(lesson,schoolId)||lesson.status==='cancelled')changed();
      if(d.id&&(!prior||prior.schoolId!==schoolId||prior.revision!==d.revision||!matching(prior,lesson)))changed();
      const next={schoolId,lessonId:d.lessonId,title:lesson.title,academicYear:lesson.academicYear,semester:lesson.semester,
        courseCode:lesson.courseCode,sectionCode:lesson.sectionCode,studentUids:[...lesson.studentUids],lecturerUid:lesson.lecturerUid,
        room:d.room,mode:d.mode,startAt:d.startAt,endAt:d.endAt,status:'scheduled',revision:d.id?d.revision+1:1,updatedAt:stamp};
      // Pin normalized input and roster revision between preview and publication.
      const fingerprint=hash(JSON.stringify({...next,updatedAt:undefined,studentUids:[...next.studentUids].sort(),id}));
      if(action==='preview'){
        if(prior&&!d.id)changed();
        return {...response,item:dto(id,next),previewHash:fingerprint,studentCount:next.studentUids.length};
      }
      if(d.previewHash!==fingerprint)changed();
      if(prior&&!d.id){
        if(prior.fingerprint===fingerprint)return {...response,item:dto(id,prior)};
        changed();
      }
      const audit=school.collection('exam_calendar_audit').doc(hash(id+':'+next.revision));
      tx.set(doc,{...next,fingerprint});tx.create(audit,{schoolId,examId:id,revision:next.revision,actorUid:uid,action:'publish',at:stamp});
      return {...response,item:dto(id,next)};
    });
  };
}
module.exports={parseExam,createExamRepository};
