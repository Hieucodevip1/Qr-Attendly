'use strict';
const {createHash}=require('node:crypto');
const {TimetableError}=require('./timetable.cjs');
const {millis}=require('./attendance.cjs');
const timeoutMs=v=>v===undefined?5000:Number.isInteger(v)&&v>=3000&&v<=8000?v:null;
function parseEndpoint(c){
  if(typeof c.token!=='string'||c.token.length<24||c.token.length>4096||!/^[\x21-\x7e]+$/.test(c.token)||
    typeof c.url!=='string'||c.url.length>1000||timeoutMs(c.timeoutMs)===null)throw Error('Invalid endpoint.');
  const u=new URL(c.url);
  if(u.protocol!=='https:'||u.username||u.password||u.search||u.hash||u.port||
    !/^[a-z0-9-]+(?:\.[a-z0-9-]+)+$/i.test(u.hostname)||/^\d+(?:\.\d+)+$/.test(u.hostname)||
    /(?:^|\.)(localhost|local|internal|test|invalid)$/i.test(u.hostname))throw Error('Invalid endpoint.');
  return {url:u.href,token:c.token,...(c.timeoutMs===undefined?{}:{timeoutMs:c.timeoutMs})};
}
const unavailable=(resp)=>{
  const e=new TimetableError(503,'SCHOOL_API_UNAVAILABLE','School API unavailable.');
  if(resp&&(resp.status===429||resp.status===503))e.retryAfter=resp.headers.get('retry-after');
  return e;
};
const boundedRetry=(value,stamp)=>{
  if(typeof value!=='string'||!value)return 0;
  const ms=/^\d+$/.test(value)?Number(value)*1000:Date.parse(value)-stamp.getTime();
  return Number.isFinite(ms)?Math.max(0,Math.min(3600000,ms)):0;
};
function failurePolicy(id,old,stamp,retryAfter=null){
  const failures=Math.min(10,(old.failures||0)+1);
  // A stable per-tenant jitter reduces coordinated retries on scheduler ticks.
  const jitter=createHash('sha256').update(id+':'+failures).digest().readUInt16BE(0)%30000;
  const delay=Math.min(3600000,2**failures*60000+jitter);
  return {failures,circuitState:failures>=3?'open':'closed',
    retryAt:new Date(stamp.getTime()+Math.max(delay,boundedRetry(retryAfter,stamp)))};
}
const successPolicy=()=>({failures:0,circuitState:'closed',retryAt:null});
const cooling=(old,stamp)=>millis(old.retryAt)>stamp.getTime();
const probeState=old=>old.circuitState==='open'||old.circuitState==='half_open'?'half_open':'closed';
// No batch barrier: as soon as one connector finishes, its slot can serve the next.
async function mapSchools(configs,work,limit=4){
  const results=new Array(configs.length);let index=0;
  await Promise.all(Array.from({length:Math.min(limit,configs.length)},async()=>{
    while(index<configs.length){const i=index++;results[i]=await work(configs[i]);}
  }));
  return results;
}
async function readJson(resp,maxBytes,invalid){
  if(!resp.ok){await resp.body?.cancel().catch(()=>{});throw unavailable(resp);}
  if(!resp.body||!/^application\/json(?:\s*;|$)/i.test(resp.headers.get('content-type')||'')){
    await resp.body?.cancel().catch(()=>{});throw unavailable(resp);
  }
  const reader=resp.body.getReader(),chunks=[];let bytes=0;
  try{
    for(;;){const {done,value}=await reader.read();if(done)break;
      bytes+=value.byteLength;if(bytes>maxBytes){await reader.cancel();invalid();}chunks.push(Buffer.from(value));
    }
  }catch(e){if(e instanceof TimetableError)throw e;throw unavailable();}
  try{return JSON.parse(Buffer.concat(chunks).toString('utf8'));}catch(_){invalid();}
}
module.exports={timeoutMs,parseEndpoint,unavailable,failurePolicy,successPolicy,cooling,probeState,mapSchools,readJson};
