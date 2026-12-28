const { LOW_STOCK_LIMIT } = require('../models/listingOptions');
const { otherWordsFor } = require('./foodWords');

// Points for each reason to show a listing first. The total is capped at MAX_SCORE.
const WEIGHTS = {
  ending: 20,
  discount: 20,
  stock: 10,
  distance: 15,
  favourite: 15,
  stall: 10,
  category: 5,
  taste: 10,
  rating: 5,
};
const MAX_SCORE = 100;
// Food that goes against the customer's preferences always ends up below food that doesn't.
const CLASH_PENALTY = 2 * MAX_SCORE;
const ENDING_MINUTES = { full: 30, none: 180 };
const DISTANCE_METRES = { full: 300, none: 2000 };
const RATING = { minCount: 3, from: 3, to: 5 };

const TERM_FIELDS = Object.fromEntries(
  Object.keys(WEIGHTS).map((term) => [term, `_points${term[0].toUpperCase()}${term.slice(1)}`])
);

const NOT_WORD = '[^a-z0-9]';
const escapeRegex = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

const clamp01 = (expr) => ({ $min: [1, { $max: [0, expr] }] });
// 1 at [full] or better, falling to 0 at [none].
const falling = (value, full, none) => clamp01({ $divide: [{ $subtract: [none, value] }, none - full] });
const weighted = (term, share) => ({ $multiply: [WEIGHTS[term], share] });
const pointsIf = (condition, points) => ({ $cond: [condition, points, 0] });
const inList = (field, values) => (values.length ? { $in: [field, values] } : false);

// A tag matches at the start of a word in the title, in either language for a single food word.
function tagPattern(tag) {
  const words = tag.toLowerCase().split(/\s+/).filter(Boolean);
  const options = words.length === 1 ? [words[0], ...otherWordsFor(words[0])] : [words.join(' ')];
  return `(^|${NOT_WORD})(${options.map((option) => escapeRegex(option).replace(/ /g, '\\s+')).join('|')})`;
}

function titleMatches(tags) {
  if (!tags.length) return false;
  return {
    $regexMatch: { input: { $ifNull: ['$title', ''] }, regex: tags.map(tagPattern).join('|'), options: 'i' },
  };
}

// The listing's points for each reason. Personal reasons are 0 without a [context].
// Needs the stall joined as vendorProfile, and _distance when [near] is set.
function termStages({ now, near = null, context = null }) {
  const minutesLeft = { $divide: [{ $subtract: ['$pickupEnd', now] }, 60000] };
  const saving = {
    $cond: [
      { $gt: ['$originalPrice', 0] },
      { $divide: [{ $subtract: ['$originalPrice', '$discountedPrice'] }, '$originalPrice'] },
      0,
    ],
  };
  const ratingCount = { $ifNull: ['$vendorProfile.ratingCount', 0] };
  const ratingAverage = { $ifNull: ['$vendorProfile.ratingAverage', 0] };
  const terms = {
    ending: weighted('ending', falling(minutesLeft, ENDING_MINUTES.full, ENDING_MINUTES.none)),
    discount: weighted('discount', clamp01(saving)),
    stock: weighted('stock', falling('$quantityAvailable', 1, LOW_STOCK_LIMIT + 1)),
    distance: near ? weighted('distance', falling('$_distance', DISTANCE_METRES.full, DISTANCE_METRES.none)) : 0,
    favourite: pointsIf(inList('$_id', context?.favourites ?? []), WEIGHTS.favourite),
    stall: pointsIf(inList('$vendor', context?.stalls ?? []), WEIGHTS.stall),
    category: pointsIf(inList('$category', context?.categories ?? []), WEIGHTS.category),
    taste: pointsIf(titleMatches(context?.tags ?? []), WEIGHTS.taste),
    rating: pointsIf(
      { $gte: [ratingCount, RATING.minCount] },
      weighted('rating', clamp01({ $divide: [{ $subtract: [ratingAverage, RATING.from] }, RATING.to - RATING.from] }))
    ),
  };
  return Object.fromEntries(Object.entries(terms).map(([term, expr]) => [TERM_FIELDS[term], expr]));
}

// Matches food that goes against the preferences; false when there are none.
function clashExpression(prefs) {
  const clashes = [];
  if (prefs?.halalOnly) clashes.push({ $ne: ['$isHalal', true] });
  if (prefs?.avoid?.length) {
    clashes.push({ $gt: [{ $size: { $setIntersection: [{ $ifNull: ['$allergens', []] }, prefs.avoid] } }, 0] });
  }
  if (!clashes.length) return false;
  return clashes.length === 1 ? clashes[0] : { $or: clashes };
}

// The listing conditions that leave out food going against the preferences.
function fitsPrefsMatch(prefs) {
  const match = {};
  if (prefs?.halalOnly) match.isHalal = true;
  if (prefs?.avoid?.length) match.allergens = { $nin: prefs.avoid };
  return match;
}

// Adds _foodScore: the capped total, pushed down for food that goes against the preferences.
function scoreStages({ now, near = null, context = null }) {
  const total = { $min: [MAX_SCORE, { $add: Object.values(TERM_FIELDS).map((field) => `$${field}`) }] };
  const clash = clashExpression(context?.prefs);
  return [
    { $addFields: termStages({ now, near, context }) },
    { $addFields: { _foodScore: clash ? { $subtract: [total, pointsIf(clash, CLASH_PENALTY)] } : total } },
  ];
}

module.exports = {
  WEIGHTS,
  MAX_SCORE,
  CLASH_PENALTY,
  ENDING_MINUTES,
  DISTANCE_METRES,
  RATING,
  TERM_FIELDS,
  scoreStages,
  fitsPrefsMatch,
  tagPattern,
};
