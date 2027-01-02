// Finding an order by its pickup code and marking it collected. These tests replace
// database calls and Firebase with mocks; nothing reaches the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Order = require('../src/models/Order');
const Vendor = require('../src/models/Vendor');
const Notification = require('../src/models/Notification');
const notifications = require('../src/services/notificationService');
const pushService = require('../src/services/pushService');
const vendorOrders = require('../src/services/vendorOrderService');
const { signToken } = require('../src/services/tokenService');
const { NO_STALL } = require('../src/controllers/orderController');
const { call } = require('./testServer');

const newId = () => new mongoose.Types.ObjectId();
const HOUR = 60 * 60 * 1000;

const vendorId = newId();
const otherStall = newId();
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
    const value = row[key];
    if (cond && typeof cond === 'object' && !(cond instanceof Date) && !(cond instanceof mongoose.Types.ObjectId)) {
      return Object.entries(cond).every(([op, arg]) => {
        if (op === '$in') return arg.map(String).includes(String(value));
        if (op === '$nin') return !arg.map(String).includes(String(value));
        throw new Error(`Unsupported ${op}`);
      });
    }
    return String(value) === String(cond);
  });
}

// In-memory orders behind the Mongoose calls the service makes. `find` honours the sort the
// code lookup asks for (latest pickup end first).
function fakeOrders(rows) {
  const pick = (filter) => rows.filter((row) => matches(row, filter));
  mock.method(Order, 'findOne', async (filter) => pick(filter)[0] ?? null);
  const find = mock.method(Order, 'find', async (filter, _fields, options = {}) => {
    const found = pick(filter);
    if (options.sort?.pickupEnd === -1) found.sort((a, b) => b.pickupEnd - a.pickupEnd);
    return found;
  });
  const update = mock.method(Order, 'findOneAndUpdate', async (filter, change) => {
    const row = pick(filter)[0];
    if (!row) return null;
    Object.assign(row, change.$set);
    return { ...row };
  });
  return { find, update };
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

function orderRow(fields = {}) {
  return {
    _id: newId(),
    customer,
    vendor: vendorId,
    listing: newId(),
    itemName: 'Nasi Lemak',
    stallName: 'Warung Pak Din',
    quantity: 2,
    unitPrice: 4.5,
    totalPrice: 9,
    status: 'pending',
    pickupCode: 'K7MQ4P',
    createdAt: new Date(Date.now() - HOUR),
    pickupStart: new Date(Date.now() + HOUR),
    pickupEnd: new Date(Date.now() + 3 * HOUR),
    ...fields,
  };
}

const ended = () => ({ pickupStart: new Date(Date.now() - 3 * HOUR), pickupEnd: new Date(Date.now() - HOUR) });

test('a pickup code opens the open order with that code, searching only the caller\'s stall', async () => {
  const token = asVendor();
  const order = orderRow();
  const { find } = fakeOrders([order, orderRow({ vendor: otherStall, pickupCode: 'AAAAAA' })]);

  const res = await call('/api/orders/vendor/code/k7mq4p', { token });

  assert.equal(res.status, 200);
  assert.deepEqual(res.body, { orderId: String(order._id), pickupEnded: false });
  const [filter] = find.mock.calls[0].arguments;
  assert.equal(String(filter.vendor), String(vendorId));
  assert.equal(filter.pickupCode, 'K7MQ4P', 'typed codes are matched in capitals');
  assert.deepEqual(filter.paymentStatus, { $nin: ['awaiting_payment', 'payment_failed'] });

  const elsewhere = await call('/api/orders/vendor/code/AAAAAA', { token });
  assert.equal(elsewhere.status, 404);
  assert.equal(elsewhere.body.code, 'NO_ORDER_FOR_CODE');
  assert.equal(elsewhere.body.error, 'No open order with this code at your stall.');
});

test('an unpaid card order is never found by its code', async () => {
  const token = asVendor();
  fakeOrders([orderRow({ paymentMethod: 'card', paymentStatus: 'awaiting_payment' })]);
  const res = await call('/api/orders/vendor/code/K7MQ4P', { token });
  assert.equal(res.status, 404);
});

test('a reused code opens the open order first, then one still to collect, then says what happened', async () => {
  const token = asVendor();
  const old = orderRow({ status: 'completed', ...ended() });
  const open = orderRow({ status: 'confirmed' });
  fakeOrders([old, open]);
  assert.equal((await call('/api/orders/vendor/code/K7MQ4P', { token })).body.orderId, String(open._id));

  const late = orderRow({ status: 'confirmed', ...ended() });
  fakeOrders([orderRow({ status: 'cancelled', ...ended(), pickupEnd: new Date() }), late]);
  const lateRes = await call('/api/orders/vendor/code/K7MQ4P', { token });
  assert.deepEqual(lateRes.body, { orderId: String(late._id), pickupEnded: true });

  fakeOrders([orderRow({ status: 'cancelled' }), orderRow({ status: 'completed', ...ended() })]);
  const collected = await call('/api/orders/vendor/code/K7MQ4P', { token });
  assert.equal(collected.status, 409);
  assert.equal(collected.body.code, 'ORDER_COMPLETED');
  assert.equal(collected.body.error, 'This order has already been collected.');

  fakeOrders([orderRow({ status: 'cancelled' })]);
  const cancelled = await call('/api/orders/vendor/code/K7MQ4P', { token });
  assert.equal(cancelled.status, 409);
  assert.equal(cancelled.body.error, 'This order was cancelled.');
});

test('the code lookup needs a vendor with a stall and a 6-character code', async () => {
  fakeOrders([]);
  const token = asVendor();
  const bad = await call('/api/orders/vendor/code/K7MQ', { token });
  assert.equal(bad.status, 400);
  assert.equal(bad.body.code, 'NOT_PICKUP_CODE');

  const noStall = await call('/api/orders/vendor/code/K7MQ4P', { token: asVendor({ stall: false }) });
  assert.equal(noStall.status, 404);
  assert.equal(noStall.body.error, NO_STALL);

  const customerToken = signedInAs(makeUser('customer'));
  assert.equal((await call('/api/orders/vendor/code/K7MQ4P', { token: customerToken })).status, 403);
});

test('Mark Collected completes a pending or confirmed order and tells the customer', async () => {
  const token = asVendor();
  const tasks = captureBackground();
  const pending = orderRow();
  fakeOrders([pending]);

  const res = await call(`/api/orders/vendor/${pending._id}/collect`, { method: 'POST', body: {}, token });

  assert.equal(res.status, 200);
  assert.equal(res.body.collected.length, 1);
  assert.equal(res.body.collected[0].status, 'completed');
  assert.equal(pending.status, 'completed');
  assert.ok(pending.completedAt instanceof Date);
  assert.equal(tasks.length, 2, 'the pickup verified push is sent in the background');
  assert.deepEqual(await stallsTold(tasks), [[String(vendorId)]], 'the stall\'s phones reload');

  const again = await call(`/api/orders/vendor/${pending._id}/collect`, { method: 'POST', body: {}, token });
  assert.equal(again.status, 200, 'collecting twice is harmless');
  assert.deepEqual(again.body.collected, []);
  assert.equal(tasks.length, 2, 'and tells nobody again');
});

test('Mark Collected works before pickup starts and after it ends, but not on a cancelled order', async () => {
  const now = new Date();
  captureBackground();
  const early = orderRow({ status: 'confirmed', pickupStart: new Date(now.getTime() + 5 * HOUR), pickupEnd: new Date(now.getTime() + 6 * HOUR) });
  const late = orderRow({ status: 'confirmed', ...ended() });
  const cancelled = orderRow({ status: 'cancelled' });
  fakeOrders([early, late, cancelled]);

  for (const order of [early, late]) {
    const result = await vendorOrders.collectOrder({ vendorId, orderId: String(order._id), now });
    assert.equal(result.collected.length, 1);
  }
  const refused = await vendorOrders.collectOrder({ vendorId, orderId: String(cancelled._id), now });
  assert.equal(refused.problem.status, 409);
  assert.equal(refused.problem.error, 'This order was cancelled.');
});

test('Mark All Collected completes every open item of the checkout at this stall only', async () => {
  const token = asVendor();
  const tasks = captureBackground();
  const checkoutId = 'checkout-7';
  const first = orderRow({ checkoutId });
  const second = orderRow({ checkoutId, itemName: 'Teh Tarik', quantity: 1, status: 'confirmed' });
  const gone = orderRow({ checkoutId, status: 'cancelled' });
  const otherStallItem = orderRow({ checkoutId, vendor: otherStall });
  fakeOrders([first, second, gone, otherStallItem]);

  const res = await call(`/api/orders/vendor/${first._id}/collect`, { method: 'POST', body: { wholeGroup: true }, token });

  assert.equal(res.status, 200);
  assert.deepEqual(res.body.collected.map((item) => item.itemName).sort(), ['Nasi Lemak', 'Teh Tarik']);
  assert.equal(gone.status, 'cancelled');
  assert.equal(otherStallItem.status, 'pending');
  assert.equal(tasks.length, 2);
  assert.deepEqual(await stallsTold(tasks), [[String(vendorId)]], 'the stall\'s phones reload');

  assert.equal(
    (await call(`/api/orders/vendor/${first._id}/collect`, { method: 'POST', body: { wholeGroup: 'yes' }, token })).status,
    400
  );
  assert.equal((await call(`/api/orders/vendor/${newId()}/collect`, { method: 'POST', body: {}, token })).status, 404);
});

test('the customer gets one "Pickup verified" per stall, always pushed, then a re-sync', async () => {
  const saved = [];
  const pushes = [];
  mock.method(notifications, 'isReady', () => true);
  mock.method(Notification, 'insertMany', async (docs) => {
    const withIds = docs.map((doc) => ({ _id: newId(), ...doc }));
    saved.push(...withIds);
    return withIds;
  });
  mock.method(User, 'find', () => ({
    select: async () => [{ _id: customer, deviceTokens: ['c-phone'], notificationPrefs: { orderPlaced: false, itemChanges: false } }],
  }));
  mock.method(User, 'updateOne', async () => ({}));
  mock.method(pushService, 'sendToTokens', async (tokens, message) => {
    pushes.push({ tokens, message });
    return [];
  });

  await notifications.pickupVerified([
    orderRow({ status: 'completed' }),
    orderRow({ status: 'completed', itemName: 'Teh Tarik', quantity: 1 }),
  ]);

  assert.equal(saved.length, 1);
  assert.equal(saved[0].type, 'pickup_verified');
  assert.equal(saved[0].title, 'Pickup verified');
  assert.equal(saved[0].body, 'You collected 2 x Nasi Lemak and 1 x Teh Tarik from Warung Pak Din. Thanks for saving food!');
  const visible = pushes.filter((push) => !push.message.silent);
  assert.equal(visible.length, 1, 'no switch turns it off');
  assert.equal(visible[0].message.data.type, 'pickup_verified');
  assert.deepEqual(pushes.filter((push) => push.message.silent).map((push) => push.message.data.type), ['orders_changed']);
  assert.deepEqual(await notifications.pickupVerified([]), []);
});
