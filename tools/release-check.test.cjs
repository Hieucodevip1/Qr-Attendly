'use strict';
const assert = require('node:assert/strict');
const { test } = require('node:test');
const { issues } = require('./release-check.cjs');

const env = {
  QR_ANDROID_APPLICATION_ID: 'vn.examplefixture.attendance',
  QR_PRODUCTION_PROJECT_ID: 'qr-prod-example01',
  QR_API_BASE_URL: 'https://asia-southeast1-qr-prod-example01.cloudfunctions.net/qrApi',
  QR_ANDROID_RELEASE_STORE_FILE: '/fixture/key.jks',
  QR_ANDROID_RELEASE_STORE_PASSWORD: 'fixture',
  QR_ANDROID_RELEASE_KEY_ALIAS: 'fixture',
  QR_ANDROID_RELEASE_KEY_PASSWORD: 'fixture',
};
const googleServices = {
  project_info: { project_id: env.QR_PRODUCTION_PROJECT_ID },
  client: [{client_info: {android_client_info: {package_name: env.QR_ANDROID_APPLICATION_ID}}}],
};
const inputs = { exists: () => true, googleServices };
test('accepts coherent synthetic configuration', () => assert.deepEqual(issues(env, inputs), []));
test('fails closed with missing inputs', () => assert.ok(issues({}, {exists: () => false}).length >= 7));
test('rejects demo, placeholder ID and wrong endpoint', () => {
  for (const change of [
    {QR_PRODUCTION_PROJECT_ID: 'demo-qr-attendly'},
    {QR_ANDROID_APPLICATION_ID: 'com.example.qrattend'},
    {QR_API_BASE_URL: 'http://localhost'},
    {QR_ANDROID_RELEASE_STORE_FILE: 'relative.jks'},
    {QR_ANDROID_RELEASE_KEY_PASSWORD: ''},
  ]) assert.ok(issues({...env, ...change}, inputs).length > 0);
});
test('reserved legacy staging project cannot be released as production',()=>{
  const project='qr-attendly-695d7';
  assert(issues({...env,QR_PRODUCTION_PROJECT_ID:project,QR_API_BASE_URL:'https://asia-southeast1-'+project+'.cloudfunctions.net/qrApi'},
    {...inputs,googleServices:{...googleServices,project_info:{project_id:project}}}).length);
});
test('rejects missing key and FlutterFire files and wrong native Firebase project', () => {
  assert.ok(issues(env, {...inputs, exists: () => false}).length >= 2);
  assert.ok(issues(env, {...inputs, googleServices: {...googleServices, project_info: {project_id: 'wrong-project'}}}).length > 0);
});
