// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Order = require('../src/models/Order');
const { signToken } = require('../src/services/tokenService');
const {
  setArrival, withCancelInfo, arrivalRange, ARRIVAL_SAVES, ARRIVAL_LIMIT_ERROR,
} = require('../src/services/orderService');
const { ARRIVAL_TIME_ERROR } = require('../src/validators/orderValidators');
const { call } = require('./testServer');

const newId = () => new mongoose.Types.ObjectId();
const MINUTE = 60 * 1000;
const HOUR = 60 * MINUTE;
// 09:00 to 11:00 UTC is 5:00 PM to 7:00 PM in Malaysia.
const NOW = new Date('2026-12-07T08:00:00Z');
const START = new Date('2026-12-07T09:00:00Z');
const END = new Date('2026-12-07T11:00:00Z');

const customer = newId();

beforeEach(() => mock.restoreAll());

function orderRow(fields = {}) {
  return {
    _id: newId(),
    customer,
    vendor: newId(),
    listing: newId(),
    requestId: 'request-123',
    itemName: 'Nasi Lemak',
    status: 'pending',
    quantity: 1,
    createdAt: new Date(NOW.getTime() - HOUR),
    pickupStart: START,
    pickupEnd: END,
    ...fields,
  };
}

function matches(row, filter) {
  return Object.entries(filter).every(([key, cond]) => {
    if (key === '$or') return cond.some((part) => matches(row, part));
    const value = row[key];
    if (cond && typeof cond === 'object' && !(cond instanceof Date) && !(cond instanceof mongoose.Types.ObjectId)) {
      return Object.entries(cond).every(([op, arg]) => {
        if (op === '$in') return arg.includes(value);
        if (op === '$gt') return value > arg;
        if (op === '$lt') return value < arg;
        if (op === '$exists') return (value !== undefined) === arg;
        throw new Error(`Unsupported ${op}`);
      });
    }
    return String(value) === String(cond);
  });
}

function fakeOrders(rows) {
  const pick = (filter) => rows.filter((item) => matches(item, filter));
  mock.method(Order, 'findOne', async (filter) => pick(filter)[0] ?? null);
  return mock.method(Order, 'findOneAndUpdate', async (filter, update) => {
    const found = pick(filter)[0];
    if (!found) return null;
    Object.assign(found, update.$set ?? {});
    for (const key of Object.keys(update.$unset ?? {})) delete found[key];
    for (const [key, by] of Object.entries(update.$inc ?? {})) found[key] = (found[key] ?? 0) + by;
    return { ...found };
  });
}

const at = (minutesAfterStart) => new Date(START.getTime() + minutesAfterStart * MINUTE);

test('an arrival time can be set anywhere in the pickup window, to the minute', async () => {
  const order = orderRow();
  fakeOrders([order]);

  const result = await setArrival({ customer, orderId: String(order._id), arriveAround: '2026-12-07T09:30:45.123Z', now: NOW });

  assert.deepEqual(order.arriveAround, at(30));
  assert.equal(order.arriveChanges, 1);
  assert.equal(result.arrivalSavesLeft, ARRIVAL_SAVES - 1);
  assert.equal('customer' in result.order, false);
  assert.ok(await setArrival({ customer, orderId: String(order._id), arriveAround: END.toISOString(), now: NOW }));
  assert.deepEqual(order.arriveAround, END);
});

test('times outside the window, or already past, are refused with the allowed range', async () => {
  const order = orderRow();
  fakeOrders([order]);

  const early = await setArrival({ customer, orderId: String(order._id), arriveAround: at(-1).toISOString(), now: NOW });
  assert.equal(early.problem.status, 400);
  assert.equal(early.problem.error, 'Choose a time between 5:00 PM and 7:00 PM.');
  const late = await setArrival({ customer, orderId: String(order._id), arriveAround: at(121).toISOString(), now: NOW });
  assert.equal(late.problem.code, 'ARRIVAL_OUTSIDE');

  const during = at(45);
  const past = await setArrival({ customer, orderId: String(order._id), arriveAround: at(30).toISOString(), now: during });
  assert.equal(past.problem.error, 'Choose a time between 5:45 PM and 7:00 PM.');
  assert.equal(order.arriveChanges, undefined, 'nothing saved');
  assert.deepEqual(arrivalRange(order, during), { earliest: during, latest: END });
});

test('the first time plus two changes are allowed; clearing counts as a change', async () => {
  const order = orderRow();
  fakeOrders([order]);
  const save = (value) => setArrival({ customer, orderId: String(order._id), arriveAround: value, now: NOW });

  assert.equal((await save(at(10).toISOString())).arrivalSavesLeft, 2);
  assert.equal((await save(at(10).toISOString())).arrivalSavesLeft, 2, 'the same time is not a change');
  assert.equal((await save(null)).arrivalSavesLeft, 1);
  assert.equal(order.arriveAround, undefined);
  assert.equal((await save(null)).arrivalSavesLeft, 1, 'clearing nothing is not a change');
  assert.equal((await save(at(20).toISOString())).arrivalSavesLeft, 0);

  const locked = await save(at(40).toISOString());
  assert.equal(locked.problem.status, 409);
  assert.equal(locked.problem.code, 'ARRIVAL_LIMIT');
  assert.equal(locked.problem.error, ARRIVAL_LIMIT_ERROR);
  assert.deepEqual(order.arriveAround, at(20));
});

test("one arrival time covers the vendor's other open orders in the same checkout", async () => {
  const vendor = newId();
  const order = orderRow({ vendor, checkoutId: 'checkout-1' });
  const sibling = orderRow({ vendor, checkoutId: 'checkout-1' });
  const lateWindow = orderRow({ vendor, checkoutId: 'checkout-1', pickupStart: at(60) });
  const otherVendor = orderRow({ checkoutId: 'checkout-1' });
  const rows = [order, sibling, lateWindow, otherVendor];
  fakeOrders(rows);
  mock.method(Order, 'find', async (filter) => rows.filter((row) => String(row._id) !== String(filter._id.$ne)
    && matches(row, { customer: filter.customer, vendor: filter.vendor, checkoutId: filter.checkoutId, status: filter.status })));
  const updates = mock.method(Order, 'updateOne', async ({ _id }, update) => {
    const row = rows.find((item) => String(item._id) === String(_id));
    Object.assign(row, update.$set ?? {});
    for (const key of Object.keys(update.$unset ?? {})) delete row[key];
    row.arriveChanges = Math.max(row.arriveChanges ?? 0, update.$max.arriveChanges);
  });

  const result = await setArrival({ customer, orderId: String(order._id), arriveAround: at(30).toISOString(), now: NOW });

  assert.deepEqual(result.alsoSet, [String(sibling._id)]);
  assert.deepEqual(sibling.arriveAround, at(30));
  assert.equal(sibling.arriveChanges, 1, 'they share the save count');
  assert.equal(lateWindow.arriveAround, undefined, 'outside its own window, so left as it was');
  assert.equal(otherVendor.arriveAround, undefined, "another vendor's order is not touched");

  await setArrival({ customer, orderId: String(order._id), arriveAround: null, now: NOW });
  assert.equal(sibling.arriveAround, undefined, 'clearing clears the checkout too');
  assert.equal(updates.mock.callCount(), 3);
});

test('an order outside any checkout only changes itself', async () => {
  const order = orderRow();
  fakeOrders([order]);
  const find = mock.method(Order, 'find', async () => []);
  const result = await setArrival({ customer, orderId: String(order._id), arriveAround: at(15).toISOString(), now: NOW });
  assert.deepEqual(result.alsoSet, []);
  assert.equal(find.mock.callCount(), 0);
});

test('cancelled, collected and ended orders take no arrival time', async () => {
  const rows = [
    orderRow({ status: 'cancelled' }),
    orderRow({ status: 'completed' }),
    orderRow({ pickupEnd: new Date(NOW.getTime() - MINUTE) }),
  ];
  fakeOrders(rows);
  for (const order of rows) {
    const result = await setArrival({ customer, orderId: String(order._id), arriveAround: null, now: NOW });
    assert.equal(result.problem.code, 'ARRIVAL_CLOSED');
  }
  const confirmed = orderRow({ status: 'confirmed' });
  fakeOrders([confirmed]);
  assert.ok((await setArrival({ customer, orderId: String(confirmed._id), arriveAround: at(5).toISOString(), now: NOW })).order);
});

test("another customer's order or a bad ID is not found", async () => {
  fakeOrders([orderRow({ customer: newId() })]);
  assert.equal((await setArrival({ customer, orderId: String(newId()), arriveAround: null, now: NOW })).problem.status, 404);
  assert.equal((await setArrival({ customer, orderId: 'nope', arriveAround: null, now: NOW })).problem.status, 404);
});

test('order details say how many arrival saves are left', async () => {
  const details = await withCancelInfo(orderRow({ arriveChanges: 2, pickupCode: 'KMQ4PA' }), customer, NOW);
  assert.equal(details.arrivalSavesLeft, 1);
  assert.equal((await withCancelInfo(orderRow({ pickupCode: 'KMQ4PA' }), customer, NOW)).arrivalSavesLeft, 3);
});

function signedInAs(role) {
  const user = new User({ name: 'Test', email: `${role}@example.com`, role, emailVerified: true });
  user._id = customer;
  mock.method(User, 'findById', () => Promise.resolve(user));
  return signToken(user.id);
}

test('PUT /api/orders/:id/arrival is customer-only and checks the time format', async () => {
  const url = `/api/orders/${newId()}/arrival`;
  assert.equal((await call(url, { method: 'PUT', body: { arriveAround: null } })).status, 401);
  assert.equal((await call(url, { method: 'PUT', body: { arriveAround: null }, token: signedInAs('vendor') })).status, 403);

  const token = signedInAs('customer');
  const update = fakeOrders([]);
  for (const arriveAround of [undefined, '', '17:30', '2026-12-07 09:30', '2026-12-07T09:30:00', 5]) {
    const res = await call(url, { method: 'PUT', body: { arriveAround }, token });
    assert.equal(res.status, 400, String(arriveAround));
    assert.equal(res.body.error, ARRIVAL_TIME_ERROR);
  }
  assert.equal(update.mock.callCount(), 0);
});

test('PUT /api/orders/:id/arrival saves the time and returns the saves left', async () => {
  const token = signedInAs('customer');
  const order = orderRow({ pickupStart: new Date(Date.now() + HOUR), pickupEnd: new Date(Date.now() + 3 * HOUR) });
  fakeOrders([order]);
  const chosen = new Date(order.pickupStart.getTime() + 30 * MINUTE);
  chosen.setUTCSeconds(0, 0);

  const res = await call(`/api/orders/${order._id}/arrival`, {
    method: 'PUT', body: { arriveAround: chosen.toISOString() }, token,
  });

  assert.equal(res.status, 200);
  assert.equal(res.body.arrivalSavesLeft, 2);
  assert.equal(res.body.order.arriveAround, chosen.toISOString());
  assert.deepEqual(res.body.alsoSet, []);
});
