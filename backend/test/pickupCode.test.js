// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const Order = require('../src/models/Order');
const User = require('../src/models/User');
const { withPickupCodes, newCode, ALPHABET, CODE_LENGTH } = require('../src/services/pickupCodeService');
const { signToken } = require('../src/services/tokenService');
const { call } = require('./testServer');

const newId = () => new mongoose.Types.ObjectId();
const HOUR = 60 * 60 * 1000;
const NOW = new Date('2026-12-07T09:00:00Z');
const customer = newId();
const stallA = newId();
const stallB = newId();

beforeEach(() => mock.restoreAll());

function orderRow(overrides = {}) {
  return {
    _id: newId(),
    customer,
    vendor: stallA,
    status: 'pending',
    pickupStart: new Date(NOW.getTime() + HOUR),
    pickupEnd: new Date(NOW.getTime() + 3 * HOUR),
    ...overrides,
  };
}

function matches(row, filter) {
  return Object.entries(filter).every(([key, cond]) => {
    if (key === '$nor') return !cond.some((sub) => matches(row, sub));
    const value = row[key];
    if (cond && typeof cond === 'object' && !(cond instanceof Date) && !(cond instanceof mongoose.Types.ObjectId)) {
      return Object.entries(cond).every(([op, arg]) => {
        if (op === '$in') return arg.map(String).includes(String(value));
        if (op === '$ne') return String(value) !== String(arg);
        if (op === '$gt') return value != null && value > arg;
        if (op === '$exists') return (value !== undefined) === arg;
        throw new Error(`Unsupported ${op}`);
      });
    }
    return String(value) === String(cond);
  });
}

// A small in-memory orders collection.
function fakeOrders(rows) {
  const pick = (filter) => rows.filter((row) => matches(row, filter));
  const copy = (row) => (row ? { ...row } : null);
  mock.method(Order, 'find', async (filter, _fields, options = {}) => {
    const found = pick(filter).map(copy);
    if (options.sort?._id) found.sort((a, b) => String(a._id).localeCompare(String(b._id)));
    return found;
  });
  mock.method(Order, 'findOne', async (filter) => copy(pick(filter)[0]));
  // My Orders' bundles: a checkout's orders at one stall together.
  mock.method(Order, 'aggregate', async ([first]) => {
    const groups = new Map();
    for (const row of pick(first.$match)) {
      const key = row.checkoutId ? `${row.vendor}:${row.checkoutId}` : `order:${row._id}`;
      if (!groups.has(key)) groups.set(key, []);
      groups.get(key).push(copy(row));
    }
    return [...groups].map(([_id, orders]) => ({ _id, orders }));
  });
  mock.method(Order, 'exists', async (filter) => (pick(filter)[0] ? { _id: pick(filter)[0]._id } : null));
  const updateOne = mock.method(Order, 'updateOne', async (filter, update) => {
    const row = pick(filter)[0];
    if (row) Object.assign(row, update.$set);
    return { modifiedCount: row ? 1 : 0 };
  });
  const updateMany = mock.method(Order, 'updateMany', async (filter, update) => {
    const found = pick(filter);
    for (const row of found) Object.assign(row, update.$set);
    return { modifiedCount: found.length };
  });
  return { updateOne, updateMany };
}

test('a code is 6 characters from letters and digits that are hard to mix up', () => {
  assert.doesNotMatch(ALPHABET, /[0O1IL2Z5S6G8B]/);
  for (let i = 0; i < 200; i += 1) {
    const code = newCode();
    assert.equal(code.length, CODE_LENGTH);
    assert.ok([...code].every((ch) => ALPHABET.includes(ch)), code);
  }
  assert.equal(newCode(() => 0), 'AAAAAA');
});

test("one checkout's orders at one stall share a code, and another stall gets its own", async () => {
  const checkoutId = 'checkout-1';
  const rows = [
    orderRow({ checkoutId }),
    orderRow({ checkoutId, status: 'confirmed' }),
    orderRow({ checkoutId, vendor: stallB }),
  ];
  fakeOrders(rows);

  const shown = await withPickupCodes(rows.map((row) => ({ ...row })), NOW);

  assert.ok(shown[0].pickupCode);
  assert.equal(shown[1].pickupCode, shown[0].pickupCode);
  assert.ok(shown[2].pickupCode);
  assert.notEqual(shown[2].pickupCode, shown[0].pickupCode);
  assert.deepEqual(rows.map((row) => row.pickupCode), shown.map((order) => order.pickupCode));
});

test('a single order (no checkout) gets its own code', async () => {
  const rows = [orderRow(), orderRow()];
  fakeOrders(rows);
  const shown = await withPickupCodes(rows.map((row) => ({ ...row })), NOW);
  assert.ok(shown[0].pickupCode && shown[1].pickupCode);
  assert.notEqual(shown[0].pickupCode, shown[1].pickupCode);
});

test('a saved code is kept and never changed, and is copied to orders of the group that lack it', async () => {
  const checkoutId = 'checkout-2';
  const first = orderRow({ checkoutId, pickupCode: 'KMQ4PA' });
  const second = orderRow({ checkoutId });
  const { updateOne } = fakeOrders([first, second]);

  const [shown] = await withPickupCodes([{ ...second }], NOW);

  assert.equal(shown.pickupCode, 'KMQ4PA');
  assert.equal(second.pickupCode, 'KMQ4PA');
  assert.equal(updateOne.mock.callCount(), 0);
  const [again] = await withPickupCodes([{ ...first }], NOW);
  assert.equal(again.pickupCode, 'KMQ4PA');
});

test('two reads at once end up with the same code', async () => {
  const checkoutId = 'checkout-3';
  const rows = [orderRow({ checkoutId }), orderRow({ checkoutId })];
  fakeOrders(rows);

  const [a, b] = await Promise.all([
    withPickupCodes([{ ...rows[0] }], NOW),
    withPickupCodes([{ ...rows[1] }], NOW),
  ]);

  assert.equal(a[0].pickupCode, b[0].pickupCode);
  assert.equal(rows[0].pickupCode, rows[1].pickupCode);
});

test('a code already used by an open order at the same stall is not given out again', async () => {
  const taken = orderRow({ pickupCode: 'AAAAAA' });
  const fresh = orderRow();
  fakeOrders([taken, fresh]);
  const picks = [0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1];
  mock.method(require('node:crypto'), 'randomInt', () => picks.shift() ?? 2);

  const [shown] = await withPickupCodes([{ ...fresh }], NOW);

  assert.equal(shown.pickupCode, 'CCCCCC');
});

test('closed orders never show a code and none is made for them', async () => {
  const rows = [
    orderRow({ status: 'completed', pickupCode: 'KMQ4PA' }),
    orderRow({ status: 'cancelled', pickupCode: 'KMQ4PC' }),
    orderRow({ pickupEnd: new Date(NOW.getTime() - HOUR), pickupCode: 'KMQ4PD' }),
    orderRow({ status: 'cancelled' }),
  ];
  const { updateOne, updateMany } = fakeOrders(rows);

  const shown = await withPickupCodes(rows.map((row) => ({ ...row })), NOW);

  for (const order of shown) assert.equal('pickupCode' in order, false);
  assert.equal(updateOne.mock.callCount(), 0);
  assert.equal(updateMany.mock.callCount(), 0);
});

test('a partly cancelled checkout keeps the same code on the rest', async () => {
  const checkoutId = 'checkout-4';
  const rows = [
    orderRow({ checkoutId, status: 'cancelled', pickupCode: 'KMQ4PA' }),
    orderRow({ checkoutId, pickupCode: 'KMQ4PA' }),
  ];
  fakeOrders(rows);
  const shown = await withPickupCodes(rows.map((row) => ({ ...row })), NOW);
  assert.equal('pickupCode' in shown[0], false);
  assert.equal(shown[1].pickupCode, 'KMQ4PA');
});

function signedIn() {
  const user = new User({ name: 'Test', email: 'customer@example.com', role: 'customer', emailVerified: true });
  user._id = customer;
  mock.method(User, 'findById', () => Promise.resolve(user));
  return signToken(user.id);
}

test('GET /api/orders/:id gives an older open order a code, and My Orders shows the same one', async () => {
  const token = signedIn();
  const now = Date.now();
  const older = orderRow({
    itemName: 'Nasi Lemak',
    stallName: 'Warung Pak Din',
    quantity: 1,
    pickupStart: new Date(now + HOUR),
    pickupEnd: new Date(now + 3 * HOUR),
    createdAt: new Date(now - HOUR),
  });
  fakeOrders([older]);

  const details = await call(`/api/orders/${older._id}`, { token });
  assert.equal(details.status, 200);
  assert.match(details.body.order.pickupCode, /^[A-Z0-9]{6}$/);

  const list = await call('/api/orders?tab=upcoming', { token });
  assert.equal(list.status, 200);
  assert.equal(list.body.orders[0].pickupCode, details.body.order.pickupCode);
});

test('GET /api/orders/:id lists the other open items the same QR covers', async () => {
  const token = signedIn();
  const now = Date.now();
  const times = { pickupStart: new Date(now + HOUR), pickupEnd: new Date(now + 3 * HOUR), stallName: 'Warung Pak Din' };
  const checkoutId = 'checkout-5';
  const nasi = orderRow({ ...times, checkoutId, itemName: 'Nasi Lemak', quantity: 1, createdAt: new Date(now - 2000) });
  const teh = orderRow({ ...times, checkoutId, itemName: 'Teh Tarik', quantity: 2, createdAt: new Date(now - 1000) });
  const gone = orderRow({ ...times, checkoutId, itemName: 'Kuih', quantity: 1, status: 'cancelled' });
  const otherStall = orderRow({ ...times, checkoutId, vendor: stallB, itemName: 'Roti', quantity: 1 });
  fakeOrders([nasi, teh, gone, otherStall]);

  const res = await call(`/api/orders/${nasi._id}`, { token });

  assert.equal(res.status, 200);
  assert.deepEqual(
    res.body.order.sameQrOrders.map(({ itemName, quantity }) => [itemName, quantity]),
    [['Teh Tarik', 2]]
  );
  assert.equal(teh.pickupCode, res.body.order.pickupCode);
  assert.notEqual(otherStall.pickupCode, res.body.order.pickupCode);
});
