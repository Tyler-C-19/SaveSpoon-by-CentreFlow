// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Order = require('../src/models/Order');
const { signToken } = require('../src/services/tokenService');
const { bundlePipeline, ordersTotal, publicBundleKey } = require('../src/services/orderService');
const { call } = require('./testServer');

const makeUser = (role) => new User({ name: 'Test', email: `${role}@example.com`, role, emailVerified: true });
const newId = () => new mongoose.Types.ObjectId();
const MINUTE = 60 * 1000;
const HOUR = 60 * MINUTE;

beforeEach(() => mock.restoreAll());

function signedInAs(user) {
  mock.method(User, 'findById', () => Promise.resolve(user));
  return signToken(user.id);
}

function orderRow(customer, fields = {}) {
  const now = Date.now();
  return {
    _id: newId(),
    customer,
    vendor: newId(),
    listing: newId(),
    requestId: 'request-1',
    itemName: 'Nasi Lemak',
    stallName: 'Warung Pak Din',
    quantity: 1,
    unitPrice: 4,
    totalPrice: 4,
    status: 'cancelled',
    imageThumbUrl: 'https://img.test/nasi-thumb.jpg',
    createdAt: new Date(now - 10 * MINUTE),
    pickupStart: new Date(now + HOUR),
    pickupEnd: new Date(now + 3 * HOUR),
    ...fields,
  };
}

test('bundles group a checkout\'s orders by stall and keep orders placed alone apart', () => {
  const pipeline = bundlePipeline('all', newId());
  const group = pipeline.find((stage) => stage.$group).$group;

  assert.deepEqual(group._id.$cond[1], { $concat: [{ $toString: '$vendor' }, ':', '$checkoutId'] });
  assert.deepEqual(group._id.$cond[2], { $concat: ['order:', { $toString: '$_id' }] });
  assert.deepEqual(pipeline[0].$match.$nor, [{ status: 'awaiting_payment' }]);
  assert.deepEqual(pipeline[1].$sort, { createdAt: 1, _id: 1 });
});

test('Upcoming bundles come soonest pickup first; the other tabs newest placed first', () => {
  const sortAfterGroup = (tab) => bundlePipeline(tab, newId())[3].$sort;

  assert.deepEqual(sortAfterGroup('upcoming'), { firstPickup: 1, _id: 1 });
  for (const tab of ['all', 'history', 'cancelled']) {
    assert.deepEqual(sortAfterGroup(tab), { lastPlaced: -1, _id: -1 });
  }
});

test('a page skips whole bundles', () => {
  const pipeline = bundlePipeline('all', newId(), { page: 3, pageSize: 20 });

  assert.equal(pipeline[4].$skip, 40);
  assert.equal(pipeline[5].$limit, 21);
});

test('GET /api/orders sends each bundle with its stall, total and items', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const stall = newId();
  const first = orderRow(customer._id, { vendor: stall, checkoutId: 'checkout-1' });
  const second = orderRow(customer._id, {
    vendor: stall, checkoutId: 'checkout-1', itemName: 'Teh Tarik', quantity: 2, totalPrice: 2,
  });
  mock.method(Order, 'aggregate', async () => [{ _id: `${stall}:checkout-1`, orders: [first, second] }]);

  const res = await call('/api/orders', { token });

  assert.equal(res.status, 200);
  const [bundle] = res.body.bundles;
  assert.equal(bundle.key, publicBundleKey(`${stall}:checkout-1`));
  assert.equal(bundle.stallName, 'Warung Pak Din');
  assert.equal(bundle.checkoutId, 'checkout-1');
  assert.equal(bundle.totalPrice, 6);
  assert.deepEqual(bundle.orders.map((order) => order.itemName), ['Nasi Lemak', 'Teh Tarik']);
  assert.deepEqual(res.body.orders.map((order) => order.itemName), ['Nasi Lemak', 'Teh Tarik']);
  assert.equal(bundle.orders[0].listingId, String(first.listing));
  assert.equal(bundle.orders[0].imageThumbUrl, 'https://img.test/nasi-thumb.jpg');
});

test('a bundle\'s total leaves out its cancelled items, unless all are cancelled', () => {
  const order = (status, totalPrice) => ({ status, totalPrice });

  assert.equal(ordersTotal([order('pending', 4.5), order('cancelled', 3)]), 4.5);
  assert.equal(ordersTotal([order('completed', 0.1), order('confirmed', 0.2), order('cancelled', 3)]), 0.3);
  assert.equal(ordersTotal([order('cancelled', 4.5), order('cancelled', 3)]), 7.5);
});

test('customers never get the vendor\'s ID, not even inside a bundle key', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const stall = newId();
  const order = orderRow(customer._id, { vendor: stall, checkoutId: 'checkout-1' });
  mock.method(Order, 'aggregate', async () => [{ _id: `${stall}:checkout-1`, orders: [order] }]);

  const res = await call('/api/orders', { token });

  assert.equal(res.status, 200);
  assert.doesNotMatch(JSON.stringify(res.body), new RegExp(String(stall)));
});

test('GET /api/orders/:id/bundle is customer-only', async () => {
  const url = `/api/orders/${newId()}/bundle`;
  assert.equal((await call(url)).status, 401);
  for (const role of ['vendor', 'admin']) {
    assert.equal((await call(url, { token: signedInAs(makeUser(role)) })).status, 403, role);
  }
});

test('GET /api/orders/:id/bundle returns every order from that stall in the checkout', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const stall = newId();
  const open = orderRow(customer._id, { vendor: stall, checkoutId: 'checkout-1', status: 'pending' });
  const cancelled = orderRow(customer._id, { vendor: stall, checkoutId: 'checkout-1', itemName: 'Teh Tarik' });
  const findOne = mock.method(Order, 'findOne', async () => open);
  const find = mock.method(Order, 'find', async (filter) => (filter.vendor ? [open, cancelled] : []));
  mock.method(Order, 'exists', async () => null);
  mock.method(Order, 'updateOne', async () => ({}));
  mock.method(Order, 'updateMany', async () => ({}));

  const res = await call(`/api/orders/${open._id}/bundle`, { token });

  assert.equal(res.status, 200);
  assert.equal(String(findOne.mock.calls[0].arguments[0].customer), customer.id);
  const [filter] = find.mock.calls.find((call_) => call_.arguments[0].checkoutId).arguments;
  assert.equal(String(filter.customer), customer.id);
  assert.equal(String(filter.vendor), String(stall));
  assert.equal(filter.checkoutId, 'checkout-1');
  const { bundle } = res.body;
  assert.deepEqual(bundle.orders.map((order) => order.itemName), ['Nasi Lemak', 'Teh Tarik']);
  assert.ok(bundle.orders[0].cancelUntil);
  assert.equal(bundle.orders[1].cancelUntil, null);
  assert.equal(bundle.orders[0].customer, undefined);
});

test('GET /api/orders/:id/bundle returns 404 for another customer\'s order, a bad ID or an unpaid card order', async () => {
  const token = signedInAs(makeUser('customer'));
  const unpaid = orderRow(newId(), { status: 'awaiting_payment' });
  const findOne = mock.method(Order, 'findOne', async (filter) =>
    (String(filter._id) === String(unpaid._id) ? unpaid : null));

  assert.equal((await call(`/api/orders/${newId()}/bundle`, { token })).status, 404);
  assert.equal((await call('/api/orders/not-an-id/bundle', { token })).status, 404);
  assert.equal((await call(`/api/orders/${unpaid._id}/bundle`, { token })).status, 404);
  assert.equal(findOne.mock.callCount(), 2);
});
