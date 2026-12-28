'use strict';
const fs = require('node:fs');
const path = require('node:path');

const packageId = 'com.example.qrattend.devtest';
const stub = `import 'package:firebase_core/firebase_core.dart';

// CI only: never use production Firebase credentials.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform =>
      throw UnsupportedError('Production Firebase configuration is not available in CI.');
}
`;
const firebase = {
  project_info: {project_number: '123456789012', project_id: 'demo-qr-attendly',
    storage_bucket: 'demo-qr-attendly.invalid'},
  client: [{client_info: {mobilesdk_app_id: '1:123456789012:android:abcdef1234567890',
    android_client_info: {package_name: packageId}},
    api_key: [{current_key: 'AIzaSySyntheticOnlyNotARealFirebaseKey'}]}],
  configuration_version: '1',
};
const nativePath = 'android/app/src/debug/google-services.json';
const dartPath = 'lib/firebase_options.dart';
const contents = {[nativePath]: JSON.stringify(firebase, null, 2) + '\n', [dartPath]: stub};

function prepare(root, env = process.env) {
  // No changes until every prospective path/configuration is validated. Use a
  // fresh worktree or CI checkout, never replace an existing real config.
  for (const key of ['QR_ANDROID_APPLICATION_ID','QR_PRODUCTION_PROJECT_ID','QR_API_BASE_URL']) {
    if (env[key]) throw Error('Remove production environment configuration before device demo.');
  }
  for (const name of ['android/app/google-services.json','android/app/src/release/google-services.json']) {
    if (fs.existsSync(path.join(root, name))) throw Error('Use a separate checkout without real Android Firebase configuration.');
  }
  for (const [name, expected] of Object.entries(contents)) {
    const target = path.join(root, name);
    if (fs.existsSync(target) && fs.readFileSync(target,'utf8').replace(/\r\n/g,'\n') !== expected)
      throw Error('Existing Firebase configuration differs. Use a separate checkout; no files changed.');
  }
  for (const [name, expected] of Object.entries(contents)) {
    const target = path.join(root, name);
    fs.mkdirSync(path.dirname(target), {recursive:true});
    if (!fs.existsSync(target)) fs.writeFileSync(target, expected, {flag:'wx'});
  }
}

if (require.main === module) {
  try {
    prepare(path.resolve(__dirname, '..'));
    console.log('Synthetic USB debug configuration ready. No deploy or school credentials.');
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
module.exports = {prepare, contents, packageId};
