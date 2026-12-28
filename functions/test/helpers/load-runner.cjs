'use strict';
const assert=require('node:assert/strict');
const round=value=>Math.round(value*100)/100;
function loadConfig(env=process.env){
  const students=Number(env.QR_LOAD_STUDENTS??120);
  if(![30,60,120].includes(students))throw Error('QR_LOAD_STUDENTS must be 30, 60 or 120 (synthetic roster only).');
  const concurrency=Number(env.QR_LOAD_CONCURRENCY??24);
  if(!Number.isInteger(concurrency)||concurrency<1||concurrency>30)
    throw Error('QR_LOAD_CONCURRENCY must be an integer from 1 to 30.');
  return {students,concurrency};
}
// Drain bounded work even if one operation fails. No detached requests or
// unbounded Promise.all on a large roster; preserve the order of results.
async function boundedMap(items,limit,work){
  assert.ok(Number.isInteger(limit)&&limit>0);
  let next=0;
  const results=new Array(items.length);
  await Promise.all(Array.from({length:Math.min(items.length,limit)},async()=>{
    for(;;){
      const index=next++;
      if(index>=items.length)return;
      try{results[index]={status:'fulfilled',value:await work(items[index],index)};}
      catch(reason){results[index]={status:'rejected',reason};}
    }
  }));
  const failed=results.find(r=>r.status==='rejected');
  if(failed)throw failed.reason;
  return results.map(r=>r.value);
}
function percentile(sorted,p){
  return sorted.length?round(sorted[Math.max(0,Math.ceil(p*sorted.length)-1)]):null;
}
class LoadMeter{
  constructor(){this.rows=new Map();}
  record(label,elapsedMs,status){
    assert.ok(typeof label==='string'&&Number.isFinite(elapsedMs)&&elapsedMs>=0);
    const rows=this.rows.get(label)||[];
    rows.push({ms:elapsedMs,status:String(status)});
    this.rows.set(label,rows);
  }
  countsAtOrAbove(milliseconds){
    assert.ok(Number.isFinite(milliseconds)&&milliseconds>=0);
    return Object.fromEntries([...this.rows.entries()].map(([label,rows])=>[label,rows.filter(r=>r.ms>=milliseconds).length]));
  }
  summary(){
    return Object.fromEntries([...this.rows.entries()].map(([label,rows])=>{
      const sorted=rows.map(r=>r.ms).sort((a,b)=>a-b),statuses={};
      for(const row of rows)statuses[row.status]=(statuses[row.status]||0)+1;
      return [label,{requests:rows.length,statuses,p50Ms:percentile(sorted,0.5),p95Ms:percentile(sorted,0.95),p99Ms:percentile(sorted,0.99),
        maxMs:percentile(sorted,1)}];
    }));
  }
}
module.exports={loadConfig,boundedMap,LoadMeter};
