'use strict';
const {onRequest} = require('firebase-functions/v2/https');
const {initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {getFirestore} = require('firebase-admin/firestore');
const {createApiHandler} = require('./src/api.cjs');
const {createFirestoreRepository} = require('./src/firestore-repository.cjs');

initializeApp();

exports.qrApi = onRequest({
  region: 'asia-southeast1',
  // Development browser origins only. Add the real web host explicitly later.
  cors: [/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/],
  maxInstances: 3,
  timeoutSeconds: 30,
  memory: '256MiB',
}, createApiHandler({
  verifyToken: token => getAuth().verifyIdToken(token, true),
  repository: createFirestoreRepository(getFirestore()),
  onError: () => console.error('QR API request failed.'),
}));
