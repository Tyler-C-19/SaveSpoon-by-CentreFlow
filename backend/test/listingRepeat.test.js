// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const Listing = require('../src/models/Listing');
const SalesRecord = require('../src/models/SalesRecord');
const Order = require('../src/models/Order');
const notifications = require('../src/services/notificationService');
const repeats = require('../src/services/listingRepeatService');
const { signToken } = require('../src/services/tokenService');
const { repeatError, repeatFrom, listingError } = require('../src/validators/listingValidators');
const { call, tomorrowAt } = require('./testServer');

const makeUser = (role) => new User({ name: 'Test', email: `${role}@example.com`, role, emailVerified: true });
const myt = (text) => new Date(`${text}+08:00`);
const EVERY_DAY = [1, 2, 3, 4, 5, 6, 7];

const vendorUser = makeUser('vendor');
const vendor = {
  _id: new mongoose.Types.ObjectId(),
  user: vendorUser._id,
  stallName: 'Warung Pak Din',
  address: 'Arked Meranti, UTM',
  location: { coordinates: [103.6385, 1.559] },
};

// Monday 14 December 2026, 5 to 7 PM in Malaysia, unless changed.
const makeListing = (overrides = {}) => new Listing({
  vendor: vendor._id,
  title: 'Nasi Lemak',
  category: 'Rice',
  isHalal: true,
  originalPrice: 8,
  discountedPrice: 4.5,
  quantityAvailable: 2,
  soldCount: 10,
  pickupStart: myt('2026-12-14T17:00'),
  pickupEnd: myt('2026-12-14T19:00'),
  status: 'active',
  repeat: { days: EVERY_DAY, quantity: 20 },
  location: { type: 'Point', coordinates: [103.6385, 1.559] },
  ...overrides,
});

beforeEach(() => {
  mock.restoreAll();
  mock.method(notifications, 'inBackground', () => {});
});

function signedInAs(user) {
  mock.method(User, 'findById', () => Promise.resolve(user));
  return signToken(user.id);
}

function dueListings(found) {
  mock.method(repeats, 'isReady', () => true);
  const limit = mock.fn(async () => found);
  const find = mock.method(Listing, 'find', () => ({ limit }));
  mock.method(Vendor, 'find', async () => [vendor]);
  return find;
}

test('repeat settings need Monday to Sunday days, each once, and a stock for each day', () => {
  assert.equal(repeatError({ days: [1, 3, 5], quantity: 20 }), null);
  assert.equal(repeatError({ days: [] }), null);
  assert.equal(repeatError(undefined), 'Choose the days to repeat on.');
  assert.equal(repeatError({ days: 'daily', quantity: 5 }), 'Choose the days to repeat on.');
  for (const days of [[0], [8], [1, 1], [1.5]]) {
    assert.equal(repeatError({ days, quantity: 5 }), 'Repeat days must be Monday to Sunday, each once.');
  }
  for (const quantity of [0, 1000, 2.5, '5', undefined]) {
    assert.match(repeatError({ days: [1], quantity }), /1 to 999/);
  }
});

test('repeat settings are saved with the days in order, and no days means no repeat', () => {
  assert.deepEqual(repeatFrom({ days: [5, 1, 3], quantity: 20 }), { days: [1, 3, 5], quantity: 20 });
  assert.equal(repeatFrom({ days: [] }), undefined);
  assert.equal(repeatFrom(undefined), undefined);
});

test('a new listing may come with repeat settings, which follow the same rules', () => {
  const body = {
    title: 'Nasi Lemak',
    category: 'Rice',
    isHalal: true,
    originalPrice: 8,
    discountedPrice: 4.5,
    quantityAvailable: 6,
    pickupStart: tomorrowAt(17).toISOString(),
    pickupEnd: tomorrowAt(19).toISOString(),
  };
  assert.equal(listingError({ ...body, repeat: { days: [1], quantity: 6 } }), null);
  assert.equal(listingError({ ...body, repeat: null }), null);
  assert.match(listingError({ ...body, repeat: { days: [9], quantity: 6 } }), /Monday to Sunday/);
});

test('after the round ends, the next round is tomorrow at the same time with the repeat stock', () => {
  const round = repeats.nextRound(makeListing(), myt('2026-12-14T19:30'));
  assert.equal(round.pickupStart.getTime(), myt('2026-12-15T17:00').getTime());
  assert.equal(round.pickupEnd.getTime(), myt('2026-12-15T19:00').getTime());
  assert.equal(round.quantityAvailable, 20);
});

test('no next round while the current round is still on', () => {
  assert.equal(repeats.nextRound(makeListing(), myt('2026-12-14T18:00')), null);
});

test('the next round waits until its repeat day is today or tomorrow', () => {
  const fridays = makeListing({ repeat: { days: [5], quantity: 20 } });
  assert.equal(repeats.nextRound(fridays, myt('2026-12-15T09:00')), null);
  assert.equal(repeats.nextRound(fridays, myt('2026-12-17T09:00')).pickupStart.getTime(), myt('2026-12-18T17:00').getTime());
});

test('missed days are skipped: the next round is today when today is still open', () => {
  const round = repeats.nextRound(makeListing(), myt('2026-12-18T09:00'));
  assert.equal(round.pickupStart.getTime(), myt('2026-12-18T17:00').getTime());
});

test("a repeat day whose pickup is over goes to the next day's round", () => {
  const lastWeek = makeListing({ pickupStart: myt('2026-12-10T17:00'), pickupEnd: myt('2026-12-10T19:00') });
  const round = repeats.nextRound(lastWeek, myt('2026-12-14T20:00'));
  assert.equal(round.pickupStart.getTime(), myt('2026-12-15T17:00').getTime());
});

test('never two rounds on the same day', () => {
  const lunch = makeListing({ pickupStart: myt('2026-12-14T11:00'), pickupEnd: myt('2026-12-14T13:00') });
  const round = repeats.nextRound(lunch, myt('2026-12-14T13:30'));
  assert.equal(round.pickupStart.getTime(), myt('2026-12-15T11:00').getTime());
});

test('a listing without repeat days gets no next round', () => {
  assert.equal(repeats.nextRound(makeListing({ repeat: undefined }), myt('2026-12-15T09:00')), null);
});

test('due listings are relisted once, saving the finished round', async () => {
  const listing = makeListing();
  const find = dueListings([listing]);
  const update = mock.method(Listing, 'findOneAndUpdate', async () => listing);
  const create = mock.method(SalesRecord, 'create', async (doc) => doc);
  mock.method(Listing, 'findById', async () => listing);
  const now = myt('2026-12-14T20:00');

  assert.equal(await repeats.relistDue({}, now), 1);

  const [query] = find.mock.calls[0].arguments;
  assert.deepEqual(query.repeat, { $exists: true });
  assert.deepEqual(query.status.$in, ['active', 'paused', 'sold_out', 'expired']);
  assert.deepEqual(query.vendorSuspended, { $ne: true });
  assert.equal(query.pickupEnd.$lte.getTime(), now.getTime());

  const [filter, change] = update.mock.calls[0].arguments;
  assert.equal(filter.pickupEnd.getTime(), listing.pickupEnd.getTime());
  assert.deepEqual(filter.repeat, { $exists: true });
  assert.equal(change.$set.pickupStart.getTime(), myt('2026-12-15T17:00').getTime());
  assert.equal(change.$set.quantityAvailable, 20);
  assert.equal(change.$set.soldCount, 0);
  assert.equal(change.$set.status, 'active');

  const record = create.mock.calls[0].arguments[0];
  assert.equal(record.sold, 10);
  assert.equal(record.stockOffered, 12);
  assert.equal(record.pickupEnd.getTime(), listing.pickupEnd.getTime());
});

test('a round turned off comes back on', async () => {
  const listing = makeListing({ status: 'paused' });
  dueListings([listing]);
  const update = mock.method(Listing, 'findOneAndUpdate', async () => listing);
  mock.method(SalesRecord, 'create', async (doc) => doc);
  mock.method(Listing, 'findById', async () => listing);
  await repeats.relistDue({}, myt('2026-12-14T20:00'));
  assert.equal(update.mock.calls[0].arguments[1].$set.status, 'active');
});

test('when another read already relisted the round, nothing more is saved', async () => {
  dueListings([makeListing()]);
  mock.method(Listing, 'findOneAndUpdate', async () => null);
  const create = mock.method(SalesRecord, 'create', async (doc) => doc);
  assert.equal(await repeats.relistDue({}, myt('2026-12-14T20:00')), 0);
  assert.equal(create.mock.callCount(), 0);
});

test('listings not due yet are left alone', async () => {
  dueListings([makeListing({ repeat: { days: [5], quantity: 20 } })]);
  const update = mock.method(Listing, 'findOneAndUpdate', async () => assert.fail('not due'));
  assert.equal(await repeats.relistDue({}, myt('2026-12-14T20:00')), 0);
  assert.equal(update.mock.callCount(), 0);
});

test('a listing whose stall is gone is left alone', async () => {
  dueListings([makeListing({ vendor: new mongoose.Types.ObjectId() })]);
  const update = mock.method(Listing, 'findOneAndUpdate', async () => assert.fail('no stall'));
  assert.equal(await repeats.relistDue({}, myt('2026-12-14T20:00')), 0);
  assert.equal(update.mock.callCount(), 0);
});

test('nothing is looked up while the database is not connected', async () => {
  mock.method(repeats, 'isReady', () => false);
  const find = mock.method(Listing, 'find', () => assert.fail('no lookup'));
  assert.equal(await repeats.relistDue(), 0);
  assert.equal(find.mock.callCount(), 0);
});

test('a failed lookup does not stop the read', async () => {
  mock.method(repeats, 'isReady', () => true);
  mock.method(Listing, 'find', () => ({ limit: async () => { throw new Error('offline'); } }));
  mock.method(console, 'error', () => {});
  assert.equal(await repeats.relistDue(), 0);
});

test('reads that arrive together share one pass', async () => {
  let finish;
  const relistDue = mock.method(repeats, 'relistDue', () => new Promise((resolve) => { finish = resolve; }));
  const first = repeats.relistAllDue();
  const second = repeats.relistAllDue();
  finish(0);
  await Promise.all([first, second]);
  assert.equal(relistDue.mock.callCount(), 1);
});

test('customer reads make due rounds first', async () => {
  const token = signedInAs(makeUser('customer'));
  const relistAllDue = mock.method(repeats, 'relistAllDue', async () => 0);
  mock.method(Listing, 'aggregate', async () => []);
  for (const url of ['/api/listings', '/api/listings/running-out', '/api/listings/search?q=nasi', '/api/listings/map']) {
    assert.equal((await call(url, { token })).status, 200, url);
  }
  assert.equal(relistAllDue.mock.callCount(), 4);
});

test("the vendor's listings make their own due rounds first", async () => {
  const token = signedInAs(vendorUser);
  mock.method(Vendor, 'findOne', async () => vendor);
  const relistDue = mock.method(repeats, 'relistDue', async () => 0);
  mock.method(Listing, 'find', () => ({ sort: async () => [] }));
  assert.equal((await call('/api/listings/mine', { token })).status, 200);
  assert.equal(String(relistDue.mock.calls[0].arguments[0].vendor), String(vendor._id));
});

test('customers do not see repeat settings', async () => {
  const token = signedInAs(makeUser('customer'));
  mock.method(repeats, 'relistAllDue', async () => 0);
  const listing = makeListing({ pickupStart: tomorrowAt(17), pickupEnd: tomorrowAt(19) });
  mock.method(Listing, 'findById', async () => listing);
  mock.method(Vendor, 'findById', async () => vendor);
  const res = await call(`/api/listings/${listing.id}`, { token });
  assert.equal(res.status, 200);
  assert.equal('repeat' in res.body.listing, false);
});

const repeatUrl = (listing) => `/api/listings/${listing?.id ?? new mongoose.Types.ObjectId()}/repeat`;

function ownListing(listing) {
  const token = signedInAs(vendorUser);
  mock.method(Vendor, 'findOne', async () => vendor);
  mock.method(Listing, 'findOne', async () => listing);
  mock.method(Order, 'countDocuments', async () => 0);
  return token;
}

test('PUT /:id/repeat returns 401 when not logged in', async () => {
  assert.equal((await call(repeatUrl(), { method: 'PUT', body: { days: [1], quantity: 5 } })).status, 401);
});

test('PUT /:id/repeat returns 403 for other roles', async () => {
  for (const role of ['customer', 'admin']) {
    const token = signedInAs(makeUser(role));
    assert.equal((await call(repeatUrl(), { method: 'PUT', token, body: { days: [1], quantity: 5 } })).status, 403, role);
    mock.restoreAll();
  }
});

test("PUT /:id/repeat on another vendor's listing returns 404", async () => {
  const token = ownListing(null);
  const res = await call(repeatUrl(), { method: 'PUT', token, body: { days: [1], quantity: 5 } });
  assert.equal(res.status, 404);
});

test('PUT /:id/repeat refuses bad settings', async () => {
  const listing = makeListing();
  const token = ownListing(listing);
  const update = mock.method(Listing, 'findOneAndUpdate', async () => listing);
  for (const body of [{}, { days: [0], quantity: 5 }, { days: [1], quantity: 0 }]) {
    assert.equal((await call(repeatUrl(listing), { method: 'PUT', token, body })).status, 400, JSON.stringify(body));
  }
  assert.equal(update.mock.callCount(), 0);
});

test('PUT /:id/repeat saves the settings and makes a round that is already due', async () => {
  const listing = makeListing({ pickupStart: tomorrowAt(17), pickupEnd: tomorrowAt(19) });
  const token = ownListing(listing);
  const update = mock.method(Listing, 'findOneAndUpdate', async () => listing);
  const relistDue = mock.method(repeats, 'relistDue', async () => 0);
  const res = await call(repeatUrl(listing), { method: 'PUT', token, body: { days: [5, 1], quantity: 12 } });
  assert.equal(res.status, 200);
  assert.deepEqual(update.mock.calls[0].arguments[1], { $set: { repeat: { days: [1, 5], quantity: 12 } } });
  assert.equal(String(relistDue.mock.calls[0].arguments[0]._id), String(listing._id));
});

test('PUT /:id/repeat with no days turns repeating off', async () => {
  const listing = makeListing();
  const token = ownListing(listing);
  const update = mock.method(Listing, 'findOneAndUpdate', async () => makeListing({ repeat: undefined }));
  const relistDue = mock.method(repeats, 'relistDue', async () => 0);
  const res = await call(repeatUrl(listing), { method: 'PUT', token, body: { days: [] } });
  assert.equal(res.status, 200);
  assert.deepEqual(update.mock.calls[0].arguments[1], { $unset: { repeat: '' } });
  assert.equal(relistDue.mock.callCount(), 0);
  assert.equal(res.body.listing.repeat, undefined);
});

test('creating a listing saves its repeat settings', async () => {
  const token = signedInAs(vendorUser);
  mock.method(Vendor, 'findOne', async () => vendor);
  mock.method(Listing, 'exists', async () => null);
  const create = mock.method(Listing, 'create', async (doc) => doc);
  const res = await call('/api/listings', {
    method: 'POST',
    token,
    body: {
      title: 'Nasi Lemak',
      category: 'Rice',
      isHalal: true,
      originalPrice: 8,
      discountedPrice: 4.5,
      quantityAvailable: 6,
      pickupStart: tomorrowAt(17).toISOString(),
      pickupEnd: tomorrowAt(19).toISOString(),
      repeat: { days: [3, 1], quantity: 6 },
    },
  });
  assert.equal(res.status, 201);
  assert.deepEqual(create.mock.calls[0].arguments[0].repeat, { days: [1, 3], quantity: 6 });
});
