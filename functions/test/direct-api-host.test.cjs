'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {prefix,directMode,assertDirectEnvironment,loadApiBase,createDirectServer}=require('./helpers/direct-api-host.cjs');
const env={QR_LOAD_API_MODE:directMode,GCLOUD_PROJECT:'demo-qr-attendly',FIRESTORE_EMULATOR_HOST:'127.0.0.1:8188',FIREBASE_AUTH_EMULATOR_HOST:'localhost:9099'};
test('persistent host is explicitly opt-in and refuses wrong hosts, project and credentials',()=>{
  assert.equal(loadApiBase({}),'http://127.0.0.1:5001'+prefix);
  assert.equal(loadApiBase(env),'http://127.0.0.1:5051'+prefix);
  for(const override of [{QR_LOAD_API_MODE:undefined},{QR_LOAD_API_MODE:'other'},{GCLOUD_PROJECT:'production'},
    {FIRESTORE_EMULATOR_HOST:'firestore.googleapis.com:443'},{FIREBASE_AUTH_EMULATOR_HOST:'127.0.0.1:443'},
    {GOOGLE_CLOUD_PROJECT:'production'},{GOOGLE_APPLICATION_CREDENTIALS:'/prod.json'},{QR_PRIVATE_DEMO_DEFER:'1'}])
    assert.throws(()=>assertDirectEnvironment({...env,...override}),/synthetic local/);
});
test('local HTTP adapter preserves method, body, header, duplicate query validation and status',async()=>{
  const {server,snapshot}=createDirectServer(async(req,res)=>{
    assert.equal(req.path,'/v1/test');assert.equal(req.method,'POST');
    assert.equal(req.get('Authorization'),'Bearer synthetic-token');assert.deepEqual(req.query.q,['a','b']);
    assert.deepEqual(req.body,{synthetic:true});
    res.set('Retry-After','2').status(503).json({error:{code:'ANALYTICS_BUSY'}});
  });
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const base='http://127.0.0.1:'+server.address().port;
  try{
    const response=await fetch(base+prefix+'/v1/test?q=a&q=b',{method:'POST',headers:{authorization:'Bearer synthetic-token','content-type':'application/json'},body:'{"synthetic":true}'});
    assert.equal(response.status,503);assert.equal(response.headers.get('retry-after'),'2');
    assert.equal((await response.json()).error.code,'ANALYTICS_BUSY');
    assert.equal((await fetch(base+'/not-api')).status,404);
    assert.equal((await fetch(base+prefix+'/v1/test',{method:'POST',headers:{'content-type':'application/json'},body:'invalid'})).status,400);
    assert.equal((await fetch(base+prefix+'/v1/test',{method:'POST',headers:{'content-type':'application/json'},body:'x'.repeat(1048577)})).status,413);
    assert.equal(snapshot().completed,4);assert.equal(snapshot().active,0);
  }finally{server.closeAllConnections();await new Promise(resolve=>server.close(resolve));}
});
