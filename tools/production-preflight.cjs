'use strict';
const fs = require('node:fs');
const path = require('node:path');
const {productionOrigins} = require('../functions/src/production-config.cjs');

function backendIssues(env, config, exists) {
  const errors = [];
  const project = env.QR_PRODUCTION_PROJECT_ID || '';
  if (project === 'qr-attendly-695d7' || !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(project) ||
      project.split('-').some(part => ['demo','test','dev','stg','staging'].includes(part))) {
    errors.push('Set a dedicated production project ID.');
  }
  if (env.QR_API_BASE_URL !== `https://asia-southeast1-${project}.cloudfunctions.net/qrApi`)
    errors.push('API endpoint does not match the production project.');
  if (['GCLOUD_PROJECT','GOOGLE_CLOUD_PROJECT','FIREBASE_PROJECT_ID'].some(k => env[k] && env[k] !== project))
    errors.push('Conflicting cloud project environment.');
  if (['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','FIREBASE_DATABASE_EMULATOR_HOST',
    'FIREBASE_STORAGE_EMULATOR_HOST','FUNCTIONS_EMULATOR_HOST'].some(k=>env[k]) ||
    env.FUNCTIONS_EMULATOR === 'true' || env.QR_PRIVATE_DEMO_DEFER === '1' || env.QR_PERF_TIMING === '1' ||
    ['QR_LOCAL_API_DEMO','QR_ANDROID_LOCAL_DEMO','QR_STAGING'].some(k=>env[k] && env[k] !== 'false'))
    errors.push('Emulator, staging or private demo flag configured.');
  if (env.QR_ACADEMIC_RISK_ENABLED && env.QR_ACADEMIC_RISK_ENABLED !== '0')
    errors.push('Keep the risk worker disabled for initial rollout; enable only after cost/behavior review.');
  try { productionOrigins(env.QR_PRODUCTION_WEB_ORIGINS); } catch (_) { errors.push('Invalid HTTPS web origin allowlist.'); }
  if (!config || config.emulators || config.hosting ||
      config.functions?.source !== 'functions' || config.functions?.codebase !== 'qr-api' ||
      config.functions?.runtime !== 'nodejs22' ||
      config.firestore?.rules !== 'firestore.account-v2.rules' ||
      config.firestore?.indexes !== 'firestore.indexes.json')
    errors.push('Production config must use the strict backend, rules and indexes, without demo hosting/emulators.');
  for (const f of ['functions/index.cjs','functions/package-lock.json','firestore.account-v2.rules','firestore.indexes.json']) {
    if (!exists(f)) errors.push('Missing required backend file: '+f);
  }
  return errors;
}

if (require.main === module) {
  const root = path.resolve(__dirname,'..');
  let config;
  try { config = JSON.parse(fs.readFileSync(path.join(root,'firebase.production.json'),'utf8')); }
  catch (_) { /* validation handles it */ }
  const errors = backendIssues(process.env,config,p=>fs.existsSync(path.join(root,p)));
  if (errors.length) {
    console.error('Production backend preflight failed:\n- '+errors.join('\n- '));
    process.exitCode = 1;
  } else {
    console.log('Local configuration checks passed. No cloud changes were made.');
    console.log('Still required: authorized project, provisioned Auth/Firestore, IAM, Secret Manager, budget, real device acceptance and explicit deployment approval.');
  }
}
module.exports = {backendIssues};
