const geminiService = require('./geminiService');
const { readSentence, ALLERGEN_WORDS } = require('./searchSentence');
const { createUsageLimiter } = require('./usageLimiter');
const { CAMPUS_PLACES, PLACE_IDS, placeById } = require('./campusPlaces');
const { CATEGORIES, ALLERGENS, OTHER_ALLERGEN_PATTERN, MAX_OTHER_ALLERGENS } = require('../models/listingOptions');
const { parseFilters, SORTS, MAX_PRICE_LIMIT } = require('../validators/searchFilters');

const HOUR_MS = 60 * 60 * 1000;
const PER_USER_LIMIT = 30;
const DAILY_LIMIT = 800;
const CACHE_MS = HOUR_MS;
const CACHE_SIZE = 500;
const KEYWORD_MAX_LENGTH = 50;
// Near a campus place means about a 6-minute walk.
const PLACE_RADIUS_METRES = 500;
const AI_SORTS = SORTS.filter((sort) => !['best', 'nearest', 'recommended'].includes(sort));
const PLACE_LIST = CAMPUS_PLACES.map((place) => `${place.id}: ${place.aliases.join(', ')}`).join('\n');

// Words that name no food or stall, so they never narrow the search.
const GENERIC_WORDS = new Set([
  'food', 'foods', 'makanan', 'makan', 'meal', 'meals', 'dish', 'dishes', 'something', 'anything', 'eat',
  'breakfast', 'lunch', 'dinner', 'supper', 'sarapan',
]);

const words = (text) => text.toLowerCase().match(/[\p{L}\p{N}]+(?:['-][\p{L}\p{N}]+)*/gu) ?? [];

function shortKeyword(text) {
  let keyword = '';
  for (const word of text.split(' ').filter(Boolean)) {
    const next = keyword ? `${keyword} ${word}` : word;
    if (next.length > KEYWORD_MAX_LENGTH) break;
    keyword = next;
  }
  return keyword || text.slice(0, KEYWORD_MAX_LENGTH).trim();
}

const unique = (values) => [...new Set(values)];

// Keeps only what the filters allow. The keyword may only use the customer's own words.
function checkAnswer(answer, text) {
  const own = new Set(words(text));
  const list = (value, allowed) => unique(Array.isArray(value) ? value.filter((item) => allowed.includes(item)) : []);
  const price = Number(answer.maxPrice);
  // Other words for a listed allergen, such as kacang, go into avoid.
  const other = (Array.isArray(answer.otherAvoid) ? answer.otherAvoid : [])
    .filter((item) => typeof item === 'string')
    .map((item) => item.trim().toLowerCase());
  const named = other.map((item) => ALLERGEN_WORDS[item] ?? item);
  return {
    keyword: typeof answer.keyword === 'string'
      ? words(answer.keyword).filter((word) => own.has(word) && !GENERIC_WORDS.has(word)).join(' ')
      : '',
    categories: list(answer.categories, CATEGORIES),
    halal: answer.halal === true,
    maxPrice: answer.maxPrice != null && Number.isFinite(price) && price > 0 && price <= MAX_PRICE_LIMIT
      ? Math.round(price * 100) / 100
      : null,
    avoid: unique([...list(answer.avoid, ALLERGENS), ...named.filter((item) => ALLERGENS.includes(item))]),
    otherAvoid: unique(
      named.filter((item) => OTHER_ALLERGEN_PATTERN.test(item) && !ALLERGENS.includes(item))
    ).slice(0, MAX_OTHER_ALLERGENS),
    openNow: answer.openNow === true,
    takesCard: answer.takesCard === true,
    favourites: answer.favourites === true,
    sort: AI_SORTS.includes(answer.sort) ? answer.sort : null,
    place: answer.place === 'me' || PLACE_IDS.includes(answer.place) ? answer.place : null,
  };
}

const coordinate = (value) => value.toFixed(3);

// Builds the same query the app sends for Search, keeping each part only if the filter check accepts it.
function toQuery(found, { text, here }) {
  const parts = [];
  if (found.categories.length) parts.push({ category: found.categories.join(',') });
  if (found.halal) parts.push({ halal: '1' });
  if (found.maxPrice !== null) parts.push({ maxPrice: found.maxPrice.toFixed(2) });
  if (found.avoid.length) parts.push({ avoid: found.avoid.join(',') });
  if (found.favourites) parts.push({ favourites: '1' });
  if (found.openNow) parts.push({ openNow: '1' });
  if (found.takesCard) parts.push({ card: '1' });

  let place = null;
  let needsLocation = false;
  if (found.place === 'me') {
    if (here) parts.push({ sort: 'nearest', lat: coordinate(here[1]), lng: coordinate(here[0]) });
    else needsLocation = true;
  } else if (found.place) {
    place = placeById(found.place);
    parts.push({
      sort: 'nearest',
      lat: coordinate(place.point[1]),
      lng: coordinate(place.point[0]),
      within: String(PLACE_RADIUS_METRES),
    });
  } else if (found.sort) {
    parts.push({ sort: found.sort });
  }

  let keyword = shortKeyword(found.keyword.trim());
  if (!keyword && !parts.length) keyword = shortKeyword(text);

  const query = keyword ? { q: keyword } : {};
  for (const part of parts) {
    if (!parseFilters({ ...query, ...part }).error) Object.assign(query, part);
    else if (part.sort === 'nearest') place = null;
  }
  return { query, place, nearMe: found.place === 'me' && !needsLocation, needsLocation };
}

function createSmartSearch({ now = Date.now, gemini = geminiService } = {}) {
  const userLimiter = createUsageLimiter({ limit: PER_USER_LIMIT, windowMs: HOUR_MS, now });
  const dailyLimiter = createUsageLimiter({ limit: DAILY_LIMIT, windowMs: 24 * HOUR_MS, now });
  const cache = new Map();

  function cached(key) {
    const entry = cache.get(key);
    if (!entry) return null;
    if (entry.expiresAt <= now()) {
      cache.delete(key);
      return null;
    }
    return entry.found;
  }

  function remember(key, found) {
    cache.delete(key);
    cache.set(key, { found, expiresAt: now() + CACHE_MS });
    if (cache.size > CACHE_SIZE) cache.delete(cache.keys().next().value);
  }

  async function read(text, userId) {
    const key = text.toLowerCase();
    const saved = cached(key);
    if (saved) return { found: saved, source: 'ai' };
    if (!userLimiter.take(userId).allowed || !dailyLimiter.take('all').allowed) {
      return { found: readSentence(text), source: 'rules' };
    }
    try {
      const answer = await gemini.understandSearch(text, {
        categories: CATEGORIES,
        sorts: AI_SORTS,
        placeIds: PLACE_IDS,
        placeList: PLACE_LIST,
      });
      const found = checkAnswer(answer, text);
      remember(key, found);
      return { found, source: 'ai' };
    } catch (err) {
      console.error('Smart search used word rules:', err.name, err.message);
      return { found: readSentence(text), source: 'rules' };
    }
  }

  // The search query a sentence asks for, and what was understood, for the chips.
  async function understand(text, { userId, here }) {
    const { found, source } = await read(text, userId);
    const { query, place, nearMe, needsLocation } = toQuery(found, { text, here });
    const { q, lat, lng, within, ...filters } = query;
    return {
      query,
      understood: {
        source,
        keyword: q ?? '',
        filters,
        place: place ? { id: place.id, name: place.name, lat: Number(lat), lng: Number(lng), within: Number(within) } : null,
        nearMe,
        needsLocation,
        cantFilter: found.otherAvoid,
      },
    };
  }

  return { understand };
}

module.exports = { createSmartSearch, checkAnswer, toQuery, PER_USER_LIMIT, DAILY_LIMIT, PLACE_RADIUS_METRES };
