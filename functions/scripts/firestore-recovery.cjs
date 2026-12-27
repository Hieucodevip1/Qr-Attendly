'use strict';
const {spawnSync}=require('node:child_process');

// Operator-only CLI; no Firebase credentials in source and no public HTTP
// backup endpoints. A plan is the default. Before execution use a private
// location-compatible GCS bucket, least-privilege IAM and explicit billing.
// Exports cover Firestore documents only, not Auth, Storage, rules or indexes.
// Managed export is not a guaranteed point-in-time snapshot unless PITR and
// an appropriate snapshot time are configured separately.
// Restore drills MUST use a disposable isolated project with triggers, app
// traffic and all outbound integrations disabled. Import may overwrite docs;
// it is not an undo or a database reset. Do not serve an imported database.
const projectOk=v=>typeof v==='string'&&/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(v);
const bucketOk=v=>typeof v==='string'&&/^[a-z0-9][a-z0-9._-]{1,61}[a-z0-9]$/.test(v);
const backupOk=v=>typeof v==='string'&&/^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$/.test(v);
const allowed=(env,name,v)=>String(env[name]||'').split(',').map(s=>s.trim()).includes(v);
const fail=message=>{throw new Error(message);};
const usage='node scripts/firestore-recovery.cjs export|restore --source PROJECT --bucket BUCKET --backup-id UNIQUE_ID [--target ISOLATED_PROJECT --ack-isolated] [--execute --confirm TOKEN]';

function plan(argv,env=process.env){
  const [action,...args]=argv;
  if(!['export','restore'].includes(action))fail(usage);
  const options={},flags=new Set();
  for(let i=0;i<args.length;i++){
    const key=args[i];
    if(['--execute','--ack-isolated'].includes(key)){
      if(flags.has(key))fail('Duplicate option.');
      flags.add(key);continue;
    }
    if(!['--source','--bucket','--backup-id','--target','--confirm'].includes(key)||Object.hasOwn(options,key))fail('Invalid or duplicate option.');
    const value=args[++i];
    if(typeof value!=='string'||!value||value.startsWith('--'))fail('Missing option value.');
    options[key]=value;
  }
  const source=options['--source'],bucket=options['--bucket'],id=options['--backup-id'],target=options['--target'];
  if(!projectOk(source)||!allowed(env,'QR_BACKUP_SOURCE_PROJECTS',source))fail('Source must be explicitly allowlisted.');
  if(!bucketOk(bucket)||!allowed(env,'QR_BACKUP_BUCKETS',bucket))fail('Bucket must be explicitly allowlisted.');
  if(!backupOk(id))fail('Provide a unique safe backup ID.');
  const restore=action==='restore';
  if(restore){
    if(!projectOk(target)||target===source||allowed(env,'QR_BACKUP_SOURCE_PROJECTS',target)||
      !allowed(env,'QR_RESTORE_TARGET_PROJECTS',target)||!/^(restore|drill)-/.test(target))
      fail('Restore target must be a separate allowlisted restore-/drill- project.');
    if(!flags.has('--ack-isolated'))fail('Acknowledge isolation and disabled triggers/integrations with --ack-isolated.');
  }else if(target||flags.has('--ack-isolated'))fail('Restore options are not valid for export.');
  const uri='gs://'+bucket+'/qr-attendly/'+source+'/'+id;
  const confirmation=restore?'RESTORE:'+source+':'+target+':'+id:'EXPORT:'+source+':'+id;
  if(flags.has('--execute')&&options['--confirm']!==confirmation)fail('Exact confirmation required: '+confirmation);
  if(!flags.has('--execute')&&options['--confirm'])fail('--confirm requires --execute.');
  const command=['firestore',restore?'import':'export',uri,'--project='+(restore?target:source),'--database=(default)'];
  return {execute:flags.has('--execute'),confirmation,command,uri};
}
function main(argv,env=process.env,run=spawnSync){
  const p=plan(argv,env);
  if(!p.execute){console.log(JSON.stringify({mode:'dry-run',command:['gcloud',...p.command],confirmation:p.confirmation},null,2));return 0;}
  // Never pass user values through a shell. gcloud retains its own prompts.
  const result=run('gcloud',p.command,{stdio:'inherit',shell:false});
  if(result.error||result.status!==0){console.error('Firestore operation did not report success. Review Cloud Console operations before retrying.');return 1;}
  return 0;
}
if(require.main===module){
  try{process.exitCode=main(process.argv.slice(2));}
  catch(e){console.error(e.message);process.exitCode=1;}
}
module.exports={plan,main};
