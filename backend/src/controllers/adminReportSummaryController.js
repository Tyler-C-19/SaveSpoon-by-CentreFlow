const mongoose = require('mongoose');
const reportSummaryService = require('../services/reportSummaryService');
const { createUsageLimiter } = require('../services/usageLimiter');

const HOUR_MS = 60 * 60 * 1000;
const LIMIT_PER_HOUR = 30;
const limiter = createUsageLimiter({ limit: LIMIT_PER_HOUR, windowMs: HOUR_MS });
const CHOOSE = { error: 'Choose one stall or one customer.' };
const NOT_FOUND = { error: "This account doesn't exist any more." };

// Exactly one of stall or customer, as an ID: summaries are never looked up by name.
function targetOf(source) {
  const { stall, customer } = source ?? {};
  const given = [['stall', stall], ['customer', customer]].filter(([, id]) => id !== undefined && id !== '');
  if (given.length !== 1) return null;
  const [[kind, id]] = given;
  return typeof id === 'string' && mongoose.isValidObjectId(id) ? { kind, id } : null;
}

async function latest(req, res) {
  const target = targetOf(req.query);
  if (!target) return res.status(400).json(CHOOSE);
  const found = await reportSummaryService.current(target.kind, target.id);
  if (!found) return res.status(404).json(NOT_FOUND);
  return res.json(found);
}

async function summarise(req, res) {
  const target = targetOf(req.body);
  if (!target) return res.status(400).json(CHOOSE);

  const { allowed, retryAfterMs } = limiter.take(String(req.user._id));
  if (!allowed) {
    const minutes = Math.ceil(retryAfterMs / 60000);
    res.set('Retry-After', String(Math.ceil(retryAfterMs / 1000)));
    return res.status(429).json({ error: `You've reached the AI summary limit. Try again in ${minutes} min.` });
  }

  try {
    const result = await reportSummaryService.summarise({ ...target, admin: req.user });
    return res.status(result.status).json(result.body);
  } catch (err) {
    console.error('Report summary failed:', err.message);
    return res.status(503).json({ error: 'The AI summary is unavailable right now. Try again later.' });
  }
}

module.exports = { latest, summarise, LIMIT_PER_HOUR };
