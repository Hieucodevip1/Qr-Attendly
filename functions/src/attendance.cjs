'use strict';
const {createHmac,randomBytes,timingSafeEqual}=require('node:crypto');
const SLOT_MS=20_000;
class AttendanceError extends Error {
  constructor(status,code,message){super(message);this.status=status;this.code=code;}
}
const fail=(status,code,message)=>{throw new AttendanceError(status,code,message);};
const invalid=()=>fail(400,'INVALID_ATTENDANCE','Invalid attendance request.');
const lessonPattern=/^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$/;
const sessionPattern=/^[a-f0-9]{32}$/;
const devicePattern=/^[a-f0-9]{64}$/;
const finite=(n,min,max)=>typeof n==='number'&&Number.isFinite(n)&&n>=min&&n<=max;
const integer=(n,min,max)=>Number.isInteger(n)&&n>=min&&n<=max;
function position(data, radius=50) {
  if(!finite(data.latitude,-90,90)||!finite(data.longitude,-180,180)||
    !finite(data.accuracy,0,100000)||typeof data.mocked!=='boolean')invalid();
  if(data.mocked)fail(400,'MOCKED_LOCATION','Mocked location is not accepted.');
  if(data.accuracy>Math.min(radius,50))fail(400,'LOW_ACCURACY','Location accuracy is too low. Try again.');
  return {latitude:data.latitude,longitude:data.longitude,accuracy:data.accuracy};
}
function readToken(qr) {
  if(typeof qr!=='string'||qr.length>120)invalid();
  const m=/^qra1\.([a-f0-9]{32})\.(\d{1,12})\.([a-f0-9]{64})$/.exec(qr);
  if(!m||!Number.isSafeInteger(Number(m[2])))invalid();
  return {sessionId:m[1],slot:Number(m[2]),signature:m[3]};
}
function parseAttendance(action,body) {
  if(!body||typeof body!=='object'||Array.isArray(body))invalid();
  const locationKeys=['latitude','longitude','accuracy','mocked'];
  const allowed={
    open:['lessonId','radius','durationMinutes','lateAfterMinutes','reason',...locationKeys],
    status:['lessonId'],close:['lessonId','sessionId'],
    'check-in':['qr','deviceId','lessonId',...locationKeys]
  }[action];
  if(!allowed||Object.keys(body).some(k=>!allowed.includes(k)))invalid();
  if(action==='check-in'){
    if(typeof body.deviceId!=='string'||!devicePattern.test(body.deviceId))invalid();
    if(body.lessonId!==undefined&&(typeof body.lessonId!=='string'||!lessonPattern.test(body.lessonId)))invalid();
    return {...position(body),deviceId:body.deviceId,token:readToken(body.qr),lessonId:body.lessonId};
  }
  if(typeof body.lessonId!=='string'||!lessonPattern.test(body.lessonId))invalid();
  if(action==='status')return {lessonId:body.lessonId};
  if(action==='close'){
    if(typeof body.sessionId!=='string'||!sessionPattern.test(body.sessionId))invalid();
    return {lessonId:body.lessonId,sessionId:body.sessionId};
  }
  const radius=body.radius??50,durationMinutes=body.durationMinutes??5,lateAfterMinutes=body.lateAfterMinutes??2;
  if(!integer(radius,20,150)||!integer(durationMinutes,1,10)||
    !integer(lateAfterMinutes,0,durationMinutes))invalid();
  const reason=body.reason??'';
  if(typeof reason!=='string'||reason.length>200||/[\x00-\x1f\x7f]/.test(reason))invalid();
  return {lessonId:body.lessonId,radius,durationMinutes,lateAfterMinutes,reason:reason.trim(),...position(body,radius)};
}
function millis(value) {
  if(value instanceof Date)return value.getTime();
  return value&&typeof value.toMillis==='function'?value.toMillis():NaN;
}
// Server-owned school policy. No arbitrary duration from the client.
function graceMinutes(policy) {
  return integer(policy?.postLessonGraceMinutes,0,60)?policy.postLessonGraceMinutes:30;
}
function attendanceBounds(lesson,grace=30) {
  const start=millis(lesson.startAt),end=millis(lesson.endAt);
  if(!Number.isFinite(start)||!Number.isFinite(end)||end<=start)
    fail(409,'LESSON_UNAVAILABLE','Lesson has invalid timing.');
  const minutes=integer(grace,0,60)?grace:30;
  return {opensAt:new Date(start-15*60_000).toISOString(),scheduledEndAt:new Date(end).toISOString(),
    extensionUntil:new Date(end+minutes*60_000).toISOString()};
}
function openWindow(lesson,now,grace,reason) {
  const bounds=attendanceBounds(lesson,grace);
  const opens=Date.parse(bounds.opensAt),end=Date.parse(bounds.scheduledEndAt),limit=Date.parse(bounds.extensionUntil);
  if(now<opens||now>=limit)
    fail(409,'OUTSIDE_LESSON_WINDOW','Attendance is outside the school opening window.');
  const supplemental=now>=end;
  if(supplemental&&(!reason||reason.length<3))
    fail(400,'EXTENSION_REASON_REQUIRED','Enter a reason for attendance after the scheduled end.');
  return {limit:supplemental?limit:end,kind:supplemental?'supplemental':'regular'};
}
function active(round,now) {
  return round?.state==='open'&&Number.isFinite(millis(round.expiresAt))&&millis(round.expiresAt)>now;
}
function signature(secret,schoolId,sessionId,slot) {
  return createHmac('sha256',secret).update('qra1|'+schoolId+'|'+sessionId+'|'+slot).digest('hex');
}
function roundView(schoolId,lessonId,id,round,now) {
  const base={schoolId,lessonId,serverNow:new Date(now).toISOString(),active:active(round,now)};
  if(!round||!id)return base;
  Object.assign(base,{sessionId:id,radius:round.radius,kind:round.kind==='supplemental'?'supplemental':'regular',openedAt:new Date(millis(round.openedAt)).toISOString(),
    lateAt:new Date(millis(round.lateAt)).toISOString(),expiresAt:new Date(millis(round.expiresAt)).toISOString()});
  if(base.active){
    const slot=Math.floor(now/SLOT_MS);
    base.qr='qra1.'+id+'.'+slot+'.'+signature(round.secret,schoolId,id,slot);
    base.qrExpiresAt=new Date(Math.min((slot+1)*SLOT_MS,millis(round.expiresAt))).toISOString();
  }
  return base;
}
function verifyQr(schoolId,round,token,now) {
  if(!active(round,now))fail(409,'SESSION_CLOSED','Attendance session is closed or expired.');
  if(token.slot!==Math.floor(now/SLOT_MS))fail(409,'QR_EXPIRED','Scan the current QR code.');
  const expected=signature(round.secret,schoolId,token.sessionId,token.slot);
  if(!timingSafeEqual(Buffer.from(expected,'hex'),Buffer.from(token.signature,'hex')))
    fail(400,'INVALID_QR','Invalid QR code.');
}
function distanceMeters(a,b) {
  const rad=x=>x*Math.PI/180;
  const dLat=rad(b.latitude-a.latitude), dLon=rad(b.longitude-a.longitude);
  const h=Math.sin(dLat/2)**2+Math.cos(rad(a.latitude))*Math.cos(rad(b.latitude))*Math.sin(dLon/2)**2;
  return 6371000*2*Math.asin(Math.sqrt(Math.min(1,Math.max(0,h))));
}
function verifyLocation(round,data) {
  if(data.accuracy>Math.min(round.radius,50))fail(400,'LOW_ACCURACY','Location accuracy is too low. Try again.');
  const distance=distanceMeters(round.center,data);
  if(!Number.isFinite(distance)||distance>round.radius)fail(403,'OUTSIDE_RADIUS','You are outside the attendance radius.');
  return Math.round(distance);
}
function newRound(lesson,uid,data,now,grace=30) {
  const {limit,kind}=openWindow(lesson,now,grace,data.reason);
  const expiresAt=Math.min(now+data.durationMinutes*60_000,limit);
  return {id:randomBytes(16).toString('hex'),record:{
    lessonId:data.lessonId,lecturerUid:uid,state:'open',kind,
    ...(kind==='supplemental'?{extensionReason:data.reason}:{}),secret:randomBytes(32).toString('hex'),
    center:{latitude:data.latitude,longitude:data.longitude,accuracy:data.accuracy},
    radius:data.radius,openedAt:new Date(now),expiresAt:new Date(expiresAt),
    lateAt:new Date(Math.min(now+data.lateAfterMinutes*60_000,expiresAt)),
  }};
}
function deviceKey(secret,deviceId) {return createHmac('sha256',secret).update('device|'+deviceId).digest('hex');}
function recordStatus(round,now){return now<=millis(round.lateAt)?'present':'late';}
module.exports={AttendanceError,parseAttendance,roundView,newRound,active,verifyQr,verifyLocation,
  deviceKey,recordStatus,distanceMeters,millis,graceMinutes,attendanceBounds};
