'use strict';
const {createHash}=require('node:crypto');
const {AttendanceError,millis}=require('./attendance.cjs');
const {controlRef,accountOpen}=require('./account-state.cjs');
const {parseIso}=require('./timetable.cjs');
const hash=s=>createHash('sha256').update(s).digest('hex');
const idPattern=/^[a-f0-9]{64}$/,requestPattern=/^[a-f0-9]{32}$/;
const fail=(status,code,message)=>{throw new AttendanceError(status,code,message);};
const bad=()=>fail(400,'INVALID_PERSONAL_EXAM','Invalid personal exam request.');
const changed=()=>fail(409,'PERSONAL_EXAM_CHANGED','Personal exam changed. Reload and try again.');
const text=(v,max,lines=false)=>typeof v==='string'&&v.length<=max&&v.trim()===v&&!(lines?/[\x00-\x09\x0b-\x1f\x7f]/:/[\x00-\x1f\x7f]/).test(v);
const time=v=>{const d=parseIso(v);if(!d||d.getUTCFullYear()<2020)bad();return d;};
const dto=(id,d)=>({id,source:'personal',title:d.title,room:d.room,notes:d.notes,revision:d.revision,
  startAt:new Date(millis(d.startAt)).toISOString(),endAt:new Date(millis(d.endAt)).toISOString()});
function parsePersonalExam(action,data){
  if(!data||typeof data!=='object'||Array.isArray(data))bad();
  const allowed={list:['from','until','cursor'],save:['id','revision','requestId','title','room','notes','startAt','endAt'],
    delete:['id','revision']}[action];
  if(!allowed||Object.keys(data).some(k=>!allowed.includes(k)))bad();
  if(action==='list'){
    const from=time(data.from),until=time(data.until);
    if(until<=from||until-from>32*86400000||data.cursor!==undefined&&(typeof data.cursor!=='string'||!idPattern.test(data.cursor)))bad();
    return {...data,from,until};
  }
  if(action==='delete'||data.id!==undefined){
    if(typeof data.id!=='string'||!idPattern.test(data.id)||!Number.isSafeInteger(data.revision)||data.revision<1||data.requestId!==undefined)bad();
    if(action==='delete')return data;
  }else if(typeof data.requestId!=='string'||!requestPattern.test(data.requestId)||data.revision!==undefined)bad();
  if(!text(data.title,180)||!data.title||!text(data.room,120)||!text(data.notes,1000,true))bad();
  const startAt=time(data.startAt),endAt=time(data.endAt);
  if(endAt<=startAt||endAt-startAt>86400000)bad();
  return {...data,startAt,endAt};
}
function createPersonalExamRepository(db,now=()=>new Date()){
  return (uid,action,data)=>db.runTransaction(async tx=>{
    if(!accountOpen((await tx.get(controlRef(db,uid))).data()))fail(403,'ACCOUNT_RESTRICTED','Account restricted.');
    const items=db.collection('users').doc(uid).collection('personal_exams');
    if(action==='list'){
      let query=items.where('startAt','>=',data.from).where('startAt','<',data.until).orderBy('startAt');
      if(data.cursor){
        const cursor=await tx.get(items.doc(data.cursor)),d=cursor.data();
        if(!d||d.ownerUid!==uid||millis(d.startAt)<+data.from||millis(d.startAt)>=+data.until)changed();
        query=query.startAfter(cursor);
      }
      const rows=(await tx.get(query.limit(101))).docs;
      return {uid,source:'personal',items:rows.slice(0,100).filter(d=>d.data().ownerUid===uid).map(d=>dto(d.id,d.data())),
        nextCursor:rows.length>100?rows[99].id:null};
    }
    const id=data.id??hash(uid+':'+data.requestId),ref=items.doc(id),prior=(await tx.get(ref)).data();
    if(data.id&&(!prior||prior.ownerUid!==uid||prior.revision!==data.revision))changed();
    if(action==='delete'){
      tx.delete(ref);return {uid,source:'personal',id,deleted:true};
    }
    const next={ownerUid:uid,title:data.title,room:data.room,notes:data.notes,startAt:data.startAt,endAt:data.endAt,
      revision:data.id?data.revision+1:1,updatedAt:now()};
    const fingerprint=hash(JSON.stringify({...next,updatedAt:undefined}));
    if(!data.id&&prior){
      if(prior.ownerUid!==uid||prior.fingerprint!==fingerprint)changed();
      return {uid,source:'personal',item:dto(id,prior)};
    }
    tx.set(ref,{...next,fingerprint});
    return {uid,source:'personal',item:dto(id,next)};
  });
}
module.exports={parsePersonalExam,createPersonalExamRepository};
