'use strict';
// Build an isolated debug APK. Firebase client SDK configuration only;
// never accept a service-account key, deploy cloud resources or read real data.
const fs=require('node:fs');
const path=require('node:path');
const {spawnSync}=require('node:child_process');
const {projectId}=require('../functions/src/staging-policy.cjs');
const root=path.resolve(__dirname,'..');
const packageId='com.example.qrattend.staging';
const native='android/app/src/debug/google-services.json';
const dart='lib/firebase_options.dart';
const placeholder=require('./device-demo.cjs').contents[dart];
const exact=(pattern,value)=>typeof value==='string'&&pattern.exec(value)?.[0]===value;
function normalize(id,raw){
  projectId(id);
  const sender=raw?.project_info?.project_number;
  const clients=raw?.client;
  if(raw?.type||raw?.private_key||raw?.client_email||raw?.project_info?.project_id!==id||
    !exact(/^[0-9]{6,20}$/,sender)||!Array.isArray(clients))throw Error('Not an Android SDK config for the confirmed staging project.');
  const matches=clients.filter(c=>c?.client_info?.android_client_info?.package_name===packageId);
  if(matches.length!==1)throw Error('Register exactly one Android staging app with package '+packageId+'.');
  const client=matches[0],app=client?.client_info?.mobilesdk_app_id,keys=client?.api_key;
  if(!exact(new RegExp('^1:'+sender+':android:[a-f0-9]+$'),app)||!Array.isArray(keys)||
    keys.length!==1||!exact(/^AIza[A-Za-z0-9_-]{30,50}$/,keys[0]?.current_key))throw Error('Invalid staging Android SDK identity.');
  const key=keys[0].current_key;
  return {projectId:id,senderId:sender,appId:app,apiKey:key,native:{
    project_info:{project_number:sender,project_id:id},
    client:[{client_info:{mobilesdk_app_id:app,android_client_info:{package_name:packageId}},api_key:[{current_key:key}]}],
    configuration_version:'1',
  }};
}
function buildArgs(raw,id){
  const c=normalize(id,raw);
  return ['build','apk','--debug','--dart-define=QR_STAGING=true','--dart-define=QR_STRICT_ACCOUNT_V2=true',
    '--dart-define=QR_STAGING_PROJECT_ID='+id,'--dart-define=QR_STAGING_APP_ID='+c.appId,
    '--dart-define=QR_STAGING_API_KEY='+c.apiKey,'--dart-define=QR_STAGING_MESSAGING_SENDER_ID='+c.senderId];
}
function offlineConfig(){
  return normalize('qr-attendly-stg-ci01',{project_info:{project_number:'123456789012',project_id:'qr-attendly-stg-ci01'},
    client:[{client_info:{mobilesdk_app_id:'1:123456789012:android:abcdef0123456789',android_client_info:{package_name:packageId}},
      api_key:[{current_key:'AIza'+'0'.repeat(35)}]}]}).native;
}
// All prospective changes checked before writing. Clean up only files created
// by this invocation; a config already on disk is never overwritten.
function prepare(dest,id,raw,env=process.env){
  const c=normalize(id,raw);
  for(const k of ['QR_ANDROID_APPLICATION_ID','QR_PRODUCTION_PROJECT_ID','QR_API_BASE_URL','QR_ANDROID_RELEASE_STORE_FILE',
    'QR_ANDROID_RELEASE_STORE_PASSWORD','QR_ANDROID_RELEASE_KEY_ALIAS','QR_ANDROID_RELEASE_KEY_PASSWORD'])
    if(env[k])throw Error('Remove production configuration before building staging.');
  for(const file of ['android/app/google-services.json','android/app/src/main/google-services.json',
    'android/app/src/release/google-services.json','android/app/src/profile/google-services.json',native,dart])
    if(fs.existsSync(path.join(dest,file)))throw Error('Use a fresh checkout without any Firebase configuration.');
  const created=[];
  try{
    fs.mkdirSync(path.dirname(path.join(dest,native)),{recursive:true});
    for(const [file,body] of [[native,JSON.stringify(c.native,null,2)+'\n'],[dart,placeholder]]){
      const target=path.join(dest,file);
      fs.writeFileSync(target,body,{flag:'wx'});created.push(target);
    }
  }catch(e){for(const file of created)fs.unlinkSync(file);throw e;}
  return ()=>{for(const file of created)fs.unlinkSync(file);};
}
function parse(argv,env=process.env){
  if(argv.length===1&&argv[0]==='ci-apk'&&env.CI==='true')
    return {id:'qr-attendly-stg-ci01',raw:offlineConfig()};
  if(argv.length===1&&argv[0]==='env-apk'&&env.CI==='true'){
    const id=projectId(env.QR_STAGING_PROJECT_ID);
    return {id,raw:JSON.parse(env.QR_STAGING_ANDROID_CONFIG||'')};
  }
  if(argv.length!==7||argv[0]!=='build'||argv[1]!=='--project'||argv[3]!=='--confirm-project'||argv[5]!=='--config')
    throw Error('Use build --project ID --confirm-project ID --config PATH, or CI-only mode.');
  const id=projectId(argv[2]);
  if(argv[4]!==id)throw Error('Confirm the exact staging project.');
  const stat=fs.statSync(argv[6]);
  if(!stat.isFile()||stat.size>128*1024)throw Error('Invalid SDK configuration file.');
  return {id,raw:JSON.parse(fs.readFileSync(argv[6],'utf8'))};
}
function main(args){
  const {id,raw}=parse(args);
  const argv=buildArgs(raw,id),cleanup=prepare(root,id,raw);
  try{
    // Flutter args are derived solely from strict SDK identity patterns.
    const env={...process.env};delete env.QR_STAGING_ANDROID_CONFIG;
    const result=spawnSync('flutter',argv,{cwd:root,env,stdio:'inherit',shell:process.platform==='win32'});
    if(result.error||result.status!==0)throw Error('Flutter staging APK build failed.');
    if(!fs.existsSync(path.join(root,'build/app/outputs/flutter-apk/app-debug.apk')))throw Error('Staging APK not found.');
    console.log('Staging debug APK built for '+id+'. No deployment.');
  }finally{cleanup();}
}
if(require.main===module)try{main(process.argv.slice(2));}catch(e){console.error('Android staging refused or failed: '+e.message);process.exitCode=1;}
module.exports={packageId,normalize,buildArgs,offlineConfig,prepare,parse};
