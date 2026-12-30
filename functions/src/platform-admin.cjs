'use strict';
const {TimetableError}=require('./timetable.cjs');
const {millis}=require('./attendance.cjs');
const {controlRef,accountOpen}=require('./account-state.cjs');
const {independentId}=require('./class-scope.cjs');
const fail=(status,code,message)=>{throw new TimetableError(status,code,message);};
const invalid=()=>fail(400,'INVALID_PLATFORM_REQUEST','Invalid platform admin request.');
const schoolIdOk=id=>typeof id==='string'&&/^[a-z0-9][a-z0-9-]{0,39}$/.test(id)&&!independentId(id);
const uidOk=id=>typeof id==='string'&&/^[A-Za-z0-9_-]{1,128}$/.test(id);
const eventIdOk=id=>typeof id==='string'&&/^[a-f0-9]{32}$/.test(id);
const registrationCursor=id=>typeof id==='string'&&id.split('~').length===2&&uidOk(id.split('~')[0])&&schoolIdOk(id.split('~')[1]);
const safe=(value,max)=>typeof value==='string'?value.replace(/[\x00-\x1f\x7f]/g,' ').trim().slice(0,max):'';
const iso=value=>Number.isFinite(millis(value))?new Date(millis(value)).toISOString():null;
const pageSize=25;
async function assertPlatform(db,uid){
  const [grant,control]=await db.getAll(db.collection('admins').doc(uid),controlRef(db,uid));
  if(grant.data()?.role!=='platform_admin'||!accountOpen(control.data()))
    fail(403,'ADMIN_REQUIRED','Platform administrator required.');
}
function parsePlatformRead(action,query){
  if(!query||typeof query!=='object'||Array.isArray(query)||Object.keys(query).some(k=>k!=='cursor'))invalid();
  const valid={'schools':schoolIdOk,'account-audit':eventIdOk,'school-audit':registrationCursor}[action];
  if(!valid||query.cursor!==undefined&&!valid(query.cursor))invalid();
  return query.cursor?{cursor:query.cursor}:{};
}
function schoolDto(doc,telemetry,instant){
  const s=doc.data(),t=telemetry?.data();
  const configured=t?.configured===true?true:t?.configured===false?false:null;
  const observed=['running','success','error','unconfigured'].includes(t?.status)?t.status:'unknown';
  const success=iso(t?.lastSuccessAt);
  return {id:doc.id,name:safe(s?.name,180)||doc.id,countryCode:typeof s?.countryCode==='string'&&/^[A-Z]{2}$/.test(s.countryCode)?s.countryCode:'',
    status:['active','inactive','suspended'].includes(s?.status)?s.status:'unknown',
    configured,syncStatus:observed,lastSuccessAt:success,
    stale:configured===true&&(!success||instant.getTime()-millis(t.lastSuccessAt)>15*60000||observed==='error'||t.hasMore===true),
    circuitOpen:t?.circuitState==='open'};
}
function accountEvent(doc){
  const d=doc.data();
  if(!eventIdOk(doc.id)||!uidOk(d.actorUid)||!uidOk(d.targetUid)||
    !['suspend','restore','approve-deletion','reject-deletion'].includes(d.action)||!iso(d.createdAt))return null;
  return {id:doc.id,kind:'account',actorUid:d.actorUid,targetUid:d.targetUid,action:d.action,
    previous:safe(d.previous,40),status:safe(d.status,40),reason:safe(d.reason,240),createdAt:iso(d.createdAt)};
}
function schoolEvent(doc){
  const m=/^users\/([A-Za-z0-9_-]{1,128})\/school_registration_requests\/([a-z0-9][a-z0-9-]{0,39})$/.exec(doc.ref.path);
  const d=doc.data();
  if(!m||!schoolIdOk(m[2])||d.schoolId!==m[2]||!uidOk(d.reviewedBy)||
    !['approved','rejected'].includes(d.status)||!iso(d.reviewedAt))return null;
  return {id:m[1]+'~'+m[2],kind:'school',actorUid:d.reviewedBy,schoolId:m[2],
    action:d.status==='approved'?'approve-school':'reject-school',
    status:d.status,createdAt:iso(d.reviewedAt)};
}
// Read-only, platform-admin only. Never enumerate private academic records or
// return connector URLs, credentials, school rosters, or login secrets.
function createPlatformAdminRepository(db,now=()=>new Date(),documentId='__name__'){
  return async(uid,action,data)=>{
    await assertPlatform(db,uid);
    let result;
    if(action==='schools'){
      const schools=db.collection('schools');
      let q=schools.orderBy(documentId);
      if(data.cursor){const c=await schools.doc(data.cursor).get();if(!c.exists)invalid();q=q.startAfter(c);}
      const docs=(await q.limit(pageSize+1).get()).docs,rows=docs.slice(0,pageSize);
      if(rows.some(d=>!schoolIdOk(d.id)))fail(409,'CATALOGUE_UNAVAILABLE','School catalogue needs review.');
      const states=rows.length?await db.getAll(...rows.map(d=>db.collection('school_api_sync').doc(d.id))):[];
      const instant=now();
      result={scope:'platform',kind:'schools',items:rows.map((d,i)=>schoolDto(d,states[i],instant)),
        nextCursor:docs.length>pageSize?rows.at(-1).id:null,checkedAt:instant.toISOString()};
    }else if(action==='account-audit'||action==='school-audit'){
      const school=action==='school-audit';
      const source=school?db.collectionGroup('school_registration_requests'):db.collection('account_admin_audit');
      let q=source.orderBy(school?'reviewedAt':'createdAt','desc');
      if(data.cursor){
        const cursor=school?db.collection('users').doc(data.cursor.split('~')[0])
          .collection('school_registration_requests').doc(data.cursor.split('~')[1]):source.doc(data.cursor);
        const c=await cursor.get();
        if(!c.exists||!(school?schoolEvent(c):accountEvent(c)))invalid();
        q=q.startAfter(c);
      }
      const docs=(await q.limit(pageSize+1).get()).docs,rows=docs.slice(0,pageSize).map(school?schoolEvent:accountEvent);
      // A malformed audit row must not silently disappear or become a false event.
      if(rows.some(r=>r===null))fail(409,'AUDIT_UNAVAILABLE','Audit entries need administrator review.');
      result={scope:'platform',kind:school?'school-audit':'account-audit',items:rows,
        nextCursor:docs.length>pageSize?rows.at(-1).id:null,checkedAt:now().toISOString()};
    }else invalid();
    await assertPlatform(db,uid);
    return result;
  };
}
module.exports={parsePlatformRead,createPlatformAdminRepository};
