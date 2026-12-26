'use strict';

function isoDate(value) {
  const date = value && typeof value.toDate === 'function' ? value.toDate() : null;
  return date instanceof Date && Number.isFinite(date.getTime()) ? date.toISOString() : null;
}

// Whitelist public DTO fields; raw Firestore documents are never returned.
function sessionDto(id, data) {
  const startAt = isoDate(data.startAt);
  const endAt = isoDate(data.endAt);
  if (!startAt || !endAt || endAt <= startAt || typeof data.title !== 'string' ||
      !data.title.trim() || data.title.length > 180 ||
      typeof data.room !== 'string' || data.room.length > 120) return null;
  return {id, title:data.title, room:data.room, startAt, endAt};
}

function createFirestoreRepository(db, now = () => new Date()) {
  const schoolRef = id => db.collection('schools').doc(id);
  return {
    async membership(uid, schoolId, role) {
      const snap = await db.collection('users').doc(uid).collection('memberships')
          .doc(role + '__' + schoolId).get();
      return snap.exists ? snap.data() : null;
    },
    async school(schoolId) {
      const snap = await schoolRef(schoolId).get();
      return snap.exists ? snap.data() : null;
    },
    async schedule(uid, schoolId, role) {
      // The provider is server-configured; accepting a client-provided source
      // would allow trial data to masquerade as an official timetable.
      const school = schoolRef(schoolId);
      const config = await school.collection('api_config').doc('schedule').get();
      if (!config.exists || config.data().mode !== 'demo') {
        return {source:'unconfigured', items:[]};
      }
      // Per-identity, per-role projection in the authorized tenant. Only
      // trusted backend jobs will populate real timetable projections.
      const instant = now().getTime();
      const from = new Date(instant - 24 * 60 * 60 * 1000);
      const to = new Date(instant + 30 * 24 * 60 * 60 * 1000);
      const result = await school.collection('schedule_views').doc(uid)
          .collection('roles').doc(role).collection('sessions')
          .where('startAt', '>=', from).where('startAt', '<', to)
          .orderBy('startAt').limit(50).get();
      return {source:'demo', items:result.docs.map(doc => sessionDto(doc.id, doc.data())).filter(Boolean)};
    },
  };
}

module.exports = {createFirestoreRepository, sessionDto};
