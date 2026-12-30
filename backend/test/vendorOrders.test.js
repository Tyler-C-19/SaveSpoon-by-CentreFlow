// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Order = require('../src/models/Order');
const Listing = require('../src/models/Listing');
const Vendor = require('../src/models/Vendor');
const notifications = require('../src/services/notificationService');
const vendorOrders = require('../src/services/vendorOrderService');
const { sampleListings } = require('../seed/sampleListings');
const { sampleOrders } = require('../seed/sampleOrders');

const newId = () => new mongoose.Types.ObjectId();
const MINUTE = 60 * 1000;
const HOUR = 60 * MINUTE;
const NOW = new Date('2026-12-07T09:00:00Z');

const vendorId = newId();
// Item name and quantity only, for tests that don't look at the times.
const named = (items) => items.map(({ itemName, quantity }) => ({ itemName, quantity }));
const customerA = newId();
const customerB = newId();

beforeEach(() => mock.restoreAll());

function matches(row, filter) {
  return Object.entries(filter).every(([key, cond]) => {
    if (key === '$or') return cond.some((part) => matches(row, part));
    const value = row[key];
    if (cond && typeof cond === 'object' && !(cond instanceof Date) && !(cond instanceof mongoose.Types.ObjectId)) {
      return Object.entries(cond).every(([op, arg]) => {
        if (op === '$in') return arg.map(String).includes(String(value));
        if (op === '$nin') return !arg.map(String).includes(String(value));
        if (op === '$gt') return value != null && value > arg;
        if (op === '$lte') return value != null && value <= arg;
        throw new Error(`Unsupported ${op}`);
      });
    }
    return String(value) === String(cond);
  });
}

function apply(row, update) {
  Object.assign(row, update.$set ?? {});
  for (const [key, by] of Object.entries(update.$inc ?? {})) row[key] = (row[key] ?? 0) + by;
}

function fakeOrders(rows) {
  const pick = (filter) => rows.filter((row) => matches(row, filter));
  mock.method(Order, 'findOne', async (filter) => pick(filter)[0] ?? null);
  mock.method(Order, 'find', async (filter) => pick(filter));
  mock.method(Order, 'findOneAndUpdate', async (filter, update) => {
    const row = pick(filter)[0];
    if (!row) return null;
    apply(row, update);
    return { ...row };
  });
}

function names(map) {
  mock.method(User, 'find', () => ({
    select: async () => Object.entries(map).map(([_id, name]) => ({ _id, name })),
  }));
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

function row(fields = {}) {
  return {
    _id: newId(),
    customer: customerA,
    vendor: vendorId,
    listing: newId(),
    requestId: 'request-123',
    itemName: 'Mee Goreng Mamak',
    stallName: 'Kafe Cendana',
    quantity: 2,
    unitPrice: 3.5,
    totalPrice: 7,
    status: 'pending',
    createdAt: new Date(NOW.getTime() - HOUR),
    pickupStart: new Date(NOW.getTime() + HOUR),
    pickupEnd: new Date(NOW.getTime() + 3 * HOUR),
    ...fields,
  };
}

test('tabs: upcoming is open orders still to collect, history the rest', () => {
  const listingId = newId();
  const upcoming = vendorOrders.vendorTabMatch('upcoming', vendorId, NOW);
  assert.deepEqual(upcoming, { vendor: vendorId, status: { $in: ['pending', 'confirmed'] }, pickupEnd: { $gt: NOW } });

  const history = vendorOrders.vendorTabMatch('history', vendorId, NOW, String(listingId));
  assert.deepEqual(history, {
    vendor: vendorId,
    listing: listingId,
    $or: [{ status: { $nin: ['pending', 'confirmed'] } }, { pickupEnd: { $lte: NOW } }],
  });
  assert.deepEqual(vendorOrders.vendorTabMatch('all', String(vendorId), NOW), { vendor: vendorId });
});

test('orders are grouped by checkout, soonest pickup first in Upcoming and newest first elsewhere', () => {
  const pipeline = vendorOrders.vendorGroupPipeline('upcoming', vendorId, { now: NOW, page: 2, pageSize: 20 });
  const group = pipeline.find((stage) => stage.$group).$group;
  assert.deepEqual(group._id, { $ifNull: ['$checkoutId', { $toString: '$_id' }] });
  assert.deepEqual(pipeline.at(-3).$sort, { firstPickup: 1, _id: 1 });
  assert.equal(pipeline.at(-2).$skip, 20);
  assert.equal(pipeline.at(-1).$limit, 21);

  const history = vendorOrders.vendorGroupPipeline('history', vendorId, { now: NOW });
  assert.deepEqual(history.at(-3).$sort, { lastPlaced: -1, _id: -1 });
});

test('the list shows first names, a group total and order references, never customer IDs', async () => {
  const first = row({ checkoutId: 'checkout-1', totalPrice: 3.5, quantity: 1 });
  const second = row({ checkoutId: 'checkout-1', itemName: 'Roti Jala', totalPrice: 2, quantity: 1 });
  const single = row({ customer: customerB, status: 'confirmed' });
  const extra = row();
  const aggregate = mock.method(Order, 'aggregate', async () => [
    { _id: 'checkout-1', orders: [first, second] },
    { _id: String(single._id), orders: [single] },
    { _id: String(extra._id), orders: [extra] },
  ]);
  names({ [customerA]: 'Aisyah Rahman', [customerB]: 'ben' });

  const result = await vendorOrders.listVendorOrders({
    vendorId, tab: 'upcoming', page: 1, pageSize: 2, now: NOW,
  });

  assert.equal(aggregate.mock.calls[0].arguments[0][0].$match.vendor.toString(), vendorId.toString());
  assert.equal(result.hasMore, true);
  assert.equal(result.groups.length, 2);
  const [group, alone] = result.groups;
  assert.equal(group.customerName, 'Aisyah');
  assert.equal(group.totalPrice, 5.5);
  second.status = 'cancelled';
  const after = await vendorOrders.listVendorOrders({ vendorId, tab: 'upcoming', page: 1, pageSize: 2, now: NOW });
  assert.equal(after.groups[0].totalPrice, 3.5);
  assert.equal(group.orders.length, 2);
  assert.equal(group.orders[0].ref, `#${String(first._id).slice(-6).toUpperCase()}`);
  assert.equal(group.orders[0].canConfirm, true);
  assert.equal(group.orders[0].canCancel, true);
  assert.equal('customer' in group.orders[0], false);
  assert.equal('requestId' in group.orders[0], false);
  assert.equal(alone.customerName, 'ben');
  assert.equal(alone.orders[0].canConfirm, false, 'already confirmed');
});

test('first names fall back when the name is blank', () => {
  assert.equal(vendorOrders.firstName('  Siti  Nur '), 'Siti');
  assert.equal(vendorOrders.firstName(''), 'Customer');
  assert.equal(vendorOrders.firstName(undefined), 'Customer');
});

test('the details show the whole checkout from this stall and how many others ordered the item', async () => {
  const listing = newId();
  const first = row({ checkoutId: 'checkout-1', listing });
  const second = row({ checkoutId: 'checkout-1', itemName: 'Roti Jala' });
  const sameItem = row({ customer: customerB, listing });
  const laterRound = row({ customer: customerB, listing, pickupEnd: new Date(NOW.getTime() + 30 * HOUR) });
  const otherStall = row({ checkoutId: 'checkout-1', vendor: newId() });
  fakeOrders([first, second, sameItem, laterRound, otherStall]);
  names({ [customerA]: 'Aisyah' });

  const result = await vendorOrders.vendorOrderDetails({ vendorId, orderId: String(second._id), now: NOW });

  assert.equal(result.orderId, String(second._id));
  assert.equal(result.group.customerName, 'Aisyah');
  assert.deepEqual(result.group.orders.map((order) => String(order._id)), [String(first._id), String(second._id)]);
  assert.equal(result.group.orders[0].otherOpenForItem, 1);
  assert.equal(result.group.orders[1].otherOpenForItem, 0);
});

test("another stall's order or a bad ID is not found", async () => {
  fakeOrders([row({ vendor: newId() })]);
  const other = await vendorOrders.vendorOrderDetails({ vendorId, orderId: String(newId()), now: NOW });
  assert.equal(other.problem.status, 404);
  const bad = await vendorOrders.vendorOrderDetails({ vendorId, orderId: 'nope', now: NOW });
  assert.equal(bad.problem.status, 404);
});

test('today ends at midnight in Malaysia', () => {
  assert.deepEqual(vendorOrders.endOfToday(new Date('2026-12-07T09:00:00Z')), new Date('2026-12-07T16:00:00Z'));
  assert.deepEqual(vendorOrders.endOfToday(new Date('2026-12-07T16:30:00Z')), new Date('2026-12-08T16:00:00Z'));
});

test("today's summary counts open orders to collect today and every pending one", async () => {
  const mee = newId();
  fakeOrders([
    row({ totalPrice: 7, listing: mee }),
    row({ status: 'confirmed', totalPrice: 3.5, itemName: 'Teh Tarik', quantity: 1 }),
    row({ pickupStart: new Date('2026-12-08T03:00:00Z'), pickupEnd: new Date('2026-12-08T05:00:00Z') }),
    row({ status: 'cancelled' }),
    row({ pickupEnd: new Date(NOW.getTime() - MINUTE) }),
  ]);

  const summary = await vendorOrders.todaySummary({ vendorId, now: NOW });
  assert.deepEqual({ ...summary, toPrepare: named(summary.toPrepare) }, {
    toCollect: 2,
    value: 10.5,
    pending: 2,
    toPrepare: [{ itemName: 'Mee Goreng Mamak', quantity: 2 }, { itemName: 'Teh Tarik', quantity: 1 }],
  });
});

test('To prepare adds up each item across orders, most first, with no customer names', () => {
  const mee = newId();
  const teh = newId();
  const items = vendorOrders.itemsToPrepare([
    row({ listing: teh, itemName: 'Teh Tarik', quantity: 1 }),
    row({ listing: mee, quantity: 2 }),
    row({ listing: mee, quantity: 1 }),
  ]);
  assert.deepEqual(named(items), [{ itemName: 'Mee Goreng Mamak', quantity: 3 }, { itemName: 'Teh Tarik', quantity: 1 }]);
  assert.deepEqual(vendorOrders.itemsToPrepare([]), []);
});

test('To prepare puts what is wanted soonest first, counting arrival times', () => {
  const at = (minutes) => new Date(NOW.getTime() + minutes * 60 * 1000);
  const [nasi, mee, teh, kuih] = [newId(), newId(), newId(), newId()];
  const items = vendorOrders.itemsToPrepare([
    // Most ordered, but wanted last.
    row({ listing: nasi, itemName: 'Nasi Lemak', quantity: 5, pickupStart: at(180) }),
    // Its window opens first, but the customer arrives (inside that window) after the others
    // open, so it moves behind them.
    row({ listing: mee, itemName: 'Mee Goreng', quantity: 1, pickupStart: at(30), arriveAround: at(120) }),
    row({ listing: teh, itemName: 'Teh Tarik', quantity: 1, pickupStart: at(60) }),
    // Same time as Teh Tarik but more of it, so it comes first.
    row({ listing: kuih, itemName: 'Kuih Lapis', quantity: 3, pickupStart: at(60) }),
    // An item is as soon as its earliest order.
    row({ listing: nasi, itemName: 'Nasi Lemak', quantity: 1, pickupStart: at(240) }),
  ]);
  assert.deepEqual(named(items), [
    { itemName: 'Kuih Lapis', quantity: 3 },
    { itemName: 'Teh Tarik', quantity: 1 },
    { itemName: 'Mee Goreng', quantity: 1 },
    { itemName: 'Nasi Lemak', quantity: 6 },
  ]);
  // Without the arrival time, Mee Goreng's earlier window would lead.
  const noArrival = vendorOrders.itemsToPrepare([
    row({ listing: mee, itemName: 'Mee Goreng', quantity: 1, pickupStart: at(30) }),
    row({ listing: teh, itemName: 'Teh Tarik', quantity: 1, pickupStart: at(60) }),
  ]);
  assert.equal(noArrival[0].itemName, 'Mee Goreng');
});

test('To prepare says how many are wanted when, arrival times marked, with no names', () => {
  const at = (minutes) => new Date(NOW.getTime() + minutes * 60 * 1000);
  const mee = newId();
  const [item] = vendorOrders.itemsToPrepare([
    // Two customers who gave no time: both from when pickup opens.
    row({ listing: mee, quantity: 1, pickupStart: at(30) }),
    row({ listing: mee, quantity: 2, pickupStart: at(30) }),
    // One arriving later, inside the window.
    row({ listing: mee, quantity: 1, pickupStart: at(30), arriveAround: at(120) }),
    // An arrival exactly when pickup opens stays its own line.
    row({ listing: mee, quantity: 1, pickupStart: at(30), arriveAround: at(30) }),
  ]);
  assert.equal(item.quantity, 5);
  assert.deepEqual(item.times, [
    { quantity: 3, at: at(30).toISOString(), arrival: false },
    { quantity: 1, at: at(30).toISOString(), arrival: true },
    { quantity: 1, at: at(120).toISOString(), arrival: true },
  ]);
  assert.deepEqual(Object.keys(item).sort(), ['itemName', 'quantity', 'times']);
});

test('confirming moves a pending order on and tells the customer; doing it twice is harmless', async () => {
  const tasks = captureBackground();
  const order = row();
  fakeOrders([order]);

  const first = await vendorOrders.confirmOrder({ vendorId, orderId: String(order._id), now: NOW });
  assert.equal(first.confirmed.length, 1);
  assert.equal(order.status, 'confirmed');
  assert.deepEqual(order.confirmedAt, NOW);
  assert.equal(tasks.length, 2);
  assert.deepEqual(await stallsTold(tasks), [[String(vendorId)]], 'the stall\'s phones reload');

  const again = await vendorOrders.confirmOrder({ vendorId, orderId: String(order._id), now: NOW });
  assert.deepEqual(again, { confirmed: [] });
  assert.equal(tasks.length, 2, 'no second push');
});

test('a cancelled, collected or ended order cannot be confirmed', async () => {
  const cancelled = row({ status: 'cancelled' });
  const completed = row({ status: 'completed' });
  const ended = row({ pickupEnd: new Date(NOW.getTime() - MINUTE) });
  fakeOrders([cancelled, completed, ended]);

  const codes = [];
  for (const order of [cancelled, completed, ended]) {
    const result = await vendorOrders.confirmOrder({ vendorId, orderId: String(order._id), now: NOW });
    assert.equal(result.problem.status, 409);
    codes.push(result.problem.code);
  }
  assert.deepEqual(codes, ['ALREADY_CANCELLED', 'ORDER_COMPLETED', 'PICKUP_ENDED']);
});

test('confirming a whole checkout skips orders that are no longer pending', async () => {
  captureBackground();
  const rows = [
    row({ checkoutId: 'checkout-1' }),
    row({ checkoutId: 'checkout-1', status: 'cancelled' }),
    row({ checkoutId: 'checkout-1' }),
  ];
  fakeOrders(rows);

  const result = await vendorOrders.confirmOrder({
    vendorId, orderId: String(rows[0]._id), wholeGroup: true, now: NOW,
  });
  assert.equal(result.confirmed.length, 2);
  assert.deepEqual(rows.map((item) => item.status), ['confirmed', 'cancelled', 'confirmed']);
});

test('Confirm All Pending confirms every pending order still to collect, optionally for one item', async () => {
  captureBackground();
  const listing = newId();
  const rows = [
    row({ listing }),
    row(),
    row({ status: 'confirmed' }),
    row({ pickupEnd: new Date(NOW.getTime() - MINUTE) }),
    row({ vendor: newId() }),
  ];
  fakeOrders(rows);

  const one = await vendorOrders.confirmAllPending({ vendorId, listingId: String(listing), now: NOW });
  assert.equal(one.confirmed.length, 1);
  const all = await vendorOrders.confirmAllPending({ vendorId, now: NOW });
  assert.equal(all.confirmed.length, 1);
  assert.deepEqual(rows.map((item) => item.status), ['confirmed', 'confirmed', 'confirmed', 'pending', 'pending']);
});

test('seed orders give each customer a mix of open orders, and one shared checkout', () => {
  const stalls = [0, 1, 2].map(() => new Vendor({ user: newId(), stallName: 'Stall', address: 'Arked A' }));
  const listings = sampleListings(stalls).map((fields) => new Listing(fields));
  const customers = [newId(), newId()].map((_id) => ({ _id }));
  const now = new Date();

  const orders = sampleOrders(customers, listings, stalls);
  const open = orders.filter((order) => order.pickupEnd > now);

  for (const customer of customers) {
    const mine = orders.filter((order) => String(order.customer) === String(customer._id));
    assert.ok(mine.filter((order) => order.pickupEnd > now).length >= 2, 'open orders');
    assert.ok(mine.some((order) => order.pickupEnd <= now), 'history');
  }
  const checkout = open.filter((order) => order.checkoutId);
  assert.equal(checkout.length, 2);
  assert.equal(new Set(checkout.map((order) => String(order.vendor))).size, 1);
  assert.ok(open.some((order) => order.status === 'confirmed' && order.confirmedAt));
  for (const order of open.filter((item) => item.arriveAround)) {
    assert.ok(order.arriveAround >= order.pickupStart && order.arriveAround <= order.pickupEnd);
    assert.equal(order.arriveChanges, 1);
  }
  for (const order of orders) assert.equal(new Order(order).validateSync(), undefined);
});
