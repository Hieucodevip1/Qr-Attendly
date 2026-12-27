'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {monitorWorker,workerStatus,createOperationsRepository}=require('../src/operations.cjs');
const {createApiHandler}=require('../src/api.cjs');
const {plan,main}=require('../scripts/firestore-recovery.cjs');

function fixture(){
  const store=new Map(),unavailable=new Set();
  const get=path=>{
    if(unavailable.has(path))throw Error('private connection details');
    return {data:()=>store.get(path)};
  };
  const write=(path,data,opts)=>{
    if(unavailable.has(path))throw Error('private connection details');
    store.set(path,{...(opts?.merge?store.get(path):{}),...data});
  };
  const db={
    collection(name){return {
      doc(id){const path=name+'/'+id;return {path,get:async()=>get(path),set:async(data,opts)=>write(path,data,opts)};},
      where(key,op,value){return {limit(n){return {get:async()=>{
        if(unavailable.has(name))throw Error('query unavailable');
        return {docs:[...store.entries()].filter(([path,data])=>path.startsWith(name+'/')&&data[key]===value).slice(0,n)};
      }};}};},
    };},
    runTransaction:async fn=>fn({get:async ref=>get(ref.path),set:(ref,data,opts)=>write(ref.path,data,opts)}),
  };
  return {store,db,unavailable};
}
const start=new Date('2026-01-01T01:00:00.000Z'),now=()=>start;
const health=id=>'system_health/'+id;

test('monitored scheduled jobs report success, partial failures and stale runs without sensitive fields',async()=>{
  const {db,store}=fixture();
  const summary=r=>r;
  await monitorWorker(db,'lesson-reminders',async()=>({failed:0,truncated:false,private:'never persisted'}),{now,summarize:summary});
  assert.equal(store.get(health('lesson-reminders')).status,'healthy');
  assert.equal(store.get(health('lesson-reminders')).private,undefined);
  await monitorWorker(db,'lesson-reminders',async()=>({failed:2,truncated:true,rawError:'private'}),{now,summarize:summary});
  const data=store.get(health('lesson-reminders'));
  assert.equal(data.status,'degraded');
  assert.equal(data.failed,2);
  assert.equal(data.rawError,undefined);
  assert.equal(workerStatus('lesson-reminders',data,new Date(+start+9*60000)).status,'stale');
  assert.equal(workerStatus('lesson-reminders',data,start).lastSuccessAt,start.toISOString());
});

test('worker errors isolated; telemetry outages fail open without masking original result',async()=>{
  const {db,store,unavailable}=fixture();
  await assert.rejects(monitorWorker(db,'school-api-sync',async()=>{throw Error('private token');},{now}),/private token/);
  assert.equal(store.get(health('school-api-sync')).status,'error');
  assert.equal(JSON.stringify(store.get(health('school-api-sync'))).includes('private token'),false);
  assert.equal(await monitorWorker(db,'lesson-reminders',async()=>42,{now}),42);
  unavailable.add(health('account-deletion'));
  assert.equal(await monitorWorker(db,'account-deletion',async()=>17,{now}),17);
});

test('push monitoring ignores deduplicated events and does not report idle service as stale',async()=>{
  const {db,store}=fixture(),summary=r=>r;
  await monitorWorker(db,'notification-push',async()=>({attempted:0,failed:0}),{now,summarize:summary});
  assert.equal(store.has(health('notification-push')),false);
  await monitorWorker(db,'notification-push',async()=>({attempted:1,failed:1}),{now,summarize:summary});
  const data=store.get(health('notification-push'));
  assert.equal(data.status,'degraded');
  assert.equal(workerStatus('notification-push',data,new Date(+start+7*24*3600000)).status,'degraded');
});

test('older concurrent worker completion cannot overwrite newer run',async()=>{
  const {db,store}=fixture();
  let release,entered;
  const gate=new Promise(resolve=>release=resolve),started=new Promise(resolve=>entered=resolve);
  const old=monitorWorker(db,'account-deletion',async()=>{entered();await gate;return {failed:1};},{now,summarize:r=>r});
  await started;
  const later=()=>new Date(+start+60000);
  await monitorWorker(db,'account-deletion',async()=>({failed:0}),{now:later,summarize:r=>r});
  release();await old;
  assert.equal(store.get(health('account-deletion')).status,'healthy');
  assert.equal(store.get(health('account-deletion')).startedAt.getTime(),+start+60000);
});

test('status REST checks authenticated identity, blocks three non-platform roles and restricted admins',async()=>{
  const {db,store,unavailable}=fixture();
  store.set('admins/platform',{role:'platform_admin'});
  store.set('admins/rep',{role:'admin',schoolId:'school-a'});
  store.set('admins/blocked',{role:'platform_admin'});
  store.set('account_controls/blocked',{status:'suspended'});
  store.set(health('lesson-reminders'),{status:'healthy',startedAt:start,lastSuccessAt:start,private:'hidden'});
  for(let i=0;i<52;i++)store.set('account_deletion_jobs/job-'+i,{status:'queued',private:'hidden'});
  unavailable.add(health('school-api-sync'));
  store.set('school_api_sync/school-a',{status:'error',sourceSecret:'hidden'});
  const handler=createApiHandler({verifyToken:async token=>({uid:token,email_verified:token!=='unverified'}),repository:{
    accountState:async uid=>store.get('account_controls/'+uid),
    operationsStatus:createOperationsRepository(db,now),
  }});
  async function request(token,query={},method='GET'){
    const response={};
    await handler({path:'/v1/admin/operations/status',method,query,get:()=>token?'Bearer '+token:undefined},
      {set(){return this;},status(code){response.status=code;return this;},json(body){response.body=body;return this;}});
    return response;
  }
  assert.equal((await request()).status,401);
  for(const uid of ['student','lecturer','rep','blocked','unverified'])assert.equal((await request(uid)).status,403);
  assert.equal((await request('platform',{role:'admin'})).status,400);
  assert.equal((await request('platform',{},'POST')).status,405);
  const result=await request('platform');
  assert.equal(result.status,200);
  assert.equal(result.body.items.length,5);
  assert.equal(result.body.items.find(i=>i.id==='school-api-sync').status,'unknown');
  assert.deepEqual(result.body.deletionQueue,{count:50,truncated:true});
  assert.deepEqual(result.body.connectorErrors,{count:1,truncated:false});
  assert.equal(result.body.backupStatus,'operator-managed');
  assert.equal(JSON.stringify(result.body).includes('hidden'),false);
});

const env={QR_BACKUP_SOURCE_PROJECTS:'school-source',QR_BACKUP_BUCKETS:'school-test-backups',QR_RESTORE_TARGET_PROJECTS:'restore-school-drill,school-production,school-source'};
const base=['--source','school-source','--bucket','school-test-backups','--backup-id','2026-01-01-test'];
test('backup export is dry-run by default; explicit confirmation and project/bucket are required',()=>{
  const p=plan(['export',...base],env);
  assert.equal(p.execute,false);
  assert.deepEqual(p.command,['firestore','export','gs://school-test-backups/qr-attendly/school-source/2026-01-01-test','--project=school-source','--database=(default)']);
  assert.throws(()=>plan(['export',...base,'--execute'],env),/confirmation/);
  assert.throws(()=>plan(['export',...base],{}),/allowlisted/);
  assert.throws(()=>plan(['export',...base,'--source','other-source'],env),/duplicate/i);
  let called=0;
  assert.equal(main(['export',...base],env,()=>{called++;}),0);
  assert.equal(called,0);
  assert.equal(main(['export',...base,'--execute','--confirm',p.confirmation],env,(cmd,args,options)=>{
    called++;assert.equal(cmd,'gcloud');assert.equal(options.shell,false);assert.deepEqual(args,p.command);return {status:0};
  }),0);
  assert.equal(called,1);
});

test('recovery only plans a separate allowlisted isolated restore target and rejects path injection',()=>{
  assert.throws(()=>plan(['restore',...base,'--target','school-source','--ack-isolated'],env),/separate/);
  assert.throws(()=>plan(['restore',...base,'--target','school-production','--ack-isolated'],env),/separate/);
  assert.throws(()=>plan(['restore',...base,'--target','restore-school-drill'],env),/isolation/);
  const args=['restore',...base,'--target','restore-school-drill','--ack-isolated'];
  const p=plan(args,env);
  assert.equal(p.execute,false);
  assert.equal(p.command[1],'import');
  assert.equal(p.command[3],'--project=restore-school-drill');
  assert.throws(()=>plan([...args,'--execute','--confirm','wrong'],env),/confirmation/);
  assert.equal(plan([...args,'--execute','--confirm',p.confirmation],env).execute,true);
  assert.throws(()=>plan(['export',...base.slice(0,-1),'../x;foo'],env),/backup ID/i);
});
