const bcrypt = require('bcryptjs');
const User = require('../models/User');
const { signToken } = require('../services/tokenService');
const adminStatsService = require('../services/adminStatsService');
const adminSummaryService = require('../services/adminSummaryService');
const adminAlertService = require('../services/adminAlertService');
const { createUsageLimiter } = require('../services/usageLimiter');
const { normaliseEmail, isText } = require('../validators/authValidators');

const ADMIN_TOKEN_LIFETIME = '8h';
const ADMIN_TOKEN_SECONDS = 8 * 60 * 60;
const BAD_LOGIN = 'Incorrect email or password.';
const MAX_FAILED = 5;
const LOCK_MS = 15 * 60 * 1000;
const MAX_TRACKED = 10000;
const summaryLimiter = createUsageLimiter({ limit: 10, windowMs: 60 * 60 * 1000 });
// Dummy hash so unknown emails take the same time.
const DUMMY_HASH = bcrypt.hashSync('not-a-real-password', 10);

// Failed tries per email, kept for every email so a lock never shows whether an account exists.
// Admin accounts also keep the lock in the database, so it survives a restart.
const failedByEmail = new Map();

function lockedMs(email, user, now) {
  const memory = failedByEmail.get(email)?.lockedUntil ?? 0;
  const stored = user?.role === 'admin' ? user.passwordLockedUntil?.getTime() ?? 0 : 0;
  return Math.max(memory, stored) - now;
}

async function recordFailure(email, user, now) {
  if (failedByEmail.size > MAX_TRACKED) {
    for (const [key, entry] of failedByEmail) {
      if ((entry.lockedUntil ?? 0) <= now && entry.lastAt + LOCK_MS <= now) failedByEmail.delete(key);
    }
  }
  const entry = failedByEmail.get(email) ?? { count: 0 };
  entry.count += 1;
  entry.lastAt = now;
  if (entry.count >= MAX_FAILED) {
    entry.count = 0;
    entry.lockedUntil = now + LOCK_MS;
  }
  failedByEmail.set(email, entry);

  if (user?.role !== 'admin') return false;
  const attempts = (user.passwordAttempts || 0) + 1;
  user.passwordAttempts = attempts >= MAX_FAILED ? 0 : attempts;
  if (attempts >= MAX_FAILED) user.passwordLockedUntil = new Date(now + LOCK_MS);
  await user.save();
  // True when this try locked an admin account.
  return attempts >= MAX_FAILED;
}

async function clearFailures(email, user) {
  failedByEmail.delete(email);
  if (user.passwordAttempts || user.passwordLockedUntil) {
    user.passwordAttempts = 0;
    user.passwordLockedUntil = undefined;
    await user.save();
  }
}

function sendLocked(res, waitMs) {
  const minutes = Math.max(1, Math.ceil(waitMs / 60000));
  res.set('Retry-After', String(Math.ceil(waitMs / 1000)));
  return res.status(429).json({ error: `Too many failed tries. Try again in ${minutes} min.`, code: 'TOO_MANY_TRIES' });
}

async function login(req, res) {
  const { email: rawEmail, password } = req.body ?? {};
  if (!isText(rawEmail) || !isText(password) || !rawEmail || !password) {
    return res.status(400).json({ error: 'Enter your email and password.' });
  }

  const now = Date.now();
  const email = normaliseEmail(rawEmail);
  const user = await User.findOne({ email }).select('+passwordHash +passwordAttempts +passwordLockedUntil');
  const waitMs = lockedMs(email, user, now);
  if (waitMs > 0) return sendLocked(res, waitMs);

  const correct = await bcrypt.compare(password, user?.passwordHash ?? DUMMY_HASH);
  if (!user || !user.passwordHash || !correct || user.role !== 'admin') {
    if (await recordFailure(email, user, now)) adminAlertService.locked(user, req, user.passwordLockedUntil);
    const lockedNow = lockedMs(email, user, now);
    return lockedNow > 0 ? sendLocked(res, lockedNow) : res.status(401).json({ error: BAD_LOGIN });
  }

  await clearFailures(email, user);
  adminAlertService.signedIn(user, req);
  return res.json({
    token: signToken(user.id, { lifetime: ADMIN_TOKEN_LIFETIME }),
    expiresIn: ADMIN_TOKEN_SECONDS,
    admin: { name: user.name, email: user.email },
  });
}

const BAD_RANGE = 'Choose a range of 1d, 1w, 1m, 6m or all.';

function rangeOf(value) {
  if (value === undefined || value === '') return adminStatsService.DEFAULT_RANGE;
  return adminStatsService.isRange(value) ? value : null;
}

async function overview(req, res) {
  const range = rangeOf(req.query.range);
  if (!range) return res.status(400).json({ error: BAD_RANGE });
  return res.json(await adminStatsService.getOverview(new Date(), range));
}

async function health(req, res) {
  res.json(await adminStatsService.getServerHealth());
}

async function latestSummary(req, res) {
  res.json({ latest: await adminSummaryService.getLatest() });
}

async function summary(req, res) {
  const range = rangeOf(req.body?.range);
  if (!range) return res.status(400).json({ error: BAD_RANGE });

  const { allowed, retryAfterMs } = summaryLimiter.take(String(req.user._id));
  if (!allowed) {
    const minutes = Math.ceil(retryAfterMs / 60000);
    res.set('Retry-After', String(Math.ceil(retryAfterMs / 1000)));
    return res.status(429).json({ error: `You've reached the AI summary limit. Try again in ${minutes} min.` });
  }

  const figures = await adminStatsService.getOverview(new Date(), range);
  let text;
  try {
    text = await adminSummaryService.summarise(figures);
  } catch (err) {
    console.error('Admin summary failed:', err.message);
    return res.status(503).json({ error: 'The AI summary is unavailable right now. Try again later.' });
  }
  const latest = await adminSummaryService.saveLatest({ text, range, figuresAt: figures.generatedAt, admin: req.user });
  return res.json({ latest });
}

module.exports = { login, overview, health, latestSummary, summary, MAX_FAILED };
