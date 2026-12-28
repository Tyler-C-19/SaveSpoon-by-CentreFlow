const { test } = require('node:test');
const assert = require('node:assert/strict');

const {
  scoreStages,
  fitsPrefsMatch,
  tagPattern,
  WEIGHTS,
  MAX_SCORE,
  TERM_FIELDS,
} = require('../src/services/foodScore');

// Evaluates the expressions the score uses, so its stages can run on plain objects.
function evaluate(expr, doc) {
  if (typeof expr === 'string' && expr.startsWith('$')) {
    return expr.slice(1).split('.').reduce((value, key) => value?.[key], doc);
  }
  if (expr === null || typeof expr !== 'object' || expr instanceof Date) return expr;
  if (Array.isArray(expr)) return expr.map((item) => evaluate(item, doc));
  const [op, args] = Object.entries(expr)[0];
  const values = () => args.map((item) => evaluate(item, doc));
  switch (op) {
    case '$add':
      return values().reduce((sum, value) => sum + value, 0);
    case '$subtract': {
      const [a, b] = values();
      return a - b;
    }
    case '$multiply':
      return values().reduce((product, value) => product * value, 1);
    case '$divide': {
      const [a, b] = values();
      return a / b;
    }
    case '$min':
      return Math.min(...values());
    case '$max':
      return Math.max(...values());
    case '$cond':
      return evaluate(args[0], doc) ? evaluate(args[1], doc) : evaluate(args[2], doc);
    case '$ifNull':
      return evaluate(args[0], doc) ?? evaluate(args[1], doc);
    case '$gt': {
      const [a, b] = values();
      return a > b;
    }
    case '$gte': {
      const [a, b] = values();
      return a >= b;
    }
    case '$ne': {
      const [a, b] = values();
      return a !== b;
    }
    case '$or':
      return args.some((item) => evaluate(item, doc));
    case '$in': {
      const [value, list] = values();
      return list.map(String).includes(String(value));
    }
    case '$size':
      return evaluate(args, doc).length;
    case '$setIntersection': {
      const [a, b] = values();
      return a.filter((item) => b.includes(item));
    }
    case '$regexMatch':
      return new RegExp(args.regex, args.options).test(evaluate(args.input, doc));
    default:
      throw new Error(`Unsupported ${op}`);
  }
}

function score(listing, options) {
  let row = listing;
  for (const stage of scoreStages(options)) {
    row = {
      ...row,
      ...Object.fromEntries(Object.entries(stage.$addFields).map(([key, expr]) => [key, evaluate(expr, row)])),
    };
  }
  return row;
}

const NOW = new Date('2026-12-21T04:00:00Z');
const minutesFromNow = (minutes) => new Date(NOW.getTime() + minutes * 60000);

const listing = (fields = {}) => ({
  _id: 'l1',
  vendor: 'v1',
  title: 'Mee Goreng',
  category: 'Noodles',
  isHalal: true,
  allergens: [],
  originalPrice: 5,
  discountedPrice: 5,
  quantityAvailable: 20,
  pickupEnd: minutesFromNow(600),
  vendorProfile: { stallName: 'Kafe Cendana' },
  ...fields,
});

const points = (row, term) => row[TERM_FIELDS[term]];
const context = (fields = {}) => ({
  favourites: [], stalls: [], categories: [], tags: [], prefs: { halalOnly: false, avoid: [] }, ...fields,
});

test('plain food far from ending scores nothing', () => {
  const row = score(listing(), { now: NOW });
  assert.equal(row._foodScore, 0);
});

test('ending soon is full at 30 minutes left and nothing from 3 hours', () => {
  for (const [minutes, expected] of [[10, 20], [30, 20], [105, 10], [180, 0], [300, 0]]) {
    const row = score(listing({ pickupEnd: minutesFromNow(minutes) }), { now: NOW });
    assert.equal(points(row, 'ending'), expected, `${minutes} min`);
  }
});

test('the discount gives its share of 20 points, and none without an original price', () => {
  assert.equal(points(score(listing({ originalPrice: 10, discountedPrice: 6 }), { now: NOW }), 'discount'), 8);
  assert.equal(points(score(listing({ originalPrice: 0, discountedPrice: 3 }), { now: NOW }), 'discount'), 0);
});

test('low stock counts only from 5 left, most for the last one', () => {
  for (const [left, expected] of [[1, 10], [3, 6], [5, 2], [6, 0], [30, 0]]) {
    assert.equal(points(score(listing({ quantityAvailable: left }), { now: NOW }), 'stock'), expected, `${left} left`);
  }
});

test('distance counts only with a location: full within 300 m, nothing from 2 km', () => {
  for (const [metres, expected] of [[100, 15], [300, 15], [1150, 7.5], [2000, 0], [4000, 0]]) {
    const row = score(listing({ _distance: metres }), { now: NOW, near: [103.6, 1.5] });
    assert.equal(points(row, 'distance'), expected, `${metres} m`);
  }
  assert.equal(points(score(listing({ _distance: 100 }), { now: NOW }), 'distance'), 0);
});

test('favourites, stalls and categories the customer collected from add points', () => {
  const row = score(listing(), {
    now: NOW,
    context: context({ favourites: ['l1'], stalls: ['v1'], categories: ['Noodles'] }),
  });
  assert.equal(points(row, 'favourite'), WEIGHTS.favourite);
  assert.equal(points(row, 'stall'), WEIGHTS.stall);
  assert.equal(points(row, 'category'), WEIGHTS.category);
  assert.equal(row._foodScore, 30);

  const other = score(listing({ _id: 'l2', vendor: 'v2', category: 'Rice' }), {
    now: NOW,
    context: context({ favourites: ['l1'], stalls: ['v1'], categories: ['Noodles'] }),
  });
  assert.equal(other._foodScore, 0);
});

test('a taste tag matches at the start of a word, in either language', () => {
  const tags = ['ayam', 'nasi lemak'];
  const scored = (title) => points(score(listing({ title }), { now: NOW, context: context({ tags }) }), 'taste');
  assert.equal(scored('Ayam Penyet'), WEIGHTS.taste);
  assert.equal(scored('Fried Chicken Wings'), WEIGHTS.taste);
  assert.equal(scored('Nasi  Lemak Biasa'), WEIGHTS.taste);
  assert.equal(scored('Nasi Goreng'), 0);
  assert.equal(scored('Kayam'), 0);
  assert.ok(new RegExp(tagPattern('teh (c)'), 'i').test('Teh (C) Ais'));
});

test('the rating counts only once a stall has 3 ratings, and is absent until ratings exist', () => {
  const rated = (vendorProfile) => points(score(listing({ vendorProfile }), { now: NOW }), 'rating');
  assert.equal(rated({ stallName: 'A' }), 0);
  assert.equal(rated({ ratingAverage: 5, ratingCount: 2 }), 0);
  assert.equal(rated({ ratingAverage: 5, ratingCount: 3 }), WEIGHTS.rating);
  assert.equal(rated({ ratingAverage: 4, ratingCount: 10 }), 2.5);
  assert.equal(rated({ ratingAverage: 2, ratingCount: 10 }), 0);
});

test('the total is capped at 100', () => {
  const row = score(
    listing({
      pickupEnd: minutesFromNow(5),
      originalPrice: 10,
      discountedPrice: 1,
      quantityAvailable: 1,
      _distance: 50,
      vendorProfile: { ratingAverage: 5, ratingCount: 9 },
    }),
    { now: NOW, near: [103.6, 1.5], context: context({ favourites: ['l1'], stalls: ['v1'], categories: ['Noodles'], tags: ['mee'] }) }
  );
  assert.equal(row._foodScore, MAX_SCORE);
});

test('food that goes against the preferences always ranks below food that fits', () => {
  const prefs = { halalOnly: true, avoid: ['peanut'] };
  const best = listing({
    isHalal: false,
    pickupEnd: minutesFromNow(5),
    originalPrice: 10,
    discountedPrice: 1,
    quantityAvailable: 1,
  });
  const nutty = listing({ allergens: ['peanut', 'egg'], pickupEnd: minutesFromNow(5), quantityAvailable: 1 });
  const plain = listing();
  const scoreOf = (item) => score(item, { now: NOW, context: context({ prefs }) })._foodScore;
  assert.ok(scoreOf(best) < scoreOf(plain));
  assert.ok(scoreOf(nutty) < scoreOf(plain));
  assert.equal(scoreOf(plain), 0);
});

test('without preferences nothing is pushed down', () => {
  const row = score(listing({ isHalal: false, allergens: ['peanut'] }), { now: NOW, context: context() });
  assert.equal(row._foodScore, 0);
});

test('the preference match leaves out non-halal food and avoided allergens', () => {
  assert.deepEqual(fitsPrefsMatch({ halalOnly: true, avoid: ['egg'] }), { isHalal: true, allergens: { $nin: ['egg'] } });
  assert.deepEqual(fitsPrefsMatch({ halalOnly: false, avoid: [] }), {});
  assert.deepEqual(fitsPrefsMatch(undefined), {});
});
