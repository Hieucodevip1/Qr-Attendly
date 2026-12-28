'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const assert = require('node:assert/strict');
const {test} = require('node:test');
const {prepare, contents, packageId} = require('./device-demo.cjs');

function fixture(t) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'qr-device-'));
  t.after(() => fs.rmSync(root,{recursive:true,force:true}));
  return root;
}
test('creates only synthetic configuration and can be rerun', t => {
  const root=fixture(t);
  prepare(root,{}); prepare(root,{});
  for(const [p,s] of Object.entries(contents)) assert.equal(fs.readFileSync(path.join(root,p),'utf8'),s);
  assert.equal(JSON.parse(contents['android/app/src/debug/google-services.json']).client[0]
    .client_info.android_client_info.package_name, packageId);
});
test('rejects production configuration without writing anything', t => {
  const root=fixture(t);
  assert.throws(()=>prepare(root,{QR_PRODUCTION_PROJECT_ID:'qr-prod-fixture'}));
  assert.deepEqual(fs.readdirSync(root),[]);
  fs.mkdirSync(path.join(root,'lib'));fs.writeFileSync(path.join(root,'lib/firebase_options.dart'),'original');
  assert.throws(()=>prepare(root,{}));
  assert.equal(fs.readFileSync(path.join(root,'lib/firebase_options.dart'),'utf8'),'original');
  assert.equal(fs.existsSync(path.join(root,'android')),false);
});
test('rejects existing root and release Firebase files', t => {
  const root=fixture(t);
  for(const p of ['android/app/google-services.json','android/app/src/release/google-services.json']){
    const full=path.join(root,p);fs.mkdirSync(path.dirname(full),{recursive:true});fs.writeFileSync(full,'fixture');
    assert.throws(()=>prepare(root,{}));fs.rmSync(full);
  }
});
