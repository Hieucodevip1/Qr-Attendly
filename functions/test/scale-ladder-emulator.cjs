'use strict';
// Sustained scale on ONE fresh local Auth/Firestore/Functions emulator
// per target. Cohorts accumulate data; all QR durations remain unchanged.
// No live credentials, production endpoints, sharding or parallel emulators.
const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path');
const {getFirestore}=require('firebase-admin/firestore');
const {assertLocal,projectId}=require('../scripts/seed-demo.cjs');
const {scaleConfig}=require('./helpers/multi-school-load.cjs');
const {directMode}=require('./helpers/direct-api-host.cjs');
const {runMultiSchool}=require('./multi-school-load-emulator.cjs');

async function main(){
  assertLocal();assert.equal(process.env.GCLOUD_PROJECT,projectId);
  assert.match(process.env.FIRESTORE_EMULATOR_HOST,/^(127\.0\.0\.1|localhost):8188$/);
  assert.match(process.env.FIREBASE_AUTH_EMULATOR_HOST,/^(127\.0\.0\.1|localhost):9099$/);
  const config=scaleConfig();
  const directory=process.env.QR_SCALE_REPORT_DIR;
  assert.ok(directory&&path.isAbsolute(directory),'Explicit absolute report directory required');
  fs.mkdirSync(directory,{recursive:true,mode:0o700});
  assert.equal(fs.readdirSync(directory).length,0,'Use an empty report directory');
  const summary={environment:process.env.QR_LOAD_API_MODE===directMode?
    'Persistent HTTP production handler + single strict Auth/Firestore emulators, sequential synthetic cohorts':
    'Single strict Account V2 emulator per level, sequential non-overlapping synthetic cohorts',
    runtime:process.env.QR_LOAD_API_MODE===directMode?directMode:'firebase-functions-emulator',
    result:'failed',targetStudents:config.targetStudents,cohortsPlanned:config.cohorts,cohortStudents:config.cohortConfig.students,
    configuredConcurrency:config.cohortConfig.concurrency,cohorts:[],recordedStudents:0,peakHttpInFlight:0,analyticsDeferred:0};
  const save=()=>fs.writeFileSync(path.join(directory,'summary.json'),JSON.stringify(summary,null,2)+'\n',{mode:0o600});
  save();
  try{
    for(let i=0;i<config.cohorts;i++){
      const namespace='scale-'+config.scaleProfile+'-c'+String(i+1).padStart(2,'0');
      const start=Date.now();
      const report=await runMultiSchool({config:config.cohortConfig,namespace,fresh:i===0,
        reportPath:path.join(directory,namespace+'.json')});
      const entry={namespace,result:report.result,recorded:report.checks.studentsRecorded??null,
        peakHttpInFlight:report.peakHttpInFlight,analyticsDeferred:report.checks.mixedDeferred??0,qrRotationRetries:report.checks.qrRotationRetries,
        completedMs:Date.now()-start,successHttp:report.successfulHttp,successAtOrAboveClientDeadline:report.successfulHttpAtOrAboveClientDeadline,logical:report.logical};
      summary.cohorts.push(entry);summary.peakHttpInFlight=Math.max(summary.peakHttpInFlight,entry.peakHttpInFlight);
      summary.analyticsDeferred+=entry.analyticsDeferred;
      if(report.result!=='passed'){summary.error=report.error||'A cohort failed.';save();throw new Error('Scale cohort failed: '+namespace);}
      assert.equal(entry.recorded,config.cohortConfig.students);
      summary.recordedStudents+=entry.recorded;save();
      console.log('SCALE_COHORT '+JSON.stringify({target:summary.targetStudents,index:i+1,recorded:summary.recordedStudents,
        peakHttpInFlight:entry.peakHttpInFlight,analyticsDeferred:entry.analyticsDeferred,
        qrRotationRetries:entry.qrRotationRetries,completedMs:entry.completedMs}));
    }
    // Count persisted canonical records across ALL accumulated cohorts;
    // a later cohort must not delete or overwrite an earlier one's results.
    const db=getFirestore();
    const [records,devices,notices]=await Promise.all(['records','devices','items'].map(async group=>
      (await db.collectionGroup(group).count().get()).data().count));
    summary.canonicalTotals={records,devices,notices};
    for(const count of [summary.recordedStudents,records,devices,notices])assert.equal(count,summary.targetStudents);
    summary.result='passed';save();
  }catch(e){
    summary.error=summary.error??String(e?.message||'Scale drill failed').slice(0,250);
    save();throw e;
  }finally{
    console.log('SCALE_SUMMARY '+JSON.stringify({targetStudents:summary.targetStudents,runtime:summary.runtime,result:summary.result,
      cohortsCompleted:summary.cohorts.filter(c=>c.result==='passed').length,recordedStudents:summary.recordedStudents,
      peakHttpInFlight:summary.peakHttpInFlight,analyticsDeferred:summary.analyticsDeferred,
      canonicalTotals:summary.canonicalTotals,error:summary.error}));
  }
}
main().catch(()=>{console.error('Scale ladder stopped; inspect synthetic summaries before increasing load.');process.exitCode=1;});
