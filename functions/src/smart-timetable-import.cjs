'use strict';
const {assertAccountOpen}=require('./account-state.cjs');
const {assertLecturerAvailability,readScheduleLock,touchScheduleLock}=require('./teaching-schedule.cjs');
const {createHash}=require('node:crypto');
const {TimetableError,parseIso,parseDelimitedRows,weekWindow}=require('./timetable.cjs');
const {millis}=require('./attendance.cjs');
const {independentId,scopeRef,zone,weekMs,termArchived}=require('./class-scope.cjs');
const {classDto,grantFor,issueIndependentInvite}=require('./independent-classes.cjs');
const header=['schoolName','academicYear','semester','courseCode','sectionCode','title','termStart','termWeeks',
  'firstDate','startTime','endTime','room','repeats','interval'];
const hash=v=>createHash('sha256').update(v).digest('hex');
const fail=(status,code,message)=>{throw new TimetableError(status,code,message);};
const bad=message=>fail(400,'INVALID_SMART_IMPORT',message);
const clean=(v,max,min=1)=>typeof v==='string'&&v.length<=max&&v.trim().length>=min&&!/[\x00-\x1f\x7f]/.test(v);
const norm=v=>String(v??'').normalize('NFC').trim().replace(/\s+/g,' ').toLowerCase();
const keyOf=v=>JSON.stringify([norm(v.schoolName),norm(v.academicYear),norm(v.semester),norm(v.courseCode),norm(v.sectionCode)]);
const dateOnly=v=>typeof v==='string'&&/^20\d\d-\d\d-\d\d$/.test(v);
const timeOnly=v=>typeof v==='string'&&/^\d\d:\d\d$/.test(v);
const dateAt=(date,time)=>dateOnly(date)&&timeOnly(time)?parseIso(date+'T'+time+':00+07:00'):null;
const overlaps=(a,b)=>millis(a.startAt)<millis(b.endAt)&&millis(b.startAt)<millis(a.endAt);
const signature=l=>JSON.stringify([millis(l.startAt),millis(l.endAt),norm(l.room)]);
const idFor=(uid,key)=>'self-'+hash(uid+':import:'+key).slice(0,32);
const int=(v,lo,hi)=>/^\d{1,2}$/.test(v)&&Number(v)>=lo&&Number(v)<=hi?Number(v):null;
function parseSmartImport(action,body){
  if(!body||typeof body!=='object'||Array.isArray(body)||!['preview','publish'].includes(action)||
    Object.keys(body).some(k=>!['csv',...(action==='publish'?['previewHash']:[])].includes(k))||
    (action==='publish'&&(typeof body.previewHash!=='string'||!/^[a-f0-9]{64}$/.test(body.previewHash))))bad('Invalid import request.');
  const rows=parseDelimitedRows(body.csv);
  if(rows.length<2||rows.length>61||rows[0].length!==header.length||!header.every((h,i)=>rows[0][i]===h))
    bad('Use the supplied template: 1–60 timetable rows.');
  const groups=new Map(),all=[];
  for(const [i,row] of rows.slice(1).entries()){
    const n=i+2;
    if(row.length!==header.length)bad('Row '+n+': incorrect number of columns.');
    const [schoolName,academicYear,semester,courseCode,sectionCode,title,termDate,termCount,firstDate,startTime,endTime,room,count,step]=row;
    const termStartAt=dateAt(termDate,'00:00'),startAt=dateAt(firstDate,startTime),endAt=dateAt(firstDate,endTime),
      termWeeks=int(termCount,1,24),repeats=int(count,1,24),interval=int(step,1,2);
    if(!clean(schoolName,120,0)||!clean(title,180)||!clean(courseCode,80)||!clean(sectionCode,80)||!clean(room,120)||
      !/^20\d\d-20\d\d$/.test(academicYear)||Number(academicYear.slice(5))!==Number(academicYear.slice(0,4))+1||
      !['1','2','3'].includes(semester)||!termStartAt||!termWeeks||!startAt||!endAt||!repeats||!interval||
      weekWindow(termStartAt,zone,0).from.getTime()!==termStartAt.getTime()||
      endAt<=startAt||endAt-startAt>12*3600000)bad('Row '+n+': invalid term, date, time, code or recurrence.');
    const termEndAt=new Date(termStartAt.getTime()+termWeeks*weekMs);
    if(startAt<termStartAt||endAt.getTime()+(repeats-1)*interval*weekMs>termEndAt.getTime())
      bad('Row '+n+': recurrence is outside the declared term.');
    const meta={schoolName,academicYear,semester,courseCode,sectionCode,title,termStartAt,termEndAt,termWeeks};
    const key=keyOf(meta);
    if(!groups.has(key))groups.set(key,{...meta,key,lessons:[]});
    const g=groups.get(key);
    if(g.termStartAt.getTime()!==termStartAt.getTime()||g.termWeeks!==termWeeks||norm(g.title)!==norm(title))
      bad('Row '+n+': same class has conflicting title or term dates.');
    for(let r=0;r<repeats;r++){
      const start=new Date(startAt.getTime()+r*interval*weekMs),end=new Date(endAt.getTime()+r*interval*weekMs);
      const lesson={title:g.title,courseCode:g.courseCode,sectionCode:g.sectionCode,academicYear,semester,
        academicWeek:Math.floor((start-termStartAt)/weekMs)+1,room,startAt:start,endAt:end,status:'scheduled'};
      if(all.some(other=>overlaps(other,lesson)))bad('Row '+n+': duplicate or overlapping teaching time.');
      g.lessons.push(lesson);all.push(lesson);
      if(all.length>180||groups.size>10||g.lessons.length>150)bad('Maximum 10 classes and 180 lessons per import.');
    }
  }
  const classes=[...groups.values()].sort((a,b)=>a.key.localeCompare(b.key));
  for(const g of classes)g.lessons.sort((a,b)=>a.startAt-b.startAt);
  const inputHash=hash(JSON.stringify(classes));
  return {classes,inputHash,previewHash:body.previewHash};
}
function createSmartTimetableRepository(db,now=()=>new Date()){
  const member=(uid,id,role)=>db.collection('users').doc(uid).collection('memberships').doc(role+'__'+id);
  const projection=(scope,uid,role,id)=>scope.collection('schedule_views').doc(uid).collection('roles').doc(role).collection('sessions').doc(id);
  return async(uid,action,data)=>{
    const stamp=now();
    return db.runTransaction(async tx=>{
      await assertAccountOpen(tx,db,uid);
      const publish=action==='publish';
      const receipt=publish?db.collection('independent_import_receipts').doc(hash(uid+':'+data.previewHash)):null;
      if(receipt){
        const prior=(await tx.get(receipt)).data();
        if(prior){
          if(prior.uid!==uid||prior.inputHash!==data.inputHash)fail(409,'PREVIEW_CHANGED','The import contents changed.');
          return prior.result;
        }
      }
      const usage=db.collection('independent_usage').doc(uid),old=(await tx.get(usage)).data()||{};
      const date=stamp.toISOString().slice(0,10),count=old.date===date?old.count:0;
      const grants=(await tx.get(db.collection('users').doc(uid).collection('memberships').where('role','==','lecturer').limit(201))).docs;
      if(grants.length>200)fail(409,'SMART_IMPORT_LIMIT','Too many teaching scopes to validate safely.');
      const own=grants.filter(d=>{const v=d.data();return v.status==='active'&&v.kind==='independent'&&independentId(v.schoolId)&&d.id==='lecturer__'+v.schoolId;});
      const start=Math.min(...data.classes.map(g=>millis(g.termStartAt))),end=Math.max(...data.classes.map(g=>millis(g.termEndAt)));
      const candidates=own.filter(d=>{
        const g=d.data(),a=Date.parse(g.termStartAt),b=Date.parse(g.termEndAt);
        return !Number.isFinite(a)||!Number.isFinite(b)||(a<end&&b>start)||data.classes.some(x=>keyOf(g)===x.key);
      });
      if(candidates.length>60)fail(409,'SMART_IMPORT_LIMIT','Too many overlapping teaching scopes. Narrow the term range.');
      const byKey=new Map(),known=[];let readCount=0;
      // Authoritative roots and their canonical occurrences, not client-supplied rosters.
      for(const d of candidates){
        const id=d.data().schoolId,scope=scopeRef(db,id),s=(await tx.get(scope)).data();
        if(!s||s.ownerUid!==uid||s.kind!=='independent'||s.status!=='active')fail(409,'CLASS_UNAVAILABLE','A teaching scope is unavailable.');
        const key=keyOf(s);
        if(!byKey.has(key))byKey.set(key,[]);
        const docs=(await tx.get(scope.collection('timetable_sessions').orderBy('startAt').limit(151))).docs;
        if(docs.length>150||(readCount+=docs.length)>2400)fail(409,'SMART_IMPORT_LIMIT','Too many existing lessons. Narrow the import.');
        const lessons=docs.map(doc=>{
          const l=doc.data();
          if(l.schoolId!==id||l.lecturerUid!==uid||!Number.isFinite(millis(l.startAt))||millis(l.endAt)<=millis(l.startAt)||!Number.isFinite(millis(l.endAt)))
            fail(409,'CLASS_UNAVAILABLE','Existing lesson requires review.');
          return {id:doc.id,...l};
        });
        byKey.get(key).push({id,scope,record:s,lessons});
        known.push(...lessons.filter(l=>l.status!=='cancelled'));
      }
      let writes=3,newClasses=0,additions=0,skipped=0,pastSkipped=0;
      const plans=[];
      for(const g of data.classes){
        const matches=byKey.get(g.key)||[];
        if(matches.length>1)fail(409,'DUPLICATE_CLASS','Multiple classes already match '+g.sectionCode+'. Review them before importing.');
        const existing=matches[0],id=existing?.id??idFor(uid,g.key),scope=existing?.scope??scopeRef(db,id);
        if(!existing&&(await tx.get(scope)).exists)fail(409,'CLASS_UNAVAILABLE','A matching class is unavailable.');
        const record=existing?.record??{kind:'independent',status:'active',ownerUid:uid,name:g.title,title:g.title,schoolName:g.schoolName,
          courseCode:g.courseCode,sectionCode:g.sectionCode,academicYear:g.academicYear,semester:g.semester,termStartAt:g.termStartAt,
          termEndAt:g.termEndAt,termWeeks:g.termWeeks,studentCount:0,studentUids:[],createdAt:stamp};
        if(existing&&(norm(record.title)!==norm(g.title)||millis(record.termStartAt)!==millis(g.termStartAt)||record.termWeeks!==g.termWeeks))
          fail(409,'TERM_MISMATCH','Existing class '+g.sectionCode+' has a different title or term. Use its saved term dates.');
        const roster=record.studentUids;
        if(!Array.isArray(roster)||roster.length!==record.studentCount||roster.length>120||
          new Set(roster).size!==roster.length||roster.some(v=>typeof v!=='string'||!v||v===uid))
          fail(409,'CLASS_UNAVAILABLE','Existing class roster requires review.');
        const seen=new Set((existing?.lessons??[]).map(signature));
        const past=g.lessons.filter(l=>!seen.has(signature(l))&&l.startAt<=stamp);
        const newLessons=g.lessons.filter(l=>!seen.has(signature(l))&&l.startAt>stamp);
        const already=g.lessons.length-newLessons.length-past.length;
        if(millis(g.termStartAt)>stamp.getTime()+365*86400000||
          (newLessons.length&&termArchived(record,stamp.getTime())))
          fail(400,'INVALID_CLASS_TIME','Only new future lessons in an active term can be imported: '+g.sectionCode);
        if((existing?.lessons.length??0)+newLessons.length>150)fail(409,'SMART_IMPORT_LIMIT','Class would exceed 150 occurrences.');
        for(const l of newLessons)if(known.some(oldLesson=>overlaps(l,oldLesson)))
          fail(409,'TIMETABLE_CONFLICT','A new lesson overlaps your existing independent timetable: '+g.sectionCode);
        if(!existing&&newLessons.length){newClasses++;writes+=5;}else if(existing&&newLessons.length)writes++;
        writes+=newLessons.length*(2+roster.length);additions+=newLessons.length;skipped+=already;pastSkipped+=past.length;
        plans.push({id,scope,record,existing:!!existing,roster,newLessons,already,
          // Preview the complete proposed dates, including already imported occurrences.
          dto:{classId:id,title:record.title,schoolName:record.schoolName,courseCode:record.courseCode,sectionCode:record.sectionCode,
            academicYear:record.academicYear,semester:record.semester,termWeeks:record.termWeeks,
            termStartAt:new Date(millis(record.termStartAt)).toISOString(),termEndAt:new Date(millis(record.termEndAt)).toISOString(),
            studentCount:record.studentCount,action:!existing?(newLessons.length?'create':'skip-past'):newLessons.length?'append':'unchanged',
            newCount:newLessons.length,existingCount:already,pastCount:past.length,lessons:g.lessons.map(l=>({startAt:l.startAt.toISOString(),endAt:l.endAt.toISOString(),
              academicWeek:l.academicWeek,room:l.room,existing:seen.has(signature(l)),pastSkipped:!seen.has(signature(l))&&l.startAt<=stamp}))}});
      }
      if(!Number.isInteger(count)||count+newClasses>10)fail(429,'CLASS_LIMIT','Daily class creation limit reached.');
      if(writes>400)fail(409,'SMART_IMPORT_LIMIT','Too many roster projections for one transaction. Split into smaller imports.');
      const lock=await readScheduleLock(tx,db,uid);
      await assertLecturerAvailability(tx,db,uid,plans.flatMap(p=>p.newLessons));
      const previewHash=hash(JSON.stringify([uid,data.inputHash,plans.map(p=>[p.dto,p.roster])]));
      const result={published:publish,previewHash,newClasses,additions,skipped,pastSkipped,classes:plans.map(p=>p.dto)};
      if(!publish)return result;
      if(data.previewHash!==previewHash)fail(409,'PREVIEW_CHANGED','Timetable or roster changed. Preview again.');
      // All reads/validation above; one atomic transaction, no partial import.
      for(const p of plans){
        const {scope,id,record,roster,newLessons}=p;
        if(!newLessons.length)continue;
        if(!p.existing){
          tx.create(scope,record);
          tx.create(member(uid,id,'lecturer'),grantFor(id,record,'lecturer',stamp));
          tx.create(scope.collection('api_config').doc('schedule'),{mode:'manual',timeZone:zone,lastImportedAt:stamp});
          issueIndependentInvite(tx,db,scope,stamp,millis(record.termEndAt));
        }else if(newLessons.length)tx.set(scope.collection('api_config').doc('schedule'),{lastChangedAt:stamp},{merge:true});
        for(const lesson of newLessons){
          const lessonId='import-'+hash(signature(lesson)).slice(0,32);
          tx.create(scope.collection('timetable_sessions').doc(lessonId),{...lesson,schoolId:id,lecturerUid:uid,studentUids:roster,source:'manual'});
          tx.create(projection(scope,uid,'lecturer',lessonId),lesson);
          for(const student of roster)tx.create(projection(scope,student,'student',lessonId),lesson);
        }
      }
      if(additions)touchScheduleLock(tx,lock,stamp);
      tx.set(usage,{date,count:count+newClasses});
      tx.create(receipt,{uid,inputHash:data.inputHash,result,createdAt:stamp});
      return result;
    });
  };
}
module.exports={header,parseSmartImport,createSmartTimetableRepository,keyOf,overlaps};
