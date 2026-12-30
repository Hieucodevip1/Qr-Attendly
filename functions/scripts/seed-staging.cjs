'use strict';
// First-time fixture creation only. No production, no imports of personal data,
// no account deletion, no shared/demo passwords. Run from the repo checkout.
const fs = require('node:fs');
const path = require('node:path');
const {randomBytes} = require('node:crypto');
const {buildSyntheticDemo} = require('./demo-plan.cjs');
const policy = require('../src/staging-policy.cjs');
const {smoke} = require('../../tools/staging.cjs');
const {createStageSemester}=require('./staging-semester-plan.cjs');
function fixturePlan(now = new Date()) {
  const source = buildSyntheticDemo(now);
  const ids = new Map(source.users.map(u => [u.uid, u.uid.replace(/^demo-api-/, 'stg-')]));
  function replace(value) {
    if (typeof value === 'string') return ids.get(value) || value;
    if (Array.isArray(value)) return value.map(replace);
    if (value && Object.getPrototypeOf(value) === Object.prototype)
      return Object.fromEntries(Object.entries(value).map(([key,v]) => [key,replace(v)]));
    return value;
  }
  return {
    users:source.users.map(u => ({...u, uid:ids.get(u.uid)})),
    documents:source.documents.map(d => ({path:d.path.split('/').map(replace).join('/'),data:replace(d.data)})),
  };
}
async function main(args) {
  if(args.length===1&&args[0]==='--plan'){
    const plan=createStageSemester(fixturePlan());
    console.log(JSON.stringify({accounts:plan.users.length,documents:plan.documents.length,
      semesterLessons:plan.semesterSessions,termWeeks:plan.termWeeks,cloudWrites:false},null,2));
    return;
  }
  if (args.length !== 6 || args[0] !== '--project' || args[2] !== '--confirm-project' || args[4] !== '--execute' || args[5] !== 'yes')
    throw new Error('Use --project ID --confirm-project ID --execute yes.');
  const id = policy.projectId(args[1]);
  if (id !== args[3]) throw new Error('Project confirmation mismatch.');
  policy.assertCloudRuntime(id);
  await smoke(id);
  const {initializeApp} = require('firebase-admin/app');
  const {getAuth} = require('firebase-admin/auth');
  const {getFirestore} = require('firebase-admin/firestore');
  const app = initializeApp({projectId:id});
  const auth = getAuth(app), db = getFirestore(app);
  // Refuse to run on a non-empty environment; never overwrite or delete.
  const [existing, collections] = await Promise.all([auth.listUsers(1), db.listCollections()]);
  if (existing.users.length || collections.length) throw new Error('Staging must have empty Auth and Firestore. Review existing data manually.');
  const plan = createStageSemester(fixturePlan());
  const credentials = plan.users.map(u => ({
    uid:u.uid,email:u.email,role:u.role||u.access||'outsider',password:randomBytes(24).toString('base64url')+'Aa1!',
  }));
  const output = path.resolve(__dirname,'../../build');
  fs.mkdirSync(output,{recursive:true});
  const file = path.join(output,id+'-test-accounts.json');
  fs.writeFileSync(file,JSON.stringify({projectId:id,accounts:credentials},null,2)+'\n',{flag:'wx',mode:0o600});
  // Save credentials first for recovery after partial failure; no automatic cleanup.
  for (const u of plan.users) {
    const credential = credentials.find(c=>c.uid===u.uid);
    await auth.createUser({uid:u.uid,email:u.email,password:credential.password,displayName:u.name,emailVerified:true,disabled:true});
    await auth.setCustomUserClaims(u.uid,{qr_staging_tester:true});
  }
  // All invited accounts remain disabled until every bounded batch is
  // committed; incomplete fixtures stay inaccessible to testers.
  for(let i=0;i<plan.documents.length;i+=350){
    const batch=db.batch();
    for(const d of plan.documents.slice(i,i+350))batch.create(db.doc(d.path),d.data);
    await batch.commit();
  }
  for(const u of plan.users)await auth.updateUser(u.uid,{disabled:false});
  console.log('Created synthetic fixture accounts. Keep this private:', file);
}
if (require.main === module) main(process.argv.slice(2)).catch(()=>{console.error('Staging seed refused or incomplete. Review the target project and private credential file; no automatic deletion.');process.exitCode=1;});
module.exports = {fixturePlan};
