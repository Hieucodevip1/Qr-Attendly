'use strict';

const projectPattern = /^qr-attendly-stg-[a-z0-9]{4,14}$/;
const legacyStagingProject = 'qr-attendly-695d7';
const region = 'asia-southeast1';
function projectId(value) {
  if (typeof value !== 'string' || (value !== legacyStagingProject && projectPattern.exec(value)?.[0] !== value)) {
    throw new Error('Use a dedicated qr-attendly-stg- project ID or the reserved legacy test project.');
  }
  return value;
}
function apiBase(id) {
  return 'https://' + region + '-' + projectId(id) + '.cloudfunctions.net/qrStageApi';
}
function hostingOrigins(id) {
  return ['https://' + projectId(id) + '.web.app', 'https://' + id + '.firebaseapp.com'];
}
function assertCloudRuntime(expected, env = process.env) {
  const id = projectId(expected);
  if (env.QR_STAGING_PROJECT_ID !== id || env.FUNCTIONS_EMULATOR === 'true' ||
      env.FIRESTORE_EMULATOR_HOST || env.FIREBASE_AUTH_EMULATOR_HOST) {
    throw new Error('Staging runtime configuration mismatch.');
  }
  const bound = [env.GCLOUD_PROJECT, env.GOOGLE_CLOUD_PROJECT, env.GCP_PROJECT].filter(Boolean);
  if (env.FIREBASE_CONFIG) {
    const config = JSON.parse(env.FIREBASE_CONFIG);
    bound.push(config.projectId);
  }
  if (!bound.length || bound.some(value => value !== id)) {
    throw new Error('Staging runtime project mismatch.');
  }
  return id;
}
const exact = (pattern,value) => typeof value === 'string' && pattern.exec(value)?.[0] === value;
function isTester(identity, id) {
  return identity?.aud === projectId(id) &&
    exact(/^stg-[a-z0-9-]{1,100}$/, identity.uid) &&
    identity.email_verified === true && identity.qr_staging_tester === true &&
    exact(/^[a-z0-9._+-]+@example[.]test$/, identity.email);
}
// Separate from the production rules: stale/changed source must be reviewed.
function stagingRules(source) {
  const signedIn = 'return request.auth != null && accountOpen(request.auth.uid) && passwordReady(request.auth.uid);';
  const publicRead = 'allow read: if true;';
  if (source.split(signedIn).length !== 2 || source.split(publicRead).length !== 5) {
    throw new Error('Review staging rules overlay: strict rules source changed.');
  }
  // Function replacement keeps regex end anchors literal (no JS replacement tokens).
  return source.replace(signedIn, () => [
    'return request.auth != null',
    "        && request.auth.uid.matches('^stg-[a-z0-9-]{1,100}$')",
    "        && request.auth.token.get('qr_staging_tester', false) == true",
    "        && request.auth.token.get('email_verified', false) == true",
    "        && request.auth.token.get('email', '').matches('^[a-z0-9._+-]+@example[.]test$')",
    '        && accountOpen(request.auth.uid) && passwordReady(request.auth.uid);',
  ].join('\n')).replaceAll(publicRead, 'allow read: if verifiedEmail();');
}

// Dependency-injected request boundary, tested without a cloud account.
function createStagingHandler({id, initialize, verifyToken, dispatch}) {
  projectId(id);
  return async (req, res) => {
    res.set('Cache-Control', 'no-store');
    res.set('X-Content-Type-Options', 'nosniff');
    try { initialize(); }
    catch (_) { return res.status(503).json({code:'STAGING_UNAVAILABLE'}); }
    if (req.path === '/v1/staging/health' && req.method === 'GET')
      return res.status(200).json({environment:'staging',projectId:id,workers:'disabled'});
    if (req.path === '/v1/health' && req.method === 'GET')
      return res.status(200).json({status:'ok',version:'v1'});
    if (req.path === '/v1/demo-school/resolve-id')
      return res.status(404).json({code:'NOT_FOUND'});
    const token = /^Bearer (\S{1,8192})$/i.exec(req.get('authorization') || '')?.[1];
    let identity;
    try { if (token) identity = await verifyToken(token); }
    catch (_) { /* Do not log identity data. */ }
    if (!identity) return res.status(401).json({code:'UNAUTHENTICATED'});
    if (!isTester(identity,id)) return res.status(403).json({code:'STAGING_TESTER_REQUIRED'});
    return dispatch(req,res,token,identity);
  };
}
module.exports = {legacyStagingProject, projectId, region, apiBase, hostingOrigins, assertCloudRuntime, isTester, stagingRules, createStagingHandler};
