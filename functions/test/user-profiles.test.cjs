'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {createHash}=require('node:crypto');
const {parseProfile,parseOfficialProfile,createProfileRepository,localAliasKey,demoPasswordDigest}=require('../src/user-profiles.cjs');
const {createFirestoreRepository}=require('../src/firestore-repository.cjs');
const {createApiHandler}=require('../src/api.cjs');
const {parseFeed,claimSchoolProvider,emailKey,runSchoolSync}=require('../src/school-api-integration.cjs');
const {buildK46Demo}=require('../scripts/k46-demo-plan.cjs');
const {writeK46Plan,parseArgs}=require('../scripts/seed-demo.cjs');
const {createMemoryFirestore}=require('./helpers/memory-firestore.cjs');
const fixed=new Date('2026-09-01T01:00:00Z'),now=()=>fixed;
const who=(uid,extra={})=>({uid,email:uid+'@example.test',email_verified:true,auth_time:Math.floor(+fixed/1000),...extra});
async function request(repository,identity,method,path,body,query={}){
 let outcome={status:200};await createApiHandler({repository,verifyToken:async()=>identity})({
   method,path,body,query,get:()=>identity?'Bearer test-token':''},{
   set(){},status(v){outcome.status=v;return this;},json(v){outcome.body=v;return this;}
 });return outcome;
}
const code=c=>e=>e?.code===c;
test('personal profile allowlist: two self-declared affiliations, no grants or private unnecessary fields',()=>{
 const result=parseProfile({displayName:'Test User',affiliations:[{schoolName:'School X',role:'lecturer',degree:'Thạc sĩ'},
  {schoolName:'School Y',role:'lecturer',academicRank:'Phó Giáo sư'}],onboardingComplete:true});
 assert.equal(result.affiliations.length,2);
 for(const bad of [{role:'school_admin'},{verified:true},{cccd:'test'},{affiliations:[{schoolName:'X',role:'student',degree:'Tiến sĩ'}]},
  {affiliations:[{schoolName:'X',role:'lecturer',schoolId:'self-0123456789abcdef0123456789abcdef'}]},
  {affiliations:[{schoolName:'X',role:'lecturer'},{schoolName:'x',role:'lecturer'}]},{contactEmail:'not-email'},
  {affiliations:[{schoolName:'X',role:'lecturer',verified:true}]}])assert.throws(()=>parseProfile(bad),code('INVALID_PROFILE'));
 assert.throws(()=>parseOfficialProfile({phone:'secret'},'student'),code('INVALID_PROFILE'));
});
test('self profile API omits others, preserves official data, skip persists, contact cannot grant recovery',async()=>{
 const {db,docs}=createMemoryFirestore(new Map([
   ['schools/school-x',{name:'School X',status:'active'}],
   ['users/user-b/profile/current',{displayName:'Private B',contactPhone:'+15555550100'}],
   ['users/user-a/memberships/student__school-x',{schoolId:'school-x',role:'student',status:'active'}],
 ]));
 const repository=createFirestoreRepository(db,now,async()=>new Map(),{authDirectory:{getUser:async()=>({email:'a@example.test',emailVerified:true,providerData:[{providerId:'password'}]})}});
 const r=await request(repository,who('user-a'),'POST','/v1/me/profile',{displayName:'User A',contactPhone:'+15555550101',onboardingComplete:true,
   affiliations:[{schoolId:'school-x',schoolName:'Forged label',role:'lecturer',degree:'Thạc sĩ'}]});
 assert.equal(r.status,200);assert.equal(r.body.personal.affiliations[0].schoolName,'School X');
 assert.equal(r.body.official.length,1);assert.equal(r.body.official[0].role,'student');
 assert.equal(r.body.recovery.phoneVerified,false);assert.equal(r.body.recovery.emailVerified,false);
 assert.equal(r.body.personal.onboardingComplete,true);
 assert.equal(docs.has('users/user-a/memberships/lecturer__school-x'),false);
 assert.ok(!JSON.stringify(r.body).includes('Private B'));
 const audit=[...docs].find(([k])=>k.includes('/profile/current/audit/'))[1];
 assert.ok(!JSON.stringify(audit).includes('15555550101'));
 assert.equal((await request(repository,who('user-a'),'POST','/v1/me/profile',{uid:'user-b'})).status,400);
 assert.equal((await request(repository,who('user-a',{email_verified:false}),'GET','/v1/me/profile')).status,403);
 docs.set('account_controls/user-a',{status:'suspended'});
 assert.equal((await request(repository,who('user-a'),'GET','/v1/me/profile')).status,403);
});
test('official feed profile is validated, updated centrally; verified provider subject binds same UID without email substitution',async()=>{
 const {db,docs}=createMemoryFirestore(new Map([['schools/school-x',{name:'School X',status:'active',authProviderId:'oidc.school-x'}]]));
 const data={id:'member-1',email:'official@school.example',role:'student',status:'active',ssoSubject:'provider-subject-1',profile:{displayName:'Official Student',memberCode:'SYN001',classCode:'SYN-A'}};
 const feed={version:1,schoolId:'school-x',timeZone:'Asia/Ho_Chi_Minh',events:[{sequence:1,type:'members',data:[data]}],hasMore:false};
 assert.throws(()=>parseFeed({...feed,events:[{sequence:1,type:'members',data:[{...data,profile:{...data.profile,cccd:'secret'}}]}]},'school-x',0),code('INVALID_SCHOOL_FEED'));
 const config={schoolId:'school-x',url:'https://school.example/feed',token:'test-not-real-token-123456'};
 const sync=await runSchoolSync(db,config,{now,fetcher:async()=>new Response(JSON.stringify(feed),{headers:{'content-type':'application/json'}})});
 assert.equal(sync.status,'success');
 const identity=who('personal-uid',{firebase:{identities:{'oidc.school-x':['provider-subject-1']}}});
 const repo=createFirestoreRepository(db,now);
 assert.equal((await request(repo,who('personal-uid'),'POST','/v1/me/school-link/school-x',{})).status,403);
 assert.equal((await request(repo,identity,'POST','/v1/me/school-link/school-x',{email:'forged@school.example'})).status,400);
 const linked=await request(repo,identity,'POST','/v1/me/school-link/school-x',{});
 assert.equal(linked.status,200);assert.equal(linked.body.linked.length,1);
 const profile=await repo.getProfile(identity);assert.equal(profile.official[0].profile.memberCode,'SYN001');
 assert.equal(docs.get('schools/school-x/school_api_members/member-1').uid,'personal-uid');
 assert.equal((await request(repo,{...identity,uid:'attacker'},'POST','/v1/me/school-link/school-x',{})).status,409);
 assert.ok(!JSON.stringify([...docs]).includes('provider-subject-1'));
 assert.ok(!JSON.stringify([...docs]).includes('official@school.example'));
 // School data updates appear without client edits, and revocation hides it.
 const memberPath='schools/school-x/school_api_members/member-1';
 const member=docs.get(memberPath);docs.set(memberPath,{...member,profile:{...member.profile,classCode:'SYN-B'}});
 assert.equal((await repo.getProfile(identity)).official[0].profile.classCode,'SYN-B');
 docs.set(memberPath,{...member,status:'revoked'});assert.equal((await repo.getProfile(identity)).official.length,0);
});
test('demo-only code resolution, forced password gate, no profile disclosure before verified change',async()=>{
 const uid='demo-k46-student-test',identifier='9999999991',email='synthetic-student@example.test';
 const {db,docs}=createMemoryFirestore(new Map([
   ['schools/demo-k46-school',{status:'active'}],
   ['demo_login_index/'+localAliasKey('demo-k46-school',identifier),{schoolId:'demo-k46-school',email}],
   ['demo_credentials/'+uid,{mustChange:true,identifier,initialDigest:demoPasswordDigest(uid,identifier)}],
   ['users/'+uid+'/profile/current',{displayName:'Private Demo'}],
 ]));
 let pw=null;const authDirectory={updatePassword:async(id,next)=>{assert.equal(id,uid);pw=next;}};
 const repo=createFirestoreRepository(db,now,async()=>new Map(),{local:true,authDirectory});
 const identity=who(uid);
 assert.equal((await request(repo,null,'POST','/v1/demo-school/resolve-id',{schoolId:'demo-k46-school',identifier})).body.email,email);
 assert.notEqual((await request(repo,null,'POST','/v1/demo-school/resolve-id',{schoolId:'demo-k46-school',identifier:'9999999992'})).body.email,email);
 assert.equal((await request(repo,identity,'GET','/v1/me')).body.error.code,'PASSWORD_CHANGE_REQUIRED');
 const state=await request(repo,identity,'GET','/v1/me/profile');assert.equal(state.body.mustChangePassword,true);assert.deepEqual(state.body.personal,{});
 assert.equal((await request(repo,identity,'POST','/v1/me/profile',{displayName:'No'})).status,403);
 assert.equal((await request(repo,identity,'POST','/v1/me/demo-password/change',{password:identifier})).status,400);
 assert.equal((await request(repo,{...identity,auth_time:1},'POST','/v1/me/demo-password/change',{password:'NewDemoPass123!'})).status,401);
 assert.equal((await request(repo,identity,'POST','/v1/me/demo-password/change',{password:'NewDemoPass123!'})).status,200);
 assert.equal(pw,'NewDemoPass123!');assert.equal(docs.get('demo_credentials/'+uid).mustChange,false);
 assert.equal((await request(repo,identity,'GET','/v1/me/profile')).body.personal.displayName,'Private Demo');
 const prod=createFirestoreRepository(db,now,async()=>new Map(),{local:false,authDirectory});
 assert.equal((await request(prod,null,'POST','/v1/demo-school/resolve-id',{schoolId:'demo-k46-school',identifier})).status,404);
 assert.equal((await request(prod,identity,'POST','/v1/me/demo-password/change',{password:'OtherDemo123!'})).status,404);
});
const {syntheticBundle}=require('./fixtures/profile-demo-bundle.cjs');
test('K46 import quarantines exactly overlapping occurrences and retains unassigned course and all roles',async()=>{
 const raw=syntheticBundle(),plan=buildK46Demo(raw,fixed),{db,docs}=createMemoryFirestore();
 assert.equal(plan.sessions.length,1);assert.equal(plan.held.length,2);assert.equal(plan.users.length,4);
 const root='schools/demo-k46-school';
 await writeK46Plan(db,plan,async()=>{
   assert.equal(docs.get(root).status,'provisioning');
   assert.equal(docs.get('demo_credentials/demo-k46-demo-student').mustChange,true);
   assert.equal(docs.has('users/demo-k46-demo-student/memberships/student__demo-k46-school'),false);
 });
 assert.equal(docs.get(root).status,'active');
 assert.ok(!docs.has(root+'/timetable_sessions/s1'));assert.ok(docs.has(root+'/review_sessions/s1'));
 assert.ok(docs.has(root+'/unassigned_courses/SYN-A__SYN3'));
 const repo=createFirestoreRepository(db,now,async()=>new Map(),{local:true,authDirectory:{updatePassword:async()=>{}}});
 const student=who('demo-k46-demo-student'),rep=who('demo-k46-demo-rep'),lecturer=who('demo-k46-demo-teacher');
 for(const id of [student,rep,lecturer])await repo.changeDemoPassword(id,{password:'ChangedDemo123!'});
 const review=await request(repo,student,'GET','/v1/schools/demo-k46-school/timetable/review',null,{role:'student'});
 assert.equal(review.status,200);assert.equal(review.body.items.length,2);
 assert.ok(review.body.items.every(x=>x.status==='pending_review'&&!('studentUids'in x)));
 assert.equal((await request(repo,who('outsider'),'GET','/v1/schools/demo-k46-school/timetable/review',null,{role:'student'})).status,403);
 const admin=await request(repo,rep,'GET','/v1/schools/demo-k46-school/timetable/review',null,{role:'school_admin'});
 assert.equal(admin.body.unassigned.length,1);
 const profile=await repo.getProfile(student);
 assert.ok(profile.official[0].courses.some(c=>c.scheduleStatus==='not_scheduled'));
 const schedule=await repo.schedule(student.uid,'demo-k46-school','student',1);
 assert.equal(schedule.items.length,1);assert.equal(schedule.items[0].id,'s3');
 const rerun=await writeK46Plan(db,plan,async()=>assert.fail('must not reprovision'));
 assert.equal(rerun.alreadySeeded,true);assert.equal(docs.get('demo_credentials/'+student.uid).mustChange,false);
});
test('K46 import rejects forged conflict flags, enrollment, duplicate IDs and changed fingerprints',async()=>{
 const raw=syntheticBundle();
 assert.throws(()=>buildK46Demo({...raw,sessions:raw.sessions.map(s=>({...s,importStatus:'ready'}))}),/Overlapping/);
 assert.throws(()=>buildK46Demo({...raw,sessions:[...raw.sessions,raw.sessions[0]]}),/Invalid/);
 assert.throws(()=>buildK46Demo({...raw,sessions:raw.sessions.map(s=>({...s,studentIds:['outsider']}))}),/Invalid/);
 assert.throws(()=>buildK46Demo({...raw,sessions:raw.sessions.map(s=>({...s,importStatus:'pending_review'}))}),/Review flags/);
 assert.deepEqual(parseArgs(['--bundle-file','private.json']),{bundleFile:'private.json'});
 const plan=buildK46Demo(raw),{db}=createMemoryFirestore();
 await writeK46Plan(db,plan,async()=>{});
 await assert.rejects(writeK46Plan(db,{...plan,fingerprint:'different'},async()=>{}),/Different K46/);
});
