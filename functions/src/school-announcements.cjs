'use strict';
const {createHash}=require('node:crypto');
const {AttendanceError,millis}=require('./attendance.cjs');
const {scopeRef,independentId,termArchived}=require('./class-scope.cjs');
const {controlRef,accountOpen}=require('./account-state.cjs');
const roles=['student','lecturer','school_admin'],audiences=['all','student','lecturer'];
const day=86400000,lessonId=/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/,uidPattern=/^[A-Za-z0-9_-]{1,128}$/,requestId=/^[a-f0-9]{32}$/;
const fail=(status,code,message)=>{throw new AttendanceError(status,code,message);};
const bad=()=>fail(400,'INVALID_ANNOUNCEMENT','Invalid announcement request.');
const forbidden=()=>fail(403,'ANNOUNCEMENT_FORBIDDEN','Announcement access denied.');
const hash=s=>createHash('sha256').update(s).digest('hex');
const stableSection=l=>['academicYear','semester','courseCode','sectionCode'].every(k=>typeof l?.[k]==='string'&&l[k].trim()===l[k]&&l[k].length>0&&l[k].length<=80);
const text=(value,max,lines=false)=>typeof value==='string'&&value.trim().length>0&&value.length<=max&&!(lines?/[\x00-\x09\x0b-\x1f\x7f]/:/[\x00-\x1f\x7f]/).test(value);
function parseAnnouncement(action,data){
  if(!data||typeof data!=='object'||Array.isArray(data)||!roles.includes(data.role))bad();
  const allowed={list:['role'],targets:['role'],publish:['role','requestId','title','message','audience','lessonId'],
    retract:['role','id']}[action];
  if(!allowed||Object.keys(data).some(k=>!allowed.includes(k)))bad();
  if(action==='targets'&&data.role!=='lecturer')bad();
  if(action==='retract'&&(data.role==='student'||typeof data.id!=='string'||!/^[a-f0-9]{64}$/.test(data.id)))bad();
  if(action==='publish'){
    if(data.role==='student'||typeof data.requestId!=='string'||!requestId.test(data.requestId)||
      !text(data.title,120)||!text(data.message,2000,true))bad();
    if(data.role==='lecturer'&&(data.audience!=='class'||typeof data.lessonId!=='string'||!lessonId.test(data.lessonId)))bad();
    if(data.role==='school_admin'&&(!audiences.includes(data.audience)||data.lessonId!==undefined))bad();
    return {...data,title:data.title.trim(),message:data.message.trim()};
  }
  return data;
}
function createAnnouncementRepository(db,now=()=>new Date()){
  return async(uid,schoolId,action,data)=>{
    const school=scopeRef(db,schoolId),account=db.collection('users').doc(uid),role=data.role,items=school.collection('announcements');
    const canonical=school.collection('timetable_sessions'),stamp=now(),instant=stamp.getTime();
    return db.runTransaction(async tx=>{
      const [root,control]=await tx.getAll(school,controlRef(db,uid));
      if(!root.exists||(root.data().status!=null&&root.data().status!=='active')||!accountOpen(control.data()))forbidden();
      if(role==='school_admin'){
        if(independentId(schoolId))forbidden();
        const [g,l]=await tx.getAll(account.collection('school_admins').doc(schoolId),db.collection('admins').doc(uid));
        const a=g.data(),b=l.data();
        if(!((a?.role==='school_admin'&&a.status==='active'&&a.schoolId===schoolId)||(b?.role==='admin'&&b.schoolId===schoolId)))forbidden();
      }else{
        const grant=(await tx.get(account.collection('memberships').doc(role+'__'+schoolId))).data();
        if(grant?.status!=='active'||grant.schoolId!==schoolId||grant.role!==role||
          (independentId(schoolId)&&(root.data().kind!=='independent'||grant.kind!=='independent'||
            (role==='lecturer'&&root.data().ownerUid!==uid))))forbidden();
      }
      const response={schoolId,role};
      const archived=termArchived(root.data(),instant);
      const dto=(id,d)=>({id,title:d.title,message:d.message,audience:d.audience,sectionCode:d.sectionCode||'',
        courseTitle:d.courseTitle||'',createdAt:new Date(millis(d.createdAt)).toISOString(),own:d.authorUid===uid,
        canRetract:!archived&&(role==='school_admin'||(role==='lecturer'&&d.authorUid===uid))});
      if(action==='targets'){
        if(archived)return {...response,targets:[],truncated:false};
        const view=school.collection('schedule_views').doc(uid).collection('roles').doc('lecturer').collection('sessions');
        const q=view.where('startAt','>=',new Date(instant-35*day)).where('startAt','<=',new Date(instant+35*day)).orderBy('startAt','desc').limit(81);
        const rows=(await tx.get(q)).docs;
        const actual=rows.length?await tx.getAll(...rows.slice(0,80).map(d=>canonical.doc(d.id))):[];
        const found=new Map();
        for(const doc of actual){
          const l=doc.data();
          if(!stableSection(l)||l.schoolId!==schoolId||l.lecturerUid!==uid||l.status==='cancelled')continue;
          const key=JSON.stringify([l.academicYear,l.semester,l.courseCode,l.sectionCode]);
          if(!found.has(key))found.set(key,{lessonId:doc.id,sectionCode:l.sectionCode,courseTitle:l.title,semester:l.semester,academicYear:l.academicYear,
            startAt:new Date(millis(l.startAt)).toISOString(),studentCount:Array.isArray(l.studentUids)?l.studentUids.length:0});
        }
        return {...response,targets:[...found.values()],truncated:rows.length>80};
      }
      if(action==='list'){
        const since=new Date(instant-30*day);
        const limit=q=>q.where('createdAt','>=',since).orderBy('createdAt','desc').limit(51);
        const lists=role==='school_admin'?[await tx.get(limit(items))]:await Promise.all([
          tx.get(limit(items.where('audience','in',['all',role]))),
          tx.get(limit(items.where(role==='student'?'recipientUids':'authorUid',role==='student'?'array-contains':'==',uid))),
        ]);
        const all=new Map(lists.flatMap(l=>l.docs).map(d=>[d.id,d.data()]));
        const visible=[...all.entries()].filter(([,d])=>d.schoolId===schoolId&&!d.revokedAt&&
          (role==='school_admin'||d.audience==='all'||d.audience===role||
            (d.audience==='class'&&(role==='lecturer'?d.authorUid===uid:Array.isArray(d.recipientUids)&&d.recipientUids.includes(uid)))))
          .sort((a,b)=>millis(b[1].createdAt)-millis(a[1].createdAt));
        return {...response,items:visible.slice(0,50).map(([id,d])=>dto(id,d)),
          truncated:visible.length>50||lists.some(l=>l.docs.length>50)};
      }
      if(archived)fail(409,'TERM_ARCHIVED','This term is read-only.');
      if(action==='retract'){
        const doc=items.doc(data.id),d=(await tx.get(doc)).data();
        if(!d||d.schoolId!==schoolId||!(role==='school_admin'||(role==='lecturer'&&d.authorUid===uid)))forbidden();
        if(!d.revokedAt)tx.update(doc,{revokedAt:stamp,revokedBy:uid});
        return {...response,id:data.id,retracted:true};
      }
      const id=hash(uid+':'+data.requestId),doc=items.doc(id),existing=(await tx.get(doc)).data();
      if(existing){
        if(existing.authorUid!==uid||existing.schoolId!==schoolId||existing.audience!==data.audience||existing.title!==data.title||
          existing.message!==data.message||(existing.lessonId||undefined)!==data.lessonId)
          fail(409,'ANNOUNCEMENT_CHANGED','This request identifier was already used.');
        return {...response,id,published:true,retracted:Boolean(existing.revokedAt)};
      }
      let metadata={};
      if(role==='lecturer'){
        const l=(await tx.get(canonical.doc(data.lessonId))).data();
        if(!stableSection(l)||l.schoolId!==schoolId||l.lecturerUid!==uid||l.status==='cancelled'||
          !Number.isFinite(millis(l.startAt))||Math.abs(millis(l.startAt)-instant)>35*day||
          !Array.isArray(l.studentUids)||l.studentUids.length>120||new Set(l.studentUids).size!==l.studentUids.length||
          l.studentUids.some(u=>typeof u!=='string'||!uidPattern.test(u)))forbidden();
        metadata={lessonId:data.lessonId,sectionCode:l.sectionCode,courseTitle:String(l.title||'').slice(0,180),recipientUids:l.studentUids};
      }
      // One durable record even for school-wide audiences, no synchronous
      // recipient fan-out or FCM topic. List endpoints enforce current access.
      const last=school.collection('announcement_rate').doc(hash(uid));
      const previous=(await tx.get(last)).data();
      if(Number.isFinite(millis(previous?.publishedAt))&&instant-millis(previous.publishedAt)<15_000)
        fail(429,'ANNOUNCEMENT_RATE_LIMIT','Please wait before publishing again.');
      tx.create(doc,{schoolId,authorUid:uid,authorRole:role,title:data.title,message:data.message,audience:data.audience,createdAt:stamp,...metadata});
      tx.set(last,{publishedAt:stamp});
      return {...response,id,published:true,retracted:false};
    });
  };
}
module.exports={parseAnnouncement,createAnnouncementRepository};
