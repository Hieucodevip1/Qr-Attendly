'use strict';
const assert=require('node:assert/strict');
const {seed,users,password,projectId,assertLocal}=require('../scripts/seed-demo.cjs');
const {runFourRoleWorkflow}=require('./helpers/four-role-workflow.cjs');
const now=()=>new Date();
async function main(){
  assertLocal();
  // This test needs a fresh emulator, not an imported personal/demo snapshot.
  // Fixed ports intentionally match firebase.api-dev.json and Flutter Chrome.
  const authHost=process.env.FIREBASE_AUTH_EMULATOR_HOST,firestoreHost=process.env.FIRESTORE_EMULATOR_HOST;
  const functionsBase='http://127.0.0.1:5001/'+projectId+'/asia-southeast1/qrApi';
  const plan=await seed();
  assert.equal(plan.kind,'synthetic');
  const tokens=new Map();
  for(const user of users){
    const response=await fetch('http://'+authHost+'/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key',{
      method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email:user.email,password,returnSecureToken:true}),
    });
    assert.equal(response.status,200,'Auth emulator login: '+user.uid);
    tokens.set(user.uid,(await response.json()).idToken);
  }
  const request=async(path,actor,body)=>{
    const r=await fetch(functionsBase+path,{method:body==null?'GET':'POST',headers:{
      ...(actor?{Authorization:'Bearer '+(tokens.get(actor)||'invalid-demo-token')}:{}),
      ...(body==null?{}:{'content-type':'application/json'})},...(body==null?{}:{body:JSON.stringify(body)})});
    return {status:r.status,body:await r.json()};
  };
  const directBase='http://'+firestoreHost+'/v1/projects/'+projectId+'/databases/(default)/documents/';
  async function direct(label,actor,roundId){
    const own='users/demo-api-student/memberships/student__demo-api-school';
    let path=own,expected=403,options={};
    if(label==='read-own-membership')expected=200;
    else if(label==='deny-personal-exam')path='users/demo-api-student/personal_exams/'+roundId;
    else if(label==='deny-exam-roster')path='schools/demo-api-school/exam_calendar/'+roundId;
    else if(label==='deny-secret-round')path='schools/demo-api-school/attendance_rounds/'+roundId;
    else if(label==='deny-forged-membership'){
      path='users/demo-api-student/school_admins/demo-api-school';
      options={method:'PATCH',body:JSON.stringify({fields:{schoolId:{stringValue:'demo-api-school'},role:{stringValue:'school_admin'},status:{stringValue:'active'}}})};
    }else if(!['deny-cross-member','deny-own-when-blocked'].includes(label))throw Error('Unknown rule test');
    const response=await fetch(directBase+path,{...options,headers:{Authorization:'Bearer '+tokens.get(actor),
      ...(options.body?{'content-type':'application/json'}:{})}});
    assert.equal(response.status,expected,'Direct Firestore rule: '+label);
    console.log('PASS Firestore rule:',label);
  }
  await runFourRoleWorkflow({request,now,direct,check:label=>console.log('PASS:',label)});
  console.log('Four-role emulator integration passed (real local Auth + Functions + Firestore + Rules).');
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
