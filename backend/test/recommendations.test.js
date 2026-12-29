// These tests replace database calls with mocks and never connect to the shared database.
const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const { query, call } = require('./testServer');
const User = require('../src/models/User');
const Listing = require('../src/models/Listing');
const Order = require('../src/models/Order');
const Favourite = require('../src/models/Favourite');
const geminiService = require('../src/services/geminiService');
const { signToken } = require('../src/services/tokenService');
const { scoreContext, savedToday } = require('../src/services/recommendationService');
const { TERM_FIELDS } = require('../src/services/foodScore');

const URL = '/api/listings/recommendations';
const id = () => new mongoose.Types.ObjectId();
const stage = (pipeline, name) => pipeline.find((item) => name in item)?.[name];

// A query result that also supports .sort() and .limit(), like Mongoose.
function rows(docs) {
  const promise = Promise.resolve(docs);
  promise.sort = () => promise;
  promise.limit = () => promise;
  return promise;
}

let customer;
let token;
let pipelines;
let answers;
let savedRows;
let orders;
let favourites;

function signedInAs(role, extra = {}) {
  customer = new User({ name: 'Test', email: `${role}@example.com`, role, emailVerified: true, ...extra });
  mock.method(User, 'findById', () => query(customer));
  return signToken(customer.id);
}

const isRunningOut = (pipeline) => pipeline[0].$match.quantityAvailable?.$lte !== undefined;
const isSavedToday = (pipeline) => pipeline.some((item) => item.$addFields?._savedToday);

beforeEach(() => {
  mock.restoreAll();
  token = signedInAs('customer');
  pipelines = [];
  answers = { runningOut: [], forYou: [], savedToday: [] };
  savedRows = [];
  orders = [];
  favourites = [];
  mock.method(Listing, 'aggregate', async (pipeline) => {
    pipelines.push(pipeline);
    if (isRunningOut(pipeline)) return answers.runningOut;
    if (isSavedToday(pipeline)) return answers.savedToday;
    return answers.forYou;
  });
  mock.method(Order, 'aggregate', async () => savedRows);
  mock.method(Order, 'find', () => rows(orders));
  mock.method(Favourite, 'find', () => rows(favourites));
  mock.method(Listing, 'find', async () => []);
  mock.method(User, 'updateOne', async () => ({}));
  mock.method(console, 'error', () => {});
  mock.method(geminiService, 'findTasteTags', async () => {
    throw new Error('not in tests');
  });
});

const forYouPipeline = () => pipelines.find((item) => !isRunningOut(item) && !isSavedToday(item));

test('recommendations are for customers only', async () => {
  mock.restoreAll();
  assert.equal((await call(URL)).status, 401);
  for (const role of ['vendor', 'admin']) {
    const other = signedInAs(role);
    assert.equal((await call(URL, { token: other })).status, 403, role);
  }
});

test('a location that is not valid is refused', async () => {
  for (const params of ['lat=abc&lng=103.6', 'lat=1.55', 'lat=91&lng=103']) {
    assert.equal((await call(`${URL}?${params}`, { token })).status, 400, params);
  }
  assert.equal(pipelines.length, 0);
});

test('For You ranks food on sale by score, 6 at most, leaving out Running Out Soon', async () => {
  const low = id();
  answers.runningOut = [{ _id: low }];
  const res = await call(URL, { token });
  assert.equal(res.status, 200);

  const pipeline = forYouPipeline();
  const match = pipeline[0].$match;
  assert.equal(match.status, 'active');
  assert.deepEqual(match._id, { $nin: [low] });
  assert.equal(match.isHalal, undefined);
  assert.deepEqual(stage(pipeline, '$sort'), { _foodScore: -1, _listedAt: -1, _id: -1 });
  assert.equal(stage(pipeline, '$limit'), 6);
  assert.ok(pipeline.some((item) => item.$addFields?._foodScore));
  assert.equal(pipeline.some((item) => item.$addFields?._distance), false);
});

test("For You leaves out food that goes against the customer's preferences", async () => {
  token = signedInAs('customer', { foodPrefs: { halalOnly: true, avoid: ['peanut'] } });
  await call(URL, { token });
  const match = forYouPipeline()[0].$match;
  assert.equal(match.isHalal, true);
  assert.deepEqual(match.allergens, { $nin: ['peanut'] });
});

test('with a location, distance is worked out for the score', async () => {
  await call(`${URL}?lat=1.5591&lng=103.6382`, { token });
  const distance = forYouPipeline().find((item) => item.$addFields?._distance);
  assert.ok(distance);
});

test('For You items come without the score or its working fields', async () => {
  answers.forYou = [{ _id: id(), title: 'Nasi Lemak', stallName: 'Warung Pak Din' }];
  const res = await call(URL, { token });
  const [item] = res.body.forYou;
  assert.equal(item.title, 'Nasi Lemak');
  assert.equal('reason' in item, false);
  const project = stage(forYouPipeline(), '$project');
  for (const field of ['_foodScore', TERM_FIELDS.ending, '_distance', 'vendorProfile']) {
    assert.equal(field in project, false, field);
  }
});

test('Others Saved These Today needs at least 3 items saved today', async () => {
  savedRows = [{ _id: id(), saved: 4 }, { _id: id(), saved: 2 }];
  const res = await call(URL, { token });
  assert.deepEqual(res.body.savedMostToday, []);
  assert.equal(pipelines.some(isSavedToday), false);
});

test('Others Saved These Today lists food still on sale by meals saved today, then score', async () => {
  const ids = [id(), id(), id()];
  savedRows = [{ _id: ids[0], saved: 5 }, { _id: ids[1], saved: 3 }, { _id: ids[2], saved: 1 }];
  answers.savedToday = ids.map((item, index) => ({ _id: item, title: `Item ${index}`, _savedToday: 5 - index, _foodScore: 1 }));
  const res = await call(URL, { token });

  const pipeline = pipelines.find(isSavedToday);
  assert.deepEqual(pipeline[0].$match._id, { $in: ids });
  assert.equal(pipeline[0].$match.status, 'active');
  assert.deepEqual(stage(pipeline, '$sort'), { _savedToday: -1, _foodScore: -1, _listedAt: -1, _id: -1 });
  assert.equal(stage(pipeline, '$limit'), 6);
  assert.deepEqual(res.body.savedMostToday.map((item) => item.savedToday), [5, 4, 3]);
  assert.equal('_savedToday' in res.body.savedMostToday[0], false);
});

test('Others Saved These Today hides when fewer than 3 of those items are still on sale', async () => {
  savedRows = [{ _id: id(), saved: 5 }, { _id: id(), saved: 3 }, { _id: id(), saved: 1 }];
  answers.savedToday = [{ _id: id(), _savedToday: 5 }, { _id: id(), _savedToday: 3 }];
  const res = await call(URL, { token });
  assert.deepEqual(res.body.savedMostToday, []);
});

test("meals saved today count placed orders since the start of today's Malaysia day", async () => {
  const now = new Date('2026-12-21T17:30:00Z');
  await savedToday(now);
  const [pipeline] = Order.aggregate.mock.calls[0].arguments;
  assert.deepEqual(pipeline[0].$match.status, { $in: ['pending', 'confirmed', 'completed'] });
  assert.deepEqual(pipeline[0].$match.createdAt, { $gte: new Date('2026-12-21T16:00:00Z') });
  assert.deepEqual(stage(pipeline, '$group'), { _id: '$listing', saved: { $sum: '$quantity' } });
});

test('the score knows favourites, and only stalls and categories the customer collected from', async () => {
  const [v1, v2, l1] = [id(), id(), id()];
  orders = [
    { vendor: v1, category: 'Rice', itemName: 'Nasi Lemak', status: 'completed', createdAt: new Date() },
    { vendor: v1, category: 'Drinks', itemName: 'Teh', status: 'completed', createdAt: new Date() },
    { vendor: v2, category: 'Noodles', itemName: 'Mee', status: 'pending', createdAt: new Date() },
  ];
  favourites = [{ listing: l1, createdAt: new Date() }];
  const user = new User({
    name: 'A', email: 'a@example.com', role: 'customer', foodPrefs: { halalOnly: true, avoid: ['egg'] }, taste: { tags: ['nasi'] },
  });
  const context = await scoreContext(user, { now: new Date() });

  assert.deepEqual(context.favourites, [l1]);
  assert.deepEqual(context.stalls, [v1]);
  assert.deepEqual(context.categories, ['Rice', 'Drinks']);
  assert.deepEqual(context.prefs, { halalOnly: true, avoid: ['egg'] });
  assert.deepEqual(context.tags, ['nasi']);
  const [filter, fields] = Order.find.mock.calls[0].arguments;
  assert.deepEqual(filter.status, { $in: ['pending', 'confirmed', 'completed'] });
  assert.equal(fields, 'vendor category itemName status createdAt');
});

test('taste tags are refreshed from order and favourite names, newest first', async () => {
  const listing = id();
  orders = [{ vendor: id(), category: 'Rice', itemName: 'Nasi Lemak', status: 'completed', createdAt: new Date('2026-12-20') }];
  favourites = [{ listing, createdAt: new Date('2026-12-21') }];
  Listing.find.mock.mockImplementation(async () => [{ _id: listing, title: 'Mee Goreng' }]);
  const tagsFor = mock.fn(async (user, { latest, loadNames }) => {
    assert.deepEqual(latest, new Date('2026-12-21'));
    assert.deepEqual(await loadNames(), ['Mee Goreng', 'Nasi Lemak']);
    return ['mee'];
  });

  const context = await scoreContext(customer, { refreshTaste: true, tasteTags: { tagsFor } });
  assert.deepEqual(context.tags, ['mee']);
  assert.equal(tagsFor.mock.callCount(), 1);
});

test('the For You search sort uses what the score knows about the customer', async () => {
  const favourite = id();
  favourites = [{ listing: favourite, createdAt: new Date() }];
  const res = await call('/api/listings/search?category=Rice', { token });
  assert.equal(res.status, 200);
  const [pipeline] = pipelines;
  const terms = pipeline.find((item) => item.$addFields?.[TERM_FIELDS.favourite]).$addFields;
  assert.deepEqual(terms[TERM_FIELDS.favourite].$cond[0], { $in: ['$_id', [favourite]] });
});

test('Best Match never loads the customer history', async () => {
  await call('/api/listings/search?q=nasi', { token });
  assert.equal(Order.find.mock.callCount(), 0);
  assert.equal(Favourite.find.mock.callCount(), 0);
});
