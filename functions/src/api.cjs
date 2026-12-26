'use strict';

// Pure HTTP contract; Firebase and the source adapter are injected.
class ApiError extends Error {
  constructor(status, code, message) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

const unauthorized = () => new ApiError(401, 'UNAUTHENTICATED', 'Sign in again.');
const forbidden = () => new ApiError(403, 'MEMBERSHIP_REQUIRED', 'Active school membership required.');
const roles = new Set(['student', 'lecturer']);

function createApiHandler({verifyToken, repository, onError = () => {}}) {
  async function authenticate(req) {
    const authorization = req.get('authorization') || '';
    const token = /^Bearer (\S{1,8192})$/i.exec(authorization)?.[1];
    if (!token) throw unauthorized();
    let identity;
    try {
      identity = await verifyToken(token);
    } catch (_) {
      throw unauthorized();
    }
    if (typeof identity?.uid !== 'string' || !identity.uid) throw unauthorized();
    if (identity.email_verified !== true) {
      throw new ApiError(403, 'EMAIL_UNVERIFIED', 'Verify your email.');
    }
    return identity.uid;
  }

  async function authorizeSchool(uid, schoolId, role) {
    if (typeof role !== 'string' || !roles.has(role)) {
      throw new ApiError(400, 'INVALID_ROLE', 'Specify student or lecturer.');
    }
    const membership = await repository.membership(uid, schoolId, role);
    if (!membership || membership.status !== 'active' ||
        membership.schoolId !== schoolId || membership.role !== role) throw forbidden();

    const school = await repository.school(schoolId);
    if (!school || (school.status != null && school.status !== 'active')) {
      throw new ApiError(404, 'SCHOOL_UNAVAILABLE', 'School not available.');
    }
    return school;
  }

  return async (req, res) => {
    res.set('Cache-Control', 'no-store');
    res.set('X-Content-Type-Options', 'nosniff');
    try {
      if (req.method !== 'GET') {
        res.set('Allow', 'GET');
        throw new ApiError(405, 'METHOD_NOT_ALLOWED', 'Only GET is supported.');
      }
      const path = req.path;
      if (path === '/v1/health') return res.status(200).json({status:'ok', version:'v1'});
      if (path === '/v1/me') {
        const uid = await authenticate(req);
        return res.status(200).json({uid, emailVerified: true});
      }
      const match = /^\/v1\/schools\/([a-z0-9][a-z0-9-]{0,39})\/(workspace|schedule)$/.exec(path);
      if (!match) throw new ApiError(404, 'NOT_FOUND', 'Endpoint not found.');
      const uid = await authenticate(req);
      const [, schoolId, action] = match;
      const role = req.query.role;
      const school = await authorizeSchool(uid, schoolId, role);
      if (action === 'workspace') {
        return res.status(200).json({
          school: {id:schoolId, name: String(school.name || schoolId),
            countryCode: String(school.countryCode || '')},
          membership: {schoolId, role, status:'active'},
        });
      }
      const schedule = await repository.schedule(uid, schoolId, role);
      return res.status(200).json({schoolId, role, source:schedule.source, items:schedule.items});
    } catch (error) {
      if (error instanceof ApiError) {
        return res.status(error.status).json({error:{code:error.code, message:error.message}});
      }
      // Never log request headers, identity tokens, student data or raw errors.
      onError();
      return res.status(500).json({error:{code:'INTERNAL', message:'Service unavailable.'}});
    }
  };
}

module.exports = {createApiHandler, ApiError};
