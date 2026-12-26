import { before, after, test } from 'node:test';
import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { writeBatch, collection, collectionGroup, getDocs, where, query, doc, getDoc, setDoc, updateDoc, deleteDoc, serverTimestamp } from 'firebase/firestore';

// Prevent tests from ever targeting a real project.
if (!/^(127\.0\.0\.1|localhost):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST ?? '')) {
  throw new Error('Run through the local Firestore emulator only.');
}
let env;
before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-qr-attendly',
    firestore: { rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8') },
  });
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await Promise.all([
      setDoc(doc(db, 'schools/a'), {name: 'Demo A', countryCode: 'VN'}),
      setDoc(doc(db, 'schools/b'), {name: 'Demo B', countryCode: 'SG'}),
      setDoc(doc(db, 'students/legacy'), {schoolId: 'a', email: 'legacy@example.test',
        role: 'student', registrationNumber: 'S01'}),
      setDoc(doc(db, 'session_attendance/demo'), {schoolId: 'a'}),
      setDoc(doc(db, 'courses/demo/modules/example'), {schoolId: 'a'}),
    ]);
  });
});
after(async () => { if (env) await env.cleanup(); });

const account = (uid, verified = true) =>
  env.authenticatedContext(uid, {email: uid + '@example.test', email_verified: verified}).firestore();
const path = (uid, role, school) => 'users/' + uid + '/membership_requests/' + role + '__' + school;
const payload = (school, role, extra = {}) => ({
  schoolId: school, requestedRole: role, status: 'pending', createdAt: serverTimestamp(), ...extra,
});
test('verified identity can request two different schools, but cannot read another user', async () => {
  const db = account('alice');
  await assertSucceeds(setDoc(doc(db, path('alice', 'student', 'a')), payload('a', 'student')));
  await assertSucceeds(setDoc(doc(db, path('alice', 'lecturer', 'b')), payload('b', 'lecturer')));
  await assertSucceeds(getDoc(doc(db, path('alice', 'student', 'a'))));
  await assertFails(getDoc(doc(account('other'), path('alice', 'student', 'a'))));
  await assertFails(setDoc(doc(db, path('other', 'student', 'a')), payload('a', 'student')));
});
test('unverified identity, forged status, privileged role, wrong id and unknown school fail', async () => {
  const db = account('bob');
  await assertFails(setDoc(doc(account('unverified', false), path('unverified', 'student', 'a')), payload('a', 'student')));
  await assertFails(setDoc(doc(db, path('bob', 'student', 'a')), payload('a', 'student', {status: 'approved'})));
  await assertFails(setDoc(doc(db, path('bob', 'platform_admin', 'a')), payload('a', 'platform_admin')));
  await assertFails(setDoc(doc(db, path('bob', 'student', 'missing')), payload('missing', 'student')));
  await assertFails(setDoc(doc(db, path('bob', 'student', 'a')), payload('b', 'student')));
  await assertFails(setDoc(doc(db, path('bob', 'student', 'a')), payload('a', 'student', {role: 'admin'})));
});
test('client cannot approve, delete, create trusted membership or provision legacy profile', async () => {
  const db = account('carol');
  const ref = doc(db, path('carol', 'student', 'a'));
  await assertSucceeds(setDoc(ref, payload('a', 'student')));
  await assertFails(updateDoc(ref, {status: 'approved'}));
  await assertFails(deleteDoc(ref));
  await assertFails(setDoc(doc(db, 'users/carol/memberships/student__a'),
    {schoolId: 'a', role: 'student', status: 'active'}));
  await assertFails(setDoc(doc(db, 'students/carol'),
    {email: 'carol@example.test', role: 'student', schoolId: 'a', registrationNumber: 'S02'}));
  await assertFails(setDoc(doc(db, 'lectures/carol'),
    {email: 'carol@example.test', role: 'lecturer', schoolId: 'a', lectureId: 'L02'}));
});
test('unlinked identities cannot access legacy protected attendance or write modules', async () => {
  const db = account('new-account');
  await assertFails(getDoc(doc(db, 'session_attendance/demo')));
  await assertFails(getDoc(doc(db, 'courses/demo/modules/example')));
  await assertFails(setDoc(doc(db, 'courses/demo/modules/new'), {schoolId: 'a'}));
  const legacy = account('legacy');
  await assertSucceeds(getDoc(doc(legacy, 'session_attendance/demo')));
});

test('school review is scoped, atomic and cannot be replayed or self-approved', async () => {
  await env.withSecurityRulesDisabled(async ctx => {
    const db = ctx.firestore();
    await setDoc(doc(db,'admins/reviewer'),{role:'admin', schoolId:'b'});
    await setDoc(doc(db,'admins/root'),{role:'platform_admin'});
  });
  const admin = account('reviewer');
  const root = account('root');
  const requester = account('demoUser');
  const create = (db, uid, school) => setDoc(doc(db,path(uid,'student',school)),payload(school,'student'));
  await create(requester,'demoUser','b');
  await create(requester,'demoUser','a');
  await create(admin,'reviewer','b');
  const list = (db,school) => getDocs(query(collectionGroup(db,'membership_requests'),where('schoolId','==',school)));
  await assertSucceeds(list(admin,'b'));
  await assertFails(list(admin,'a'));
  await assertFails(list(requester,'b'));
  await assertSucceeds(getDocs(collectionGroup(root,'membership_requests')));
  function decide(db, who, uid, school, role='student', status='approved') {
    const batch = writeBatch(db);
    batch.update(doc(db,path(uid,'student',school)),{status, reviewedAt:serverTimestamp(), reviewedBy:who});
    if (role) batch.set(doc(db,'users/'+uid+'/memberships/student__'+school),
      {role,schoolId:school,status:'active',approvedBy:who,approvedAt:serverTimestamp()});
    return batch.commit();
  }
  await assertFails(decide(admin,'reviewer','reviewer','b'));
  await assertFails(decide(admin,'reviewer','demoUser','a'));
  await assertFails(decide(admin,'reviewer','demoUser','b','lecturer'));
  await assertFails(decide(admin,'reviewer','demoUser','b',null));
  await assertFails(decide(requester,'demoUser','demoUser','b'));
  await assertSucceeds(decide(admin,'reviewer','demoUser','b'));
  await assertFails(decide(admin,'reviewer','demoUser','b',null,'rejected'));
  await assertSucceeds(decide(root,'root','demoUser','a',null,'rejected'));
  await assertFails(decide(root,'root','demoUser','a'));
});

const regPath = (uid, school) => 'users/' + uid + '/school_registration_requests/' + school;
const grantPath = (uid, school) => 'users/' + uid + '/school_admins/' + school;
const registration = (uid, school, extra = {}) => ({
  schoolId: school, name: 'Registration Demo ' + school, countryCode: 'SG',
  website: 'https://school.example.test', representativeName: 'Demo Representative',
  contactEmail: uid + '@example.test', status: 'pending', createdAt: serverTimestamp(), ...extra,
});
function register(db, uid, school, extra = {}) {
  return setDoc(doc(db, regPath(uid, school)), registration(uid, school, extra));
}
function reviewRegistration(db, who, uid, school, {status='approved', createSchool=true, createGrant=true, grantRole='school_admin'} = {}) {
  const data = registration(uid, school);
  const batch = writeBatch(db);
  batch.update(doc(db, regPath(uid, school)), {status, reviewedBy:who, reviewedAt:serverTimestamp()});
  if (createSchool) batch.set(doc(db, 'schools/' + school), {
    code:school, name:data.name, countryCode:data.countryCode, website:data.website,
    status:'active', createdAt:serverTimestamp(),
  });
  if (createGrant) batch.set(doc(db, grantPath(uid,school)), {
    schoolId:school, role:grantRole, status:'active', approvedBy:who, approvedAt:serverTimestamp(),
  });
  return batch.commit();
}
test('school registrations are private, verified, and do not grant privileges before approval', async () => {
  await env.withSecurityRulesDisabled(async ctx => {
    await setDoc(doc(ctx.firestore(), 'admins/reg-root'), {role:'platform_admin'});
  });
  const rep = account('rep');
  const root = account('reg-root');
  const school = 'sg-registration-a';
  await assertSucceeds(register(rep,'rep',school));
  await assertSucceeds(register(rep,'rep','sg-registration-b'));
  await assertSucceeds(getDocs(collection(rep,'users/rep/school_registration_requests')));
  await assertSucceeds(getDocs(collectionGroup(root,'school_registration_requests')));
  await assertFails(getDocs(collectionGroup(rep,'school_registration_requests')));
  await assertFails(getDoc(doc(account('outsider'),regPath('rep',school))));
  await assertFails(register(account('unverified-reg',false),'unverified-reg','sg-unverified'));
  await assertFails(register(rep,'other','sg-other'));
  await assertFails(register(rep,'rep','sg-fake-status',{status:'approved'}));
  await assertFails(register(rep,'rep','sg-fake-email',{contactEmail:'other@example.test'}));
  await assertFails(register(rep,'rep','sg-bad-country',{countryCode:'ZZ'}));
  await assertFails(register(rep,'rep','sg-bad-url',{website:'http://school.example.test'}));
  await assertFails(register(rep,'rep','a'));
  await assertFails(setDoc(doc(rep,'schools/'+school),{name:'Forged school'}));
  await assertFails(setDoc(doc(rep,grantPath('rep',school)),{schoolId:school,role:'school_admin',status:'active'}));
  await assertFails(updateDoc(doc(rep,regPath('rep',school)),{status:'approved'}));
  await assertFails(deleteDoc(doc(rep,regPath('rep',school))));
  const pendingSchool = await assertSucceeds(getDoc(doc(rep,'schools/'+school)));
  if (pendingSchool.exists()) throw new Error('Pending school became public.');
});

test('school approval creates matching public school and scoped admin atomically; no self-approval or collision', async () => {
  const rep = account('rep');
  const root = account('reg-root');
  const school = 'sg-registration-a';
  await assertSucceeds(register(account('competing-rep'),'competing-rep',school));
  await assertSucceeds(register(root,'reg-root','sg-self'));
  await assertFails(reviewRegistration(root,'reg-root','reg-root','sg-self'));
  await assertFails(reviewRegistration(rep,'rep','rep',school));
  await assertFails(reviewRegistration(account('reg-root',false),'reg-root','rep',school));
  await assertFails(reviewRegistration(root,'reg-root','rep',school,{createGrant:false}));
  await assertFails(reviewRegistration(root,'reg-root','rep',school,{createSchool:false}));
  await assertFails(reviewRegistration(root,'reg-root','rep',school,{grantRole:'platform_admin'}));
  await assertSucceeds(reviewRegistration(root,'reg-root','rep',school));
  await assertSucceeds(reviewRegistration(root,'reg-root','rep','sg-registration-b'));
  const approved = await assertSucceeds(getDoc(doc(rep,'schools/'+school)));
  if (approved.data()?.status !== 'active' || approved.data()?.contactEmail !== undefined) {
    throw new Error('Public school data is incorrect or leaks representative email.');
  }
  const grants = await assertSucceeds(getDocs(collection(rep,'users/rep/school_admins')));
  if (grants.size !== 2) throw new Error('Expected two school-specific admin grants.');
  await assertFails(getDoc(doc(account('outsider'),grantPath('rep',school))));
  await assertFails(reviewRegistration(root,'reg-root','rep',school));
  await assertFails(reviewRegistration(root,'reg-root','competing-rep',school));
  await assertSucceeds(reviewRegistration(root,'reg-root','competing-rep',school,
    {status:'rejected',createSchool:false,createGrant:false}));
  const otherGrant = await assertSucceeds(getDoc(doc(account('competing-rep'),grantPath('competing-rep',school))));
  if (otherGrant.exists()) throw new Error('Rejected request granted admin rights.');
});

test('new school admin can review memberships for both granted schools, never another school or global registration', async () => {
  const rep = account('rep');
  const student = account('new-enrollment');
  const school = 'sg-registration-a';
  await assertSucceeds(setDoc(doc(student,path('new-enrollment','student',school)),payload(school,'student')));
  await assertSucceeds(setDoc(doc(student,path('new-enrollment','student','sg-registration-b')),payload('sg-registration-b','student')));
  await assertSucceeds(setDoc(doc(student,path('new-enrollment','student','a')),payload('a','student')));
  const list = (db, id) => getDocs(query(collectionGroup(db,'membership_requests'),where('schoolId','==',id)));
  await assertSucceeds(list(rep,school));
  await assertSucceeds(list(rep,'sg-registration-b'));
  await assertFails(list(rep,'a'));
  await assertFails(list(account('rep',false),school));
  await assertFails(getDocs(collectionGroup(rep,'school_registration_requests')));
  await assertFails(reviewRegistration(rep,'rep','reg-root','sg-self'));
  await assertFails(getDoc(doc(rep,'session_attendance/demo')));
  await assertFails(setDoc(doc(rep,'admins/rep'),{role:'platform_admin'}));
  function approve(db, id) {
    const batch = writeBatch(db);
    batch.update(doc(db,path('new-enrollment','student',id)),
      {status:'approved',reviewedBy:'rep',reviewedAt:serverTimestamp()});
    batch.set(doc(db,'users/new-enrollment/memberships/student__'+id),
      {schoolId:id,role:'student',status:'active',approvedBy:'rep',approvedAt:serverTimestamp()});
    return batch.commit();
  }
  await assertFails(approve(rep,'a'));
  await assertSucceeds(approve(rep,school));
  await assertSucceeds(approve(rep,'sg-registration-b'));
});
