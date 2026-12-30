'use strict';
const assert = require('node:assert/strict');
const {test}=require('node:test');
const {backendIssues}=require('./production-preflight.cjs');
const {apiCors,productionOrigins}=require('../functions/src/production-config.cjs');
const config=require('../firebase.production.json');
const env={QR_PRODUCTION_PROJECT_ID:'qr-prod-fixture01',
  QR_API_BASE_URL:'https://asia-southeast1-qr-prod-fixture01.cloudfunctions.net/qrApi'};
test('only strict isolated backend configuration accepted',()=>{
  assert.deepEqual(backendIssues(env,config,()=>true),[]);
  assert.ok(backendIssues({QR_PRODUCTION_PROJECT_ID:'qr-attendly-695d7',QR_API_BASE_URL:'https://asia-southeast1-qr-attendly-695d7.cloudfunctions.net/qrApi'},config,()=>true).length);
  assert.ok(backendIssues({},config,()=>true).length);
  assert.ok(backendIssues({...env,FIRESTORE_EMULATOR_HOST:'localhost:8188'},config,()=>true).length);
  assert.ok(backendIssues({...env,QR_ACADEMIC_RISK_ENABLED:'1'},config,()=>true).length);
  assert.ok(backendIssues({...env,QR_PRIVATE_DEMO_DEFER:'1'},config,()=>true).length);
  assert.ok(backendIssues({...env,GCLOUD_PROJECT:'wrong'},config,()=>true).length);
  assert.ok(backendIssues(env,{...config,firestore:{rules:'firestore.rules'}},()=>true).length);
  assert.ok(backendIssues(env,config,()=>false).length);
});
test('production CORS is disabled unless explicit canonical HTTPS origins are supplied',()=>{
  assert.equal(apiCors(false,''),false);
  assert.deepEqual(productionOrigins('https://portal.school.edu.vn, https://app.school.edu.vn'),
    ['https://portal.school.edu.vn','https://app.school.edu.vn']);
  for(const v of ['*','http://localhost:3000','https://127.0.0.1','https://portal.school.edu.vn/path',
    'https://portal.school.edu.vn/','https://app.example.test','https://a@portal.school.edu.vn',
    'https://bad-.school.edu.vn']) {
    assert.throws(()=>productionOrigins(v));
    let warnings=0;
    assert.equal(apiCors(false,v,()=>warnings++),false);
    assert.equal(warnings,1);
  }
  assert.ok(apiCors(true,'')[0].test('http://localhost:8080'));
  assert.ok(!apiCors(true,'')[0].test('https://malicious.example.org'));
});
