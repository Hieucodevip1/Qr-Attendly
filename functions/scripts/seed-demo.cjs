'use strict';
const {initializeApp, getApps} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {getFirestore, Timestamp} = require('firebase-admin/firestore');
const projectId = 'demo-qr-attendly';
const users = [
  {uid:'demo-api-student', email:'student.demo@example.test', role:'student'},
  {uid:'demo-api-lecturer', email:'lecturer.demo@example.test', role:'lecturer'},
  {uid:'demo-api-outsider', email:'outsider.demo@example.test', role:null},
];
const password = 'DemoOnly123!';

function assertLocal() {
  for (const name of ['FIRESTORE_EMULATOR_HOST', 'FIREBASE_AUTH_EMULATOR_HOST']) {
    if (!/^(127\.0\.0\.1|localhost):\d+$/.test(process.env[name] || '')) {
      throw new Error('Refusing to seed: local emulator host required for ' + name);
    }
  }
  for (const name of ['GCLOUD_PROJECT','GOOGLE_CLOUD_PROJECT']) {
    if (process.env[name] && process.env[name] !== projectId) throw new Error('Refusing non-demo project.');
  }
}

async function seed() {
  assertLocal();
  if (getApps().length === 0) initializeApp({projectId});
  if (getApps()[0].options.projectId !== projectId) throw new Error('Refusing non-demo Firebase app.');
  const db = getFirestore();
  const auth = getAuth();
  for (const user of users) {
    const fields = {email:user.email, password, emailVerified:true, displayName:'Demo ' + (user.role || 'Outsider')};
    try {
      await auth.getUser(user.uid);
      await auth.updateUser(user.uid, fields);
    } catch (error) {
      if (error.code !== 'auth/user-not-found') throw error;
      await auth.createUser({uid:user.uid, ...fields});
    }
  }
  const school = db.collection('schools').doc('demo-api-school');
  await school.set({code:'DEMO-API', name:'QR Attendly Demo School', countryCode:'VN', status:'active'});
  await school.collection('api_config').doc('schedule').set({mode:'demo'});
  const midnight = new Date();
  midnight.setHours(0, 0, 0, 0);
  for (const user of users.filter(v => v.role)) {
    await db.collection('users').doc(user.uid).collection('memberships')
        .doc(user.role + '__demo-api-school').set({schoolId:'demo-api-school', role:user.role,
          status:'active', approvedBy:'demo-seed', approvedAt:Timestamp.now()});
    const schedule = school.collection('schedule_views').doc(user.uid)
        .collection('roles').doc(user.role).collection('sessions');
    for (const [id, title, hour] of [
      ['demo-01','Demo — Software Engineering',9], ['demo-02','Demo — Database Systems',14],
    ]) {
      const start = new Date(midnight); start.setHours(hour);
      const end = new Date(start); end.setHours(hour + 2);
      await schedule.doc(id).set({title, room:'DEMO-A101',
        startAt:Timestamp.fromDate(start), endAt:Timestamp.fromDate(end)});
    }
  }
  await db.collection('schools').doc('demo-api-other').set({
    code:'DEMO-OTHER',name:'Other Demo School',countryCode:'SG',status:'active',
  });
  console.log('Local demo records seeded. No cloud project was used.');
}

if (require.main === module) seed().catch(error => {
  console.error('Seed failed:', error.message); process.exitCode = 1;
});
module.exports = {seed, users, password, projectId};
