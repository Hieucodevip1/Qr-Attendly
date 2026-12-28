'use strict';
const {randomBytes}=require('node:crypto');
const {TimetableError}=require('./timetable.cjs');
const {millis}=require('./attendance.cjs');
const {accountOpen,controlRef}=require('./account-state.cjs');

// Keep this registry bounded. Staleness thresholds include scheduler jitter
// and the maximum configured execution duration. Push has no expected cadence.
const workers=Object.freeze({
  'lesson-reminders':8,
  'school-api-sync':20,
  'school-attendance-sync':20,
  'account-deletion':20,
  'notification-push':null,
  'independent-push':null,
});
const known=id=>Object.hasOwn(workers,id);
const ref=(db,id)=>db.collection('system_health').doc(id);
const iso=v=>Number.isFinite(millis(v))?new Date(millis(v)).toISOString():null;
const count=v=>Number.isSafeInteger(v)&&v>=0?Math.min(v,1000000):0;
const metric=(result={})=>({failed:count(result.failed),truncated:result.truncated===true,
  ...(typeof result.configured==='number'?{configured:count(result.configured)}:{})});
async function bestEffort(fn){
  try{return await fn();}catch(_){console.warn('Operations telemetry unavailable.');return null;}
}

// A telemetry failure must not prevent any independent service from running.
// Newer invocations own the latest-run status; older finishes cannot overwrite it.
async function monitorWorker(db,id,work,{now=()=>new Date(),summarize=()=>({})}={}){
  if(!known(id))throw Error('Unknown worker.');
  const scheduled=workers[id]!==null,run=randomBytes(16).toString('hex'),startedAt=now();
  if(scheduled)await bestEffort(()=>ref(db,id).set({run,startedAt,status:'running',failed:0,truncated:false},{merge:true}));
  let result,summary,status;
  try{
    result=await work();
    summary=metric(summarize(result));
    status=summary.failed||summary.truncated?'degraded':'healthy';
  }catch(e){
    status='error';summary={failed:1,truncated:false};
    await finish();
    throw e;
  }
  // No recipients (or a deduplicated event) cannot certify push delivery.
  if(scheduled||result?.attempted>0||summary.failed)await finish();
  return result;
  async function finish(){
    await bestEffort(()=>db.runTransaction(async tx=>{
      const doc=await tx.get(ref(db,id)),previous=doc.data();
      if(scheduled&&previous?.run!==run)return;
      if(!scheduled&&Number.isFinite(millis(previous?.startedAt))&&millis(previous.startedAt)>startedAt.getTime())return;
      const finishedAt=now();
      tx.set(ref(db,id),{run,startedAt,finishedAt,status,...summary,
        ...(status==='healthy'?{lastSuccessAt:finishedAt}:{})},{merge:true});
    }));
  }
}

function workerStatus(id,data,now){
  const limit=workers[id],last=millis(data?.startedAt);
  const stale=limit!==null&&Number.isFinite(last)&&now.getTime()-last>limit*60000;
  const state=['healthy','degraded','error','running'].includes(data?.status)?data.status:'unknown';
  return {id,status:stale?'stale':state,scheduled:limit!==null,
    lastAttemptAt:iso(data?.startedAt),lastFinishedAt:iso(data?.finishedAt),lastSuccessAt:iso(data?.lastSuccessAt),
    failed:count(data?.failed),truncated:data?.truncated===true,
    ...(['school-api-sync','school-attendance-sync'].includes(id)&&typeof data?.configured==='number'?{configured:count(data.configured)}:{})};
}

function createOperationsRepository(db,now=()=>new Date()){
  return async uid=>{
    // Only platform admins, never school admins or ordinary members.
    const [admin,control]=await Promise.all([db.collection('admins').doc(uid).get(),controlRef(db,uid).get()]);
    if(admin.data()?.role!=='platform_admin'||!accountOpen(control.data()))
      throw new TimetableError(403,'ADMIN_REQUIRED','Platform administrator required.');
    const instant=now();
    const items=await Promise.all(Object.keys(workers).map(async id=>{
      try{return workerStatus(id,(await ref(db,id).get()).data(),instant);}
      catch(_){return workerStatus(id,null,instant);}
    }));
    // A worker can run successfully while a connector is in retry backoff.
    // Keep the persisted error count distinct from the worker's last execution.
    async function boundedCount(name,key,value){
      try{
        const snapshot=await db.collection(name).where(key,'==',value).limit(51).get();
        return {count:Math.min(snapshot.docs.length,50),truncated:snapshot.docs.length>50};
      }catch(_){return null;}
    }
    const [deletionQueue,connectorErrors]=await Promise.all([
      boundedCount('account_deletion_jobs','status','queued'),
      boundedCount('school_api_sync','status','error'),
    ]);
    return {checkedAt:instant.toISOString(),items,deletionQueue,connectorErrors,
      // Authorization and Firestore worked for this request; not uptime/SLA.
      requestPath:'reachable',backupStatus:'operator-managed'};
  };
}
module.exports={monitorWorker,workerStatus,createOperationsRepository};
