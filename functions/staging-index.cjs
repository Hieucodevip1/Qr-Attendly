'use strict';
// A separate deploy entrypoint. No production triggers, secrets, or schedules.
const {onRequest} = require('firebase-functions/v2/https');
const {initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {getFirestore, FieldPath} = require('firebase-admin/firestore');
const {createApiHandler} = require('./src/api.cjs');
const {createAnalyticsAdmission}=require('./src/analytics-admission.cjs');
const analyticsAdmission=createAnalyticsAdmission();
const {createFirestoreRepository} = require('./src/firestore-repository.cjs');
const {projectId, region, hostingOrigins, assertCloudRuntime, createStagingHandler} = require('./src/staging-policy.cjs');

const id = projectId(process.env.QR_STAGING_PROJECT_ID);
let directory, repository;
function initialize() {
  assertCloudRuntime(id);
  if (repository) return;
  const app = initializeApp({projectId: id});
  directory = getAuth(app);
  repository = createFirestoreRepository(getFirestore(app), () => new Date(), async uids => {
    const names = new Map();
    for (let i = 0; i < uids.length; i += 100) {
      const result = await directory.getUsers(uids.slice(i, i + 100).map(uid => ({uid})));
      for (const user of result.users) if (user.displayName) names.set(user.uid, user.displayName);
    }
    return names;
  }, {local: false, profileDemo: false, documentId: FieldPath.documentId(), authDirectory: {
    getUser: uid => directory.getUser(uid),
    listUsers: (size, cursor) => directory.listUsers(size, cursor),
    updatePassword: (uid, password) => directory.updateUser(uid, {password}),
  }});
}

exports.qrStageApi = onRequest({
  region, cors: hostingOrigins(id), maxInstances: 2, timeoutSeconds: 30, memory: '256MiB',
}, createStagingHandler({
  id, initialize,
  verifyToken: token => directory.verifyIdToken(token, true),
  // Reuse the production-shaped business rules without re-verifying a token.
  dispatch: (req,res,token,identity) => createApiHandler({
    repository,analyticsAdmission,
    verifyToken: async candidate => {
      if (candidate !== token) throw new Error('Unauthorized');
      return identity;
    },
    onError: () => console.error('Staging API request failed.'),
  })(req,res),
}));
