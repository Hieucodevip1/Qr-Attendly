'use strict';
const {initializeApp, getApps} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {getFirestore, Timestamp} = require('firebase-admin/firestore');
const projectId = 'demo-qr-attendly';
const users = [
  {uid:'demo-api-student', email:'student.demo@example.test', role:'student'},
  {uid:'demo-api-lecturer', email:'lecturer.demo@example.test', role:'lecturer'},
  {uid:'demo-api-outsider', email:'outsider.demo@example.test', role:null},
  {uid:'demo-api-admin', email:'admin.demo@example.test', role:null},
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

async function seed({reminderDemo=false}={}) {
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
  await school.collection('api_config').doc('schedule').set({mode:'demo',timeZone:'Asia/Ho_Chi_Minh'});
  await db.collection('users').doc('demo-api-admin').collection('school_admins').doc('demo-api-school')
    .set({role:'school_admin',status:'active',schoolId:'demo-api-school',approvedBy:'demo-seed',approvedAt:Timestamp.now()});
  const day = new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Ho_Chi_Minh',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
  const midnight = new Date(day+'T00:00:00+07:00');
  // Keep two synthetic lessons, with one available for live attendance testing.
  const current=new Date();
  const liveStart=reminderDemo?new Date(current.getTime()-2*3600000):new Date(Math.max(midnight.getTime(),current.getTime()-5*60_000));
  const liveEnd=reminderDemo?new Date(current.getTime()-3600000):new Date(current.getTime()+55*60_000);
  let otherStart=new Date(midnight.getTime()+14*3600000);
  if(otherStart<liveEnd&&new Date(otherStart.getTime()+2*3600000)>liveStart)
    otherStart=new Date(midnight.getTime()+33*3600000);
  if(reminderDemo)otherStart=new Date(current.getTime()+9*60_000);
  for (const user of users.filter(v => v.role)) {
    await db.collection('users').doc(user.uid).collection('memberships')
        .doc(user.role + '__demo-api-school').set({schoolId:'demo-api-school', role:user.role,
          status:'active', approvedBy:'demo-seed', approvedAt:Timestamp.now()});
    const schedule = school.collection('schedule_views').doc(user.uid)
        .collection('roles').doc(user.role).collection('sessions');
    for (const [id, title, hour] of [
      ['demo-01','Demo — Software Engineering',9], ['demo-02','Demo — Database Systems',14],
    ]) {
      const start = id==='demo-01'?liveStart:otherStart;
      const end = id==='demo-01'?liveEnd:new Date(start.getTime()+2*3600000);
      const record={title,room:'DEMO-A101',semester:'HK1',courseCode:id.toUpperCase(),
        academicYear:'2026-2027',sectionCode:'DEMO-'+id.slice(-2),classCode:'DEMO-IT01',groupCode:'01',
        lecturerName:'Demo Lecturer',credits:id==='demo-01'?3:4,
        ...(id==='demo-02'?{periodStart:7,periodEnd:8}:{}),
        startAt:Timestamp.fromDate(start), endAt:Timestamp.fromDate(end)};
      await schedule.doc(id).set(record);
      await school.collection('timetable_sessions').doc(id).set({...record,schoolId:'demo-api-school',
        lecturerUid:'demo-api-lecturer',studentUids:['demo-api-student'],source:'demo',importedBy:'demo-seed'});
    }
  }
  await db.collection('schools').doc('demo-api-other').set({
    code:'DEMO-OTHER',name:'Other Demo School',countryCode:'SG',status:'active',
  });
  console.log('Local demo records seeded. No cloud project was used.');
}

if (require.main === module) seed({reminderDemo:process.argv.includes('--reminder-demo')}).catch(error => {
  console.error('Seed failed:', error.message); process.exitCode = 1;
});
module.exports = {seed, users, password, projectId};
