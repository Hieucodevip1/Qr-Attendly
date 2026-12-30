'use strict';
const {TimetableError,parseIso,weekWindow}=require('./timetable.cjs');
const {millis}=require('./attendance.cjs');
const {scopeRef,independentId,zone,termArchived,weekMs}=require('./class-scope.cjs');
const {loadHeldWeek}=require('./timetable-conflicts.cjs');
const fail=(status,code,message)=>{throw new TimetableError(status,code,message);};
const validId=id=>typeof id==='string'&&/^[a-z0-9][a-z0-9-]{0,39}$/.test(id);
const memberships=(db,uid)=>db.collection('users').doc(uid).collection('memberships');
const validGrant=(d,v)=>v?.role==='lecturer'&&v.status==='active'&&validId(v.schoolId)&&d.id==='lecturer__'+v.schoolId&&
  (independentId(v.schoolId)?v.kind==='independent':v.kind!=='independent');
const overlap=(a,b)=>millis(a.startAt)<millis(b.endAt)&&millis(b.startAt)<millis(a.endAt);
const label=v=>typeof v==='string'?v.slice(0,180):'';
const failClosed=()=>fail(409,'TEACHING_SCOPE_UNAVAILABLE','Unable to verify all teaching schedules. Try again or shorten the date range.');
function parseTeachingWeek(query){
  if(!query||typeof query!=='object'||Object.keys(query).some(k=>k!=='weekStart'))fail(400,'INVALID_WEEK','Choose a Monday.');
  if(query.weekStart===undefined)return null;
  const v=query.weekStart,d=typeof v==='string'&&/^20\d\d-\d\d-\d\d$/.test(v)?parseIso(v+'T00:00:00+07:00'):null;
  if(!d||weekWindow(d,zone,0).from.getTime()!==d.getTime())fail(400,'INVALID_WEEK','Choose a Monday.');
  return d;
}
async function listGrants(reader,db,uid){
  const docs=(await reader.get(memberships(db,uid).where('role','==','lecturer').limit(201))).docs;
  return {truncated:docs.length>200,docs:docs.slice(0,200).filter(d=>validGrant(d,d.data()))};
}
async function readScope(tx,db,uid,id,from,to,limit=501){
  const scope=scopeRef(db,id);
  const [grant,root]=await tx.getAll(memberships(db,uid).doc('lecturer__'+id),scope);
  const g=grant.data(),s=root.data();
  if(!validGrant(grant,g))return null;
  if(!s||(s.status!=null&&s.status!=='active')||
    (independentId(id)&&(s.kind!=='independent'||s.ownerUid!==uid)))failClosed();
  // Bounded per-identity projections, then check canonical ownership and dates.
  const views=(await tx.get(scope.collection('schedule_views').doc(uid).collection('roles').doc('lecturer').collection('sessions')
    .where('startAt','>=',new Date(from.getTime()-12*3600000)).where('startAt','<',to).orderBy('startAt').limit(limit))).docs;
  if(views.length>=limit)failClosed();
  const records=views.length?await tx.getAll(...views.map(v=>scope.collection('timetable_sessions').doc(v.id))):[];
  const rows=[];
  for(const d of records){
    const l=d.data(),a=millis(l?.startAt),b=millis(l?.endAt);
    if(!l||l.schoolId!==id||l.lecturerUid!==uid||!Number.isFinite(a)||!Number.isFinite(b)||b<=a)failClosed();
    if(a<to.getTime()&&b>from.getTime())rows.push({id:d.id,data:l});
  }
  return {id,root:s,rows};
}
async function readScheduleLock(tx,db,uid){
  const ref=db.collection('lecturer_schedule_locks').doc(uid);
  await tx.get(ref);return ref;
}
const touchScheduleLock=(tx,ref,stamp)=>tx.set(ref,{lastChangedAt:stamp},{merge:true});
async function assertLecturerAvailability(tx,db,uid,candidates,{excludeScopeId}={}){
  if(!candidates.length)return;
  const from=new Date(Math.min(...candidates.map(c=>millis(c.startAt)))),to=new Date(Math.max(...candidates.map(c=>millis(c.endAt))));
  const grants=await listGrants(tx,db,uid);
  if(grants.truncated)failClosed();
  let total=0;
  for(const d of grants.docs){
    const id=d.data().schoolId;if(id===excludeScopeId)continue;
    const s=await readScope(tx,db,uid,id,from,to);
    if(!s)continue;
    if((total+=s.rows.length)>2400)failClosed();
    for(const {data:l} of s.rows)if(l.status!=='cancelled'&&candidates.some(c=>overlap(l,c)))
      fail(409,'TEACHING_CONFLICT','The lecturer has another overlapping teaching lesson. Choose another time.');
  }
}
function createTeachingScheduleRepository(db,now,sessionDto,{reviewDemo=false,reviewStage=false}={}){
  return async(uid,weekStart)=>{
    const from=weekStart??weekWindow(now(),zone,0).from,to=new Date(from.getTime()+weekMs);
    const grants=await listGrants({get:r=>r.get()},db,uid);
    const rows=[],reviewItems=[],schools=new Map();let unavailableCount=0;
    // Isolate errors per scope. Limit concurrency and total returned data.
    for(let i=0;i<grants.docs.length;i+=8){
      const results=await Promise.all(grants.docs.slice(i,i+8).map(async d=>{
        try{return await db.runTransaction(tx=>readScope(tx,db,uid,d.data().schoolId,from,to,151));}
        catch(_){unavailableCount++;return null;}
      }));
      for(const s of results){
        if(!s)continue;
        const independent=independentId(s.id),name=label(independent?s.root.schoolName:s.root.name);
        const schoolKey=independent?'independent:'+name.normalize('NFC').trim().replace(/\s+/g,' ').toLowerCase():'school:'+s.id;
        const school={key:schoolKey,name,kind:independent?'independent':'official'};
        if(!schools.has(schoolKey))schools.set(schoolKey,school);
        if(reviewDemo&&s.id==='demo-k46-school'){
          try{
            const held=await loadHeldWeek(db,uid,s.id,'lecturer',from,to,{enabled:true,limit:50,staging:reviewStage});
            if(held.truncated||held.unavailable)unavailableCount++;
            for(const {id,data} of held.rows){
              const dto=sessionDto(id,data);
              if(!dto){unavailableCount++;continue;}
              reviewItems.push({...dto,status:'pending_review',reason:'TIMETABLE_CONFLICT',scopeId:s.id,
                schoolKey,schoolName:name,scopeKind:school.kind,archived:termArchived(s.root,now().getTime()),conflict:true});
            }
          }catch(_){unavailableCount++;}
        }
        for(const {id,data} of s.rows){
          const dto=sessionDto(id,data);
          if(!dto){unavailableCount++;continue;}
          if(rows.length>=1000){unavailableCount++;break;}
          rows.push({...dto,scopeId:s.id,schoolKey,schoolName:name,scopeKind:school.kind,
            archived:termArchived(s.root,now().getTime()),conflict:false});
        }
      }
    }
    rows.sort((a,b)=>a.startAt.localeCompare(b.startAt)||a.scopeId.localeCompare(b.scopeId)||a.id.localeCompare(b.id));
    const display=[...rows,...reviewItems].sort((a,b)=>a.startAt.localeCompare(b.startAt)||a.scopeId.localeCompare(b.scopeId)||a.id.localeCompare(b.id));
    for(let i=0;i<display.length;i++){
      const a=display[i];
      if(a.status==='cancelled')continue;
      for(let j=i+1;j<display.length&&display[j].startAt<a.endAt;j++){
        const b=display[j];if(b.status==='cancelled')continue;
        a.conflict=b.conflict=true;
        for(const [x,y] of [[a,b],[b,a]]){
          const titles=x.conflictTitles??=[];
          if(titles.length<12&&!titles.includes(y.title))titles.push(y.title);
        }
      }
    }
    return {weekStart:from.toISOString(),weekEnd:to.toISOString(),timeZone:zone,schools:[...schools.values()],items:rows,
      ...(reviewItems.length?{reviewItems}:{}),
      conflictCount:display.filter(r=>r.conflict).length,partial:grants.truncated||unavailableCount>0,unavailableCount};
  };
}
module.exports={parseTeachingWeek,createTeachingScheduleRepository,assertLecturerAvailability,readScheduleLock,touchScheduleLock};
