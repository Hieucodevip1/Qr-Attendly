'use strict';
const {createHash,randomBytes}=require('node:crypto');
const {TimetableError}=require('./timetable.cjs');
const {millis}=require('./attendance.cjs');
const {timeoutMs,unavailable,readJson,failurePolicy,successPolicy,cooling,probeState,mapSchools}=require('./school-api-policy.cjs');
const hash=s=>createHash('sha256').update(s).digest('hex');
const refs=(db,id)=>{
  const root=db.collection('school_api_sync').doc(id);
  return {root,setting:root.collection('settings').doc('attendance'),queue:root.collection('attendance_outbox')};
};
const externalId=v=>typeof v==='string'&&/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/.test(v);
const eventId=v=>typeof v==='string'&&/^[0-9a-f]{64}$/.test(v);
const activeSchool=s=>s&&(s.status==null||s.status==='active');
const maxBatch=100,maxBatches=5;
const invalidAck=()=>{throw new TimetableError(503,'INVALID_ATTENDANCE_ACK','Invalid attendance acknowledgement.');};

// This is called after authorization, QR, device and GPS checks, but BEFORE
// any transaction write. No HTTP traffic or shared counter update on check-in.
async function prepareAttendanceOutbox(tx,db,{schoolId,uid,member,lesson,lessonId,roundId,status,kind,recordedAt}){
  if(lesson.provider!=='school_api'||member.source!=='school_api')return null;
  const {root,setting,queue}=refs(db,schoolId);
  const [settings,mapping]=(await tx.getAll(setting,root.collection('lesson_links').doc(lessonId))).map(s=>s.data());
  if(settings?.enabled!==true)return null;
  const id=hash(JSON.stringify([schoolId,roundId,uid]));
  const base={schoolId,createdAt:recordedAt,attempts:0};
  if(mapping?.schoolId!==schoolId||mapping.localLessonId!==lessonId||!externalId(mapping.externalLessonId)||
    lessonId!=='api-'+hash(mapping.externalLessonId).slice(0,40)||!externalId(member.sourceMemberId)){
    return {ref:queue.doc(id),data:{...base,state:'dead_letter',errorCode:'ATTENDANCE_MAPPING_REVIEW',
      // Internal reference for an authorized operator; never sent to school.
      receiptPath:'schools/'+schoolId+'/attendance_rounds/'+roundId+'/records/'+uid}};
  }
  return {ref:queue.doc(id),data:{...base,state:'pending',nextAttemptAt:recordedAt,event:{
    id,schoolId,lessonId:mapping.externalLessonId,studentId:member.sourceMemberId,status,
    roundKind:kind,recordedAt:recordedAt.toISOString()}}};
}

function validQueued(row,id,schoolId){
  const e=row?.event;
  return row?.state==='pending'&&row.schoolId===schoolId&&Number.isInteger(row.attempts)&&row.attempts>=0&&
    eventId(id)&&e&&Object.keys(e).length===7&&e.id===id&&e.schoolId===schoolId&&externalId(e.lessonId)&&externalId(e.studentId)&&
    ['present','late'].includes(e.status)&&['regular','supplemental'].includes(e.roundKind)&&typeof e.recordedAt==='string'&&Number.isFinite(Date.parse(e.recordedAt));
}
async function sendBatch(config,events,fetcher){
  let response;
  try{response=await fetcher(new URL(config.attendance.url),{method:'POST',headers:{Authorization:'Bearer '+config.attendance.token,
    Accept:'application/json','Content-Type':'application/json'},redirect:'error',signal:AbortSignal.timeout(timeoutMs(config.attendance.timeoutMs)??5000),
    body:JSON.stringify({version:1,schoolId:config.schoolId,events})});}
  catch(_){throw unavailable();}
  const raw=await readJson(response,128*1024,invalidAck);
  if(!raw||Object.keys(raw).length!==3||raw.version!==1||raw.schoolId!==config.schoolId||!Array.isArray(raw.results)||raw.results.length!==events.length)invalidAck();
  const ids=new Set(events.map(e=>e.id)),result=new Map();
  for(const ack of raw.results){
    if(!ack||Object.keys(ack).length!==2||!ids.has(ack.eventId)||result.has(ack.eventId)||
      !['accepted','duplicate','retry','rejected'].includes(ack.status))invalidAck();
    result.set(ack.eventId,ack.status);
  }
  return result;
}

async function runBatch(db,config,{now,fetcher}){
  const id=config.schoolId,{setting,queue}=refs(db,id),lease=randomBytes(16).toString('hex'),start=now();
  const acquired=await db.runTransaction(async tx=>{
    const [s,school]=await tx.getAll(setting,db.collection('schools').doc(id)),old=s.data()||{};
    if(old.enabled!==true||!activeSchool(school.data())||millis(old.leaseUntil)>start.getTime()||cooling(old,start))
      return null;
    const docs=(await tx.get(queue.where('state','==','pending').where('nextAttemptAt','<=',start).orderBy('nextAttemptAt').limit(maxBatch))).docs;
    if(!docs.length)return {rows:[],invalid:0};
    const rows=[],invalid=[];
    for(const doc of docs){const row=doc.data();if(validQueued(row,doc.id,id))rows.push({ref:doc.ref,data:row});else invalid.push(doc.ref);}
    for(const ref of invalid)tx.update(ref,{state:'dead_letter',errorCode:'INVALID_OUTBOX_EVENT',nextAttemptAt:null});
    tx.update(setting,{status:rows.length?'running':'review',lease:rows.length?lease:null,
      leaseUntil:rows.length?new Date(start.getTime()+5*60000):start,lastAttemptAt:start,circuitState:probeState(old)});
    return {rows,invalid:invalid.length,failures:old.failures||0,full:docs.length===maxBatch};
  });
  if(!acquired)return {status:'skipped',sent:0,review:0};
  if(!acquired.rows.length)return {status:acquired.invalid?'review':'idle',sent:0,review:acquired.invalid,full:acquired.full};
  const {rows}=acquired;
  let result,error;
  try{result=await sendBatch(config,rows.map(r=>r.data.event),fetcher);}catch(e){error=e;}
  const finish=now();
  // If the lease expired after an uncertain network result, a subsequent run
  // resends the same event IDs. The school MUST deduplicate them durably.
  return db.runTransaction(async tx=>{
    const s=(await tx.get(setting)).data();
    if(s?.lease!==lease||millis(s.leaseUntil)<=finish.getTime())return {status:'lease_lost',sent:0,review:acquired.invalid};
    const current=await tx.getAll(...rows.map(r=>r.ref));
    let sent=0,review=acquired.invalid,retries=0;
    for(let i=0;i<rows.length;i++){
      const row=current[i].data(),ref=rows[i].ref;
      if(!validQueued(row,ref.id,id)||row.attempts!==rows[i].data.attempts)continue;
      if(error)continue; // transport failure: keep all receipts pending indefinitely, with connector backoff.
      const ack=result.get(ref.id),attempts=row.attempts+1;
      if(ack==='accepted'||ack==='duplicate'){
        tx.update(ref,{state:'sent',sentAt:finish,attempts,nextAttemptAt:null,errorCode:null});sent++;
      }else if(ack==='rejected'||attempts>=10){
        tx.update(ref,{state:'dead_letter',attempts,nextAttemptAt:null,errorCode:ack==='rejected'?'SCHOOL_REJECTED':'RETRY_LIMIT'});review++;
      }else{
        tx.update(ref,{attempts,nextAttemptAt:failurePolicy(id+ref.id,{failures:row.attempts},finish).retryAt,errorCode:'SCHOOL_REQUESTED_RETRY'});retries++;
      }
    }
    const policy=error?failurePolicy(id,acquired,finish,error.retryAfter):successPolicy();
    tx.update(setting,{status:error?'error':review?'review':retries?'retry':'success',lease:null,leaseUntil:finish,
      ...policy,errorCode:error?(error.code||'SYNC_INTERNAL'):null,...(error?{}:{lastSuccessAt:finish})});
    return {status:error?'error':review?'review':retries?'retry':'success',sent,review,retries,full:acquired.full};
  });
}
async function runSchoolAttendanceSync(db,config,{now=()=>new Date(),fetcher=globalThis.fetch}={}){
  if(!config.attendance)return {schoolId:config.schoolId,status:'unconfigured',sent:0,review:0};
  let sent=0,review=0,status='idle';
  for(let i=0;i<maxBatches;i++){
    const r=await runBatch(db,config,{now,fetcher});
    sent+=r.sent;review+=r.review;status=r.status;
    if(r.status!=='success'||!r.full)break;
  }
  return {schoolId:config.schoolId,status:review&&status==='idle'?'review':status,sent,review};
}
async function runSchoolAttendanceSyncs(db,configs,options={}){
  return mapSchools(configs.filter(c=>c.attendance),async c=>{
    try{return await runSchoolAttendanceSync(db,c,options);}
    catch(_){return {schoolId:c.schoolId,status:'error',sent:0,review:0};}
  });
}
module.exports={prepareAttendanceOutbox,runSchoolAttendanceSync,runSchoolAttendanceSyncs};
