'use strict';
const {TimetableError,weekWindow}=require('./timetable.cjs');
const {millis}=require('./attendance.cjs');
const independentId=id=>typeof id==='string'&&/^self-[a-f0-9]{32}$/.test(id);
// The personal timetable demo models an entire fixed term while retaining
// the normal official-school roles. The ID is reserved by the local seed.
const personalDemoId=id=>['demo-personal-school','demo-k46-school'].includes(id);
const fixedTermId=id=>independentId(id)||personalDemoId(id);
const fixedTermScope=scope=>scope?.kind==='independent'||(scope?.kind==='personal_demo'&&typeof scope.demoSeedFingerprint==='string');
const scopeCollection=id=>independentId(id)?'independent_classes':'schools';
const scopeRef=(db,id)=>db.collection(scopeCollection(id)).doc(id);
const termArchived=(scope,instant)=>fixedTermScope(scope)&&
  (!Number.isFinite(millis(scope.termEndAt))||instant>=millis(scope.termEndAt));
const assertTermWritable=(scope,instant)=>{
  if(termArchived(scope,instant))throw new TimetableError(409,'TERM_ARCHIVED','This term is read-only.');
};
const zone='Asia/Ho_Chi_Minh',weekMs=7*86400000;
// Fixed-term scopes use zero-based academic weeks. Ordinary official
// school APIs retain their relative-week contract.
function validWeekOffset(value,id){
  return Number.isInteger(value)&&(fixedTermId(id)?value>=0&&value<24:Math.abs(value)<=12);
}
function scopeWeek(scope,instant,timeZone,offset){
  if(!fixedTermScope(scope))return weekWindow(instant,timeZone,offset??0);
  const from=millis(scope.termStartAt),weeks=scope.termWeeks;
  if(!Number.isFinite(from)||!Number.isInteger(weeks)||weeks<1||weeks>24)
    throw new TimetableError(409,'TERM_UNAVAILABLE','Class term is unavailable.');
  const current=Math.max(0,Math.min(weeks-1,Math.floor((instant.getTime()-from)/weekMs)));
  const selected=offset??current;
  if(!Number.isInteger(selected)||selected<0||selected>=weeks)
    throw new TimetableError(400,'INVALID_WEEK','Choose a week within this term.');
  return {...weekWindow(new Date(from),zone,selected),termWeek:selected,termWeeks:weeks,currentTermWeek:current,
    archived:termArchived(scope,instant.getTime())};
}
module.exports={independentId,personalDemoId,fixedTermId,fixedTermScope,scopeCollection,scopeRef,termArchived,assertTermWritable,validWeekOffset,scopeWeek,zone,weekMs};
