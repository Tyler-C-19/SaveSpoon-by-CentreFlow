// The vendor's sales figures. These tests replace database calls with mocks and never
// connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const Listing = require('../src/models/Listing');
const SalesRecord = require('../src/models/SalesRecord');
const Order = require('../src/models/Order');
const { signToken } = require('../src/services/tokenService');
const sales = require('../src/services/salesInsightsService');
const { call } = require('./testServer');

const HOUR_MS = 60 * 60 * 1000;
const DAY_MS = 24 * HOUR_MS;
const makeUser = (role) => new User({ name: 'Test', email: `${role}@example.com`, role, emailVerified: true });
const vendorUser = makeUser('vendor');
const vendor = { _id: new mongoose.Types.ObjectId(), user: vendorUser._id, stallName: 'Warung Pak Din' };
const ago = (ms) => new Date(Date.now() - ms);

const record = (itemName, sold, offered, { price = 4, at = ago(DAY_MS), listing = new mongoose.Types.ObjectId() } = {}) => ({
  listing, itemName, discountedPrice: price, pickupStart: at, stockOffered: offered, sold,
});
const listingRow = (title, soldCount, quantityAvailable, { price = 4, at = ago(HOUR_MS), id = new mongoose.Types.ObjectId() } = {}) => ({
  _id: id, title, discountedPrice: price, pickupStart: at, quantityAvailable, soldCount,
});

beforeEach(() => mock.restoreAll());

function signedInAs(user) {
  mock.method(User, 'findById', () => Promise.resolve(user));
  return signToken(user.id);
}

function stall({ records = [], listings = [], orders = [], own = null, hasProfile = true } = {}) {
  const token = signedInAs(vendorUser);
  mock.method(Vendor, 'findOne', async () => (hasProfile ? vendor : null));
  const findRecords = mock.method(SalesRecord, 'find', async () => records);
  mock.method(Listing, 'find', async () => listings);
  mock.method(Listing, 'findOne', async () => own);
  const findOrders = mock.method(Order, 'find', async () => orders);
  return { token, findRecords, findOrders };
}

test('GET /mine/sales is for vendors only and needs a business profile', async () => {
  assert.equal((await call('/api/listings/mine/sales')).status, 401);
  const customer = signedInAs(makeUser('customer'));
  assert.equal((await call('/api/listings/mine/sales', { token: customer })).status, 403);

  const { token } = stall({ hasProfile: false });
  const res = await call('/api/listings/mine/sales', { token });
  assert.equal(res.status, 404);
  assert.equal(res.body.code, 'NO_VENDOR_PROFILE');
});

test('GET /mine/sales refuses an unknown period', async () => {
  const { token } = stall();
  const res = await call('/api/listings/mine/sales?period=year', { token });
  assert.equal(res.status, 400);
  assert.equal(res.body.error, 'Period must be today, 7d or 30d.');
});

test('the figures add sales records and each listing\'s current round', async () => {
  const nasi = new mongoose.Types.ObjectId();
  const { token, findRecords } = stall({
    records: [record('Nasi Campur Set', 9, 10, { price: 4.5, listing: nasi }), record('Mee Goreng', 6, 8, { price: 3.5 })],
    // A round that ended but wasn't relisted only lives on its listing; one starting tomorrow
    // (listed ahead for tomorrow) and one older than the period don't count.
    listings: [
      listingRow('Nasi Campur Set', 3, 2, { price: 4.5, id: nasi }),
      listingRow('Kuih Box', 5, 0, { price: 3.5 }),
      listingRow('Roti Jala', 4, 6, { at: new Date(Date.now() + 2 * DAY_MS) }),
      listingRow('Teh Tarik', 8, 0, { at: ago(40 * DAY_MS) }),
      listingRow('Air Sirap', 0, 0),
    ],
  });

  const res = await call('/api/listings/mine/sales', { token });

  assert.equal(res.status, 200);
  assert.equal(res.body.period, '30d');
  assert.equal(res.body.itemsSold, 9 + 6 + 3 + 5);
  assert.equal(res.body.stockOffered, 10 + 8 + 5 + 5);
  assert.equal(res.body.sales, 9 * 4.5 + 6 * 3.5 + 3 * 4.5 + 5 * 3.5);
  assert.equal(res.body.soldShare, Math.round((23 / 28) * 100));
  const [filter] = findRecords.mock.calls[0].arguments;
  assert.equal(String(filter.vendor), String(vendor._id));
});

test('sales come from what each order paid when the price changed during the round', async () => {
  const nasi = new mongoose.Types.ObjectId();
  const mee = new mongoose.Types.ObjectId();
  const end = new Date(Date.now() + HOUR_MS);
  const ended = ago(DAY_MS - HOUR_MS);
  const order = (listing, pickupEnd, quantity, totalPrice, status = 'confirmed') => ({
    _id: new mongoose.Types.ObjectId(), checkoutId: null, status, listing, pickupEnd, quantity, totalPrice,
  });
  const { token } = stall({
    records: [{ ...record('Mee Goreng', 3, 5, { price: 5, listing: mee }), pickupEnd: ended }],
    // 2 sold at RM 4.00, then the price went up to RM 5.00 and 1 more sold.
    listings: [{ ...listingRow('Nasi Lemak', 3, 2, { price: 5, id: nasi }), pickupEnd: end }],
    orders: [
      order(nasi, end, 2, 8),
      order(nasi, end, 1, 5, 'completed'),
      order(mee, ended, 1, 3.5),
      order(mee, ended, 2, 7),
    ],
  });

  const res = await call('/api/listings/mine/sales', { token });

  assert.equal(res.body.itemsSold, 6);
  assert.equal(res.body.sales, 8 + 5 + 3.5 + 7);
  assert.deepEqual(
    res.body.bestSellers.map(({ itemName, sales }) => [itemName, sales]),
    [['Nasi Lemak', 13], ['Mee Goreng', 10.5]]
  );
  assert.equal(res.body.orders, 4);
  assert.equal(res.body.collected, 1);
});

test('units sold without an order count at the round price', async () => {
  const nasi = new mongoose.Types.ObjectId();
  const end = new Date(Date.now() + HOUR_MS);
  const { token } = stall({
    listings: [{ ...listingRow('Nasi Lemak', 5, 0, { price: 5, id: nasi }), pickupEnd: end }],
    orders: [{ _id: new mongoose.Types.ObjectId(), status: 'pending', listing: nasi, pickupEnd: end, quantity: 1, totalPrice: 4 }],
  });
  const res = await call('/api/listings/mine/sales', { token });
  assert.equal(res.body.itemsSold, 5);
  assert.equal(res.body.sales, 4 + 4 * 5);
});

test('best sellers group an item by name and link to a listing that still exists', async () => {
  const live = new mongoose.Types.ObjectId();
  const { token } = stall({
    records: [
      record('Nasi Lemak', 6, 8, { at: ago(3 * DAY_MS) }),
      // Deleted and listed again under the same name (case and spaces ignored).
      record(' nasi  LEMAK ', 5, 5, { at: ago(2 * DAY_MS) }),
      record('Mee Goreng', 11, 12),
      record('Kuih Box', 4, 6),
      record('Roti Jala', 4, 6, { price: 2 }),
      record('Teh Tarik', 2, 2),
      record('Air Sirap', 0, 5),
    ],
    listings: [listingRow('Nasi Lemak', 0, 10, { id: live })],
  });

  const res = await call('/api/listings/mine/sales?period=7d', { token });

  const best = res.body.bestSellers;
  assert.deepEqual(best.map((item) => [item.itemName, item.sold]), [
    ['Mee Goreng', 11], ['Nasi Lemak', 11], ['Kuih Box', 4], ['Roti Jala', 4], ['Teh Tarik', 2],
  ]);
  assert.equal(best[1].listingId, String(live), 'the same-name listing on sale now');
  assert.equal(best[0].listingId, null, 'its listing was deleted');
  assert.equal(best[2].sales, 16);
});

test('orders count one checkout once, and collected only when all of it was collected', async () => {
  const { token, findOrders } = stall({
    orders: [
      { _id: 'a', checkoutId: 'c1', status: 'completed' },
      { _id: 'b', checkoutId: 'c1', status: 'completed' },
      { _id: 'c', checkoutId: 'c2', status: 'completed' },
      { _id: 'd', checkoutId: 'c2', status: 'confirmed' },
      { _id: 'e', status: 'pending' },
    ],
  });

  const res = await call('/api/listings/mine/sales?period=today', { token });

  assert.equal(res.body.orders, 3);
  assert.equal(res.body.collected, 1);
  const [filter] = findOrders.mock.calls[0].arguments;
  assert.deepEqual(filter.status.$in, ['pending', 'confirmed', 'completed']);
});

test('the response has figures only, nothing about customers', async () => {
  const { token } = stall({ records: [record('Nasi Lemak', 2, 3)], orders: [{ _id: 'a', status: 'pending' }] });
  const res = await call('/api/listings/mine/sales', { token });
  assert.deepEqual(Object.keys(res.body).sort(), [
    'bestSellers', 'collected', 'from', 'itemsSold', 'orders', 'period', 'ratingAverage', 'ratingCount', 'sales',
    'soldShare', 'stallName', 'stockOffered', 'to',
  ]);
  assert.deepEqual(Object.keys(res.body.bestSellers[0]).sort(), ['itemName', 'listingId', 'sales', 'sold']);
});

test('Vendor Home gets the stall\'s own rating average and count', async () => {
  const { token } = stall();
  const rated = { _id: new mongoose.Types.ObjectId(), stallName: 'Warung Pak Din', ratingAverage: 4.4, ratingCount: 7 };
  mock.method(Vendor, 'findOne', async () => rated);
  const res = await call('/api/listings/mine/sales?period=today', { token });
  assert.equal(res.body.ratingAverage, 4.4);
  assert.equal(res.body.ratingCount, 7);
});

test('nothing sold gives zeros and no share', async () => {
  const { token } = stall();
  const res = await call('/api/listings/mine/sales?period=today', { token });
  assert.equal(res.body.itemsSold, 0);
  assert.equal(res.body.sales, 0);
  assert.equal(res.body.soldShare, null);
  assert.deepEqual(res.body.bestSellers, []);
});

test('periods are Malaysia days ending with today', () => {
  // 00:30 on 2 Dec in Malaysia is still 1 Dec in UTC.
  const now = new Date('2026-12-01T16:30:00Z');
  const today = sales.periodRange('today', now);
  assert.equal(today.from.toISOString(), '2026-12-01T16:00:00.000Z');
  assert.equal(today.to.toISOString(), '2026-12-02T16:00:00.000Z');
  assert.equal(sales.periodRange('7d', now).from.toISOString(), '2026-11-25T16:00:00.000Z');
  assert.equal(sales.periodRange('30d', now).from.toISOString(), '2026-11-02T16:00:00.000Z');
  // 23:59 on 1 Dec in Malaysia.
  const late = sales.periodRange('today', new Date('2026-12-01T15:59:00Z'));
  assert.equal(late.from.toISOString(), '2026-11-30T16:00:00.000Z');
});

test('GET /mine/:id/sales averages earlier rounds of the item over 30 days', async () => {
  const own = { _id: new mongoose.Types.ObjectId(), vendor: vendor._id, title: 'Nasi Lemak' };
  const { token, findRecords } = stall({
    own,
    records: [
      record('Nasi Lemak', 8, 10),
      record('nasi lemak', 5, 10),
      record('Nasi Lemak', 9, 9),
      record('Mee Goreng', 12, 12),
    ],
  });

  const res = await call(`/api/listings/mine/${own._id}/sales`, { token });

  assert.equal(res.status, 200);
  assert.deepEqual(res.body.previouslySold, { rounds: 3, averageSold: 7.3, averageOffered: 9.7, soldShare: 76 });
  const [filter] = findRecords.mock.calls[0].arguments;
  assert.ok(filter.pickupStart.$gte.getTime() <= Date.now() - 29 * DAY_MS);
});

test('GET /mine/:id/sales keeps a few sales over many rounds above zero', async () => {
  const own = { _id: new mongoose.Types.ObjectId(), vendor: vendor._id, title: 'Kuih Lapis' };
  const records = Array.from({ length: 30 }, (_, i) => record('Kuih Lapis', i === 0 ? 1 : 0, 10));
  const { token } = stall({ own, records });
  const res = await call(`/api/listings/mine/${own._id}/sales`, { token });
  assert.deepEqual(res.body.previouslySold, { rounds: 30, averageSold: 0.1, averageOffered: 10, soldShare: 0 });
});

test('GET /mine/:id/sales says when an item has no earlier rounds', async () => {
  const own = { _id: new mongoose.Types.ObjectId(), vendor: vendor._id, title: 'Mee Tarik' };
  const { token } = stall({ own, records: [record('Nasi Lemak', 8, 10)] });
  const res = await call(`/api/listings/mine/${own._id}/sales`, { token });
  assert.deepEqual(res.body.previouslySold, { rounds: 0, averageSold: 0, averageOffered: 0, soldShare: null });
});

test('GET /mine/:id/sales is 404 for another stall\'s listing or a bad ID, 403 for customers', async () => {
  const { token } = stall({ own: null });
  assert.equal((await call(`/api/listings/mine/${new mongoose.Types.ObjectId()}/sales`, { token })).status, 404);
  assert.equal((await call('/api/listings/mine/not-an-id/sales', { token })).status, 404);
  const customer = signedInAs(makeUser('customer'));
  assert.equal((await call(`/api/listings/mine/${new mongoose.Types.ObjectId()}/sales`, { token: customer })).status, 403);
});
