'use strict';
const {createHash}=require('node:crypto');
const {millis,graceMinutes}=require('./attendance.cjs');
const {readLessonResults,countStatuses}=require('./attendance-records.cjs');
const {scopeRef,scopeCollection,termArchived}=require('./class-scope.cjs');
const {controlRef,accountOpen}=require('./account-state.cjs');
const {writeNotification,reminderScope}=require('./notifications.cjs');

const minute=60_000;
const uidPattern=/^[A-Za-z0-9_-]{1,128}$/;
const lessonPattern=/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/;
const fields=['academicYear','semester','courseCode','sectionCode'];
const hash=v=>createHash('sha256').update(v).digest('hex');
const keyOf=lesson=>fields.every(k=>typeof lesson?.[k]==='string'&&lesson[k].trim()===lesson[k]&&lesson[k].length>0&&lesson[k].length<=80)?
  JSON.stringify(fields.map(k=>lesson[k])):null;
const thresholdOf=p=>Number.isInteger(p?.analyticsWarningPercent)&&p.analyticsWarningPercent>=50&&p.analyticsWarningPercent<=100?p.analyticsWarningPercent:80;
function riskOf(c,threshold){
  const total=c.present+c.late+c.absent;
  const percent=total>=3?Math.round(100*(c.present+c.late)/total):null;
  return percent!==null&&percent<threshold?{percent,counted:total,threshold}:null;
}
function roster(lesson){
  const rows=lesson.studentUids;
  return Array.isArray(rows)&&rows.length<=120&&new Set(rows).size===rows.length&&rows.every(x=>typeof x==='string'&&uidPattern.test(x))?rows:null;
}
// One warning per exact school / section / academic term, not per QR code.
// Evaluated only after the newest occurrence's full grace period. Historical
// incomplete data can never manufacture absences; the event is a snapshot.
async function evaluateRisk(db,schoolId,lessonId,stamp){
  if(!lessonPattern.test(lessonId))return {created:0};
  const school=scopeRef(db,schoolId),lessons=school.collection('timetable_sessions');
  return db.runTransaction(async tx=>{
    const [s,anchor,p,notificationPolicy]=await tx.getAll(school,lessons.doc(lessonId),
      school.collection('api_config').doc('attendance'),school.collection('api_config').doc('notifications'));
    const lesson=anchor.data(),key=keyOf(lesson),instant=stamp.getTime();
    if(!s.exists||(s.data().status!=null&&s.data().status!=='active')||termArchived(s.data(),instant)||
      !lesson||lesson.schoolId!==schoolId||!key||lesson.status==='cancelled'||notificationPolicy.data()?.remindersEnabled===false||
      !Number.isFinite(millis(lesson.endAt))||millis(lesson.endAt)>instant-60*minute)return {created:0};
    const marker=school.collection('academic_risk_checks').doc(hash(key+':'+stamp.toISOString().slice(0,10)));
    if((await tx.get(marker)).exists)return {created:0};
    let q=lessons;
    for(const k of fields)q=q.where(k,'==',lesson[k]);
    const docs=(await tx.get(q.where('endAt','<=',new Date(instant-60*minute)).orderBy('endAt').limit(81))).docs;
    if(docs.length>80)return {created:0,truncated:true};
    const latest=docs.filter(d=>d.data().status!=='cancelled').at(-1);
    if(!latest||latest.data()?.schoolId!==schoolId||keyOf(latest.data())!==key)return {created:0};
    const latestLesson=latest.data(),recipients=roster(latestLesson);
    if(!recipients)throw Error('Invalid section roster.');
    if(!recipients.length)return {created:0};
    const scopeKey=reminderScope(latestLesson,latest.id).key;
    // One warning per exact section and term. Existing hidden notices also
    // count as delivered: removing an alert does not generate another.
    const eventKey='academic-risk:'+key,noticeId=hash(eventKey);
    const candidates=await Promise.all(recipients.map(async uid=>{
      const account=db.collection('users').doc(uid);
      const pref=school.collection('notification_preferences').doc(uid).collection('roles').doc('student');
      const notice=school.collection('notification_inboxes').doc('student__'+uid).collection('items').doc(noticeId);
      const [member,control,settings,classSettings,prior]=await tx.getAll(account.collection('memberships').doc('student__'+schoolId),
        controlRef(db,uid),pref,pref.collection('classes').doc(scopeKey),notice);
      const m=member.data();
      return m?.schoolId===schoolId&&m.role==='student'&&m.status==='active'&&accountOpen(control.data())&&
        settings.data()?.remindersEnabled===true&&classSettings.data()?.enabled!==false&&!prior.exists?uid:null;
    }));
    const opted=candidates.filter(Boolean);
    if(!opted.length){tx.create(marker,{checkedAt:stamp});return {created:0};}
    const counts=new Map(opted.map(uid=>[uid,countStatuses([])]));
    const grace=graceMinutes(p.data()),percent=thresholdOf(p.data());
    for(const doc of docs){
      const row=doc.data();
      if(row.schoolId!==schoolId||keyOf(row)!==key)throw Error('Inconsistent section.');
      if(row.status==='cancelled')continue;
      if(row.makeupOf){
        if(!lessonPattern.test(row.makeupOf))throw Error('Invalid makeup link.');
        const original=(await tx.get(lessons.doc(row.makeupOf))).data();
        if(original?.status!=='cancelled'||original.makeupLessonId!==doc.id||original.schoolId!==schoolId||keyOf(original)!==key)
          throw Error('Invalid makeup link.');
      }
      const students=roster(row);
      if(!students)throw Error('Invalid historical roster.');
      const assigned=students.filter(uid=>counts.has(uid));
      if(!assigned.length)continue;
      const result=await readLessonResults(tx,school,schoolId,doc.id,row,assigned,instant,grace,true);
      if(result.activeUntil||result.rows.some(r=>r.status==='pending'))throw Error('Attendance is not finalized.');
      for(const r of result.rows){
        if(!counts.has(r.studentUid))continue;
        counts.get(r.studentUid)[r.status]++;
      }
    }
    let created=0;
    for(const [uid,c] of counts){
      const risk=riskOf(c,percent);
      if(!risk)continue;
      writeNotification(tx,school,{schoolId,uid,role:'student',eventKey,type:'academic_risk',
        lessonId:latest.id,lessonTitle:latestLesson.title,lessonSectionCode:latestLesson.sectionCode,createdAt:stamp,risk});
      created++;
    }
    tx.create(marker,{checkedAt:stamp});
    return {created};
  });
}

// A persistent ordered cursor prevents a busy school's first page from
// starving other schools. Each run is bounded, failures retried next sweep;
// no work occurs in the QR check-in request or on app startup.
async function runAcademicRisk(db,now=()=>new Date()){
  const stamp=now(),from=new Date(stamp.getTime()-48*60*minute),to=new Date(stamp.getTime()-60*minute);
  const ref=db.collection('academic_risk_worker').doc('cursor');
  const state=(await ref.get()).data()||{};
  let query=db.collectionGroup('timetable_sessions').where('endAt','>=',from).where('endAt','<=',to).orderBy('endAt').limit(25);
  if(typeof state.path==='string'&&state.path.split('/').length===4){
    const cursor=await db.doc(state.path).get();
    if(cursor.exists&&millis(cursor.data()?.endAt)>=from.getTime()&&millis(cursor.data()?.endAt)<=to.getTime())
      query=query.startAfter(cursor);
  }
  const docs=(await query.get()).docs;
  let created=0,failed=0,truncated=false,processed=0,last=null;
  for(const doc of docs){
    // Don't start another expensive section near the worker deadline.
    if(now().getTime()-stamp.getTime()>160_000){truncated=true;break;}
    last=doc;processed++;
    const parts=doc.ref.path.split('/');
    if(parts.length!==4||parts[0]!==scopeCollection(parts[1])||parts[2]!=='timetable_sessions')continue;
    try{
      const result=await evaluateRisk(db,parts[1],doc.id,stamp);
      created+=result.created;truncated||=result.truncated===true;
    }catch(_){failed++;}
  }
  const more=processed<docs.length||docs.length===25;
  await ref.set({path:more&&last?last.ref.path:null,updatedAt:stamp});
  return {processed,created,failed,truncated:truncated||more};
}

module.exports={riskOf,thresholdOf,keyOf,evaluateRisk,runAcademicRisk};
