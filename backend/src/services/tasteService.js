const crypto = require('crypto');

const User = require('../models/User');
const geminiService = require('./geminiService');
const { createUsageLimiter } = require('./usageLimiter');
const { otherWordsFor } = require('./foodWords');

const DAY_MS = 24 * 60 * 60 * 1000;
const MAX_TAGS = 5;
const MAX_NAMES = 30;
const NAME_MAX_LENGTH = 80;
const TAG_MAX_WORDS = 3;
const TAG_MAX_LENGTH = 30;
const MIN_WORD_LENGTH = 3;
// A cap on AI calls for the whole server.
const DAILY_AI_LIMIT = 500;

// Words in food names that say nothing about the food itself.
const NOISE_WORDS = new Set([
  'special', 'istimewa', 'set', 'biasa', 'pack', 'bungkus', 'with', 'and', 'the', 'dan', 'dengan', 'extra', 'tambah',
  'large', 'small', 'big', 'regular', 'mini', 'combo', 'free', 'new', 'promo', 'food', 'makanan', 'meal', 'pcs',
]);

const wordsOf = (text) => String(text).toLowerCase().match(/\p{L}+/gu) ?? [];
const foodWordsOf = (text) => wordsOf(text).filter((word) => word.length >= MIN_WORD_LENGTH && !NOISE_WORDS.has(word));
// The same food in either language counts as one word.
const groupKey = (word) => [word, ...otherWordsFor(word)].sort()[0];

// The food words that appear in the most names, the most recent first on a tie.
function rulesTags(names) {
  const counts = new Map();
  names.forEach((name, index) => {
    for (const word of new Set(foodWordsOf(name))) {
      const key = groupKey(word);
      const entry = counts.get(key) ?? { word, count: 0, first: index };
      entry.count += 1;
      counts.set(key, entry);
    }
  });
  return [...counts.values()]
    .sort((a, b) => b.count - a.count || a.first - b.first)
    .slice(0, MAX_TAGS)
    .map((entry) => entry.word);
}

// Keeps only tags made of words from the names themselves.
function checkAiTags(tags, names) {
  const own = new Set(names.flatMap(wordsOf));
  const kept = [];
  for (const tag of Array.isArray(tags) ? tags : []) {
    if (typeof tag !== 'string') continue;
    const words = wordsOf(tag);
    const text = words.join(' ');
    if (!words.length || words.length > TAG_MAX_WORDS || text.length > TAG_MAX_LENGTH) continue;
    if (!words.every((word) => own.has(word)) || words.every((word) => NOISE_WORDS.has(word))) continue;
    if (!kept.includes(text)) kept.push(text);
  }
  return kept.slice(0, MAX_TAGS);
}

function cleanNames(names) {
  const seen = new Set();
  const kept = [];
  for (const name of names) {
    const text = String(name ?? '').trim().replace(/\s+/g, ' ').slice(0, NAME_MAX_LENGTH);
    const key = text.toLowerCase();
    if (!text || seen.has(key)) continue;
    seen.add(key);
    kept.push(text);
    if (kept.length >= MAX_NAMES) break;
  }
  return kept;
}

// The same foods give the same key, whatever their order.
const namesKeyOf = (names) => crypto
  .createHash('sha256')
  .update([...names].map((name) => name.toLowerCase()).sort().join('\n'))
  .digest('hex');

const saveToUser = (userId, fields) => User.updateOne(
  { _id: userId },
  { $set: Object.fromEntries(Object.entries(fields).map(([key, value]) => [`taste.${key}`, value])) }
);

function createTaste({ now = Date.now, gemini = geminiService, save = saveToUser } = {}) {
  const daily = createUsageLimiter({ limit: DAILY_AI_LIMIT, windowMs: DAY_MS, now });
  const running = new Map();

  // At most once a day per customer, and never while a call is running.
  function aiAllowed(key, taste) {
    if (running.has(key)) return false;
    return !taste.aiAt || now() - new Date(taste.aiAt).getTime() >= DAY_MS;
  }

  function startAi(userId, key, names, basedOn, namesKey) {
    const job = (async () => {
      try {
        await save(userId, { aiAt: new Date(now()) });
        const tags = checkAiTags(await gemini.findTasteTags(names), names);
        if (tags.length) await save(userId, { tags, source: 'ai', basedOn, namesKey });
      } catch (err) {
        console.error('Taste tags used word rules:', err.name, err.message);
      }
    })().finally(() => running.delete(key));
    running.set(key, job);
  }

  // The customer's food tags. [latest] is the time of their newest order or favourite, and
  // [loadNames] gives the food names, newest first. The AI reads the names only when they
  // differ from the ones it last read.
  async function tagsFor(user, { latest, loadNames }) {
    if (!latest) return [];
    const taste = user.taste ?? {};
    const key = String(user._id);
    const current = taste.basedOn && new Date(taste.basedOn).getTime() >= new Date(latest).getTime();
    const settled = taste.source === 'ai' || !aiAllowed(key, taste);
    if (taste.tags?.length && current && settled) return taste.tags;

    const names = cleanNames(await loadNames());
    const namesKey = namesKeyOf(names);
    const sameNames = Boolean(taste.tags?.length) && taste.namesKey === namesKey;
    let tags = taste.tags ?? [];
    if (!sameNames) {
      tags = rulesTags(names);
      await save(user._id, { tags, source: 'rules', basedOn: latest, namesKey });
    } else if (!current) {
      await save(user._id, { basedOn: latest });
    }
    const aiRead = sameNames && taste.source === 'ai';
    if (!aiRead && names.length && aiAllowed(key, taste) && daily.take('all').allowed) {
      startAi(user._id, key, names, latest, namesKey);
    }
    return tags;
  }

  // Waits for AI calls still running; for tests.
  const idle = () => Promise.all(running.values());

  return { tagsFor, idle };
}

module.exports = { createTaste, rulesTags, checkAiTags, cleanNames, namesKeyOf, MAX_TAGS, DAILY_AI_LIMIT };
