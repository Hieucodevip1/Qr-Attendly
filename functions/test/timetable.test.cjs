'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {parseTable,parseIso,parseImport,weekWindow,header}=require('../src/timetable.cjs');
const {createApiHandler}=require('../src/api.cjs');
const row=['lesson-1','2026-2027','IT101','"Software, engineering"','B2','2026-12-28T09:00:00+07:00','2026-12-28T10:00:00+07:00','lecturer','student'];
const csv=header.join(',')+'\n'+row.join(',');
test('CSV and TSV preserve dates and quoted title',()=>{
  const [s]=parseTable('\uFEFF'+csv);
  assert.equal(s.title,'Software, engineering');
  assert.equal(s.startAt.toISOString(),'2026-12-28T02:00:00.000Z');
  assert.deepEqual(s.studentUids,['student']);
  assert.equal(parseTable(header.join('\t')+'\n'+row.join('\t')).length,1);
});
test('bad datetime, invalid member assignment, duplicate and conflicting room rejected',()=>{
  assert.equal(parseIso('2026-02-30T09:00:00+07:00'),null);
  assert.equal(parseIso('2026-12-28T09:00:00'),null);
  assert.throws(()=>parseTable(csv.replace(',student',',student|student')));
  assert.throws(()=>parseTable(csv+'\n'+row.join(',')));
  assert.throws(()=>parseTable(csv+'\n'+row.join(',').replace('lesson-1','lesson-2')),e=>e.status===409);
  assert.throws(()=>parseImport({timeZone:'Not/A_Zone',csv}));
});
test('maximum batch limits',()=>{
  const many=Array.from({length:21},(_,i)=>row.join(',').replace('lesson-1','s'+i));
  assert.throws(()=>parseTable(header.join(',')+'\n'+many.join('\n')),/1–20/);
});
test('school week boundaries include DST and local Monday',()=>{
  const w=weekWindow(new Date('2026-03-05T12:00:00Z'),'America/New_York',0);
  assert.equal(w.weekStart,'2026-03-02');
  assert.equal(w.from.toISOString(),'2026-03-02T05:00:00.000Z');
  assert.equal(w.to.toISOString(),'2026-03-09T04:00:00.000Z');
  const v=weekWindow(new Date('2026-12-27T20:00:00Z'),'Asia/Ho_Chi_Minh',0);
  assert.equal(v.weekStart,'2026-12-28');
});
test('admin routes: scoped permission, verified identity, preview before publish',async()=>{
  const writes=[];
  const handler=createApiHandler({verifyToken:async token=>({uid:token,email_verified:token!=='unverified'}),
    repository:{school:async()=>({status:'active'}),schoolAdmin:async(uid,id)=>uid==='admin'&&id==='school-a',
      roster:async schoolId=>({schoolId,members:[]}),
      applyTimetable:async(uid,schoolId,data,publish)=>{if(publish)writes.push(data);return {schoolId,published:publish};}}});
  async function req(uid,action,school='school-a',body={csv,timeZone:'Asia/Ho_Chi_Minh'}){
    const out={};
    await handler({method:action==='roster'?'GET':'POST',path:'/v1/schools/'+school+'/timetable/'+action,
      body,query:{},get:()=>uid?'Bearer '+uid:''},{set(){},status(n){out.status=n;return this;},json(data){out.body=data;}});
    return out;
  }
  assert.equal((await req('student','import')).status,403);
  assert.equal((await req('admin','import','school-b')).status,403);
  assert.equal((await req('unverified','roster')).status,403);
  assert.equal((await req('admin','roster')).status,200);
  assert.equal((await req('admin','preview')).body.published,false);
  assert.equal(writes.length,0);
  assert.equal((await req('admin','import')).body.published,true);
  assert.equal(writes.length,1);
  assert.equal((await req('admin','import','school-a',{csv:'bad',timeZone:'UTC'})).status,400);
  assert.equal(writes.length,1);
});