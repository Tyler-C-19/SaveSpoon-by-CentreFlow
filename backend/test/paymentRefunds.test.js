// Refunds for every kind of cancel, Stripe's webhook, the vendor's card setting, the
// summary's "To collect" and the sample paid orders. Database calls and Stripe are faked.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, afterEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Order = require('../src/models/Order');
const Listing = require('../src/models/Listing');
const Vendor = require('../src/models/Vendor');
const Notification = require('../src/models/Notification');
const payments = require('../src/services/paymentService');
const orderService = require('../src/services/orderService');
const vendorOrders = require('../src/services/vendorOrderService');
const notifications = require('../src/services/notificationService');
const { signToken } = require('../src/services/tokenService');
const { sampleListings } = require('../seed/sampleListings');
const { sampleOrders, SEED_PAYMENT_PREFIX } = require('../seed/sampleOrders');
const { SAMPLE_ACCOUNTS } = require('../seed/sampleAccounts');
const { call } = require('./testServer');
const { fakeStore, fakeStripe, noStripe } = require('./paymentFakes');

const newId = () => new mongoose.Types.ObjectId();
const MINUTE = 60 * 1000;
const hoursFromNow = (hours) => new Date(Date.now() + hours * 60 * MINUTE);
// Noon today in Malaysia, so a pickup a few hours ahead stays on the same day.
const noonToday = () => {
  const day = 24 * 60 * MINUTE;
  const zone = 8 * 60 * MINUTE;
  return new Date(Math.floor((Date.now() + zone) / day) * day - zone + day / 2);
};

let tasks;
beforeEach(() => {
  mock.restoreAll();
  noStripe();
  tasks = [];
  mock.method(notifications, 'inBackground', (task) => tasks.push(task));
});
afterEach(() => {
  noStripe();
  delete process.env.STRIPE_WEBHOOK_SECRET;
});

const makeUser = (role) => new User({ name: 'Test', email: `${role}@example.com`, role, emailVerified: true });

const customer = newId();
const vendorId = newId();

function paidOrder(extra = {}) {
  return {
    _id: newId(),
    customer,
    vendor: vendorId,
    listing: newId(),
    requestId: `request-${Math.random()}`,
    itemName: 'Nasi Lemak',
    stallName: 'Warung Pak Din',
    quantity: 2,
    unitPrice: 4.5,
    originalUnitPrice: 8,
    totalPrice: 9,
    pickupStart: hoursFromNow(2),
    pickupEnd: hoursFromNow(4),
    createdAt: new Date(),
    status: 'confirmed',
    paymentMethod: 'card',
    paymentStatus: 'paid',
    paymentIntentId: 'pi_test1',
    ...extra,
  };
}

const listingFor = (order) => ({ _id: order.listing, pickupEnd: order.pickupEnd, quantityAvailable: 0, soldCount: order.quantity });

// ---- refundOrder -------------------------------------------------------------------------------

test('a paid card order is refunded in full, once, with its own idempotency key', async () => {
  const stripe = fakeStripe();
  const order = paidOrder({ status: 'cancelled' });
  fakeStore({ orders: [order] });

  // The cancel doesn't wait for Stripe: Refund Pending at once, Refunded after.
  assert.equal(await payments.refundOrder({ ...order }), 'refund_pending');
  await payments.settled();
  assert.equal(stripe.calls.refunds.length, 1);
  const [{ params, options }] = stripe.calls.refunds;
  assert.deepEqual(params, { payment_intent: 'pi_test1', amount: 900, metadata: { orderId: String(order._id) } });
  assert.equal(options.idempotencyKey, `refund-${order._id}`);
  assert.equal(order.paymentStatus, 'refunded');
  assert.equal(order.refundId, 're_test1');
  assert.ok(order.refundedAt);

  await payments.refundOrder({ ...order, paymentStatus: 'paid' });
  await payments.settled();
  assert.equal(stripe.calls.refunds.length, 1, 'never refunded twice');
});

test('a refund Stripe has not finished stays Refund Pending until the webhook says so', async () => {
  fakeStripe({ refundStatus: 'pending' });
  const order = paidOrder({ status: 'cancelled' });
  fakeStore({ orders: [order] });

  assert.equal(await payments.refundOrder({ ...order }), 'refund_pending');
  await payments.settled();
  assert.equal(order.paymentStatus, 'refund_pending');
  assert.equal(order.refundId, 're_test1');
});

test('Pay at Pickup and unpaid orders are never refunded', async () => {
  const stripe = fakeStripe();
  const cash = paidOrder({ paymentMethod: 'pay_at_pickup', paymentStatus: 'due_at_pickup', paymentIntentId: undefined });
  const old = paidOrder({ paymentMethod: undefined, paymentStatus: undefined, paymentIntentId: undefined });
  fakeStore({ orders: [cash, old] });
  assert.equal(await payments.refundOrder(cash), 'due_at_pickup');
  assert.equal(await payments.refundOrder(old), null);
  assert.equal(stripe.calls.refunds.length, 0);
});

test('a refund that fails to reach Stripe is retried by the sweep', async () => {
  const stripe = fakeStripe({ failRefund: true });
  const order = paidOrder({ status: 'cancelled' });
  fakeStore({ orders: [order] });

  assert.equal(await payments.refundOrder({ ...order }), 'refund_pending');
  await payments.settled();
  assert.equal(order.refundId, undefined);

  stripe.calls.refunds.length = 0;
  const working = fakeStripe();
  await payments.sweep();
  assert.equal(working.calls.refunds.length, 1);
  assert.equal(working.calls.refunds[0].options.idempotencyKey, `refund-${order._id}`);
  assert.equal(order.paymentStatus, 'refunded');
});

test('sample orders from the seed are refunded without calling Stripe', async () => {
  const stripe = fakeStripe();
  const order = paidOrder({ status: 'cancelled', paymentIntentId: `${SEED_PAYMENT_PREFIX}3` });
  fakeStore({ orders: [order] });
  assert.equal(await payments.refundOrder({ ...order }), 'refunded');
  assert.equal(stripe.calls.refunds.length, 0);
});

// ---- Every cancel refunds ----------------------------------------------------------------------

test('a customer who cancels a paid order gets it refunded, and is told in the reply', async () => {
  const stripe = fakeStripe();
  const order = paidOrder({ status: 'pending' });
  fakeStore({ orders: [order], listings: [listingFor(order)] });
  mock.method(Order, 'aggregate', async () => []);

  const result = await orderService.cancelOrder({ customer, orderId: String(order._id) });

  // Answered before Stripe: the reply says Refund Pending, then the refund goes through.
  assert.equal(result.cancelled[0].paymentStatus, 'refund_pending');
  assert.equal(order.status, 'cancelled');
  await payments.settled();
  assert.equal(stripe.calls.refunds.length, 1);
  assert.equal(order.paymentStatus, 'refunded');
});

test('a whole-checkout cancel refunds each paid order on its own', async () => {
  const stripe = fakeStripe();
  const first = paidOrder({ status: 'pending', checkoutId: 'checkout-1' });
  const second = paidOrder({ status: 'pending', checkoutId: 'checkout-1', totalPrice: 3.2 });
  fakeStore({ orders: [first, second], listings: [listingFor(first), listingFor(second)] });
  mock.method(Order, 'aggregate', async () => []);

  await orderService.cancelOrder({ customer, orderId: String(first._id), wholeCheckout: true });
  await payments.settled();

  assert.deepEqual(stripe.calls.refunds.map(({ params }) => params.amount), [900, 320]);
});

test('vendor cancels refund card orders: one, a group, Sold out with its other orders, and Cancel All today', async () => {
  const stripe = fakeStripe();
  const listing = newId();
  const now = noonToday();
  const pickupEnd = new Date(now.getTime() + 240 * MINUTE);
  const single = paidOrder({ listing, pickupEnd });
  const groupA = paidOrder({ checkoutId: 'checkout-2', pickupEnd });
  const groupB = paidOrder({ checkoutId: 'checkout-2', pickupEnd });
  const sameItem = paidOrder({ listing, pickupEnd, customer: newId() });
  const cash = paidOrder({ listing, pickupEnd, paymentMethod: 'pay_at_pickup', paymentStatus: 'due_at_pickup', paymentIntentId: undefined });
  const today = paidOrder({ pickupStart: new Date(now.getTime() + 10 * MINUTE), pickupEnd });
  const all = [single, groupA, groupB, sameItem, cash, today];
  fakeStore({ orders: all, listings: all.map(listingFor) });

  await vendorOrders.cancelForVendor({ vendorId, orderId: String(single._id), reason: 'sold_out', alsoSameItem: true, now });
  await payments.settled();
  assert.deepEqual([single, sameItem, cash].map((order) => order.paymentStatus), ['refunded', 'refunded', 'due_at_pickup']);

  await vendorOrders.cancelForVendor({ vendorId, orderId: String(groupA._id), reason: 'closing_early', wholeGroup: true, now });
  await payments.settled();
  assert.deepEqual([groupA, groupB].map((order) => order.paymentStatus), ['refunded', 'refunded']);

  await vendorOrders.cancelAllToday({ vendorId, reason: 'closing_early', now });
  await payments.settled();
  assert.equal(today.paymentStatus, 'refunded');
  assert.equal(stripe.calls.refunds.length, 5);
  assert.equal(new Set(stripe.calls.refunds.map(({ options }) => options.idempotencyKey)).size, 5);
});

test("the vendor-cancel push tells the customer how much goes back to their card", async () => {
  const saved = [];
  mock.method(Notification, 'insertMany', async (docs) => {
    saved.push(...docs);
    return docs.map((doc) => ({ _id: newId(), ...doc }));
  });
  const users = { select: async () => [] };
  mock.method(User, 'find', () => users);
  const card = paidOrder({ status: 'cancelled', cancelReason: 'sold_out', paymentStatus: 'refund_pending' });
  const cash = paidOrder({
    status: 'cancelled', cancelReason: 'sold_out', paymentMethod: 'pay_at_pickup', paymentStatus: 'due_at_pickup', customer: newId(),
  });

  await notifications.vendorCancelled([card, cash]);

  const bodies = saved.map((note) => note.body);
  assert.ok(bodies.some((text) => text.endsWith('Sold out. RM 9.00 will be refunded to your card.')), bodies.join(' | '));
  assert.ok(bodies.some((text) => text.endsWith(': Sold out.')), 'no refund line for Pay at Pickup');
});

// ---- The summary -------------------------------------------------------------------------------

test('"To collect" counts only Pay at Pickup money; paid card orders still count as orders today', async () => {
  const now = noonToday();
  const soon = { pickupStart: new Date(now.getTime() + 30 * MINUTE), pickupEnd: new Date(now.getTime() + 90 * MINUTE) };
  fakeStore({
    orders: [
      paidOrder({ ...soon, status: 'pending' }),
      paidOrder({ ...soon, totalPrice: 3.5, paymentMethod: 'pay_at_pickup', paymentStatus: 'due_at_pickup' }),
      paidOrder({ ...soon, totalPrice: 2, paymentMethod: undefined, paymentStatus: undefined }),
    ],
  });

  const summary = await vendorOrders.todaySummary({ vendorId, now });

  assert.equal(summary.toCollect, 3);
  assert.equal(summary.value, 5.5);
  assert.equal(summary.paidByCard, true);
});

// ---- Hidden while unpaid ----------------------------------------------------------------------

test('vendors never see a card order before it is paid, or one that was never paid', async () => {
  const vendorId = newId();
  const pipeline = vendorOrders.vendorGroupPipeline('all', vendorId);
  assert.deepEqual(pipeline[1], { $match: { paymentStatus: { $nin: ['awaiting_payment', 'payment_failed'] } } });

  const waiting = paidOrder({ vendor: vendorId, status: 'awaiting_payment', paymentStatus: 'awaiting_payment', customer: newId() });
  const failed = paidOrder({ vendor: vendorId, status: 'cancelled', paymentStatus: 'payment_failed', customer: newId() });
  fakeStore({ orders: [waiting, failed] });
  mock.method(Order, 'aggregate', async () => []);
  for (const order of [waiting, failed]) {
    const result = await vendorOrders.vendorOrderDetails({ vendorId, orderId: String(order._id) });
    assert.equal(result.problem?.status, 404);
  }
  const summary = await vendorOrders.todaySummary({ vendorId });
  assert.equal(summary.toCollect, 0, 'awaiting orders are not open orders');
});

// ---- Webhook -----------------------------------------------------------------------------------

async function webhook(event, signature = 'good-signature') {
  const listener = require('../src/app').listen(0);
  await new Promise((resolve) => listener.once('listening', resolve));
  try {
    const res = await fetch(`http://127.0.0.1:${listener.address().port}/api/payments/webhook`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'Stripe-Signature': signature },
      body: JSON.stringify(event),
    });
    return { status: res.status, body: await res.json() };
  } finally {
    listener.closeAllConnections();
    await new Promise((resolve) => listener.close(resolve));
  }
}

test('the webhook is refused until Stripe is set up, and with a bad signature', async () => {
  assert.equal((await webhook({ type: 'payment_intent.succeeded' })).status, 503);
  fakeStripe();
  process.env.STRIPE_WEBHOOK_SECRET = 'whsec_test';
  const orders = [paidOrder({ status: 'awaiting_payment', paymentStatus: 'awaiting_payment' })];
  fakeStore({ orders });

  const forged = await webhook({ type: 'payment_intent.succeeded', data: { object: { id: 'pi_test1' } } }, 'forged');
  assert.equal(forged.status, 400);
  assert.equal(orders[0].status, 'awaiting_payment');
});

test('payment_intent.succeeded places the orders; refund.updated marks the order refunded', async () => {
  fakeStripe();
  process.env.STRIPE_WEBHOOK_SECRET = 'whsec_test';
  const waiting = paidOrder({ status: 'awaiting_payment', paymentStatus: 'awaiting_payment' });
  const refunding = paidOrder({ status: 'cancelled', paymentStatus: 'refund_pending', paymentIntentId: 'pi_test9' });
  fakeStore({ orders: [waiting, refunding] });

  const paid = await webhook({ type: 'payment_intent.succeeded', data: { object: { id: 'pi_test1' } } });
  assert.equal(paid.status, 200);
  assert.equal(waiting.status, 'pending');
  assert.equal(waiting.paymentStatus, 'paid');

  const again = await webhook({ type: 'payment_intent.succeeded', data: { object: { id: 'pi_test1' } } });
  assert.equal(again.status, 200);
  assert.equal(tasks.length, 1, 'the vendor is told once');

  await webhook({
    type: 'refund.updated',
    data: { object: { id: 're_9', status: 'succeeded', metadata: { orderId: String(refunding._id) } } },
  });
  assert.equal(refunding.paymentStatus, 'refunded');
  assert.equal(refunding.refundId, 're_9');

  assert.equal((await webhook({ type: 'customer.created', data: { object: {} } })).status, 200, 'other events are ignored');
});

test('payment_intent.canceled cancels the unpaid orders and returns their stock', async () => {
  fakeStripe();
  process.env.STRIPE_WEBHOOK_SECRET = 'whsec_test';
  const waiting = paidOrder({ status: 'awaiting_payment', paymentStatus: 'awaiting_payment' });
  const listing = listingFor(waiting);
  fakeStore({ orders: [waiting], listings: [listing] });

  await webhook({ type: 'payment_intent.canceled', data: { object: { id: 'pi_test1' } } });

  assert.equal(waiting.status, 'cancelled');
  assert.equal(waiting.paymentStatus, 'payment_failed');
  assert.deepEqual([listing.quantityAvailable, listing.soldCount], [2, 0]);
});

// ---- Vendor card setting -----------------------------------------------------------------------

const profile = (extra = {}) => ({
  stallName: 'Warung Pak Din',
  phone: '012-3456781',
  address: 'Cafeteria A, UTM Skudai',
  location: { type: 'Point', coordinates: [103.6385, 1.559] },
  ...extra,
});

test('vendors start with card off and can turn it on or off; anything but true or false is refused', async () => {
  assert.equal(new Vendor({}).acceptsCard, false);
  const user = makeUser('vendor');
  mock.method(User, 'findById', () => Promise.resolve(user));
  const token = signToken(user.id);
  const stall = { _id: newId(), ...profile() };
  mock.method(Vendor, 'findOne', async () => stall);
  const update = mock.method(Vendor, 'findOneAndUpdate', async (filter, changes) => ({ ...stall, ...changes.$set }));

  const bad = await call('/api/vendors/me', { method: 'PUT', token, body: profile({ acceptsCard: 'yes' }) });
  assert.equal(bad.status, 400);
  assert.equal(bad.body.error, 'Card payments must be on or off.');

  const on = await call('/api/vendors/me', { method: 'PUT', token, body: profile({ acceptsCard: true }) });
  assert.equal(on.status, 200);
  assert.equal(update.mock.calls[0].arguments[1].$set.acceptsCard, true);

  await call('/api/vendors/me', { method: 'PUT', token, body: profile() });
  assert.equal('acceptsCard' in update.mock.calls[1].arguments[1].$set, false, 'left as it was when not sent');
});

test('Food Details says whether the stall takes cards', async () => {
  const vendor = new Vendor({ user: newId(), ...profile(), acceptsCard: true });
  const listing = new Listing({
    vendor: vendor._id, title: 'Nasi Lemak', category: 'Rice', originalPrice: 8, discountedPrice: 4.5,
    quantityAvailable: 3, pickupStart: hoursFromNow(1), pickupEnd: hoursFromNow(3), location: vendor.location,
  });
  mock.method(Listing, 'findById', async () => listing);
  mock.method(Vendor, 'findById', async () => vendor);
  const user = makeUser('customer');
  mock.method(User, 'findById', () => Promise.resolve(user));
  const res = await call(`/api/listings/${listing._id}`, { token: signToken(user.id) });
  assert.equal(res.status, 200);
  assert.equal(res.body.listing.acceptsCard, true);
});

// ---- Seed --------------------------------------------------------------------------------------

test('the seed has a card-paid order, a refunded one, and Pay at Pickup for the rest', () => {
  const stalls = SAMPLE_ACCOUNTS.filter((account) => account.stall)
    .map((account) => new Vendor({ user: newId(), ...account.stall }));
  assert.deepEqual(stalls.map((stall) => stall.acceptsCard), [true, true, false]);
  const listings = sampleListings(stalls).map((fields) => new Listing(fields));
  const customers = [makeUser('customer'), makeUser('customer')];

  const orders = sampleOrders(customers, listings, stalls);

  const card = orders.filter((order) => order.paymentMethod === 'card');
  assert.deepEqual(card.map((order) => order.paymentStatus).sort(), ['paid', 'refunded']);
  for (const order of card) {
    assert.ok(order.paymentIntentId.startsWith(SEED_PAYMENT_PREFIX));
    const stall = stalls.find((item) => String(item._id) === String(order.vendor));
    assert.equal(stall.acceptsCard, true, 'only stalls that take cards');
  }
  assert.ok(orders.filter((order) => order.paymentMethod !== 'card').every((order) => order.paymentStatus === 'due_at_pickup'));
  for (const order of orders) assert.equal(new Order(order).validateSync(), undefined);
});
