'use strict';

const fs = require('node:fs');
const path = require('node:path');

function issues(env, { exists, googleServices }) {
  const problems = [];
  const id = env.QR_ANDROID_APPLICATION_ID || '';
  const project = env.QR_PRODUCTION_PROJECT_ID || '';
  if (!/^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$/.test(id) ||
      /^(com|org)\.example\./.test(id)) {
    problems.push('Choose a non-placeholder Android application ID.');
  }
  if (project === 'qr-attendly-695d7' || !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(project) ||
      project.split('-').some(x => ['demo', 'test', 'stg', 'staging', 'dev'].includes(x))) {
    problems.push('Choose an isolated production Firebase project ID.');
  }
  if (env.QR_API_BASE_URL !== `https://asia-southeast1-${project}.cloudfunctions.net/qrApi`) {
    problems.push('Set the matching HTTPS production API endpoint.');
  }
  const key = env.QR_ANDROID_RELEASE_STORE_FILE || '';
  if (!path.isAbsolute(key) || !exists(key)) {
    problems.push('Provide an existing absolute path to the release keystore.');
  }
  for (const k of ['QR_ANDROID_RELEASE_STORE_PASSWORD', 'QR_ANDROID_RELEASE_KEY_ALIAS',
    'QR_ANDROID_RELEASE_KEY_PASSWORD']) {
    if (!env[k]?.trim()) problems.push(`Missing ${k}.`);
  }
  if (!exists('lib/firebase_options.dart')) {
    problems.push('Generate the production FlutterFire configuration privately.');
  }
  if (googleServices?.project_info?.project_id !== project ||
      !Array.isArray(googleServices?.client) ||
      !googleServices.client.some(c => c?.client_info?.android_client_info?.package_name === id)) {
    problems.push('Android Firebase configuration does not match the production project and app ID.');
  }
  return problems;
}

if (require.main === module) {
  const root = path.resolve(__dirname, '..');
  let googleServices;
  try {
    googleServices = JSON.parse(fs.readFileSync(
      path.join(root, 'android/app/google-services.json'), 'utf8'));
  } catch (_) { /* reported by preflight; never print config or secrets */ }
  const problems = issues(process.env, {
    exists: p => { try { return fs.statSync(path.resolve(root, p)).isFile(); } catch (_) { return false; } },
    googleServices,
  });
  if (problems.length) {
    console.error('Production release preflight failed:\n- ' + problems.join('\n- '));
    process.exitCode = 1;
  } else {
    console.log('Production release configuration preflight passed. Device, security and deployment gates remain.');
  }
}

module.exports = { issues };
