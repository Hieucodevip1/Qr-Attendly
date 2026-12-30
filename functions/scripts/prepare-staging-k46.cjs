'use strict';
// Offline transformation only. Do not put either JSON in Git.
const fs=require('node:fs');
const {sanitizeK46,buildStagingK46Plan}=require('./staging-k46-plan.cjs');
try{
  const [input,output,...rest]=process.argv.slice(2);
  if(!input||!output||rest.length)throw Error('Use INPUT OUTPUT.');
  const safe=sanitizeK46(JSON.parse(fs.readFileSync(input,'utf8')));
  const plan=buildStagingK46Plan(safe);
  fs.writeFileSync(output,JSON.stringify(safe,null,2)+'\n',{flag:'wx',mode:0o600});
  console.log(JSON.stringify({accounts:plan.users.length,semesterLessons:plan.semesterSessions,heldForReview:plan.reviewSessions,documents:plan.documents.length,cloudWrites:false}));
}catch(_){console.error('K46 preparation refused: verify the original private bundle and choose an unused output path.');process.exitCode=1;}
