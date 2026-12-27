'use strict';
const fs=require('node:fs');
const {buildK46Demo}=require('./k46-demo-plan.cjs');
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
  if(argv.length===2&&argv[0]==='--bundle-file'&&argv[1]&&!argv[1].startsWith('--'))return {bundleFile:argv[1]};
  throw Error('Usage: npm run demo:seed -- [--reminder-demo | --schedule-file <private JSON> | --bundle-file <private K46 JSON>]');
}
function readPrivateSchedule(path,maxBytes=512*1024){
  const stat=fs.statSync(path);
  if(!stat.isFile()||stat.size>maxBytes)throw Error('Private schedule exceeds the permitted file size.');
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
// K46 private demo: keep unconfirmed lessons out of operational collections,
// stage in resumable chunks, guard initial passwords BEFORE Auth provisioning.
async function writeK46Plan(db,plan,provisionAccounts){
  if(plan.kind!=='k46'||plan.schoolId!=='demo-k46-school'||typeof plan.fingerprint!=='string')throw Error('Not a K46 demo plan.');
  const rootPath='schools/'+plan.schoolId,root=plan.documents.find(r=>r.path===rootPath),school=db.doc(rootPath);
  const staged=plan.documents.filter(r=>r.path.startsWith(rootPath+'/'));
  const grants=plan.documents.filter(r=>r.path!==rootPath&&!r.path.startsWith(rootPath+'/'));
  const guards=plan.guards;
  if(!root||guards.length>80||grants.length>400||
    grants.some(r=>!/^users\/demo-k46-|^admins\/demo-k46-|^demo_login_index\/[a-f0-9]{64}$/.test(r.path))||
    guards.some(r=>!/^demo_credentials\/demo-k46-[a-z0-9-]+$/.test(r.path)))throw Error('Unexpected K46 demo paths.');
  const verify=state=>{
    if(state?.demoSeedFingerprint!==plan.fingerprint)throw Error('Different K46 demo exists. Use a fresh isolated emulator; history was not overwritten.');
    if(state.status==='active')return null;
    if(state.status==='provisioning'&&state.demoSeedState==='seeding'&&Number.isInteger(state.demoSeedNext)&&state.demoSeedNext>=0&&state.demoSeedNext<=staged.length)return state.demoSeedNext;
    throw Error('K46 demo initialization requires review.');
  };
  const initial=await db.runTransaction(async tx=>{
    const snap=await tx.get(school);
    if(snap.exists)return verify(snap.data());
    const prior=await tx.getAll(...guards.map(r=>db.doc(r.path)));
    if(prior.some(s=>s.exists))throw Error('Existing K46 credential controls require a fresh emulator.');
    tx.create(school,{...root.data,status:'provisioning',demoSeedState:'seeding',demoSeedNext:0});
    for(const row of guards)tx.create(db.doc(row.path),row.data);
    return 0;
  });
  if(initial===null)return {alreadySeeded:true};
  await provisionAccounts();
  while(true){
    const step=await db.runTransaction(async tx=>{
      const next=verify((await tx.get(school)).data());
      if(next===null)return 'complete';
      if(next===staged.length){
        for(const row of grants)tx.create(db.doc(row.path),row.data);
        tx.set(school,{...root.data,demoSeedState:'complete'});return 'complete';
      }
      const chunk=staged.slice(next,next+300);
      for(const row of chunk)tx.create(db.doc(row.path),row.data);
      tx.update(school,{demoSeedNext:next+chunk.length});return 'continue';
    });
    if(step==='complete')return {alreadySeeded:false};
  }
}
async function seed({reminderDemo=false,scheduleFile,bundleFile}={}){
  assertLocal();
  // Validate every occurrence and cross-batch conflict before touching Auth/DB.
  const plan=bundleFile?buildK46Demo(readPrivateSchedule(bundleFile,3*1024*1024)):scheduleFile?buildScheduleDemo(readPrivateSchedule(scheduleFile)):buildSyntheticDemo(new Date(),{reminderDemo});
  const {initializeApp,getApps}=require('firebase-admin/app');
  const {getAuth}=require('firebase-admin/auth');
  const {getFirestore}=require('firebase-admin/firestore');
  if(getApps().length===0)initializeApp({projectId});
  if(getApps().some(app=>app.options.projectId!==projectId))throw Error('Refusing non-demo Firebase app.');
  const db=getFirestore(),auth=getAuth();
  async function provisionAccounts(){
    for(const user of plan.users){
      const fields={email:user.email,password:user.initialPassword||password,emailVerified:true,displayName:user.displayName||user.name};
      try{
        const existing=await auth.getUser(user.uid);
        if(plan.kind==='k46'){
          if(existing.email!==user.email)throw Error('K46 Auth identity mismatch. Use a fresh emulator.');
          // Resume interrupted seeding without resetting a changed password.
        }else await auth.updateUser(user.uid,fields);
      }catch(e){
        if(e.code!=='auth/user-not-found')throw e;
        await auth.createUser({uid:user.uid,...fields});
      }
    }
  }
  if(plan.kind==='k46'){
    const result=await writeK46Plan(db,plan,provisionAccounts);
    if(result.alreadySeeded){console.log('K46 demo already seeded; credentials and history preserved.');return plan;}
  }else if(plan.kind==='personal'){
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
  console.error('Demo seed failed:',process.argv.includes('--bundle-file')?'Private K46 bundle or emulator unavailable; no cloud project was used.':e instanceof SyntaxError?'Invalid JSON.':e.message);
  process.exitCode=1;
});
module.exports={seed,users,password,projectId,assertLocal,parseArgs,writePersonalPlan,writeK46Plan};
