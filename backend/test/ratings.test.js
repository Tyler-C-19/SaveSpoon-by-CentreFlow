// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Order = require('../src/models/Order');
const Vendor = require('../src/models/Vendor');
const { signToken } = require('../src/services/tokenService');
const ratings = require('../src/services/ratingService');
const notifications = require('../src/services/notificationService');
const { call } = require('./testServer');

const makeUser = (role) => new User({ name: 'Test', email: `${role}@example.com`, role, emailVerified: true });
const newId = () => new mongoose.Types.ObjectId();
const HOUR = 60 * 60 * 1000;
const DAY = 24 * HOUR;

beforeEach(() => mock.restoreAll());

function signedInAs(user) {
  mock.method(User, 'findById', () => Promise.resolve(user));
  return signToken(user.id);
}

function collectedOrder(customer, fields = {}) {
  return {
    _id: newId(),
    customer,
    vendor: newId(),
    status: 'completed',
    completedAt: new Date(Date.now() - HOUR),
    ...fields,
  };
}

// Mocks one order and the collected orders of its visit; records what gets written.
function mockVisit(order, collected = [order], { ownStall = false, summary, modified } = {}) {
  const writes = { orders: [], vendor: [] };
  mock.method(Order, 'findOne', async () => order);
  const find = mock.method(Order, 'find', async () => collected);
  mock.method(Order, 'updateMany', async (filter, update) => {
    writes.orders.push({ filter, update });
    return { modifiedCount: modified ?? filter._id.$in.length };
  });
  const aggregate = mock.method(Order, 'aggregate', async () => (summary ? [summary] : []));
  mock.method(Vendor, 'exists', async () => (ownStall ? { _id: order.vendor } : null));
  mock.method(Vendor, 'updateOne', async (filter, update) => {
    writes.vendor.push({ filter, update });
    return {};
  });
  return { writes, find, aggregate };
}

test('PUT /api/orders/:id/rating is customer-only', async () => {
  const url = `/api/orders/${newId()}/rating`;
  assert.equal((await call(url, { method: 'PUT', body: { stars: 5 } })).status, 401);
  for (const role of ['vendor', 'admin']) {
    const res = await call(url, { method: 'PUT', body: { stars: 5 }, token: signedInAs(makeUser(role)) });
    assert.equal(res.status, 403, role);
  }
});

test('stars must be a whole number from 1 to 5', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const findOne = mock.method(Order, 'findOne', async () => null);

  for (const stars of [0, 6, 4.5, '4', null, undefined, -1]) {
    const res = await call(`/api/orders/${newId()}/rating`, { method: 'PUT', body: { stars }, token });
    assert.equal(res.status, 400, String(stars));
    assert.equal(res.body.error, 'Choose 1 to 5 stars.');
  }
  assert.equal(findOne.mock.callCount(), 0);
});

test('a collected order is rated and the stall average is worked out again', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const order = collectedOrder(customer._id);
  const { writes, aggregate } = mockVisit(order, [order], { summary: { average: 4.25, count: 4 } });

  const res = await call(`/api/orders/${order._id}/rating`, { method: 'PUT', body: { stars: 4 }, token });

  assert.equal(res.status, 200);
  assert.equal(res.body.rating, 4);
  assert.equal(new Date(res.body.rateUntil).getTime(), order.completedAt.getTime() + 3 * DAY);
  assert.deepEqual(res.body.orderIds, [String(order._id)]);
  assert.equal(writes.orders.length, 1);
  assert.equal(String(writes.orders[0].filter.customer), customer.id);
  assert.equal(writes.orders[0].update.$set.rating, 4);
  assert.ok(writes.orders[0].update.$set.ratedAt instanceof Date);
  assert.equal(String(aggregate.mock.calls[0].arguments[0][0].$match.vendor), String(order.vendor));
  assert.deepEqual(writes.vendor[0].update, { $set: { ratingAverage: 4.3, ratingCount: 4 } });
});

test('a checkout from one stall is rated once: every collected item gets the same stars', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const stall = newId();
  const first = collectedOrder(customer._id, { vendor: stall, checkoutId: 'checkout-1' });
  const second = collectedOrder(customer._id, { vendor: stall, checkoutId: 'checkout-1' });
  const { writes, find } = mockVisit(first, [first, second], { summary: { average: 5, count: 1 } });

  const res = await call(`/api/orders/${first._id}/rating`, { method: 'PUT', body: { stars: 5 }, token });

  assert.equal(res.status, 200);
  const [filter] = find.mock.calls[0].arguments;
  assert.equal(String(filter.customer), customer.id);
  assert.equal(String(filter.vendor), String(stall));
  assert.equal(filter.checkoutId, 'checkout-1');
  assert.equal(filter.status, 'completed');
  assert.deepEqual(writes.orders[0].filter._id.$in.map(String), [String(first._id), String(second._id)]);
});

test('a cancelled item in a collected checkout can open the rating for the visit', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const stall = newId();
  const cancelled = { ...collectedOrder(customer._id, { vendor: stall, checkoutId: 'c-2' }), status: 'cancelled' };
  const collected = collectedOrder(customer._id, { vendor: stall, checkoutId: 'c-2' });
  const { writes } = mockVisit(cancelled, [collected], { summary: { average: 3, count: 1 } });

  const res = await call(`/api/orders/${cancelled._id}/rating`, { method: 'PUT', body: { stars: 3 }, token });

  assert.equal(res.status, 200);
  assert.deepEqual(writes.orders[0].filter._id.$in.map(String), [String(collected._id)]);
});

test('orders not collected yet cannot be rated', async () => {
  const customer = makeUser('customer');
  for (const status of ['pending', 'confirmed', 'cancelled']) {
    mock.restoreAll();
    const token = signedInAs(customer);
    const order = { ...collectedOrder(customer._id), status, completedAt: undefined };
    const { writes } = mockVisit(order, []);

    const res = await call(`/api/orders/${order._id}/rating`, { method: 'PUT', body: { stars: 5 }, token });

    assert.equal(res.status, 409, status);
    assert.equal(res.body.code, 'NOT_COLLECTED');
    assert.equal(writes.orders.length, 0);
  }
});

test('someone else\'s order, an unpaid card order or a bad ID is not found', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const findOne = mock.method(Order, 'findOne', async () => null);

  const res = await call(`/api/orders/${newId()}/rating`, { method: 'PUT', body: { stars: 5 }, token });
  assert.equal(res.status, 404);
  assert.equal(String(findOne.mock.calls[0].arguments[0].customer), customer.id);

  findOne.mock.mockImplementation(async () => ({ ...collectedOrder(customer._id), status: 'awaiting_payment' }));
  assert.equal((await call(`/api/orders/${newId()}/rating`, { method: 'PUT', body: { stars: 5 }, token })).status, 404);

  assert.equal((await call('/api/orders/not-an-id/rating', { method: 'PUT', body: { stars: 5 }, token })).status, 404);
});

test('a rating can be given for 3 days after collection, then it is closed', async () => {
  const customer = makeUser('customer');
  const now = new Date('2026-12-20T15:59:00.000Z');
  const inside = collectedOrder(customer._id, { completedAt: new Date(now.getTime() - 3 * DAY + 60 * 1000) });
  mockVisit(inside, [inside], { summary: { average: 2, count: 1 } });
  const given = await ratings.rateOrder({ customer: customer._id, orderId: inside._id, stars: 2, now });
  assert.equal(given.rating, 2);

  mock.restoreAll();
  const past = collectedOrder(customer._id, { completedAt: new Date(now.getTime() - 3 * DAY) });
  const { writes } = mockVisit(past);
  const closed = await ratings.rateOrder({ customer: customer._id, orderId: past._id, stars: 2, now });
  assert.equal(closed.problem.status, 409);
  assert.equal(closed.problem.code, 'RATING_CLOSED');
  assert.equal(closed.problem.error, 'Ratings can only be given for 3 days after collection.');
  assert.equal(writes.orders.length, 0);
});

test('a rating is given once: a second one is refused and nothing changes', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const order = collectedOrder(customer._id, { rating: 5 });
  const { writes } = mockVisit(order);

  const res = await call(`/api/orders/${order._id}/rating`, { method: 'PUT', body: { stars: 1 }, token });

  assert.equal(res.status, 409);
  assert.equal(res.body.code, 'ALREADY_RATED');
  assert.equal(res.body.error, "You've already rated this order.");
  assert.equal(writes.orders.length, 0);
  assert.equal(writes.vendor.length, 0);
});

test('two ratings sent at once: only the first is saved', async () => {
  const customer = makeUser('customer');
  const order = collectedOrder(customer._id);
  const { writes } = mockVisit(order, [order], { modified: 0 });

  const result = await ratings.rateOrder({ customer: customer._id, orderId: order._id, stars: 1 });

  assert.equal(result.problem.code, 'ALREADY_RATED');
  assert.deepEqual(writes.orders[0].filter.rating, { $exists: false });
  assert.equal(writes.vendor.length, 0);
});

test('a new rating updates open screens at once: the stall\'s phones and the customer\'s', async () => {
  const customer = makeUser('customer');
  const order = collectedOrder(customer._id);
  mockVisit(order, [order], { summary: { average: 4, count: 3 } });
  const tasks = [];
  mock.method(notifications, 'inBackground', (task) => tasks.push(task));
  const stall = mock.method(notifications, 'stallOrdersChanged', async () => {});
  const phones = mock.method(notifications, 'resync', async () => {});

  await ratings.rateOrder({ customer: customer._id, orderId: order._id, stars: 4 });
  for (const task of tasks) await task();

  assert.deepEqual(stall.mock.calls[0].arguments[0].map(String), [String(order.vendor)]);
  assert.deepEqual(phones.mock.calls[0].arguments[0].map(String), [customer.id]);
});

test('a refused rating sends no update', async () => {
  const customer = makeUser('customer');
  const order = collectedOrder(customer._id, { rating: 3 });
  mockVisit(order);
  const sent = mock.method(notifications, 'inBackground', () => {});

  await ratings.rateOrder({ customer: customer._id, orderId: order._id, stars: 4 });

  assert.equal(sent.mock.callCount(), 0);
});

test('a checkout\'s window runs from its last collected item', async () => {
  const customer = makeUser('customer');
  const now = new Date();
  const early = collectedOrder(customer._id, { checkoutId: 'c', completedAt: new Date(now.getTime() - 4 * DAY) });
  const late = collectedOrder(customer._id, { checkoutId: 'c', completedAt: new Date(now.getTime() - 2 * DAY) });
  mockVisit(early, [early, late], { summary: { average: 4, count: 1 } });

  const result = await ratings.rateOrder({ customer: customer._id, orderId: early._id, stars: 4, now });

  assert.equal(result.rateUntil.getTime(), late.completedAt.getTime() + 3 * DAY);
});

test('a stall cannot rate itself', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const order = collectedOrder(customer._id);
  const { writes } = mockVisit(order, [order], { ownStall: true });

  const res = await call(`/api/orders/${order._id}/rating`, { method: 'PUT', body: { stars: 5 }, token });

  assert.equal(res.status, 403);
  assert.equal(res.body.code, 'OWN_STALL');
  assert.equal(writes.orders.length, 0);
  assert.equal(writes.vendor.length, 0);
});

test('a failed save says so and keeps the error out of the reply', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  mock.method(Order, 'findOne', async () => {
    throw new Error('connection lost');
  });
  mock.method(console, 'error', () => {});

  const res = await call(`/api/orders/${newId()}/rating`, { method: 'PUT', body: { stars: 5 }, token });

  assert.equal(res.status, 500);
  assert.equal(res.body.error, "We couldn't save your rating. Please try again.");
});

test('the customer\'s order shows its stars and until when they can be changed', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const order = {
    ...collectedOrder(customer._id),
    listing: newId(),
    itemName: 'Nasi Lemak',
    stallName: 'Warung Pak Din',
    totalPrice: 4,
    rating: 5,
  };
  mock.method(Order, 'findOne', async () => order);
  mock.method(Order, 'find', async () => []);
  mock.method(Order, 'updateMany', async () => ({}));

  const res = await call(`/api/orders/${order._id}`, { token });

  assert.equal(res.status, 200);
  assert.equal(res.body.order.rating, 5);
  assert.equal(new Date(res.body.order.rateUntil).getTime(), order.completedAt.getTime() + 3 * DAY);
});

test('an order still to collect has no rating window', async () => {
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const order = {
    ...collectedOrder(customer._id),
    status: 'confirmed',
    completedAt: undefined,
    listing: newId(),
    itemName: 'Nasi Lemak',
    stallName: 'Warung Pak Din',
    totalPrice: 4,
    pickupStart: new Date(Date.now() + HOUR),
    pickupEnd: new Date(Date.now() + 2 * HOUR),
  };
  mock.method(Order, 'findOne', async () => order);
  mock.method(Order, 'find', async () => []);
  mock.method(Order, 'updateMany', async () => ({}));
  mock.method(Order, 'exists', async () => null);
  mock.method(Order, 'updateOne', async () => ({}));

  const res = await call(`/api/orders/${order._id}`, { token });

  assert.equal(res.status, 200);
  assert.equal(res.body.order.rateUntil, null);
});

test('the stall average counts each visit once, by its stars', () => {
  const vendor = newId();
  const [match, visits, total] = ratings.stallRatingPipeline(vendor);

  assert.deepEqual(match.$match, { vendor, status: 'completed', rating: { $gte: 1 } });
  assert.deepEqual(visits.$group.stars, { $max: '$rating' });
  assert.deepEqual(visits.$group._id.$cond[1], { $concat: [{ $toString: '$customer' }, ':', '$checkoutId'] });
  assert.deepEqual(visits.$group._id.$cond[2], { $concat: ['order:', { $toString: '$_id' }] });
  assert.deepEqual(total.$group, { _id: null, average: { $avg: '$stars' }, count: { $sum: 1 } });
});

test('a stall with no ratings left has a count of 0 and no average', async () => {
  const vendor = newId();
  mock.method(Order, 'aggregate', async () => []);
  const updateOne = mock.method(Vendor, 'updateOne', async () => ({}));

  const result = await ratings.refreshStallRating(vendor);

  assert.deepEqual(result, { ratingAverage: null, ratingCount: 0 });
  assert.deepEqual(updateOne.mock.calls[0].arguments[1], { $set: { ratingCount: 0 }, $unset: { ratingAverage: 1 } });
});

test('only collected orders with a collection time have a rating window', () => {
  const completedAt = new Date('2026-12-17T10:00:00.000Z');
  assert.equal(ratings.rateUntil({ status: 'completed', completedAt }).toISOString(), '2026-12-20T10:00:00.000Z');
  assert.equal(ratings.rateUntil({ status: 'completed' }), null);
  assert.equal(ratings.rateUntil({ status: 'confirmed', completedAt }), null);
  assert.equal(ratings.rateUntil(null), null);
});

test('what customers see of a stall\'s rating: the average and the count only', () => {
  assert.deepEqual(ratings.stallRating({ ratingAverage: 4.6, ratingCount: 12, user: newId() }), {
    ratingAverage: 4.6,
    ratingCount: 12,
  });
  assert.deepEqual(ratings.stallRating({}), { ratingAverage: null, ratingCount: 0 });
});
