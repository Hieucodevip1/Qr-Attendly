'use strict';
const {randomBytes}=require('node:crypto');
const {TimetableError}=require('./timetable.cjs');
const {millis}=require('./attendance.cjs');
const {scopeRef,independentId,termArchived}=require('./class-scope.cjs');
const {controlRef,accountOpen}=require('./account-state.cjs');
const uidOk=id=>typeof id==='string'&&/^[A-Za-z0-9_-]{1,128}$/.test(id)&&!id.startsWith('api-pending-');
const schoolOk=id=>typeof id==='string'&&/^[a-z0-9][a-z0-9-]{0,39}$/.test(id)&&!independentId(id);
const roles=['student','lecturer'],memberStates=['active','suspended','revoked'];
const fail=(status,code,message)=>{throw new TimetableError(status,code,message);};
const invalid=()=>fail(400,'INVALID_ACCOUNT_ACTION','Invalid account action.');
const forbidden=()=>fail(403,'ADMIN_REQUIRED','Administrator permission required.');
const clean=(s,max,min=1)=>typeof s==='string'&&s.length<=max&&s.trim().length>=min&&!/[\x00-\x1f\x7f]/.test(s);
const fields=(v,keys)=>v&&typeof v==='object'&&!Array.isArray(v)&&Object.keys(v).every(k=>keys.includes(k));
const userRef=(db,uid)=>db.collection('users').doc(uid);
const override=(db,uid)=>db.collection('admins').doc(uid);
const member=(db,uid,id,role)=>userRef(db,uid).collection('memberships').doc(role+'__'+id);
const requestRef=(db,uid)=>db.collection('account_deletion_requests').doc(uid);
const jobRef=(db,uid)=>db.collection('account_deletion_jobs').doc(uid);
const iso=v=>Number.isFinite(millis(v))?new Date(millis(v)).toISOString():null;
const stateDto=(uid,c,r)=>({uid,status:c?.status||'active',deletionStatus:r?.status||null,
  requestedAt:iso(r?.requestedAt),updatedAt:iso(c?.updatedAt),reviewReason:typeof r?.reviewReason==='string'?r.reviewReason:null});
const validGrant=(g,id,role)=>g?.schoolId===id&&g.role===role&&roles.includes(role)&&memberStates.includes(g.status)&&g.kind!=='independent';
async function assertPlatform(tx,db,uid){
  const [g,c]=await Promise.all([tx.get(override(db,uid)),tx.get(controlRef(db,uid))]);
  if(g.data()?.role!=='platform_admin'||!accountOpen(c.data()))forbidden();
}
async function assertSchoolAdmin(tx,db,uid,id){
  if(!schoolOk(id))forbidden();
  const [g,l,s,c]=await Promise.all([tx.get(userRef(db,uid).collection('school_admins').doc(id)),tx.get(override(db,uid)),
    tx.get(scopeRef(db,id)),tx.get(controlRef(db,uid))]);
  const grant=g.data(),legacy=l.data(),school=s.data();
  if(!accountOpen(c.data())||!((grant?.role==='school_admin'&&grant.status==='active'&&grant.schoolId===id)||
    (legacy?.role==='admin'&&legacy.schoolId===id)))forbidden();
  if(!school||(school.status!=null&&school.status!=='active'))fail(404,'SCHOOL_UNAVAILABLE','School not available.');
}
function parseAccountRequest(kind,action,body){
  if(kind==='self'){
    if(!['status','request-deletion','cancel-deletion'].includes(action)||!fields(body,[]))invalid();
    return {};
  }
  if(kind==='school'){
    if(action==='audit'){
      if(!fields(body,['cursor'])||(body.cursor!==undefined&&(typeof body.cursor!=='string'||!/^[a-f0-9]{32}$/.test(body.cursor))))invalid();
      return body;
    }
    if(action==='list'){
      if(!fields(body,['cursor'])||(body.cursor!==undefined&&(!clean(body.cursor,150)||!/^([A-Za-z0-9_-]{1,128})~(student|lecturer)$/.test(body.cursor))))invalid();
      return body;
    }
    if(!['suspend','revoke','restore'].includes(action)||!fields(body,['uid','role','reason'])||
      !uidOk(body.uid)||!roles.includes(body.role)||!clean(body.reason,240,3))invalid();
    return {...body,reason:body.reason.trim()};
  }
  if(kind==='platform'){
    if(action==='list'){
      if(!fields(body,['cursor','uid','roleDetails'])||(body.roleDetails!==undefined&&body.roleDetails!=='1')||
        (body.cursor!==undefined&&!clean(body.cursor,4096))||
        (body.uid!==undefined&&!uidOk(body.uid))||(body.uid&&body.cursor))invalid();
      return body;
    }
    if(action==='deletion-list'){
      if(!fields(body,['cursor'])||(body.cursor!==undefined&&!uidOk(body.cursor)))invalid();
      return body;
    }
    if(!['suspend','restore','approve-deletion','reject-deletion'].includes(action)||!fields(body,['uid','reason'])||
      !uidOk(body.uid)||!clean(body.reason,240,3))invalid();
    return {...body,reason:body.reason.trim()};
  }
  invalid();
}
function createSchoolMembers(db,now,lookupNames,documentId='__name__'){
  return async(actor,id,action,data)=>{
    if(action==='audit'){
      return db.runTransaction(async tx=>{
        await assertSchoolAdmin(tx,db,actor,id);
        const events=scopeRef(db,id).collection('membership_admin_audit');
        let q=events.orderBy('createdAt','desc').limit(51);
        if(data.cursor){const d=await tx.get(events.doc(data.cursor));if(!d.exists)invalid();q=q.startAfter(d);}
        const docs=(await tx.get(q)).docs;
        return {schoolId:id,items:docs.slice(0,50).map(d=>{
          const a=d.data();return {id:d.id,actorUid:a.actorUid,targetUid:a.targetUid,role:a.role,previous:a.previous,status:a.status,reason:a.reason,createdAt:iso(a.createdAt)};
        }),nextCursor:docs.length>50?docs[49].id:null};
      });
    }
    if(action==='list'){
      const result=await db.runTransaction(async tx=>{
        await assertSchoolAdmin(tx,db,actor,id);
        let q=db.collectionGroup('memberships').where('schoolId','==',id).orderBy(documentId).limit(51);
        if(data.cursor){
          const [uid,role]=data.cursor.split('~'),cursor=await tx.get(member(db,uid,id,role));
          if(!validGrant(cursor.data(),id,role))invalid();q=q.startAfter(cursor);
        }
        const docs=(await tx.get(q)).docs;
        const rows=docs.slice(0,50).map(d=>{
          const parts=d.ref.path.split('/'),g=d.data(),uid=parts[1];
          if(parts.length!==4||parts[0]!=='users'||parts[2]!=='memberships'||!uidOk(uid)||
            !validGrant(g,id,g.role)||d.id!==g.role+'__'+id)fail(409,'ROSTER_REVIEW_REQUIRED','School roster requires review.');
          return {uid,role:g.role,status:g.status,source:g.source==='school_api'?'school_api':'manual',updatedAt:iso(g.adminChangedAt)};
        });
        const controls=rows.length?await tx.getAll(...rows.map(r=>controlRef(db,r.uid))):[];
        for(let i=0;i<rows.length;i++)rows[i].accountBlocked=!accountOpen(controls[i].data());
        return {schoolId:id,items:rows,nextCursor:docs.length>50?rows.at(-1).uid+'~'+rows.at(-1).role:null};
      });
      try{
        const names=await lookupNames([...new Set(result.items.map(r=>r.uid))]);
        for(const r of result.items)r.name=typeof names.get(r.uid)==='string'?names.get(r.uid).slice(0,160):'';
      }catch(_){}
      return result;
    }
    if(data.uid===actor)forbidden();
    return db.runTransaction(async tx=>{
      await assertSchoolAdmin(tx,db,actor,id);
      const ref=member(db,data.uid,id,data.role),g=(await tx.get(ref)).data();
      if(!validGrant(g,id,data.role))fail(404,'MEMBER_UNAVAILABLE','School member unavailable.');
      const stamp=now(),target=action==='restore'?'active':action==='suspend'?'suspended':'revoked';
      if(g.status===target&&(target==='active'||g.adminBlock===target))return {schoolId:id,uid:data.uid,role:data.role,status:target,changed:false};
      if(action==='restore'){
        if(!g.adminBlock)fail(409,'SOURCE_STATUS_LOCKED','Only a school administrator restriction can be restored here.');
        if(g.source==='school_api'){
          if(!uidOk(g.sourceMemberId))fail(409,'SOURCE_STATUS_LOCKED','School API membership needs review.');
          const m=(await tx.get(scopeRef(db,id).collection('school_api_members').doc(g.sourceMemberId))).data();
          if(m?.uid!==data.uid||m.role!==data.role||m.status!=='active')
            fail(409,'SOURCE_STATUS_LOCKED','School API must authorize this member before restoring access.');
        }
      }
      // The canonical timetable, roster history and attendance are retained.
      // The effective membership status is checked by every scoped API.
      tx.update(ref,{status:target,adminBlock:target==='active'?null:target,adminChangedAt:stamp});
      tx.create(scopeRef(db,id).collection('membership_admin_audit').doc(randomBytes(16).toString('hex')),
        {actorUid:actor,targetUid:data.uid,role:data.role,previous:g.status,status:target,reason:data.reason,createdAt:stamp});
      return {schoolId:id,uid:data.uid,role:data.role,status:target,changed:true};
    });
  };
}
const recent=(authTime,now)=>Number.isSafeInteger(authTime)&&authTime*1000<=now.getTime()+30000&&now.getTime()-authTime*1000<=10*60000;
function createAccountSelf(db,now){
  return async(uid,action,authTime)=>db.runTransaction(async tx=>{
    const ref=controlRef(db,uid),req=requestRef(db,uid),[c,r]=await tx.getAll(ref,req),state=c.data(),request=r.data(),status=state?.status||'active';
    if(action==='status')return stateDto(uid,state,request);
    const stamp=now();
    if(action==='request-deletion'){
      if(status==='deletion_pending'&&request?.status==='pending')return stateDto(uid,state,request);
      if(!recent(authTime,stamp))fail(403,'RECENT_LOGIN_REQUIRED','Sign in again before requesting account deletion.');
      if(!['active','suspended'].includes(status))fail(409,'ACCOUNT_ACTION_LOCKED','Account action unavailable.');
      const next={status:'deletion_pending',previousStatus:status,updatedAt:stamp};
      const deletion={status:'pending',requestedAt:stamp};
      tx.set(ref,next);tx.set(req,deletion);
      return stateDto(uid,next,deletion);
    }
    if(status!=='deletion_pending'||request?.status!=='pending')fail(409,'ACCOUNT_ACTION_LOCKED','Deletion cannot be cancelled at this stage.');
    const next={status:state.previousStatus==='suspended'?'suspended':'active',updatedAt:stamp},deletion={...request,status:'cancelled',cancelledAt:stamp};
    tx.set(ref,next);tx.set(req,deletion);
    return stateDto(uid,next,deletion);
  });
}
async function closableScopes(tx,db,uid,stamp){
  const [privileged,s,l,admins,members]=await Promise.all([
    tx.get(override(db,uid)),tx.get(db.collection('students').doc(uid)),tx.get(db.collection('lectures').doc(uid)),
    tx.get(userRef(db,uid).collection('school_admins').limit(201)),tx.get(userRef(db,uid).collection('memberships').limit(201))]);
  // Legacy profiles and privileged accounts require a separate handoff and
  // reviewed retention/migration plan before destructive work.
  if(privileged.exists||s.exists||l.exists||admins.docs.some(d=>d.data()?.status==='active')||admins.docs.length>200||members.docs.length>200)
    fail(409,'DELETION_REVIEW_REQUIRED','Legacy or privileged account requires a reviewed handoff.');
  const scopes=new Set();
  for(const d of members.docs){
    const g=d.data(),id=g.schoolId;
    if(typeof id!=='string'||!/^[a-z0-9][a-z0-9-]{0,39}$/.test(id)||!roles.includes(g.role)||d.id!==g.role+'__'+id)
      fail(409,'DELETION_REVIEW_REQUIRED','Account memberships require review.');
    scopes.add(id);
    if(g.role==='lecturer'){
      if(independentId(id)){
        const root=(await tx.get(scopeRef(db,id))).data();
        if(root?.ownerUid===uid&&!termArchived(root,stamp.getTime()))
          fail(409,'DELETION_REVIEW_REQUIRED','Independent class needs a teaching handoff.');
      }else if(g.status==='active')fail(409,'DELETION_REVIEW_REQUIRED','Current teaching role must be handed off before deletion.');
      // Revoked/suspended lecturers still require checking upcoming assigned lessons.
      if(!independentId(id)){
        const future=(await tx.get(scopeRef(db,id).collection('schedule_views').doc(uid).collection('roles').doc('lecturer')
          .collection('sessions').where('startAt','>=',new Date(stamp.getTime()-12*3600000)).orderBy('startAt').limit(151))).docs;
        if(future.length>150||future.some(d=>d.data()?.status!=='cancelled'&&millis(d.data()?.endAt)>stamp.getTime()))
          fail(409,'DELETION_REVIEW_REQUIRED','Upcoming teaching assignments require handoff.');
      }
    }
  }
  return [...scopes];
}
// Optional role enrichment for the V2 account directory. Read trusted grants,
// never self-declared profile affinities. 20 accounts/page, 9 active grants
// per collection, 4 accounts concurrently; incomplete evidence is explicit.
async function platformRoleDetails(db,users){
  const overrides=users.length?await db.getAll(...users.map(u=>override(db,u.uid))):[];
  const result=[];
  for(let i=0;i<users.length;i+=4){
    await Promise.all(users.slice(i,i+4).map(async(u,offset)=>{
      const index=i+offset,admin=overrides[index].data(),found=new Set();
      if(admin?.role==='platform_admin')found.add('platform_admin');
      if(admin?.role==='admin'&&schoolOk(admin.schoolId))found.add('school_admin');
      let complete=true;
      try{
        const user=userRef(db,u.uid);
        const [memberRows,adminRows]=await Promise.all([
          user.collection('memberships').where('status','==','active').limit(9).get(),
          user.collection('school_admins').where('status','==','active').limit(9).get(),
        ]);
        if(memberRows.docs.length>8||adminRows.docs.length>8)complete=false;
        for(const row of memberRows.docs.slice(0,8)){
          const g=row.data(),validSchool=schoolOk(g.schoolId)||(independentId(g.schoolId)&&g.kind==='independent');
          if(g.status==='active'&&validSchool&&roles.includes(g.role)&&row.id===g.role+'__'+g.schoolId)found.add(g.role);
        }
        for(const row of adminRows.docs.slice(0,8)){
          const g=row.data();
          if(g.role==='school_admin'&&g.status==='active'&&schoolOk(g.schoolId)&&row.id===g.schoolId)found.add('school_admin');
        }
      }catch(_){complete=false;}
      result[index]={roles:[...found].sort(),rolesComplete:complete};
    }));
  }
  return result;
}
function createPlatformAccounts(db,now,authDirectory){
  const read={get:r=>r.get()};
  return async(actor,action,data)=>{
    if(action==='list'){
      await assertPlatform(read,db,actor);
      if(!authDirectory)fail(503,'DIRECTORY_UNAVAILABLE','Account directory unavailable.');
      let result;
      try{result=data.uid?{users:[await authDirectory.getUser(data.uid)]}:await authDirectory.listUsers(data.roleDetails==='1'?20:50,data.cursor);}
      catch(e){if(e?.code==='auth/user-not-found')return {items:[],nextCursor:null};fail(503,'DIRECTORY_UNAVAILABLE','Account directory unavailable.');}
      if(!Array.isArray(result.users)||result.users.length>(data.roleDetails==='1'?20:50))fail(503,'DIRECTORY_UNAVAILABLE','Account directory unavailable.');
      const users=result.users.filter(u=>uidOk(u.uid)),controls=users.length?await db.getAll(...users.map(u=>controlRef(db,u.uid))):[];
      const details=data.roleDetails==='1'?await platformRoleDetails(db,users):null;
      await assertPlatform(read,db,actor);
      return {items:users.map((u,i)=>({uid:u.uid,name:typeof u.displayName==='string'?u.displayName.slice(0,160):'',
        status:controls[i].data()?.status||'active',authDisabled:u.disabled===true,...(details?details[i]:{})})),nextCursor:result.pageToken||null};
    }
    if(action==='deletion-list'){
      await assertPlatform(read,db,actor);
      let q=db.collection('account_deletion_requests').where('status','==','pending').limit(51);
      if(data.cursor){const d=await requestRef(db,data.cursor).get();if(!d.exists)invalid();q=q.startAfter(d);}
      const docs=(await q.get()).docs;
      await assertPlatform(read,db,actor);
      return {items:docs.slice(0,50).map(d=>({uid:d.id,status:'deletion_pending',requestedAt:iso(d.data().requestedAt)})),nextCursor:docs.length>50?docs[49].id:null};
    }
    if(actor===data.uid)forbidden();
    if(['suspend','restore'].includes(action)){
      await assertPlatform(read,db,actor);
      if(!authDirectory)fail(503,'DIRECTORY_UNAVAILABLE','Account directory unavailable.');
      try{await authDirectory.getUser(data.uid);}catch(_){fail(404,'ACCOUNT_UNAVAILABLE','Account unavailable.');}
    }
    return db.runTransaction(async tx=>{
      await assertPlatform(tx,db,actor);
      const uid=data.uid,ref=controlRef(db,uid),req=requestRef(db,uid);
      const [c,r,priv]=await tx.getAll(ref,req,override(db,uid)),state=c.data(),request=r.data(),old=state?.status||'active',stamp=now();
      if(priv.data()?.role==='platform_admin')fail(409,'PROTECTED_ACCOUNT','Platform administrator requires separate operator review.');
      let next,deletion;
      if(action==='suspend'||action==='restore'){
        if(!['active','suspended'].includes(old))fail(409,'ACCOUNT_ACTION_LOCKED','Account deletion is in progress.');
        next={status:action==='restore'?'active':'suspended',updatedAt:stamp};
        if(old===next.status)return stateDto(uid,state,request);
      }else{
        if(old!=='deletion_pending'||request?.status!=='pending')fail(409,'ACCOUNT_ACTION_LOCKED','No pending deletion request.');
        if(action==='reject-deletion'){
          next={status:state.previousStatus==='suspended'?'suspended':'active',updatedAt:stamp};
          deletion={...request,status:'rejected',reviewedAt:stamp,reviewReason:data.reason};
        }else if(action==='approve-deletion'){
          const scopes=await closableScopes(tx,db,uid,stamp);
          next={status:'closing',updatedAt:stamp};
          deletion={...request,status:'approved',reviewedAt:stamp,reviewReason:data.reason};
          tx.create(jobRef(db,uid),{status:'queued',scopeIds:scopes,nextScope:0,createdAt:stamp,retryAt:stamp,failures:0});
        }else invalid();
      }
      tx.set(ref,next);
      if(deletion)tx.set(req,deletion);
      tx.create(db.collection('account_admin_audit').doc(randomBytes(16).toString('hex')),
        {actorUid:actor,targetUid:uid,action,previous:old,status:next.status,reason:data.reason,createdAt:stamp});
      return stateDto(uid,next,deletion||request);
    });
  };
}
// Only explicitly approved, eligible Account V2 accounts enter this queue.
// Academic canonical lessons, attendance/leave results, audit IDs and the
// deletion tombstone are intentionally retained; no school data is restored or erased.
async function runAccountDeletionJobs(db,deleteAuthUser,now=()=>new Date()){
  const jobs=(await db.collection('account_deletion_jobs').where('status','==','queued').where('retryAt','<=',now()).orderBy('retryAt').limit(5).get()).docs;
  const results=[];
  for(const doc of jobs){
    const uid=doc.id,ref=doc.ref,lease=randomBytes(16).toString('hex'),stamp=now();
    if(!uidOk(uid))continue;
    let acquired;
    try{
      acquired=await db.runTransaction(async tx=>{
        const [j,c]=await tx.getAll(ref,controlRef(db,uid)),job=j.data();
        if(c.data()?.status!=='closing'||job?.status!=='queued'||millis(job.leaseUntil)>stamp.getTime())return null;
        if(!Array.isArray(job.scopeIds)||job.scopeIds.length>200||job.scopeIds.some(id=>typeof id!=='string'||!/^[a-z0-9][a-z0-9-]{0,39}$/.test(id))||
          !Number.isInteger(job.nextScope)||job.nextScope<0||job.nextScope>job.scopeIds.length)throw Error('Invalid deletion job.');
        tx.update(ref,{lease,leaseUntil:new Date(stamp.getTime()+5*60000),lastAttemptAt:stamp});
        return job;
      });
      if(!acquired)continue;
      let position=acquired.nextScope;
      for(const id of acquired.scopeIds.slice(position,position+5)){
        const scope=scopeRef(db,id);
        for(const child of [scope.collection('schedule_views').doc(uid),scope.collection('notification_preferences').doc(uid),
          ...roles.map(role=>scope.collection('notification_inboxes').doc(role+'__'+uid))])await db.recursiveDelete(child);
        position++;
        await db.runTransaction(async tx=>{
          const j=(await tx.get(ref)).data();if(j?.lease!==lease)throw Error('Lease lost.');
          tx.update(ref,{nextScope:position});
        });
      }
      if(position===acquired.scopeIds.length){
        await db.runTransaction(async tx=>{
          const devices=(await tx.get(db.collection('push_devices').where('uid','==',uid).limit(51))).docs;
          if(devices.length>50)throw Error('Device cleanup requires review.');
          for(const d of devices)tx.delete(d.ref);
        });
        await db.recursiveDelete(userRef(db,uid));
        await db.recursiveDelete(db.collection('independent_usage').doc(uid));
        try{await deleteAuthUser(uid);}catch(e){if(e?.code!=='auth/user-not-found')throw e;}
        await db.runTransaction(async tx=>{
          const [j,c,r]=await tx.getAll(ref,controlRef(db,uid),requestRef(db,uid));
          if(j.data()?.lease!==lease||c.data()?.status!=='closing')throw Error('Lease lost.');
          const at=now();
          tx.set(controlRef(db,uid),{status:'deleted',updatedAt:at});
          tx.set(requestRef(db,uid),{status:'completed',requestedAt:r.data()?.requestedAt??at,completedAt:at});
          tx.update(ref,{status:'completed',completedAt:at,lease:null,leaseUntil:at,scopeIds:[],nextScope:0,errorCode:null});
        });
        results.push({status:'completed'});
      }else{
        await db.runTransaction(async tx=>{
          if((await tx.get(ref)).data()?.lease===lease)tx.update(ref,{lease:null,leaseUntil:now(),retryAt:now(),errorCode:null,failures:0});
        });
        results.push({status:'pending'});
      }
    }catch(_){
      if(acquired)try{await db.runTransaction(async tx=>{
        if((await tx.get(ref)).data()?.lease===lease){
          const failures=Math.min(10,(acquired.failures||0)+1),at=now();
          tx.update(ref,{lease:null,leaseUntil:at,retryAt:new Date(at.getTime()+Math.min(60,2**failures)*60000),failures,errorCode:'DELETION_RETRY'});
        }
      });}catch(_){}
      results.push({status:'error'});
    }
  }
  return results;
}
module.exports={createSchoolMembers,createAccountSelf,createPlatformAccounts,parseAccountRequest,runAccountDeletionJobs};
