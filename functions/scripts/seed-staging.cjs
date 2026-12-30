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
const {buildStagingK46Plan}=require('./staging-k46-plan.cjs');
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
function parseSeedArgs(args){
  const plan=args[0]==='--plan';
  const opts={};
  for(let i=plan?1:0;i<args.length;i+=2){
    const key=args[i],value=args[i+1];
    if(!['--bundle-file','--project','--confirm-project','--execute','--reuse-legacy'].includes(key)||!value||value.startsWith('--')||Object.hasOwn(opts,key))throw Error('Invalid seed arguments.');
    opts[key]=value;
  }
  if(plan){
    if(Object.keys(opts).some(k=>k!=='--bundle-file'))throw Error('Offline plan only.');
    return {plan,bundle:opts['--bundle-file']};
  }
  const id=policy.projectId(opts['--project']);
  if(opts['--confirm-project']!==id||opts['--execute']!=='yes')throw Error('Confirm explicit project.');
  const legacy=id===policy.legacyStagingProject;
  if(legacy?(opts['--reuse-legacy']!=='yes'||!opts['--bundle-file']):Object.hasOwn(opts,'--reuse-legacy'))
    throw Error('Legacy staging needs an explicit reuse flag and anonymized K46 bundle.');
  return {id,legacy,bundle:opts['--bundle-file']};
}
async function assertEmptyOrDisjoint(auth,db,plan,legacy){
  if(!legacy){
    const [existing,collections]=await Promise.all([auth.listUsers(1),db.listCollections()]);
    if(existing.users.length||collections.length)throw Error('Staging must be empty.');
    return;
  }
  // The old demo project can contain legacy dummy documents and accounts.
  // Read-only preflight, reject every collision, no overwrite/delete. Old
  // non-staging users cannot access the staging API or staging rules.
  let cursor,seen=0;
  const uidSet=new Set(plan.users.map(u=>u.uid)),emailSet=new Set(plan.users.map(u=>u.email.toLowerCase()));
  do{
    const page=await auth.listUsers(1000,cursor);
    seen+=page.users.length;
    if(seen>10000||page.users.some(u=>uidSet.has(u.uid)||emailSet.has(u.email?.toLowerCase())||
      u.uid.startsWith('stg-')||u.customClaims?.qr_staging_tester===true))
      throw Error('Existing staging users or conflicting account; review manually.');
    cursor=page.pageToken;
  }while(cursor);
  const school=db.doc('schools/demo-k46-school');
  if((await school.listCollections()).length)throw Error('Existing K46 school subcollections.');
  for(let i=0;i<plan.documents.length;i+=200){
    const result=await db.getAll(...plan.documents.slice(i,i+200).map(d=>db.doc(d.path)));
    if(result.some(s=>s.exists))throw Error('Existing K46 document; no overwrite.');
  }
}
async function main(args) {
  const options=parseSeedArgs(args);
  const plan=options.bundle?buildStagingK46Plan(JSON.parse(fs.readFileSync(options.bundle,'utf8'))):createStageSemester(fixturePlan());
  if(options.plan){
    console.log(JSON.stringify({accounts:plan.users.length,documents:plan.documents.length,
      semesterLessons:plan.semesterSessions,heldForReview:plan.reviewSessions||0,termWeeks:plan.termWeeks,cloudWrites:false},null,2));
    return;
  }
  const {id,legacy}=options;
  policy.assertCloudRuntime(id);
  await smoke(id);
  const {initializeApp} = require('firebase-admin/app');
  const {getAuth} = require('firebase-admin/auth');
  const {getFirestore} = require('firebase-admin/firestore');
  const app = initializeApp({projectId:id});
  const auth = getAuth(app), db = getFirestore(app);
  await assertEmptyOrDisjoint(auth,db,plan,legacy);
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
module.exports = {fixturePlan,parseSeedArgs,assertEmptyOrDisjoint};
