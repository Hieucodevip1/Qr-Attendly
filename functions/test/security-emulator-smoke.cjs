'use strict';
// Release-candidate rules regression. ONLY synthetic data on localhost.
const assert=require('node:assert/strict');
const {seed,assertLocal,projectId,password,users}=require('../scripts/seed-demo.cjs');
const {getFirestore}=require('firebase-admin/firestore');
const {getAuth}=require('firebase-admin/auth');

async function main(){
  assertLocal();
  const plan=await seed();
  assert.equal(plan.kind,'synthetic');
  const db=getFirestore(),auth=getAuth();
  const student='demo-api-student',lecturer='demo-api-lecturer',outsider='demo-api-outsider';
  const rep='demo-api-admin',platform='demo-api-platform',otherRep='security-other-rep',unverified='security-unverified';
  const school=plan.schoolId,other='demo-api-other',root='schools/'+school;
  const authHost=process.env.FIREBASE_AUTH_EMULATOR_HOST;
  const base='http://'+process.env.FIRESTORE_EMULATOR_HOST+'/v1/projects/'+projectId+'/databases/(default)/documents';
  const apiBase='http://127.0.0.1:5001/'+projectId+'/asia-southeast1/qrApi';
  const name=path=>'projects/'+projectId+'/databases/(default)/documents/'+path;
  const extra=[
    {uid:otherRep,email:'security-other-rep@example.test',emailVerified:true},
    {uid:unverified,email:'security-unverified@example.test',emailVerified:false},
  ];
  for(const actor of extra)await auth.createUser({...actor,password});
  const fixture={
    ['students/'+student]:{schoolId:school,name:'Synthetic Student',email:'student.demo@example.test',studentId:'9000000031'},
    ['students/'+outsider]:{schoolId:other,name:'Synthetic Outsider',email:'outsider.demo@example.test'},
    ['lectures/'+lecturer]:{schoolId:school,name:'Synthetic Lecturer'},
    ['schedule_sessions/security-old']: {schoolId:school,lecturerUid:lecturer},
    ['app_config/timetable']:{schoolId:school},
    ['session_attendance/security-old']:{schoolId:school,students:{[student]:{status:'present'}},lecturerUid:lecturer},
    ['courses/security-old']:{schoolId:school,title:'Synthetic Course'},
    ['courses/security-old/modules/security-module']:{schoolId:school},
    ['lectureMessages/security-old']:{schoolId:school},
    ['sentMessages/security-old']:{schoolId:school},
    ['users/'+otherRep+'/school_admins/'+other]:{schoolId:other,role:'school_admin',status:'active'},
    [root+'/attendance_rounds/security-test']:{marker:'synthetic-only'},
    [root+'/school_api_members/security-test']:{marker:'synthetic-only'},
    [root+'/notification_inboxes/student__'+student+'/items/security-test']:{marker:'synthetic-only'},
    ['users/'+student+'/profile/current']:{displayName:'Synthetic Student'},
    ['push_devices/security-test']:{uid:student,marker:'synthetic-only'},
    ['school_api_sync/'+school]:{marker:'synthetic-only'},
    ['school_api_sync/'+school+'/attendance_outbox/security-test']:{marker:'synthetic-only'},
    ['school_api_sync/'+school+'/lesson_links/security-test']:{marker:'synthetic-only'},
    ['school_api_sync/'+school+'/settings/attendance']:{enabled:false},
    ['school_api_identity_index/security-test/grants/security-test']:{marker:'synthetic-only'},
    ['system_health/security-test']:{marker:'synthetic-only'},
    ['demo_credentials/security-test']:{marker:'synthetic-only'},
    ['demo_login_index/security-test']:{marker:'synthetic-only'},
    ['account_controls/'+student]:{status:'active'},
    ['schools/security-inactive']:{name:'Inactive synthetic school',status:'suspended'},
  };
  const batch=db.batch();
  for(const [path,value] of Object.entries(fixture))batch.set(db.doc(path),value);
  await batch.commit();

  const tokens=new Map();
  const json=(body,token,method=body===undefined?'GET':'POST')=>({
    method,headers:{...(token?{authorization:'Bearer '+token}:{}),...(body!==undefined?{'content-type':'application/json'}:{})},
    ...(body!==undefined?{body:JSON.stringify(body)}:{}),signal:AbortSignal.timeout(20000),
  });
  for(const user of [...users,...extra]){
    const res=await fetch('http://'+authHost+'/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key',
      json({email:user.email,password,returnSecureToken:true}));
    assert.equal(res.status,200,'Authenticate synthetic fixture');
    tokens.set(user.uid,(await res.json()).idToken);
  }
  let checks=0;
  async function check(label,url,actor,status,body,method){
    const token=actor==='invalid'?'invalid-demo-token':actor?tokens.get(actor):undefined;
    if(actor&&actor!=='invalid')assert.ok(token,'Unknown test actor');
    const response=await fetch(url,json(body,token,method));
    assert.equal(response.status,status,label);
    checks++;
    console.log('PASS security:',label);
    return response;
  }
  const read=(label,path,actor,status)=>check(label,base+'/'+path,actor,status);
  const api=(label,path,actor,status,body)=>check(label,apiBase+path,actor,status,body);
  const field=(v)=>typeof v==='boolean'?{booleanValue:v}:{stringValue:String(v)};
  const fields=values=>Object.fromEntries(Object.entries(values).map(([k,v])=>[k,field(v)]));
  const create=(path,values,times=[])=>({
    update:{name:name(path),fields:fields(values)},currentDocument:{exists:false},
    ...(times.length?{updateTransforms:times.map(fieldPath=>({fieldPath,setToServerValue:'REQUEST_TIME'}))}:{}),
  });
  const update=(path,values,times=[])=>({
    update:{name:name(path),fields:fields(values)},updateMask:{fieldPaths:Object.keys(values)},
    currentDocument:{exists:true},...(times.length?{updateTransforms:times.map(fieldPath=>({fieldPath,setToServerValue:'REQUEST_TIME'}))}:{}),
  });
  const commit=(label,actor,status,writes)=>check(label,base+':commit',actor,status,{writes});

  await read('public school catalogue remains accessible',root,null,200);
  for(const [label,path,actor,expected] of [
    ['anonymous student profile blocked','students/'+student,null,403],
    ['anonymous teacher profile blocked','lectures/'+lecturer,null,403],
    ['anonymous student collection blocked','students',null,403],
    ['student own legacy marker readable for migration','students/'+student,student,200],
    ['teacher own legacy marker readable for migration','lectures/'+lecturer,lecturer,200],
    ['student collection scan blocked','students',student,403],
    ['teacher collection scan blocked','lectures',lecturer,403],
    ['cross-school legacy profile blocked','students/'+student,outsider,403],
    ['same-school teacher cannot read private student profile','students/'+student,lecturer,403],
    ['representative cannot read private legacy profile','students/'+student,rep,403],
    ['public legacy timetable blocked','schedule_sessions/security-old',null,403],
    ['authenticated legacy timetable blocked','schedule_sessions/security-old',student,403],
    ['legacy semester config blocked','app_config/timetable',student,403],
    ['legacy attendance blocked','session_attendance/security-old',student,403],
    ['legacy course metadata blocked','courses/security-old',null,403],
    ['legacy module blocked','courses/security-old/modules/security-module',lecturer,403],
    ['legacy teacher message blocked','lectureMessages/security-old',student,403],
    ['legacy sent message blocked','sentMessages/security-old',lecturer,403],
    ['own V2 membership accessible','users/'+student+'/memberships/student__'+school,student,200],
    ['other V2 membership blocked','users/'+student+'/memberships/student__'+school,outsider,403],
    ['modern timetable must use REST',root+'/timetable_sessions/demo-01',student,403],
    ['modern QR secret inaccessible to lecturer',root+'/attendance_rounds/security-test',lecturer,403],
    ['modern notification direct read blocked',root+'/notification_inboxes/student__'+student+'/items/security-test',student,403],
    ['personal profile via REST only','users/'+student+'/profile/current',student,403],
    ['push tokens private','push_devices/security-test',platform,403],
    ['school API roster private',root+'/school_api_members/security-test',rep,403],
    ['school API sync private','school_api_sync/'+school,platform,403],
    ['outbound receipts private','school_api_sync/'+school+'/attendance_outbox/security-test',rep,403],
    ['official lesson mapping private','school_api_sync/'+school+'/lesson_links/security-test',lecturer,403],
    ['outbound connector settings private','school_api_sync/'+school+'/settings/attendance',platform,403],
    ['school identity index private','school_api_identity_index/security-test/grants/security-test',rep,403],
    ['worker health private','system_health/security-test',platform,403],
    ['demo credential private','demo_credentials/security-test',platform,403],
    ['demo alias index private','demo_login_index/security-test',student,403],
    ['account controls private','account_controls/'+student,student,403],
  ])await read(label,path,actor,expected);
  await commit('forged outbound receipt blocked',student,403,[create('school_api_sync/'+school+'/attendance_outbox/forged',{state:'pending'})]);
  await commit('school representative cannot enable external export',rep,403,[update('school_api_sync/'+school+'/settings/attendance',{enabled:true})]);
  await commit('legacy profile self mutation blocked',student,403,[update('students/'+student,{name:'Synthetic Edit'})]);
  await commit('legacy attendance mutation blocked',lecturer,403,[update('session_attendance/security-old',{closed:true})]);
  await commit('legacy course mutation blocked',student,403,[update('courses/security-old',{title:'Synthetic Edit'})]);
  await commit('anonymous catalogue write blocked',null,403,[create('departments/security-test',{name:'Synthetic'})]);
  await commit('forged platform role blocked',student,403,[create('admins/'+student,{role:'platform_admin'})]);
  await commit('forged school admin blocked',student,403,[create('users/'+student+'/school_admins/'+school,{schoolId:school,role:'school_admin',status:'active'})]);
  await commit('catalogue cannot contain private fields even for platform admin',platform,403,
    [create('schools/security-invalid',{code:'security-invalid',name:'Synthetic',countryCode:'VN',privateField:'synthetic'},['createdAt'])]);

  const missing=await api('missing auth rejected','/v1/me',null,401);
  assert.equal(missing.headers.get('cache-control'),'no-store');
  assert.equal(missing.headers.get('x-content-type-options'),'nosniff');
  await api('invalid token rejected','/v1/me','invalid',401);
  await api('unverified email rejected','/v1/me',unverified,403);
  await api('assigned REST schedule remains usable','/v1/schools/'+school+'/schedule?role=student',student,200);
  await api('REST wrong role rejected','/v1/schools/'+school+'/schedule?role=lecturer',student,403);
  await api('REST cross-school rejected','/v1/schools/'+other+'/schedule?role=student',student,403);
  await api('other school representative rejected','/v1/schools/'+school+'/timetable/roster',otherRep,403);
  await api('own school representative remains usable','/v1/schools/'+school+'/timetable/roster',rep,200);
  await api('student cannot inspect platform operations','/v1/admin/operations/status',student,403);
  await api('platform operations available','/v1/admin/operations/status',platform,200);
  await api('profile owner update remains usable','/v1/me/profile',student,200,{displayName:'Synthetic Edited'});
  await api('profile refuses role injection','/v1/me/profile',student,400,{role:'platform_admin'});
  await db.doc('account_controls/'+student).set({status:'suspended'});
  await api('suspended account denied with existing token','/v1/me',student,403);
  await read('suspended account own membership denied','users/'+student+'/memberships/student__'+school,student,403);
  await read('suspended account legacy profile denied','students/'+student,student,403);
  await db.doc('account_controls/'+student).set({status:'active'});
  await api('restored account on same identity works','/v1/me',student,200);

  const requestPath='users/'+outsider+'/membership_requests/student__'+school;
  const grantPath='users/'+outsider+'/memberships/student__'+school;
  const request={schoolId:school,requestedRole:'student',status:'pending'};
  await commit('unverified applicant cannot request membership',unverified,403,
    [create('users/'+unverified+'/membership_requests/student__'+school,request,['createdAt'])]);
  await commit('inactive school rejects new membership',outsider,403,
    [create('users/'+outsider+'/membership_requests/student__security-inactive',{...request,schoolId:'security-inactive'},['createdAt'])]);
  await commit('verified membership request accepted',outsider,200,[create(requestPath,request,['createdAt'])]);
  await read('matching representative may inspect request',requestPath,rep,200);
  await read('other representative cannot inspect request',requestPath,otherRep,403);
  const query={structuredQuery:{from:[{collectionId:'membership_requests',allDescendants:true}],
    where:{fieldFilter:{field:{fieldPath:'schoolId'},op:'EQUAL',value:{stringValue:school}}}}};
  await check('scoped representative collection-group query',base+':runQuery',rep,200,query);
  await check('cross-tenant representative collection-group query rejected',base+':runQuery',otherRep,403,query);
  const decision=uid=>update(requestPath,{status:'approved',reviewedBy:uid},['reviewedAt']);
  const grant=(uid,role='student')=>create(grantPath,{schoolId:school,role,status:'active',approvedBy:uid},['approvedAt']);
  await commit('self-approval rejected',outsider,403,[decision(outsider),grant(outsider)]);
  await commit('cross-tenant approval rejected',otherRep,403,[decision(otherRep),grant(otherRep)]);
  await commit('approval without membership rejected',rep,403,[decision(rep)]);
  await commit('membership without paired approval rejected',rep,403,[grant(rep)]);
  await commit('approval with substituted role rejected',rep,403,[decision(rep),grant(rep,'lecturer')]);
  await read('failed approvals did not publish grant',grantPath,outsider,404);
  await commit('atomic authorized approval succeeds',rep,200,[decision(rep),grant(rep)]);
  await read('new membership visible only to its owner',grantPath,outsider,200);
  await api('approved membership accesses scoped workspace','/v1/schools/'+school+'/workspace?role=student',outsider,200);
  await commit('approved role cannot be rewritten by owner',outsider,403,[update(grantPath,{role:'lecturer'})]);

  // Register a synthetic school and prove the platform's paired three-write
  // approval still functions under the stricter public catalogue policy.
  const newSchool='security-new-school',registration='users/'+outsider+'/school_registration_requests/'+newSchool;
  const registrationGrant='users/'+outsider+'/school_admins/'+newSchool;
  const publicInfo={name:'Synthetic New School',countryCode:'VN',website:'https://example.test'};
  await commit('verified school registration accepted',outsider,200,[create(registration,{
    schoolId:newSchool,...publicInfo,representativeName:'Synthetic Representative',contactEmail:'outsider.demo@example.test',status:'pending',
  },['createdAt'])]);
  const approveSchool=uid=>[
    update(registration,{status:'approved',reviewedBy:uid},['reviewedAt']),
    create('schools/'+newSchool,{code:newSchool,...publicInfo,status:'active'},['createdAt']),
    create(registrationGrant,{schoolId:newSchool,role:'school_admin',status:'active',approvedBy:uid},['approvedAt']),
  ];
  await commit('school representative cannot approve own school registration',outsider,403,approveSchool(outsider));
  await commit('verified platform paired school approval succeeds',platform,200,approveSchool(platform));
  await read('approved school is discoverable', 'schools/'+newSchool,null,200);
  await read('school administrator sees own grant',registrationGrant,outsider,200);
  console.log('Strict Account V2 security emulator:',checks,'checks passed.');
}
main().catch(e=>{console.error('Security emulator failed:',e.message);process.exitCode=1;});
