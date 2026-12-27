'use strict';
const fs=require('node:fs');
const {buildK46Demo}=require('./k46-demo-plan.cjs');
try{
  const file=process.argv[2];
  if(!file||process.argv.length!==3)throw Error('Provide one private bundle JSON path.');
  const stat=fs.statSync(file);
  if(!stat.isFile()||stat.size>3*1024*1024)throw Error('Bundle size is invalid.');
  const plan=buildK46Demo(JSON.parse(fs.readFileSync(file,'utf8')));
  console.log(JSON.stringify({accounts:plan.users.length,scheduled:plan.sessions.length,pendingReview:plan.held.length,
    documents:plan.documents.length,guards:plan.guards.length},null,2));
}catch(_){console.error('Private bundle validation failed. No data was written.');process.exitCode=1;}
