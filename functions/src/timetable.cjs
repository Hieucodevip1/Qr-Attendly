'use strict';

class TimetableError extends Error {
  constructor(status, code, message) {
    super(message);
    this.status = status;
    this.code = code;
  }
}
const invalid = message => new TimetableError(400, 'INVALID_TIMETABLE', message);
const conflict = message => new TimetableError(409, 'TIMETABLE_CONFLICT', message);
const header = ['sessionId','semester','courseCode','title','room','startAt','endAt','lecturerUid','studentUids'];
// The original nine-column format remains valid. The extended template
// appends optional display metadata; explicit timestamps remain authoritative.
const extendedHeader = [...header,'academicYear','sectionCode','classCode','groupCode',
  'lecturerName','credits','periodStart','periodEnd','academicWeek'];
const metadataTextLimits={academicYear:30,sectionCode:80,classCode:80,groupCode:40,lecturerName:160};
const cleanText=(v,max)=>typeof v==='string'&&v.trim().length>0&&v.length<=max&&!/[\x00-\x1f\x7f]/.test(v);
const boundedInt=(v,max)=>Number.isInteger(v)&&v>=1&&v<=max;

function metadataDto(data) {
  const result={};
  for(const [key,max] of Object.entries(metadataTextLimits)){
    if(cleanText(data[key],max)) result[key]=data[key].trim();
  }
  if(typeof data.credits==='number'&&Number.isFinite(data.credits)&&data.credits>0&&data.credits<=60)
    result.credits=data.credits;
  if(boundedInt(data.periodStart,48)&&boundedInt(data.periodEnd,48)&&data.periodEnd>=data.periodStart){
    result.periodStart=data.periodStart; result.periodEnd=data.periodEnd;
  }
  if(boundedInt(data.academicWeek,60))result.academicWeek=data.academicWeek;
  return result;
}
function parseMetadata(row,n) {
  const keys=extendedHeader.slice(header.length);
  const fields=Object.fromEntries(keys.map((key,i)=>[key,row[header.length+i]||'']));
  const data={};
  for(const [key,max] of Object.entries(metadataTextLimits)){
    if(fields[key]){
      if(!cleanText(fields[key],max))throw invalid('Row '+n+': invalid '+key+'.');
      data[key]=fields[key];
    }
  }
  if(fields.credits){
    if(!/^\d{1,2}(?:\.\d{1,2})?$/.test(fields.credits)||+fields.credits<=0||+fields.credits>60)
      throw invalid('Row '+n+': invalid credits.');
    data.credits=+fields.credits;
  }
  for(const [key,max] of [['periodStart',48],['periodEnd',48],['academicWeek',60]]){
    if(fields[key]){
      if(!/^\d{1,2}$/.test(fields[key])||!boundedInt(+fields[key],max))throw invalid('Row '+n+': invalid '+key+'.');
      data[key]=+fields[key];
    }
  }
  if((data.periodStart==null)!==(data.periodEnd==null)||
      (data.periodStart!=null&&data.periodEnd<data.periodStart)){
    throw invalid('Row '+n+': specify a valid start and end period together.');
  }
  return data;
}
const idPattern = /^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$/;
const uidPattern = /^[a-zA-Z0-9_-]{1,128}$/;

function validTimeZone(value) {
  if (typeof value !== 'string' || !/^[A-Za-z][A-Za-z0-9_+\/-]{0,79}$/.test(value)) return false;
  try { new Intl.DateTimeFormat('en-US', {timeZone:value}).format(new Date()); return true; }
  catch (_) { return false; }
}

function parseIso(value) {
  if (typeof value !== 'string') return null;
  const m = /^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.\d{1,3})?(Z|[+-]\d\d:\d\d)$/.exec(value);
  if (!m) return null;
  const [,y,month,day,h,min,sec,offset] = m;
  if (+y < 2000 || +y > 2100 || +month < 1 || +month > 12 || +day < 1 ||
      +day > new Date(Date.UTC(+y,+month,0)).getUTCDate() || +h > 23 || +min > 59 || +sec > 59) return null;
  if (offset !== 'Z' && (+offset.slice(1,3)>14 || +offset.slice(4)>59 ||
      (+offset.slice(1,3)===14 && +offset.slice(4)!==0))) return null;
  const date = new Date(value);
  return Number.isFinite(date.getTime()) ? date : null;
}

// CSV exported by Excel and tab-separated clipboard data. Quoted commas and
// escaped double quotes are supported. No spreadsheet expressions are executed.
function parseDelimitedRows(raw) {
  if (typeof raw !== 'string' || Buffer.byteLength(raw,'utf8') > 128*1024) throw invalid('CSV must be at most 128 KiB.');
  const text = raw.replace(/^\uFEFF/,'').replace(/\r\n/g,'\n').replace(/\r/g,'\n');
  const delimiter = text.split('\n',1)[0].includes('\t') ? '\t' : ',';
  const rows=[]; let row=[], field='', quoted=false, afterQuote=false;
  function endField() { row.push(field.trim()); field=''; afterQuote=false; }
  function endRow() { endField(); if(row.some(x=>x.length)) rows.push(row); row=[]; }
  for(let i=0;i<text.length;i++){
    const c=text[i];
    if(quoted){
      if(c==='"'){if(text[i+1]==='"'){field+='"'; i++;}else{quoted=false; afterQuote=true;}}
      else field+=c;
    } else if(c===delimiter) endField();
    else if(c==='\n') endRow();
    else if(c==='"' && field.length===0 && !afterQuote) quoted=true;
    else if(afterQuote || c==='"') throw invalid('Invalid CSV quoting.');
    else field+=c;
  }
  if(quoted) throw invalid('Unclosed CSV quotation.');
  endRow();
  return rows;
}
function parseTable(raw) {
  const rows=parseDelimitedRows(raw);
  const selectedHeader=[header,extendedHeader].find(h=>rows.length&&rows[0].length===h.length&&rows[0].every((v,i)=>v===h[i]));
  if(!selectedHeader) {
    throw invalid('Incorrect CSV header. Use the supplied template.');
  }
  if(rows.length<2 || rows.length>21) throw invalid('Import 1–20 sessions at a time.');
  const ids=new Set(); let writes=1;
  const sessions=rows.slice(1).map((r,i)=>{
    const n=i+2;
    if(r.length!==selectedHeader.length) throw invalid('Row '+n+': incorrect number of columns.');
    const [sessionId,semester,courseCode,title,room,startRaw,endRaw,lecturerUid,students]=r;
    const studentUids=students.split('|').map(v=>v.trim());
    const startAt=parseIso(startRaw), endAt=parseIso(endRaw);
    const textOk=(v,max)=> v.length>0 && v.length<=max && !/[\x00-\x1f\x7f]/.test(v);
    if(!idPattern.test(sessionId)||ids.has(sessionId)||!textOk(semester,80)||!textOk(courseCode,80)||
      !textOk(title,180)||!textOk(room,120)||!startAt||!endAt||
      endAt<=startAt||endAt-startAt>12*3600000||!uidPattern.test(lecturerUid)||
      studentUids.length>120||studentUids.some(v=>!uidPattern.test(v))||
      new Set(studentUids).size!==studentUids.length||studentUids.includes(lecturerUid)){
      throw invalid('Row '+n+': invalid ID, date, assignment or duplicate value.');
    }
    ids.add(sessionId); writes+=2+studentUids.length;
    return {sessionId,semester,courseCode,title,room,startAt,endAt,lecturerUid,studentUids,
      ...(selectedHeader===extendedHeader?parseMetadata(r,n):{})};
  });
  if(writes>400) throw invalid('Too many assignments. Split the import into smaller batches.');
  assertNoConflicts(sessions, []);
  return sessions;
}

function overlaps(a,b) { return a.startAt < b.endAt && b.startAt < a.endAt; }
function collides(a,b) {
  if (!overlaps(a,b)) return false;
  if(a.room.trim().toLowerCase()===b.room.trim().toLowerCase()) return true;
  const people=new Set([a.lecturerUid,...a.studentUids]);
  return [b.lecturerUid,...b.studentUids].some(uid=>people.has(uid));
}
function assertNoConflicts(sessions,existing) {
  const known=[...existing];
  for(const s of sessions){
    if(known.some(v=>v.sessionId===s.sessionId)) throw conflict('Duplicate session ID: '+s.sessionId);
    if(known.some(v=>collides(s,v))) throw conflict('Overlapping room or participant for session: '+s.sessionId);
    known.push(s);
  }
}

function localDay(date, timeZone) {
  const parts = new Intl.DateTimeFormat('en-CA',{timeZone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(date);
  const get=type=>parts.find(p=>p.type===type).value;
  return get('year')+'-'+get('month')+'-'+get('day');
}
// Find the first UTC millisecond in a local calendar date. Unlike adding a
// fixed 7*24h, this also works for daylight-saving transitions.
function localBoundary(day, zone) {
  const center=Date.parse(day+'T00:00:00Z');
  let lo=center-36*3600000, hi=center+36*3600000;
  while(lo<hi){
    const mid=Math.floor((lo+hi)/2);
    if(localDay(new Date(mid),zone)<day)lo=mid+1;else hi=mid;
  }
  return new Date(lo);
}
function dayWindow(now,zone,requestedDay) {
  const day=requestedDay??localDay(now,zone);
  const tomorrow=new Date(day+'T00:00:00Z');
  tomorrow.setUTCDate(tomorrow.getUTCDate()+1);
  return {day,from:localBoundary(day,zone),to:localBoundary(tomorrow.toISOString().slice(0,10),zone)};
}
function weekWindow(now,zone,offset) {
  const day=new Date(localDay(now,zone)+'T00:00:00Z');
  day.setUTCDate(day.getUTCDate()-((day.getUTCDay()+6)%7)+7*offset);
  const weekStart=day.toISOString().slice(0,10);
  day.setUTCDate(day.getUTCDate()+7);
  const weekEnd=day.toISOString().slice(0,10);
  return {from:localBoundary(weekStart,zone),to:localBoundary(weekEnd,zone),weekStart,weekEnd};
}
function parseImport(body) {
  if(!body||typeof body!=='object'||Array.isArray(body)||
      Object.keys(body).some(k=>!['csv','timeZone'].includes(k))||!validTimeZone(body.timeZone)){
    throw invalid('A valid IANA time zone and CSV are required.');
  }
  return {timeZone:body.timeZone,sessions:parseTable(body.csv)};
}
module.exports={TimetableError,parseImport,parseTable,parseDelimitedRows,parseIso,assertNoConflicts,validTimeZone,weekWindow,dayWindow,header,extendedHeader,metadataDto};
