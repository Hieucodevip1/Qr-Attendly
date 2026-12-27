'use strict';
const fs=require('node:fs/promises'),os=require('node:os'),path=require('node:path');
const assert=require('node:assert/strict');
const {seed,assertLocal,projectId}=require('../scripts/seed-demo.cjs');
const {syntheticBundle}=require('./fixtures/profile-demo-bundle.cjs');
async function main(){
  assertLocal();
  const dir=await fs.mkdtemp(path.join(os.tmpdir(),'qr-demo-profile-'));
  try{
    const file=path.join(dir,'synthetic.json');await fs.writeFile(file,JSON.stringify(syntheticBundle()),{mode:0o600});
    const plan=await seed({bundleFile:file});
    const user=plan.users.find(u=>u.role==='student');
    const host=process.env.FIREBASE_AUTH_EMULATOR_HOST,base='http://127.0.0.1:5001/'+projectId+'/asia-southeast1/qrApi';
    const json=(body,token)=>({method:body===undefined?'GET':'POST',headers:{...(body!==undefined?{'content-type':'application/json'}:{}),...(token?{authorization:'Bearer '+token}:{})},...(body!==undefined?{body:JSON.stringify(body)}:{})});
    const req=async(route,token,body)=>{const r=await fetch(base+route,json(body,token));return {status:r.status,body:await r.json()};};
    const login=async(email,password)=>{
      const r=await fetch('http://'+host+'/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key',json({email,password,returnSecureToken:true}));
      assert.equal(r.status,200);return (await r.json()).idToken;
    };
    const alias=await req('/v1/demo-school/resolve-id',null,{schoolId:plan.schoolId,identifier:user.identifier});
    assert.equal(alias.status,200);assert.equal(alias.body.email,user.email);
    const token=await login(alias.body.email,user.initialPassword);
    assert.equal((await req('/v1/me',token)).body.error.code,'PASSWORD_CHANGE_REQUIRED');
    const direct='http://'+process.env.FIRESTORE_EMULATOR_HOST+'/v1/projects/'+projectId+'/databases/(default)/documents/';
    const membership='users/'+user.uid+'/memberships/student__'+plan.schoolId;
    assert.equal((await fetch(direct+membership,json(undefined,token))).status,403);
    assert.equal((await req('/v1/me/profile',token)).body.mustChangePassword,true);
    const newPassword='ChangedSynthetic123!';
    assert.equal((await req('/v1/me/demo-password/change',token,{password:newPassword})).status,200);
    const changedToken=await login(user.email,newPassword);
    assert.equal((await req('/v1/me/profile',changedToken)).body.mustChangePassword,false);
    assert.equal((await fetch(direct+membership,json(undefined,changedToken))).status,200);
    assert.equal((await fetch(direct+'demo_credentials/'+user.uid,json(undefined,changedToken))).status,403);
    const review=await req('/v1/schools/'+plan.schoolId+'/timetable/review?role=student',changedToken);
    assert.equal(review.status,200);assert.equal(review.body.items.length,2);
    console.log('PASS profile demo: actual emulator identity, password gate, direct rules, review scope.');
  }finally{await fs.rm(dir,{recursive:true,force:true});}
}
main().catch(()=>{console.error('Profile emulator smoke failed. Inspect local emulator logs.');process.exitCode=1;});
