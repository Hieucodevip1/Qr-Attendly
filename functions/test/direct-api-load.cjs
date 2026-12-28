'use strict';
// Start one loopback-only HTTP backend for the whole capacity run. Keep the
// load generator and API on separate Node processes; preserve exit/fault status.
const assert=require('node:assert/strict');
const {fork,spawn}=require('node:child_process');
const fs=require('node:fs'),path=require('node:path');
const {directMode,assertDirectEnvironment}=require('./helpers/direct-api-host.cjs');
const env={...process.env,QR_LOAD_API_MODE:directMode};
assertDirectEnvironment(env);
assert.equal(process.argv.length,3,'Choose capacity or scale.');
const driver={capacity:'multi-school-load-emulator.cjs',scale:'scale-ladder-emulator.cjs'}[process.argv[2]];
assert.ok(driver,'Unknown diagnostic mode.');
const runtimePath=process.argv[2]==='scale'?
  path.join(process.env.QR_SCALE_REPORT_DIR||'','api-runtime.json'):
  process.env.QR_MULTI_REPORT_PATH?process.env.QR_MULTI_REPORT_PATH+'.runtime.json':null;
assert.ok(runtimePath&&path.isAbsolute(runtimePath),'Explicit diagnostic report location required.');
let backend,load,stopping=false,stats;
function cleanup(){if(load&&!load.killed)load.kill('SIGTERM');if(backend&&!backend.killed)backend.kill('SIGTERM');}
process.on('SIGINT',()=>{cleanup();process.exit(130);});
process.on('SIGTERM',()=>{cleanup();process.exit(143);});
async function main(){
  backend=fork(path.join(__dirname,'direct-api-server.cjs'),[],{env,stdio:['ignore','inherit','inherit','ipc']});
  let exited=false;
  const exit=new Promise(resolve=>backend.once('exit',(code,signal)=>{exited=true;resolve({code,signal});}));
  backend.on('message',m=>{if(m?.type==='stats')stats=m.stats;});
  try{
    await new Promise((resolve,reject)=>{
      const timer=setTimeout(()=>reject(Error('Local backend readiness timeout.')),20000);
      backend.once('message',m=>{clearTimeout(timer);if(m?.type==='ready')resolve();else reject(Error('Unexpected readiness message.'));});
      backend.once('exit',()=>{clearTimeout(timer);reject(Error('Local backend exited before readiness.'));});
      backend.once('error',()=>{clearTimeout(timer);reject(Error('Local backend could not start.'));});
    });
    load=spawn(process.execPath,[path.join(__dirname,driver)],{env,stdio:'inherit'});
    const done=new Promise((resolve,reject)=>{load.once('exit',(code,signal)=>resolve({code,signal}));load.once('error',reject);});
    const result=await Promise.race([done.then(v=>({from:'load',...v})),exit.then(v=>({from:'backend',...v}))]);
    if(result.from==='backend'){load.kill('SIGTERM');throw Error('Diagnostic backend exited during load.');}
    stopping=true;
    if(!exited&&backend.connected)backend.send({type:'stop'});
    let timer;
    const stopped=await Promise.race([exit,new Promise(resolve=>{timer=setTimeout(()=>resolve(null),15000);})]);
    clearTimeout(timer);
    if(!stopped||stopped.code!==0||!stats)throw Error('Diagnostic backend did not shut down cleanly.');
    if(result.code!==0||result.signal)throw Error('Diagnostic load failed.');
  }finally{
    if(stats){
      fs.mkdirSync(path.dirname(runtimePath),{recursive:true});
      fs.writeFileSync(runtimePath,JSON.stringify(stats,null,2)+'\n',{mode:0o600});
      console.log('DIRECT_API_RUNTIME '+JSON.stringify(stats));
    }
    if(!exited)backend.kill('SIGTERM');
    if(!stopping&&load&&!load.killed)load.kill('SIGTERM');
  }
}
main().catch(e=>{console.error(String(e.message).slice(0,180));process.exitCode=1;});
