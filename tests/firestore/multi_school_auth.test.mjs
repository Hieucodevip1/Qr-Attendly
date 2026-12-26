import { before, after, beforeEach, test } from 'node:test';
import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { doc, setDoc, updateDoc } from 'firebase/firestore';

let env;
before(async () => {
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    throw new Error('Start the Firestore emulator before running tests.');
  }
  env = await initializeTestEnvironment({
    projectId: 'demo-qrattendly-auth',
    firestore: {
      rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8'),
    },
  });
});
after(async () => { await env?.cleanup(); });
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'students/s1'), {
      schoolId: 'a', role: 'student', registrationNumber: 'SV01',
      maLop: 'L01', name: 'Student', email: 'student@example.test',
    });
    await setDoc(doc(db, 'lectures/l1'), {
      schoolId: 'a', role: 'lecturer', lectureId: 'GV01',
    });
    await setDoc(doc(db, 'admins/staff'), {schoolId: 'a', role: 'staff'});
    await setDoc(doc(db, 'admins/platform'), {role: 'platform_admin'});
    await setDoc(doc(db, 'session_attendance/b-session'), {
      schoolId: 'b', maLop: 'L01', sessionId: 'session-b',
      lecturerUid: 'l2', students: {},
      closed: false, expiresAt: new Date(Date.now() + 60000),
    });
  });
});

test('a student may change display name but not school, class, role or email', async () => {
  const db = env.authenticatedContext('s1').firestore();
  const ref = doc(db, 'students/s1');
  await assertSucceeds(updateDoc(ref, {name: 'New display name'}));
  await assertFails(updateDoc(ref, {schoolId: 'b'}));
  await assertFails(updateDoc(ref, {maLop: 'L02'}));
  await assertFails(updateDoc(ref, {role: 'admin'}));
  await assertFails(updateDoc(ref, {email: 'other@example.test'}));
});
test('a lecturer cannot self-promote or change lecturer identity', async () => {
  const db = env.authenticatedContext('l1').firestore();
  const ref = doc(db, 'lectures/l1');
  await assertFails(updateDoc(ref, {role: 'admin'}));
  await assertFails(updateDoc(ref, {lectureId: 'GV02'}));
});
test('staff writes are limited to their own school', async () => {
  const db = env.authenticatedContext('staff').firestore();
  await assertSucceeds(setDoc(doc(db, 'schedule_sessions/a'), {schoolId: 'a'}));
  await assertFails(setDoc(doc(db, 'schedule_sessions/b'), {schoolId: 'b'}));
  await assertFails(updateDoc(doc(db, 'students/s1'), {role: 'admin'}));
  await assertFails(updateDoc(doc(db, 'schedule_sessions/a'), {schoolId: 'b'}));
  await assertFails(setDoc(doc(db, 'app_config/b_timetable'), {hocKy: 'HK1'}));
  await assertSucceeds(setDoc(doc(db, 'app_config/a_timetable'), {hocKy: 'HK1'}));
});
test('only a platform admin may create a school using the client API', async () => {
  const staff = env.authenticatedContext('staff').firestore();
  const platform = env.authenticatedContext('platform').firestore();
  await assertFails(setDoc(doc(staff, 'schools/b'), {name: 'School B'}));
  await assertSucceeds(setDoc(doc(platform, 'schools/b'), {name: 'School B'}));
});
test('the same class code in a different school is not an attendance permission', async () => {
  const db = env.authenticatedContext('s1').firestore();
  await assertFails(updateDoc(doc(db, 'session_attendance/b-session'), {
    'students.s1': {name: 'Student'},
  }));
});
