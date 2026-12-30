'use strict';
const {millis}=require('./attendance.cjs');
const {TimetableError}=require('./timetable.cjs');
const {accountOpen,controlRef}=require('./account-state.cjs');
const overlap=(a,b)=>millis(a.startAt)<millis(b.endAt)&&millis(b.startAt)<millis(a.endAt);
const validTitle=value=>typeof value==='string'&&value.trim()&&value.length<=180;
function sharedResource(a,b){
  return (typeof a.lecturerUid==='string'&&a.lecturerUid&&a.lecturerUid===b.lecturerUid)||
    (typeof a.room==='string'&&a.room&&a.room===b.room)||
    (Array.isArray(a.classCodes)&&Array.isArray(b.classCodes)&&a.classCodes.some(c=>b.classCodes.includes(c)));
}
function peerTitles(row,rows,{schoolWide=false}={}){
  return [...new Set(rows.filter(other=>other.id!==row.id&&other.data.status!=='cancelled'&&
    row.data.status!=='cancelled'&&overlap(row.data,other.data)&&
    (!schoolWide||sharedResource(row.data,other.data))&&validTitle(other.data.title))
    .map(other=>other.data.title.trim()))].sort().slice(0,12);
}
// The local review lane is separate from operational timetable/attendance.
// Canonical ownership and the active membership are rechecked in one snapshot.
async function loadHeldWeek(db,uid,schoolId,role,from,to,{enabled=false,limit=50,staging=false}={}){
  if(!enabled||schoolId!=='demo-k46-school'||!['student','lecturer'].includes(role))return {rows:[],truncated:false,unavailable:false};
  const school=db.collection('schools').doc(schoolId);
  const grant=db.collection('users').doc(uid).collection('memberships').doc(role+'__'+schoolId);
  try{
    return await db.runTransaction(async tx=>{
      const [control,root,member]=await tx.getAll(controlRef(db,uid),school,grant);
      if(!accountOpen(control.data()))throw new TimetableError(403,'ACCOUNT_RESTRICTED','Account access restricted.');
      const scope=root.data(),g=member.data();
      if(!scope||scope.status!=='active'||g?.schoolId!==schoolId||g.role!==role||g.status!=='active')
        throw new TimetableError(403,'MEMBERSHIP_REQUIRED','Active school membership required.');
      if(scope.kind!=='personal_demo'||(staging?scope.reviewMode!=='staging_k46':scope.authMode!=='demo_school')||typeof scope.demoSeedFingerprint!=='string')
        return {rows:[],truncated:false,unavailable:false};
      const views=(await tx.get(school.collection('review_views').doc(uid).collection('roles').doc(role).collection('sessions')
        .where('startAt','>=',from).where('startAt','<',to).orderBy('startAt').limit(limit+1))).docs;
      const candidates=views.slice(0,limit),canonical=candidates.length?await tx.getAll(...candidates.map(doc=>school.collection('review_sessions').doc(doc.id))):[];
      let unavailable=false;
      const rows=canonical.flatMap(doc=>{
        const data=doc.data(),a=millis(data?.startAt),b=millis(data?.endAt);
        const own=role==='lecturer'?data?.lecturerUid===uid:Array.isArray(data?.studentUids)&&data.studentUids.includes(uid);
        if(!data||data.schoolId!==schoolId||data.status!=='pending_review'||!own||
          !Number.isFinite(a)||!Number.isFinite(b)||b<=a||a<+from||a>=+to){unavailable=true;return [];}
        return [{id:doc.id,data}];
      });
      return {rows,truncated:views.length>limit,unavailable};
    },{readOnly:true});
  }catch(e){
    if(e instanceof TimetableError)throw e;
    // A review projection failure must not hide verified operational lessons.
    return {rows:[],truncated:false,unavailable:true};
  }
}
module.exports={overlap,peerTitles,loadHeldWeek};
