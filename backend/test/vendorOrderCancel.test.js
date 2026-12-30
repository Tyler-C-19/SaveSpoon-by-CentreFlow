// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Order = require('../src/models/Order');
const Listing = require('../src/models/Listing');
const Vendor = require('../src/models/Vendor');
const SalesRecord = require('../src/models/SalesRecord');
const notifications = require('../src/services/notificationService');
const { signToken } = require('../src/services/tokenService');
const { VENDOR_CANCEL_REASON_ERROR } = require('../src/validators/orderValidators');
const { NO_STALL } = require('../src/controllers/orderController');
const { call } = require('./testServer');

const newId = () => new mongoose.Types.ObjectId();
const MINUTE = 60 * 1000;
const HOUR = 60 * MINUTE;

const vendorId = newId();
const customer = newId();

beforeEach(() => mock.restoreAll());

const makeUser = (role) => new User({ name: 'Test', email: `${role}@example.com`, role, emailVerified: true });

function signedInAs(user) {
  mock.method(User, 'findById', () => Promise.resolve(user));
  return signToken(user.id);
}

function asVendor({ stall = true } = {}) {
  mock.method(Vendor, 'findOne', async () => (stall ? { _id: vendorId } : null));
  return signedInAs(makeUser('vendor'));
}

function matches(row, filter) {
  return Object.entries(filter).every(([key, cond]) => {
    if (key === '$or') return cond.some((part) => matches(row, part));
    const value = row[key];
    if (cond && typeof cond === 'object' && !(cond instanceof Date) && !(cond instanceof mongoose.Types.ObjectId)) {
      return Object.entries(cond).every(([op, arg]) => {
        if (op === '$in') return arg.map(String).includes(String(value));
        if (op === '$gt') return value != null && new Date(value) > new Date(arg);
        if (op === '$gte') return value != null && value >= arg;
        throw new Error(`Unsupported ${op}`);
      });
    }
    if (cond instanceof Date) return new Date(value).getTime() === cond.getTime();
    return String(value) === String(cond);
  });
}

function apply(row, update) {
  Object.assign(row, update.$set ?? {});
  for (const [key, by] of Object.entries(update.$inc ?? {})) row[key] = (row[key] ?? 0) + by;
}

// In-memory orders, listings and sales records behind the Mongoose calls the service makes.
function fakeStore({ orders = [], listings = [], records = [] }) {
  const pick = (rows, filter) => rows.filter((item) => matches(item, filter));
  mock.method(Order, 'findOne', async (filter) => pick(orders, filter)[0] ?? null);
  mock.method(Order, 'find', async (filter) => pick(orders, filter));
  mock.method(Order, 'findOneAndUpdate', async (filter, update) => {
    const found = pick(orders, filter)[0];
    if (!found) return null;
    apply(found, update);
    return { ...found };
  });
  const updater = (rows) => async (filter, update) => {
    const found = pick(rows, filter)[0];
    if (found) apply(found, update);
    return { matchedCount: found ? 1 : 0 };
  };
  mock.method(Listing, 'updateOne', updater(listings));
  mock.method(SalesRecord, 'updateOne', updater(records));
}

function captureBackground() {
  const tasks = [];
  mock.method(notifications, 'inBackground', (task) => tasks.push(task));
  return tasks;
}

// Runs the last background task, which tells the stall's own phones, and returns the stalls told.
async function stallsTold(tasks) {
  const told = mock.method(notifications, 'stallOrdersChanged', async () => {});
  await tasks.at(-1)();
  return told.mock.calls.map((item) => item.arguments[0].map(String));
}

const pickupEnd = new Date(Date.now() + 3 * HOUR);

function orderRow(fields = {}) {
  return {
    _id: newId(),
    customer,
    vendor: vendorId,
    listing: 'listing-1',
    itemName: 'Mee Goreng Mamak',
    stallName: 'Kafe Cendana',
    quantity: 2,
    totalPrice: 7,
    status: 'pending',
    createdAt: new Date(Date.now() - HOUR),
    pickupStart: new Date(Date.now() + HOUR),
    pickupEnd,
    ...fields,
  };
}

const listingRow = (fields = {}) => ({ _id: 'listing-1', pickupEnd, quantityAvailable: 3, soldCount: 5, ...fields });

const cancelUrl = (order) => `/api/orders/vendor/${order._id}/cancel`;

test('every vendor order route is for vendors only', async () => {
  const routes = [
    ['GET', '/api/orders/vendor'],
    ['GET', '/api/orders/vendor/summary'],
    ['POST', '/api/orders/vendor/confirm-all'],
    ['POST', '/api/orders/vendor/cancel-all'],
    ['GET', `/api/orders/vendor/${newId()}`],
    ['POST', `/api/orders/vendor/${newId()}/confirm`],
    ['POST', `/api/orders/vendor/${newId()}/cancel`],
  ];
  for (const [method, url] of routes) {
    assert.equal((await call(url, { method, body: method === 'POST' ? {} : undefined })).status, 401, url);
    for (const role of ['customer', 'admin']) {
      const res = await call(url, { method, body: method === 'POST' ? {} : undefined, token: signedInAs(makeUser(role)) });
      assert.equal(res.status, 403, `${role} ${url}`);
    }
  }
});

test('a vendor without a stall is told to set it up', async () => {
  const token = asVendor({ stall: false });
  const res = await call('/api/orders/vendor', { token });
  assert.equal(res.status, 404);
  assert.equal(res.body.error, NO_STALL);
});

test('the list checks its tab, page and listing filter', async () => {
  const token = asVendor();
  const aggregate = mock.method(Order, 'aggregate', async () => []);
  mock.method(User, 'find', () => ({ select: async () => [] }));

  assert.equal((await call('/api/orders/vendor?tab=cancelled', { token })).status, 400);
  assert.equal((await call('/api/orders/vendor?page=0', { token })).status, 400);
  assert.equal((await call('/api/orders/vendor?listing=nope', { token })).status, 400);
  assert.equal(aggregate.mock.callCount(), 0);

  const listing = newId();
  const res = await call(`/api/orders/vendor?tab=upcoming&listing=${listing}`, { token });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body, { groups: [], hasMore: false });
  const match = aggregate.mock.calls[0].arguments[0][0].$match;
  assert.equal(String(match.listing), String(listing));
  assert.equal(String(match.vendor), String(vendorId));
});

test('a vendor must give one of the stall reasons', async () => {
  const token = asVendor();
  const url = `/api/orders/vendor/${newId()}/cancel`;
  for (const body of [{}, { reason: 'changed_mind' }, { reason: 'sold_out', wholeGroup: 'yes' }]) {
    const res = await call(url, { method: 'POST', body, token });
    assert.equal(res.status, 400, JSON.stringify(body));
  }
  assert.equal((await call(url, { method: 'POST', body: {}, token })).body.error, VENDOR_CANCEL_REASON_ERROR);
});

test("another stall's order is not found", async () => {
  const token = asVendor();
  fakeStore({ orders: [orderRow({ vendor: newId() })] });
  const res = await call(`/api/orders/vendor/${newId()}/cancel`, { method: 'POST', body: { reason: 'other' }, token });
  assert.equal(res.status, 404);
});

test('a stall cancel returns the stock once and tells the customer', async () => {
  const token = asVendor();
  const tasks = captureBackground();
  const order = orderRow();
  const listing = listingRow();
  fakeStore({ orders: [order], listings: [listing] });

  const res = await call(cancelUrl(order), { method: 'POST', body: { reason: 'closing_early' }, token });

  assert.equal(res.status, 200);
  assert.equal(res.body.cancelled.length, 1);
  assert.equal(res.body.cancelled[0].cancelledBy, 'vendor');
  assert.equal(res.body.cancelled[0].cancelReason, 'closing_early');
  assert.equal(order.status, 'cancelled');
  assert.equal(listing.quantityAvailable, 5);
  assert.equal(listing.soldCount, 3);
  assert.equal(tasks.length, 2, 'the customer is told in the background');
  assert.deepEqual(await stallsTold(tasks), [[String(vendorId)]], 'the stall\'s phones reload');

  const again = await call(cancelUrl(order), { method: 'POST', body: { reason: 'closing_early' }, token });
  assert.equal(again.status, 409);
  assert.equal(again.body.code, 'ALREADY_CANCELLED');
  assert.equal(listing.quantityAvailable, 5, 'stock not returned twice');
});

test('stock goes back to a turned-off listing too', async () => {
  const token = asVendor();
  captureBackground();
  const order = orderRow();
  const listing = listingRow({ status: 'inactive' });
  fakeStore({ orders: [order], listings: [listing] });

  await call(cancelUrl(order), { method: 'POST', body: { reason: 'other' }, token });
  assert.equal(listing.quantityAvailable, 5);
});

test('"Sold out" reverses the sale but leaves nothing to order', async () => {
  const token = asVendor();
  captureBackground();
  const order = orderRow();
  const listing = listingRow();
  fakeStore({ orders: [order], listings: [listing] });

  const res = await call(cancelUrl(order), { method: 'POST', body: { reason: 'sold_out' }, token });
  assert.equal(res.status, 200);
  assert.equal(listing.quantityAvailable, 0);
  assert.equal(listing.soldCount, 3);
});

test('an earlier round corrects its sales record instead of today\'s stock', async () => {
  const token = asVendor();
  captureBackground();
  const order = orderRow();
  const listing = listingRow({ pickupEnd: new Date(pickupEnd.getTime() + 24 * HOUR) });
  const record = { listing: 'listing-1', pickupEnd, stockOffered: 10, sold: 6, leftover: 4 };
  const soldOutOrder = orderRow({ quantity: 1 });
  fakeStore({ orders: [order, soldOutOrder], listings: [listing], records: [record] });

  await call(cancelUrl(order), { method: 'POST', body: { reason: 'other' }, token });
  assert.deepEqual([record.sold, record.leftover, record.stockOffered], [4, 6, 10]);
  assert.equal(listing.quantityAvailable, 3, 'the current round is not touched');

  await call(cancelUrl(soldOutOrder), { method: 'POST', body: { reason: 'sold_out' }, token });
  assert.deepEqual([record.sold, record.leftover, record.stockOffered], [3, 6, 9]);
});

test('a whole checkout can be cancelled, skipping what is already closed', async () => {
  const token = asVendor();
  captureBackground();
  const first = orderRow({ checkoutId: 'checkout-1' });
  const second = orderRow({ checkoutId: 'checkout-1', status: 'confirmed', quantity: 1 });
  const done = orderRow({ checkoutId: 'checkout-1', status: 'completed' });
  const otherStall = orderRow({ checkoutId: 'checkout-1', vendor: newId() });
  const listing = listingRow();
  fakeStore({ orders: [first, second, done, otherStall], listings: [listing] });

  const res = await call(cancelUrl(first), {
    method: 'POST', body: { reason: 'closing_early', wholeGroup: true }, token,
  });
  assert.equal(res.body.cancelled.length, 2);
  assert.deepEqual([first, second, done, otherStall].map((item) => item.status), ['cancelled', 'cancelled', 'completed', 'pending']);
  assert.equal(listing.quantityAvailable, 6);
});

test('"Sold out" can also cancel the other open orders for the item in the same round', async () => {
  const token = asVendor();
  captureBackground();
  const order = orderRow();
  const sameItem = orderRow({ customer: newId(), quantity: 1 });
  const nextRound = orderRow({ customer: newId(), pickupEnd: new Date(pickupEnd.getTime() + 24 * HOUR) });
  const otherItem = orderRow({ listing: 'listing-2' });
  const listing = listingRow();
  fakeStore({ orders: [order, sameItem, nextRound, otherItem], listings: [listing] });

  const res = await call(cancelUrl(order), {
    method: 'POST', body: { reason: 'sold_out', alsoSameItem: true }, token,
  });
  assert.equal(res.body.cancelled.length, 2);
  assert.deepEqual([order, sameItem, nextRound, otherItem].map((item) => item.status), ['cancelled', 'cancelled', 'pending', 'pending']);
  assert.equal(sameItem.cancelReason, 'sold_out');
  assert.deepEqual([listing.quantityAvailable, listing.soldCount], [0, 2]);
});

test('alsoSameItem is ignored for other reasons', async () => {
  const token = asVendor();
  captureBackground();
  const order = orderRow();
  const sameItem = orderRow({ customer: newId() });
  fakeStore({ orders: [order, sameItem], listings: [listingRow()] });

  await call(cancelUrl(order), { method: 'POST', body: { reason: 'other', alsoSameItem: true }, token });
  assert.equal(sameItem.status, 'pending');
});

test('a stall can still cancel after pickup starts, but not once it ends or is collected', async () => {
  const token = asVendor();
  captureBackground();
  const started = orderRow({ pickupStart: new Date(Date.now() - MINUTE), status: 'confirmed' });
  const ended = orderRow({ pickupEnd: new Date(Date.now() - MINUTE) });
  const collected = orderRow({ status: 'completed' });
  fakeStore({ orders: [started, ended, collected], listings: [listingRow()] });

  assert.equal((await call(cancelUrl(started), { method: 'POST', body: { reason: 'other' }, token })).status, 200);
  const late = await call(cancelUrl(ended), { method: 'POST', body: { reason: 'other' }, token });
  assert.deepEqual([late.status, late.body.code], [409, 'PICKUP_ENDED']);
  const gone = await call(cancelUrl(collected), { method: 'POST', body: { reason: 'other' }, token });
  assert.deepEqual([gone.status, gone.body.code], [409, 'ORDER_COMPLETED']);
});

test('confirm, Confirm All and the summary work over HTTP', async () => {
  const token = asVendor();
  captureBackground();
  const order = orderRow();
  fakeStore({ orders: [order, orderRow()] });

  const summary = await call('/api/orders/vendor/summary', { token });
  assert.equal(summary.status, 200);
  assert.equal(summary.body.pending, 2);

  const confirmed = await call(`/api/orders/vendor/${order._id}/confirm`, { method: 'POST', body: {}, token });
  assert.equal(confirmed.status, 200);
  assert.equal(confirmed.body.confirmed[0].status, 'confirmed');

  assert.equal((await call('/api/orders/vendor/confirm-all', { method: 'POST', body: { listing: 'x' }, token })).status, 400);
  const all = await call('/api/orders/vendor/confirm-all', { method: 'POST', body: {}, token });
  assert.equal(all.body.confirmed.length, 1);
});

test('Cancel All cancels every open order to collect today, with its reason', async () => {
  const token = asVendor();
  const tasks = captureBackground();
  // Pickups that opened half an hour ago are today's whatever the time of day.
  const today = { pickupStart: new Date(Date.now() - HOUR / 2) };
  const pending = orderRow(today);
  const confirmed = orderRow({ ...today, status: 'confirmed', quantity: 1 });
  const tomorrow = orderRow({
    pickupStart: new Date(Date.now() + 30 * HOUR),
    pickupEnd: new Date(Date.now() + 32 * HOUR),
  });
  const done = orderRow({ status: 'completed' });
  const listing = listingRow();
  fakeStore({ orders: [pending, confirmed, tomorrow, done], listings: [listing] });

  const noReason = await call('/api/orders/vendor/cancel-all', { method: 'POST', body: {}, token });
  assert.equal(noReason.status, 400);
  assert.equal(noReason.body.error, VENDOR_CANCEL_REASON_ERROR);
  const badListing = await call('/api/orders/vendor/cancel-all', {
    method: 'POST', body: { reason: 'closing_early', listing: 'x' }, token,
  });
  assert.equal(badListing.status, 400);

  const res = await call('/api/orders/vendor/cancel-all', {
    method: 'POST', body: { reason: 'closing_early' }, token,
  });
  assert.equal(res.status, 200);
  assert.equal(res.body.cancelled.length, 2);
  for (const order of [pending, confirmed]) {
    assert.equal(order.status, 'cancelled');
    assert.equal(order.cancelledBy, 'vendor');
    assert.equal(order.cancelReason, 'closing_early');
  }
  assert.equal(tomorrow.status, 'pending', 'only today is cancelled');
  assert.equal(done.status, 'completed');
  // Stock goes back, once per order.
  assert.equal(listing.quantityAvailable, 6);
  assert.equal(listing.soldCount, 2);
  assert.equal(tasks.length, 2, 'customers are told');
  assert.deepEqual(await stallsTold(tasks), [[String(vendorId)]], 'the stall\'s phones reload');

  const again = await call('/api/orders/vendor/cancel-all', {
    method: 'POST', body: { reason: 'closing_early' }, token,
  });
  assert.equal(again.body.cancelled.length, 0, 'a repeat changes nothing');
  assert.equal(listing.quantityAvailable, 6);
});

test('a database error is reported plainly', async () => {
  const token = asVendor();
  mock.method(Order, 'findOne', async () => { throw new Error('down'); });
  mock.method(console, 'error', () => {});
  const res = await call(`/api/orders/vendor/${newId()}/cancel`, { method: 'POST', body: { reason: 'other' }, token });
  assert.equal(res.status, 500);
  assert.match(res.body.error, /couldn't update this order/);
});
