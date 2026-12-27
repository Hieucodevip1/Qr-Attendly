'use strict';
const fs=require('node:fs');
const {projectId,password,users,buildSyntheticDemo,buildScheduleDemo}=require('./demo-plan.cjs');

function assertLocal(env=process.env){
  for(const name of ['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST']){
    if(!/^(127\.0\.0\.1|localhost):\d+$/.test(env[name]||''))throw Error('Refusing to seed: local emulator host required for '+name);
  }
  for(const name of ['GCLOUD_PROJECT','GOOGLE_CLOUD_PROJECT','GCLOUD_PROJECT_ID','FIREBASE_PROJECT_ID']){
    if(env[name]&&env[name]!==projectId)throw Error('Refusing non-demo project.');
  }
}
function parseArgs(argv){
  if(argv.length===0)return {};
  if(argv.length===1&&argv[0]==='--reminder-demo')return {reminderDemo:true};
  if(argv.length===2&&argv[0]==='--schedule-file'&&argv[1]&&!argv[1].startsWith('--'))return {scheduleFile:argv[1]};
  throw Error('Usage: npm run demo:seed -- [--reminder-demo | --schedule-file <private JSON>]');
}
function readPrivateSchedule(path){
  const stat=fs.statSync(path);
  if(!stat.isFile()||stat.size>512*1024)throw Error('Private schedule must be a JSON file under 512 KiB.');
  return JSON.parse(fs.readFileSync(path,'utf8'));
}

// A semester can exceed Firestore's 500-write transaction limit. Reserve
// only the isolated personal demo school, stage immutable lesson documents
// in bounded transactions and publish membership/admin grants at the end.
// Interrupted seeds resume using a fingerprint+cursor; changed input cannot
// overwrite a previously seeded school or attendance history.
async function writePersonalPlan(db,plan,provisionAccounts){
  if(plan.kind!=='personal'||plan.schoolId!=='demo-personal-school'||typeof plan.fingerprint!=='string')
    throw Error('Not a personal demo plan.');
  const rootPath='schools/'+plan.schoolId,root=plan.documents.find(r=>r.path===rootPath);
  const school=db.doc(rootPath);
  if(!root)throw Error('Missing demo school.');
  const staged=plan.documents.filter(r=>r.path.startsWith(rootPath+'/'));
  const grants=plan.documents.filter(r=>r.path!==rootPath&&!r.path.startsWith(rootPath+'/'));
  if(grants.length>100||grants.some(r=>!r.path.startsWith('users/demo-personal-')&&!r.path.startsWith('admins/demo-personal-')))
    throw Error('Unexpected demo grant paths.');
  const verify=state=>{
    if(state?.demoSeedFingerprint!==plan.fingerprint)
      throw Error('Different personal demo already exists. Start a fresh isolated emulator instead of erasing its history.');
    if(state.status==='active')return null;
    if(state.status!=='provisioning'||state.demoSeedState!=='seeding'||
      !Number.isInteger(state.demoSeedNext)||state.demoSeedNext<0||state.demoSeedNext>staged.length)
      throw Error('Personal demo initialization needs review.');
    return state.demoSeedNext;
  };
  const initial=await db.runTransaction(async tx=>{
    const snap=await tx.get(school);
    if(snap.exists)return verify(snap.data());
    tx.create(school,{...root.data,status:'provisioning',demoSeedState:'seeding',demoSeedNext:0});
    return 0;
  });
  if(initial===null)return {alreadySeeded:true};
  await provisionAccounts();
  // A transaction creates its chunk and advances the cursor atomically. It
  // will never create a second copy or overwrite prior lesson documents.
  while(true){
    const step=await db.runTransaction(async tx=>{
      const next=verify((await tx.get(school)).data());
      if(next===null)return 'complete';
      if(next===staged.length){
        for(const row of grants)tx.create(db.doc(row.path),row.data);
        tx.set(school,{...root.data,demoSeedState:'complete'});
        return 'complete';
      }
      const chunk=staged.slice(next,next+300);
      for(const row of chunk)tx.create(db.doc(row.path),row.data);
      tx.update(school,{demoSeedNext:next+chunk.length});
      return 'continue';
    });
    if(step==='complete')return {alreadySeeded:false};
  }
}
async function seed({reminderDemo=false,scheduleFile}={}){
  assertLocal();
  // Validate every occurrence and cross-batch conflict before touching Auth/DB.
  const plan=scheduleFile?buildScheduleDemo(readPrivateSchedule(scheduleFile)):buildSyntheticDemo(new Date(),{reminderDemo});
  const {initializeApp,getApps}=require('firebase-admin/app');
  const {getAuth}=require('firebase-admin/auth');
  const {getFirestore}=require('firebase-admin/firestore');
  if(getApps().length===0)initializeApp({projectId});
  if(getApps().some(app=>app.options.projectId!==projectId))throw Error('Refusing non-demo Firebase app.');
  const db=getFirestore(),auth=getAuth();
  async function provisionAccounts(){
    for(const user of plan.users){
      const fields={email:user.email,password,emailVerified:true,displayName:user.name};
      try{
        await auth.getUser(user.uid);
        await auth.updateUser(user.uid,fields);
      }catch(e){
        if(e.code!=='auth/user-not-found')throw e;
        await auth.createUser({uid:user.uid,...fields});
      }
    }
  }
  if(plan.kind==='personal'){
    const result=await writePersonalPlan(db,plan,provisionAccounts);
    if(result.alreadySeeded){console.log('Personal demo already seeded; history preserved.');return plan;}
  }else{
    await provisionAccounts();
    const batch=db.batch();
    for(const row of plan.documents)batch.set(db.doc(row.path),row.data);
    await batch.commit();
  }
  console.log('Local demo seeded:',plan.kind,plan.sessions.length,'lessons,',plan.users.length,'accounts. No cloud project was used.');
  return plan;
}
if(require.main===module)Promise.resolve().then(()=>seed(parseArgs(process.argv.slice(2)))).catch(e=>{
  // Avoid printing source file paths, names, timetable content or tokens.
  console.error('Demo seed failed:',e instanceof SyntaxError?'Invalid JSON.':e.message);
  process.exitCode=1;
});
module.exports={seed,users,password,projectId,assertLocal,parseArgs,writePersonalPlan};
