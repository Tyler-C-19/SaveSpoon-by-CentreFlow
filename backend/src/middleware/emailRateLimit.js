const LIMIT = 30;
const LOGIN_NETWORK_LIMIT = 200;
const LOGIN_EMAIL_LIMIT = 10;
const CODE_EMAIL_LIMIT = 20;
const WINDOW_MS = 60 * 60 * 1000;
const MAX_TRACKED = 10000;
const LOCAL = new Set(['127.0.0.1', '::1', '::ffff:127.0.0.1']);

// On the hosted server req.ip is a proxy's address, the same for every visitor. Cloudflare, in front of it,
// puts the visitor's own address in this header and replaces any value sent by the visitor.
const byNetwork = (req) => req.headers?.['cf-connecting-ip'] || req.ip;
const byNetworkAndEmail = (req) => `${byNetwork(req)} ${String(req.body?.email ?? '').trim().toLowerCase()}`;

// Counts requests per IP address unless keyOf says otherwise. Requests from this computer are not counted.
function createEmailRateLimit({ limit = LIMIT, windowMs = WINDOW_MS, now = Date.now, keyOf = byNetwork, what = 'requests from this network' } = {}) {
  const usage = new Map();

  return function emailRateLimit(req, res, next) {
    if (LOCAL.has(req.ip)) return next();

    const time = now();
    if (usage.size > MAX_TRACKED) {
      for (const [key, entry] of usage) {
        if (entry.resetAt <= time) usage.delete(key);
      }
    }

    const id = keyOf(req);
    let entry = usage.get(id);
    if (!entry || entry.resetAt <= time) {
      entry = { count: 0, resetAt: time + windowMs };
      usage.set(id, entry);
    }

    if (entry.count >= limit) {
      const waitMs = entry.resetAt - time;
      res.set('Retry-After', String(Math.ceil(waitMs / 1000)));
      return res.status(429).json({
        error: `Too many ${what}. Try again in ${Math.ceil(waitMs / 60000)} min.`,
      });
    }

    entry.count += 1;
    return next();
  };
}

const emailRateLimit = createEmailRateLimit();

module.exports = {
  createEmailRateLimit, emailRateLimit, byNetworkAndEmail,
  EMAIL_LIMIT: LIMIT, LOGIN_NETWORK_LIMIT, LOGIN_EMAIL_LIMIT, CODE_EMAIL_LIMIT,
};
