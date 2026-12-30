'use strict';
// No implicit project selection or production deployment. The default command
// is an offline plan. All cloud actions require an exact stage project.
const fs = require('node:fs');
const path = require('node:path');
const {spawnSync} = require('node:child_process');
const {projectId, apiBase, hostingOrigins, stagingRules} = require('../functions/src/staging-policy.cjs');
const root = path.resolve(__dirname, '..');
const cliVersion = '14.27.0';
const disabledWorker = '// STAGING: Firebase Messaging intentionally disabled.\n';
const placeholder = `import 'package:firebase_core/firebase_core.dart';
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform =>
      throw UnsupportedError('Production configuration excluded from staging.');
}
`;
function assertWebConfig(id, app, config) {
  projectId(id);
  if (!config || config.projectId !== id || config.appId !== app ||
      !/^1:[0-9]{6,20}:web:[a-f0-9]+$/.test(app) ||
      !/^AIza[A-Za-z0-9_-]{30,50}$/.test(config.apiKey || '') ||
      app.split(':')[1] !== config.messagingSenderId ||
      config.authDomain !== id + '.firebaseapp.com') {
    throw new Error('Web app configuration is not for the selected staging project.');
  }
  return config;
}
function deployConfig(id) {
  projectId(id);
  return {
    functions: {source: 'functions', codebase: 'qr-staging', runtime: 'nodejs22'},
    firestore: {rules: 'firestore.rules', indexes: 'firestore.indexes.json'},
    hosting: {site: id, public: 'web', rewrites: [{source: '**', destination: '/index.html'}]},
  };
}
function deployArgs(id) {
  return ['deploy', '--project', projectId(id), '--config', 'firebase.json', '--only',
    'functions:qr-staging,firestore:rules,firestore:indexes,hosting', '--non-interactive'];
}
function webBuildArgs(id, config) {
  assertWebConfig(id, config.appId, config);
  return ['build', 'web', '--dart-define=QR_STAGING=true', '--dart-define=QR_STRICT_ACCOUNT_V2=true',
    '--dart-define=QR_STAGING_PROJECT_ID=' + id, '--dart-define=QR_STAGING_API_KEY=' + config.apiKey,
    '--dart-define=QR_STAGING_APP_ID=' + config.appId,
    '--dart-define=QR_STAGING_MESSAGING_SENDER_ID=' + config.messagingSenderId];
}
function run(binary, args, cwd = root, capture = false, env = process.env) {
  const result = spawnSync(binary, args, {cwd, env, encoding: 'utf8', stdio: capture ? 'pipe' : 'inherit'});
  if (result.error || result.status !== 0) throw new Error(binary + ' command failed.');
  return capture ? result.stdout.trim() : '';
}
function writeJson(file, value) { fs.writeFileSync(file, JSON.stringify(value, null, 2) + '\n', {flag: 'wx'}); }
function makeRules(rootPath, output) {
  fs.writeFileSync(path.join(output, 'firestore.rules'), stagingRules(fs.readFileSync(path.join(rootPath,'firestore.account-v2.rules'), 'utf8')), {flag:'wx'});
  fs.copyFileSync(path.join(rootPath, 'firestore.indexes.json'), path.join(output, 'firestore.indexes.json'), fs.constants.COPYFILE_EXCL);
}
function stageWebBuild(id, config) {
  // FlutterFire generates a separate production-configured messaging worker.
  // Replace it ONLY during the staging build; never publish or mutate it.
  const worker = path.join(root, 'web', 'firebase-messaging-sw.js');
  const original = fs.readFileSync(worker);
  fs.writeFileSync(worker, disabledWorker);
  try { run('flutter', webBuildArgs(id, config)); }
  finally { fs.writeFileSync(worker, original); }
  if (fs.readFileSync(path.join(root, 'build', 'web', 'firebase-messaging-sw.js'), 'utf8') !== disabledWorker)
    throw new Error('Staging messaging worker was not disabled.');
}
function makeBackendBundle(rootPath, output, id) {
  const config = deployConfig(id);
  delete config.hosting;
  fs.mkdirSync(path.join(output, 'functions'));
  const source = path.join(rootPath, 'functions');
  const target = path.join(output, 'functions');
  // Only reviewed backend runtime files. No .env, production entrypoint, demos,
  // credentials, seed files, test fixtures, or existing Firebase configuration.
  fs.mkdirSync(path.join(target, 'src'));
  for (const file of fs.readdirSync(path.join(source, 'src'), {withFileTypes:true})) {
    if (!file.isFile() || !/^[a-z0-9-]+[.]cjs$/.test(file.name))
      throw new Error('Unexpected runtime source file; review before deployment.');
    fs.copyFileSync(path.join(source, 'src', file.name), path.join(target, 'src', file.name), fs.constants.COPYFILE_EXCL);
  }
  fs.copyFileSync(path.join(source, 'staging-index.cjs'), path.join(target, 'staging-index.cjs'));
  const pkg = JSON.parse(fs.readFileSync(path.join(source, 'package.json'), 'utf8'));
  pkg.main = 'staging-index.cjs';
  delete pkg.scripts;
  writeJson(path.join(target, 'package.json'), pkg);
  fs.copyFileSync(path.join(source, 'package-lock.json'), path.join(target, 'package-lock.json'));
  fs.writeFileSync(path.join(target, '.env.' + id), 'QR_STAGING_PROJECT_ID=' + id + '\n', {flag:'wx'});
  makeRules(rootPath, output);
  writeJson(path.join(output, 'firebase.json'), config);
  return output;
}
function makeBundle(rootPath, output, id) {
  makeBackendBundle(rootPath, output, id);
  fs.writeFileSync(path.join(output,'firebase.json'), JSON.stringify(deployConfig(id),null,2)+'\n');
  if (fs.readFileSync(path.join(rootPath, 'build', 'web', 'firebase-messaging-sw.js'), 'utf8') !== disabledWorker)
    throw new Error('Refusing to bundle an active messaging worker.');
  fs.cpSync(path.join(rootPath, 'build', 'web'), path.join(output, 'web'), {recursive: true, errorOnExist:true, force:false});
  return output;
}
function offlineConfig() {
  return {projectId:'qr-attendly-stg-ci01', appId:'1:123456789012:web:abcdef0123456789',
    messagingSenderId:'123456789012', apiKey:'AIza'+'0'.repeat(35), authDomain:'qr-attendly-stg-ci01.firebaseapp.com'};
}
function parseArgs(argv) {
  const command = argv[0] || 'plan';
  const args = {};
  for (let i=1; i<argv.length; i+=2) {
    const key = argv[i], value = argv[i+1];
    if (!['--project','--confirm-project','--web-app','--execute'].includes(key) || !value || value.startsWith('--') || Object.hasOwn(args,key)) {
      throw new Error('Invalid staging command arguments.');
    }
    args[key] = value;
  }
  if (!['plan','prepare','deploy','smoke','rules-test','ci-web','backend-prepare'].includes(command)) throw new Error('Unknown staging command.');
  if (['rules-test','ci-web'].includes(command)) {
    if (Object.keys(args).length || process.env.CI !== 'true') throw new Error('Offline CI only.');
    return {command};
  }
  const id = projectId(args['--project']);
  if (command !== 'plan' && args['--confirm-project'] !== id) throw new Error('Confirm the exact staging project.');
  if (['prepare','deploy'].includes(command) && !/^1:[0-9]{6,20}:web:[a-f0-9]+$/.test(args['--web-app'] || '')) throw new Error('Provide staging web app ID.');
  if (command === 'deploy' && args['--execute'] !== 'yes') throw new Error('Deployment requires --execute yes.');
  if (command !== 'deploy' && args['--execute']) throw new Error('Unexpected execution flag.');
  return {command, id, app:args['--web-app']};
}
async function smoke(id, fetcher = fetch) {
  const base = apiBase(id);
  const get = path => fetcher(base + path, {redirect:'error', signal:AbortSignal.timeout(15000)});
  const health = await get('/v1/staging/health');
  if (health.status !== 200) throw new Error('Staging health check failed.');
  const body = await health.json();
  if (body.environment !== 'staging' || body.projectId !== id || body.workers !== 'disabled') throw new Error('Unexpected staging health data.');
  const protectedResponse = await get('/v1/me');
  if (protectedResponse.status !== 401) throw new Error('Unauthenticated request was not denied.');
}
function rulesTest() {
  const base = path.join(root, 'build');
  fs.mkdirSync(base, {recursive:true});
  const output = fs.mkdtempSync(path.join(base, 'staging-rules-'));
  makeRules(root, output);
  writeJson(path.join(output, 'firebase.json'), {
    firestore:{rules:'firestore.rules',indexes:'firestore.indexes.json'},
    emulators:{auth:{host:'127.0.0.1',port:9099},firestore:{host:'127.0.0.1',port:8188},ui:{enabled:false},singleProjectMode:true},
  });
  console.log(path.join(output, 'firebase.json'));
}
async function main(argv) {
  const {command, id, app} = parseArgs(argv);
  if (command === 'rules-test') return rulesTest();
  if (command === 'ci-web') return stageWebBuild(offlineConfig().projectId, offlineConfig());
  if (command === 'plan') {
    console.log(JSON.stringify({projectId:id, api:apiBase(id), hosting:hostingOrigins(id), deploy:deployArgs(id), workers:'disabled', cloudWrites:false},null,2));
    return;
  }
  if (command === 'smoke') { await smoke(id); console.log('Staging health and authentication smoke passed.'); return; }
  if (command === 'backend-prepare') {
    // Windows-compatible, offline preparation. The operator explicitly
    // deploys only the generated backend from its own directory.
    if (app) throw new Error('Backend preparation does not require a web app.');
    fs.mkdirSync(path.join(root,'build'),{recursive:true});
    const output = fs.mkdtempSync(path.join(root,'build','staging-backend-'+id+'-'));
    makeBackendBundle(root,output,id);
    console.log(output);
    return;
  }
  if (process.platform === 'win32') throw new Error('Use WSL/Linux with the pinned Flutter and Firebase CLI.');
  const firebaseOptions = path.join(root, 'lib', 'firebase_options.dart');
  if (fs.existsSync(firebaseOptions)) throw new Error('Use a fresh checkout without default Firebase options.');
  if (run('firebase', ['--version'], root, true) !== cliVersion) throw new Error('Use Firebase CLI ' + cliVersion + '.');
  const raw = JSON.parse(run('firebase', ['apps:sdkconfig','WEB',app,'--project',id,'--json','--non-interactive'],root,true));
  const config = assertWebConfig(id, app, raw.result?.sdkConfig || raw.result);
  fs.writeFileSync(firebaseOptions, placeholder, {flag:'wx'});
  try { stageWebBuild(id, config); }
  finally { fs.unlinkSync(firebaseOptions); }
  const output = fs.mkdtempSync(path.join(root, 'build', 'staging-' + id + '-'));
  makeBundle(root, output, id);
  console.log('Prepared isolated staging bundle:', output);
  if (command === 'deploy') {
    // The isolated source directory must be independently installable; the
    // Firebase CLI analyzes the entrypoint locally before deploying.
    run('npm', ['ci','--omit=dev'], path.join(output,'functions'));
    run('node', ['-e', "const a=require('.'); if(Object.keys(a).join()!=='qrStageApi')process.exit(1);"], path.join(output,'functions'), false,
      {...process.env, QR_STAGING_PROJECT_ID:id});
    run('firebase', deployArgs(id), output, false, {...process.env, QR_STAGING_PROJECT_ID:id});
    await smoke(id);
    console.log('Staging health and authentication smoke passed.');
  }
}
if (require.main === module) main(process.argv.slice(2)).catch(error => { console.error(error.message); process.exitCode = 1; });
module.exports = {assertWebConfig, deployConfig, deployArgs, webBuildArgs, makeRules, makeBackendBundle, makeBundle, offlineConfig, parseArgs, smoke};
