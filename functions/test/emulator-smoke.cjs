'use strict';
const assert=require('node:assert/strict');
const {seed, users, password, projectId}=require('../scripts/seed-demo.cjs');

async function token(email) {
  const response=await fetch('http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key',{
    method:'POST',headers:{'Content-Type':'application/json'},
    body:JSON.stringify({email,password,returnSecureToken:true}),
  });
  if (!response.ok) throw new Error('Demo sign-in failed.');
  return (await response.json()).idToken;
}
async function main() {
  await seed();
  const base='http://127.0.0.1:5001/'+projectId+'/asia-southeast1/qrApi';
  async function get(path,idToken) {
    return fetch(base+path,{headers:idToken?{Authorization:'Bearer '+idToken}:{}});
  }
  assert.equal((await get('/v1/health')).status,200);
  assert.equal((await get('/v1/me')).status,401);
  for (const user of users) {
    const idToken=await token(user.email);
    assert.equal((await get('/v1/me',idToken)).status,200);
    const role=user.role||'student';
    const response=await get('/v1/schools/demo-api-school/schedule?role='+role,idToken);
    assert.equal(response.status,user.role ? 200 : 403);
    if (user.role) {
      const body=await response.json();
      assert.equal(body.source,'demo');
      assert.equal(body.items.length,2);
      assert.equal((await get('/v1/schools/demo-api-other/schedule?role='+role,idToken)).status,403);
      assert.equal((await get('/v1/schools/demo-api-school/schedule?role='+
        (role==='student'?'lecturer':'student'),idToken)).status,403);
    }
  }
  console.log('Emulator REST smoke test passed (Auth + Functions + Firestore).');
}
main().catch(error=>{console.error(error.message);process.exitCode=1;});
