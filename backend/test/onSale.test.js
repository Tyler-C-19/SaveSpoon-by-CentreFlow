// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');

const User = require('../src/models/User');
const Listing = require('../src/models/Listing');
const Favourite = require('../src/models/Favourite');
const { onSaleFilter, isOnSale } = require('../src/services/onSale');
const orderService = require('../src/services/orderService');
const notificationService = require('../src/services/notificationService');
const { signToken } = require('../src/services/tokenService');
const { call } = require('./testServer');

beforeEach(() => mock.restoreAll());

const NOW = new Date('2026-12-14T04:00:00Z');
const LATER = new Date('2026-12-14T08:00:00Z');

const listing = (fields = {}) => ({
  _id: '6560000000000000000000aa', title: 'Nasi Lemak', status: 'active', quantityAvailable: 3, pickupEnd: LATER, ...fields,
});

test('the on-sale rule leaves out suspended stalls', () => {
  assert.deepEqual(onSaleFilter(NOW), {
    status: 'active', quantityAvailable: { $gt: 0 }, pickupEnd: { $gt: NOW }, vendorSuspended: { $ne: true },
  });
  assert.deepEqual(onSaleFilter(NOW, { $gte: 2 }).quantityAvailable, { $gte: 2 });
});

test('a listing is on sale only when active, in stock, open for pickup and its stall is not suspended', () => {
  assert.equal(isOnSale(listing(), NOW), true);
  assert.equal(isOnSale(listing({ vendorSuspended: false }), NOW), true);
  assert.equal(isOnSale(listing({ vendorSuspended: true }), NOW), false);
  assert.equal(isOnSale(listing({ status: 'paused' }), NOW), false);
  assert.equal(isOnSale(listing({ status: 'removed' }), NOW), false);
  assert.equal(isOnSale(listing({ quantityAvailable: 0 }), NOW), false);
  assert.equal(isOnSale(listing({ pickupEnd: NOW }), NOW), false);
  assert.equal(isOnSale(null, NOW), false);
});

test('a suspended stall\'s listing is gone for customers', () => {
  assert.equal(orderService.unavailableProblem(listing({ vendorSuspended: true }), NOW), orderService.GONE);
  assert.equal(orderService.unavailableProblem(listing(), NOW), null);
});

test('stock is only reserved from a listing that is on sale', async () => {
  const update = mock.method(Listing, 'findOneAndUpdate', async () => null);
  await orderService.reserveStock('6560000000000000000000aa', 2, NOW);
  const [filter] = update.mock.calls[0].arguments;
  assert.deepEqual(filter, { _id: '6560000000000000000000aa', ...onSaleFilter(NOW, { $gte: 2 }) });
});

test('favourite-back alerts are not sent for a suspended stall', async () => {
  const favourites = mock.method(Favourite, 'find', () => ({ select: async () => [] }));
  const sent = await notificationService.favouriteBack(listing({ vendorSuspended: true }), { stallName: 'Warung' }, 'relisted', NOW);
  assert.deepEqual(sent, []);
  assert.equal(favourites.mock.callCount(), 0);
});

test('Home, Search and the stall page ask only for listings on sale', async () => {
  const user = new User({ name: 'Customer', email: 'customer@example.com', role: 'customer', emailVerified: true });
  mock.method(User, 'findById', async () => user);
  const aggregate = mock.method(Listing, 'aggregate', async () => []);
  const token = signToken(user.id);

  for (const url of ['/api/listings', '/api/listings/running-out', '/api/listings/search?q=rice']) {
    assert.equal((await call(url, { token })).status, 200);
  }
  for (const { arguments: [pipeline] } of aggregate.mock.calls) {
    const match = pipeline.find((item) => item.$match)?.$match;
    assert.deepEqual(match.vendorSuspended, { $ne: true });
    assert.equal(match.status, 'active');
  }
});
