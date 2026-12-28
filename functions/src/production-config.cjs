'use strict';

// A native Android client does not need CORS. Production browsers are
// disabled by default; localhost is allowed only for emulator development.
function productionOrigins(raw = '') {
  if (!raw.trim()) return [];
  const input = raw.split(',').map(v => v.trim());
  if (input.length > 10 || new Set(input).size !== input.length) throw Error('Invalid production web origins.');
  for (const origin of input) {
    let url;
    try { url = new URL(origin); } catch (_) { throw Error('Invalid production web origins.'); }
    if (url.protocol !== 'https:' || url.origin !== origin || url.username || url.password ||
        url.port || !/^[a-z0-9-]+(?:\.[a-z0-9-]+)+$/.test(url.hostname) ||
        /^\d+(?:\.\d+){3}$/.test(url.hostname) ||
        /(?:^|\.)(?:localhost|local|test|invalid|example)$/.test(url.hostname) ||
        url.hostname.split('.').some(label => label.startsWith('-') || label.endsWith('-'))) {
      throw Error('Invalid production web origins.');
    }
  }
  return input;
}

function apiCors(local, raw, onInvalid = () => {}) {
  if (local) return [/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/];
  try {
    const origins = productionOrigins(raw);
    return origins.length ? origins : false;
  } catch (_) {
    onInvalid(); // do not log input or disable other services
    return false;
  }
}
module.exports = {productionOrigins, apiCors};
