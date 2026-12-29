'use strict';
const fs=require('node:fs/promises'),os=require('node:os'),path=require('node:path');
const {randomBytes}=require('node:crypto');
const assert=require('node:assert/strict');
const {seed,assertLocal,projectId}=require('../scripts/seed-demo.cjs');
const {syntheticBundle}=require('./fixtures/profile-demo-bundle.cjs');
async function main(){
  assertLocal();
  assert.equal(process.env.QR_PRIVATE_DEMO_DEFER,'1');
  const dir=await fs.mkdtemp(path.join(os.tmpdir(),'qr-private-defer-'));
  try{
    const raw=syntheticBundle(),teacher=raw.accounts.find(a=>a.role==='lecturer');
    teacher.initialPassword=teacher.identifier;
    const file=path.join(dir,'fixture.json');
    await fs.writeFile(file,JSON.stringify(raw),{mode:0o600});
    const plan=await seed({bundleFile:file});
    const base='http://127.0.0.1:5001/'+projectId+'/asia-southeast1/qrApi';
    const direct='http://'+process.env.FIRESTORE_EMULATOR_HOST+'/v1/projects/'+projectId+'/databases/(default)/documents/';
    const json=(body,token)=>({method:body===undefined?'GET':'POST',headers:{...(body!==undefined?{'content-type':'application/json'}:{}),...(token?{authorization:'Bearer '+token}:{})},...(body!==undefined?{body:JSON.stringify(body)}:{})});
    const req=async(route,token,body)=>{const r=await fetch(base+route,json(body,token));return {status:r.status,body:await r.json()};};
    const login=async(email,password)=>{
      const r=await fetch('http://'+process.env.FIREBASE_AUTH_EMULATOR_HOST+'/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key',json({email,password,returnSecureToken:true}));
      assert.equal(r.status,200);return (await r.json()).idToken;
    };
    let checks=0;
    const eq=(actual,expected)=>{assert.equal(actual,expected);checks++;};
    eq((await req('/v1/me/demo-password/defer',null,{})).status,401);
    for(const role of ['student','lecturer']){
      const user=plan.users.find(u=>u.role===role);
      const membership='users/'+user.uid+'/memberships/'+role+'__'+plan.schoolId;
      const alias=await req('/v1/demo-school/resolve-id',null,{schoolId:plan.schoolId,identifier:user.identifier});
      eq(alias.status,200);eq(alias.body.email,user.email);
      const token=await login(alias.body.email,user.identifier);
      eq((await req('/v1/me',token)).status,403);
      eq((await fetch(direct+membership,json(undefined,token))).status,403);
      const before=(await req('/v1/me/profile',token)).body;
      eq(before.mustChangePassword,true);eq(before.canDeferPassword,true);eq(before.initialPasswordMinLength,8);
      eq((await req('/v1/me/demo-password/defer',token,{})).status,200);
      eq((await req('/v1/me',token)).status,200);
      eq((await fetch(direct+membership,json(undefined,token))).status,200);
      eq((await fetch(direct+'demo_credentials/'+user.uid,json(undefined,token))).status,403);
      const after=(await req('/v1/me/profile',token)).body;
      eq(after.mustChangePassword,false);eq(after.initialPasswordPending,true);
      await new Promise(resolve=>setTimeout(resolve,1200));
      const next=await login(user.email,user.identifier);
      eq((await req('/v1/me',next)).status,403);
      eq((await fetch(direct+membership,json(undefined,next))).status,403);
      eq((await req('/v1/me/profile',next)).body.mustChangePassword,true);
      const changed='A1'+randomBytes(3).toString('hex');
      eq((await req('/v1/me/demo-password/change',next,{password:changed})).status,200);
      const fresh=await login(user.email,changed);
      const profile=(await req('/v1/me/profile',fresh)).body;
      eq(profile.mustChangePassword,false);eq(profile.initialPasswordPending,false);
      eq((await fetch(direct+membership,json(undefined,fresh))).status,200);
      const schedule=await req('/v1/schools/'+plan.schoolId+'/schedule?role='+role+'&weekOffset=1',fresh);
      eq(schedule.status,200);
      eq(schedule.body.items.length,1);
      eq(schedule.body.reviewItems.length,2);
      eq(schedule.body.reviewItems.every(r=>r.status==='pending_review'&&!('attendance' in r)&&!('studentAttendance' in r)),true);
      if(role==='lecturer'){
        const teaching=await req('/v1/me/teaching-schedule?weekStart=2026-08-31',fresh);
        eq(teaching.status,200);eq(teaching.body.reviewItems.length,2);
        eq(teaching.body.conflictCount,2);
      }
    }
    for(const role of ['school_admin','platform_admin']){
      const user=plan.users.find(u=>u.role===role);
      const token=await login(user.email,user.initialPassword);
      eq((await req('/v1/me/profile',token)).body.canDeferPassword,false);
      eq((await req('/v1/me/demo-password/defer',token,{})).status,403);
    }
    console.log('Private demo password deferral:',checks,'checks passed, including fresh login and direct Firestore rules.');
  }finally{await fs.rm(dir,{recursive:true,force:true});}
}
main().catch(error=>{console.error('Private demo deferral smoke failed:',error.message);process.exitCode=1;});
