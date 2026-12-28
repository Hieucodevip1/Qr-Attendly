'use strict';
// One persistent HTTP process, real Admin SDK, no Firebase Functions worker
// spawning and no trigger registration. Only the synthetic diagnostic may run.
const assert=require('node:assert/strict');
const {project,port,assertDirectEnvironment,createDirectServer}=require('./helpers/direct-api-host.cjs');
assertDirectEnvironment();
assert.ok(process.send,'Launch via the direct capacity harness only.');
const {initializeApp,getApps}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
if(!getApps().length)initializeApp({projectId:project});
assert.ok(getApps().every(app=>app.options.projectId===project));
const {createFirebaseApi}=require('../src/firebase-http.cjs');
const {server,snapshot}=createDirectServer(createFirebaseApi({local:true,
  env:{...process.env,FUNCTIONS_EMULATOR:'true'}}));
let closing=false;
async function stop(){
  if(closing)return;closing=true;
  const stats=snapshot();
  server.close(async()=>{
    try{await getFirestore().terminate();}catch(_){}
    if(process.connected)process.send({type:'stats',stats},()=>process.disconnect());
  });
  server.closeIdleConnections();
}
process.on('message',m=>{if(m?.type==='stop')stop();});
process.on('disconnect',()=>{stop();});
server.on('error',()=>{console.error('Local diagnostic HTTP server could not bind.');process.exit(1);});
server.listen(port,'127.0.0.1',()=>process.send({type:'ready'}));
