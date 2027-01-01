// Choosing a payment method, starting a card payment, and what happens once it is paid,
// closed or left unpaid. Database calls and Stripe are faked; nothing reaches either.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, afterEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Order = require('../src/models/Order');
const Listing = require('../src/models/Listing');
const Vendor = require('../src/models/Vendor');
const Cart = require('../src/models/Cart');
const payments = require('../src/services/paymentService');
const notifications = require('../src/services/notificationService');
const { signToken } = require('../src/services/tokenService');
const { call } = require('./testServer');
const { fakeStore, fakeStripe, noStripe, matches } = require('./paymentFakes');

const newId = () => new mongoose.Types.ObjectId();
const MINUTE = 60 * 1000;
const hoursFromNow = (hours) => new Date(Date.now() + hours * 60 * MINUTE);

let tasks;
beforeEach(() => {
  mock.restoreAll();
  noStripe();
  tasks = [];
  mock.method(notifications, 'inBackground', (task) => tasks.push(task));
});
afterEach(() => noStripe());

const makeUser = (role) => new User({ name: 'Test', email: `${role}@example.com`, role, emailVerified: true });

function signedInAs(user) {
  mock.method(User, 'findById', () => Promise.resolve(user));
  return signToken(user.id);
}

const vendorDoc = (fields = {}) => new Vendor({
  user: newId(),
  stallName: 'Warung Pak Din',
  address: 'Cafeteria A, UTM Skudai',
  phone: '012-3456781',
  location: { type: 'Point', coordinates: [103.6385, 1.559] },
  ...fields,
});

const listingDoc = (vendor, fields = {}) => new Listing({
  vendor: vendor._id,
  title: 'Nasi Lemak',
  category: 'Rice',
  isHalal: true,
  originalPrice: 8,
  discountedPrice: 4.5,
  quantityAvailable: 5,
  pickupStart: hoursFromNow(1),
  pickupEnd: hoursFromNow(3),
  location: { type: 'Point', coordinates: vendor.location.coordinates },
  ...fields,
});

// Order Now for one listing: the listing, its stall and an empty order store.
function orderNow({ vendor = vendorDoc({ acceptsCard: true }), listing = listingDoc(vendor) } = {}) {
  const store = fakeStore({ listings: [listing] });
  mock.method(Listing, 'findById', async () => listing);
  mock.method(Vendor, 'findById', async () => vendor);
  const reserve = mock.method(Listing, 'findOneAndUpdate', async () => listing);
  mock.method(Order, 'create', async (fields) => {
    const row = { _id: newId(), createdAt: new Date(), ...fields };
    store.orders.push(row);
    return { ...row };
  });
  return { store, vendor, listing, reserve };
}

const body = (listing, extra = {}) => ({ listingId: String(listing._id), quantity: 2, requestId: 'request-0001', ...extra });

// ---- Choosing a method -------------------------------------------------------------------------

test('card is offered only when every stall takes it, the total is RM 2.00 or more, and Stripe is set up', () => {
  const takes = { _id: newId(), stallName: 'Warung Pak Din', acceptsCard: true };
  const cash = { _id: newId(), stallName: 'Roti Bakar Kak Ina', acceptsCard: false };
  assert.equal(payments.cardProblem({ vendors: [takes], total: 10 }), payments.CARD_OFF_ERROR);

  fakeStripe();
  assert.equal(payments.cardProblem({ vendors: [takes], total: 10 }), null);
  assert.equal(payments.cardProblem({ vendors: [takes], total: 2 }), null);
  assert.equal(payments.cardProblem({ vendors: [takes], total: 1.99 }), payments.CARD_MINIMUM_ERROR);
  // A cart is one payment, so a mixed one says to order the other stall separately.
  assert.equal(
    payments.cardProblem({ vendors: [takes, cash], total: 10 }),
    "Roti Bakar Kak Ina only takes Pay at Pickup. To pay the other stalls by card, order Roti Bakar Kak Ina's items separately."
  );
  assert.equal(payments.cardProblem({ vendors: [cash], total: 10 }), 'Roti Bakar Kak Ina only takes Pay at Pickup.');
  assert.equal(
    payments.cardProblem({ vendors: [cash, cash], total: 10 }),
    'Roti Bakar Kak Ina only takes Pay at Pickup.',
    'two items from one stall are one stall'
  );
  const other = { ...cash, _id: newId(), stallName: 'Other' };
  assert.equal(payments.cardProblem({ vendors: [cash, other], total: 10 }), 'These stalls only take Pay at Pickup.');
  assert.equal(
    payments.cardProblem({ vendors: [cash, other, takes], total: 10 }),
    "Some stalls only take Pay at Pickup. To pay the others by card, order those stalls' items separately."
  );
});

test('an order with no payment method is Pay at Pickup, so older app versions keep working', async () => {
  const token = signedInAs(makeUser('customer'));
  const { store, listing } = orderNow();

  const res = await call('/api/orders', { method: 'POST', token, body: body(listing) });

  assert.equal(res.status, 201);
  assert.equal(res.body.payment, null);
  assert.equal(store.orders[0].paymentMethod, 'pay_at_pickup');
  assert.equal(store.orders[0].paymentStatus, 'due_at_pickup');
  assert.equal(store.orders[0].status, undefined, 'the default, pending');
  assert.equal(new Order(store.orders[0]).status, 'pending');
  assert.equal(tasks.length, 1, 'the vendor is told at once');
});

test('a payment method other than Pay at Pickup or Card is refused', async () => {
  const token = signedInAs(makeUser('customer'));
  const { listing } = orderNow();
  for (const paymentMethod of ['cash', 1, true]) {
    const res = await call('/api/orders', { method: 'POST', token, body: body(listing, { paymentMethod }) });
    assert.equal(res.status, 400, String(paymentMethod));
    assert.equal(res.body.error, 'Choose Pay at Pickup or Card.');
  }
  const res = await call('/api/cart/checkout', {
    method: 'POST', token, body: { requestId: 'checkout-0001', expectedTotal: 4, paymentMethod: 'cash' },
  });
  assert.equal(res.status, 400);
});

test('card is refused for a stall that only takes Pay at Pickup, before any stock is taken', async () => {
  fakeStripe();
  const token = signedInAs(makeUser('customer'));
  const { store, listing, reserve } = orderNow({ vendor: vendorDoc({ acceptsCard: false }) });

  const res = await call('/api/orders', { method: 'POST', token, body: body(listing, { paymentMethod: 'card' }) });

  assert.equal(res.status, 409);
  assert.equal(res.body.code, payments.CARD_UNAVAILABLE);
  assert.match(res.body.error, /only takes Pay at Pickup/);
  assert.equal(reserve.mock.callCount(), 0);
  assert.equal(store.orders.length, 0);
});

test('card is refused under RM 2.00 and when Stripe is not set up', async () => {
  const token = signedInAs(makeUser('customer'));
  const vendor = vendorDoc({ acceptsCard: true });
  orderNow({ vendor, listing: listingDoc(vendor, { discountedPrice: 0.9 }) });
  const off = await call('/api/orders', { method: 'POST', token, body: body(listingDoc(vendor), { paymentMethod: 'card' }) });
  assert.equal(off.status, 409);
  assert.equal(off.body.error, payments.CARD_OFF_ERROR);

  fakeStripe();
  const cheap = await call('/api/orders', { method: 'POST', token, body: body(listingDoc(vendor), { paymentMethod: 'card' }) });
  assert.equal(cheap.status, 409);
  assert.equal(cheap.body.error, payments.CARD_MINIMUM_ERROR);
});

// ---- Starting a card payment -------------------------------------------------------------------

test('a card order waits for payment: one PaymentIntent in sen and MYR, no alerts yet', async () => {
  const stripe = fakeStripe();
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const { store, listing } = orderNow();

  const res = await call('/api/orders', { method: 'POST', token, body: body(listing, { paymentMethod: 'card' }) });

  assert.equal(res.status, 201);
  const [order] = store.orders;
  assert.equal(order.status, 'awaiting_payment');
  assert.equal(order.paymentMethod, 'card');
  assert.equal(order.paymentStatus, 'awaiting_payment');
  assert.equal(order.paymentIntentId, 'pi_test1');
  const hold = new Date(order.paymentExpiresAt).getTime() - Date.now();
  assert.ok(hold > 14 * MINUTE && hold <= 15 * MINUTE, 'held for 15 minutes');

  const [{ params, options }] = stripe.calls.create;
  assert.equal(params.amount, 900);
  assert.equal(params.currency, 'myr');
  assert.deepEqual(params.automatic_payment_methods, { enabled: true, allow_redirects: 'never' });
  assert.equal(options.idempotencyKey, `pay-${customer._id}-request-0001`);

  assert.deepEqual(
    { intentId: res.body.payment.intentId, clientSecret: res.body.payment.clientSecret, amount: res.body.payment.amount },
    { intentId: 'pi_test1', clientSecret: 'pi_test1_secret_abc', amount: 9 }
  );
  assert.equal(tasks.length, 0, 'the vendor is only told once it is paid');
  assert.equal(res.body.order.cancelUntil, null, 'not cancellable while unpaid');
});

test('a card payment sets up saved cards: one Stripe customer per user, a key for the sheet', async () => {
  const stripe = fakeStripe();
  const customer = makeUser('customer');
  const token = signedInAs(customer);
  const { listing } = orderNow();

  const res = await call('/api/orders', { method: 'POST', token, body: body(listing, { paymentMethod: 'card' }) });

  assert.equal(res.status, 201);
  const [{ params, options }] = stripe.calls.customers;
  assert.deepEqual(params, { metadata: { userId: String(customer._id) } }, 'only the user ID, no name or email');
  assert.equal(options.idempotencyKey, `customer-${customer._id}`);
  assert.equal(stripe.calls.savedCustomer[0].update.$set.stripeCustomerId, 'cus_test1');
  assert.equal(stripe.calls.create[0].params.customer, 'cus_test1');
  assert.equal(res.body.payment.customerId, 'cus_test1');
  assert.equal(res.body.payment.ephemeralKey, 'ek_test_cus_test1');
  assert.equal(stripe.calls.keys[0].options.apiVersion, require('stripe').API_VERSION);
});

test('a user who already has a Stripe customer keeps it', async () => {
  const stripe = fakeStripe();
  const customer = makeUser('customer');
  customer.stripeCustomerId = 'cus_existing';
  const token = signedInAs(customer);
  const { listing } = orderNow();

  const res = await call('/api/orders', { method: 'POST', token, body: body(listing, { paymentMethod: 'card' }) });

  assert.equal(stripe.calls.customers.length, 0);
  assert.equal(stripe.calls.create[0].params.customer, 'cus_existing');
  assert.equal(res.body.payment.customerId, 'cus_existing');
});

test('card payment still works when saved cards cannot be set up', async () => {
  const stripe = fakeStripe({ failCustomer: true });
  const token = signedInAs(makeUser('customer'));
  const { listing } = orderNow();

  const res = await call('/api/orders', { method: 'POST', token, body: body(listing, { paymentMethod: 'card' }) });

  assert.equal(res.status, 201);
  assert.equal(stripe.calls.create[0].params.customer, undefined);
  assert.equal(res.body.payment.customerId, null);
  assert.equal(res.body.payment.clientSecret, 'pi_test1_secret_abc');
});

test('the User model never sends the Stripe customer ID to the app', () => {
  const user = makeUser('customer');
  user.stripeCustomerId = 'cus_secret';
  assert.equal(user.toJSON().stripeCustomerId, undefined);
});

test('when Stripe fails to start the payment, the order is removed and its stock comes back', async () => {
  fakeStripe({ failCreate: true });
  const token = signedInAs(makeUser('customer'));
  const { store, listing } = orderNow();
  const release = mock.method(Listing, 'updateOne', async () => ({ matchedCount: 1 }));

  const res = await call('/api/orders', { method: 'POST', token, body: body(listing, { paymentMethod: 'card' }) });

  assert.equal(res.status, 502);
  assert.equal(res.body.code, payments.CARD_FAILED);
  assert.equal(store.orders.length, 0);
  assert.equal(release.mock.callCount(), 1);
  assert.deepEqual(release.mock.calls[0].arguments[1], { $inc: { quantityAvailable: 2, soldCount: -2 } });
});

test('repeating a card order returns the same order and its payment, without a second PaymentIntent', async () => {
  const stripe = fakeStripe();
  const token = signedInAs(makeUser('customer'));
  const { store, listing } = orderNow();
  await call('/api/orders', { method: 'POST', token, body: body(listing, { paymentMethod: 'card' }) });

  const again = await call('/api/orders', { method: 'POST', token, body: body(listing, { paymentMethod: 'card' }) });

  assert.equal(again.status, 200);
  assert.equal(store.orders.length, 1);
  assert.equal(stripe.calls.create.length, 1);
  assert.equal(again.body.payment.clientSecret, 'pi_test1_secret_abc');
});

// ---- Cart checkout -----------------------------------------------------------------------------

function cartCheckout({ vendors, prices = [4.5, 4.5] }) {
  const customer = makeUser('customer');
  const listings = vendors.map((vendor, index) => listingDoc(vendor, { title: `Item ${index + 1}`, discountedPrice: prices[index] }));
  const cart = new Cart({
    customer: customer._id,
    items: listings.map((listing, index) => ({
      listing: listing._id, quantity: 1, itemName: listing.title, stallName: vendors[index].stallName,
      unitPriceWhenAdded: listing.discountedPrice,
    })),
  });
  const store = fakeStore({ listings, carts: [cart] });
  mock.method(Cart, 'findOne', async () => cart);
  mock.method(Listing, 'find', async () => listings);
  mock.method(Vendor, 'find', async () => vendors);
  mock.method(Listing, 'findOneAndUpdate', async (filter) => ({ _id: filter._id }));
  mock.method(Order, 'deleteMany', async () => ({}));
  mock.method(Order, 'insertMany', async (rows) => {
    const saved = rows.map((row) => ({ _id: newId(), createdAt: new Date(), ...row }));
    store.orders.push(...saved);
    return saved.map((row) => ({ ...row }));
  });
  const save = mock.method(cart, 'save', async () => cart);
  const total = prices.reduce((sum, price) => sum + price, 0);
  return { token: signedInAs(customer), cart, store, save, total, listings };
}

test('the cart says when card can be used, and why not', async () => {
  fakeStripe();
  const both = cartCheckout({ vendors: [vendorDoc({ acceptsCard: true }), vendorDoc({ acceptsCard: true, stallName: 'Kafe Cendana' })] });
  const ok = await call('/api/cart', { token: both.token });
  assert.equal(ok.body.cart.cardAvailable, true);
  assert.equal(ok.body.cart.cardNote, null);
  assert.deepEqual(ok.body.cart.items.map((item) => item.acceptsCard), [true, true]);

  mock.restoreAll();
  fakeStripe();
  const mixed = cartCheckout({ vendors: [vendorDoc({ acceptsCard: true }), vendorDoc({ stallName: 'Roti Bakar Kak Ina' })] });
  const no = await call('/api/cart', { token: mixed.token });
  assert.equal(no.body.cart.cardAvailable, false);
  assert.equal(
    no.body.cart.cardNote,
    "Roti Bakar Kak Ina only takes Pay at Pickup. To pay the other stalls by card, order Roti Bakar Kak Ina's items separately."
  );
});

test('a mixed cart can still check out with Pay at Pickup, but not with card', async () => {
  fakeStripe();
  const mixed = cartCheckout({ vendors: [vendorDoc({ acceptsCard: true }), vendorDoc({ stallName: 'Roti Bakar Kak Ina' })] });

  const card = await call('/api/cart/checkout', {
    method: 'POST', token: mixed.token, body: { requestId: 'checkout-0001', expectedTotal: mixed.total, paymentMethod: 'card' },
  });
  assert.equal(card.status, 409);
  assert.equal(card.body.code, payments.CARD_UNAVAILABLE);
  assert.equal(mixed.store.orders.length, 0);

  const cash = await call('/api/cart/checkout', {
    method: 'POST', token: mixed.token, body: { requestId: 'checkout-0002', expectedTotal: mixed.total, paymentMethod: 'pay_at_pickup' },
  });
  assert.equal(cash.status, 201);
  assert.equal(cash.body.payment, null);
  assert.deepEqual(mixed.store.orders.map((order) => order.paymentStatus), ['due_at_pickup', 'due_at_pickup']);
  assert.equal(mixed.cart.items.length, 0, 'the cart is emptied at once');
});

test('a card checkout makes one payment for all its orders and keeps the cart until paid', async () => {
  const stripe = fakeStripe();
  const checkout = cartCheckout({
    vendors: [vendorDoc({ acceptsCard: true }), vendorDoc({ acceptsCard: true, stallName: 'Kafe Cendana' })],
    prices: [4.5, 3.2],
  });

  const res = await call('/api/cart/checkout', {
    method: 'POST', token: checkout.token, body: { requestId: 'checkout-0001', expectedTotal: 7.7, paymentMethod: 'card' },
  });

  assert.equal(res.status, 201);
  assert.equal(stripe.calls.create.length, 1);
  assert.equal(stripe.calls.create[0].params.amount, 770);
  assert.deepEqual(checkout.store.orders.map((order) => [order.status, order.paymentIntentId]), [
    ['awaiting_payment', 'pi_test1'],
    ['awaiting_payment', 'pi_test1'],
  ]);
  assert.equal(res.body.payment.amount, 7.7);
  assert.equal(checkout.cart.items.length, 2, 'cart kept until paid');
  assert.equal(tasks.length, 0);
});

// ---- Paid, closed or left unpaid ---------------------------------------------------------------

function waitingOrders(customer, count = 2, extra = {}) {
  return Array.from({ length: count }, (_, index) => ({
    _id: newId(),
    customer,
    vendor: newId(),
    listing: newId(),
    checkoutId: 'checkout-0001',
    requestId: `checkout-0001:${index}`,
    itemName: `Item ${index + 1}`,
    unitPrice: 4.5,
    originalUnitPrice: 8,
    stallName: 'Warung Pak Din',
    quantity: 1,
    totalPrice: 4.5,
    pickupStart: hoursFromNow(1),
    pickupEnd: hoursFromNow(3),
    createdAt: new Date(),
    status: 'awaiting_payment',
    paymentMethod: 'card',
    paymentStatus: 'awaiting_payment',
    paymentIntentId: 'pi_test1',
    paymentExpiresAt: new Date(Date.now() + 15 * MINUTE),
    ...extra,
  }));
}

test('once paid, the orders become pending, the cart is emptied and the vendor is told, once', async () => {
  fakeStripe({ status: 'succeeded' });
  const customer = newId();
  const orders = waitingOrders(customer);
  const cart = { customer, items: [...orders.map((order) => ({ listing: order.listing })), { listing: newId() }] };
  const store = fakeStore({ orders, carts: [cart] });

  const paid = await payments.markPaid('pi_test1');
  assert.equal(paid.length, 2);
  for (const order of store.orders) {
    assert.equal(order.status, 'pending');
    assert.equal(order.paymentStatus, 'paid');
    assert.ok(order.paidAt);
    assert.equal(order.paymentExpiresAt, undefined);
  }
  assert.equal(cart.items.length, 1, 'only the paid items leave the cart');
  assert.equal(tasks.length, 1);

  assert.deepEqual(await payments.markPaid('pi_test1'), [], 'a repeated event changes nothing');
  assert.equal(tasks.length, 1);
});

test('a paid order keeps the paying card brand and last 4, from the webhook or the status check', async () => {
  const stripe = fakeStripe({ status: 'succeeded' });
  stripe.state.cards.pm_card1 = 'cus_test1';
  stripe.state.paymentMethod = 'pm_card1';
  const orders = waitingOrders(newId());
  fakeStore({ orders });

  await payments.handleEvent({ type: 'payment_intent.succeeded', data: { object: { id: 'pi_test1', payment_method: 'pm_card1' } } });
  for (const order of orders) {
    assert.equal(order.cardBrand, 'visa');
    assert.equal(order.cardLast4, '4242');
  }

  // Asking for the status after the sheet does the same.
  mock.restoreAll();
  const again = fakeStripe({ status: 'succeeded' });
  again.state.cards.pm_card1 = 'cus_test1';
  again.state.paymentMethod = 'pm_card1';
  const customer = newId();
  const later = waitingOrders(customer);
  fakeStore({ orders: later });
  const status = await payments.paymentStatus({ customer, intentId: 'pi_test1' });
  assert.equal(status.status, 'paid');
  assert.deepEqual(later.map((order) => order.cardLast4), ['4242', '4242']);

  // A repeated event reads nothing more from Stripe.
  const reads = again.calls.cardRetrieve.length;
  await payments.handleEvent({ type: 'payment_intent.succeeded', data: { object: { id: 'pi_test1', payment_method: 'pm_card1' } } });
  assert.equal(again.calls.cardRetrieve.length, reads);
});

test('a paid order without card details from Stripe is still paid', async () => {
  fakeStripe({ status: 'succeeded' });
  const orders = waitingOrders(newId(), 1);
  fakeStore({ orders });
  // The card can't be read (Stripe answers not found): payment goes on without it.
  await payments.handleEvent({ type: 'payment_intent.succeeded', data: { object: { id: 'pi_test1', payment_method: 'pm_gone' } } });
  assert.equal(orders[0].paymentStatus, 'paid');
  assert.equal(orders[0].cardLast4, undefined);
});

test('a payment that arrives after its orders were cancelled unpaid is refunded in full', async () => {
  const stripe = fakeStripe({ status: 'succeeded' });
  const orders = waitingOrders(newId(), 1, { status: 'cancelled', paymentStatus: 'payment_failed', cancelledBy: 'system' });
  fakeStore({ orders });

  assert.deepEqual(await payments.markPaid('pi_test1'), []);
  assert.equal(stripe.calls.refunds.length, 1);
  assert.deepEqual(stripe.calls.refunds[0].params, { payment_intent: 'pi_test1' });
  assert.equal(stripe.calls.refunds[0].options.idempotencyKey, 'late-pi_test1');
  assert.equal(orders[0].status, 'cancelled');
});

test('closing the payment sheet cancels the orders as not paid and returns stock once', async () => {
  const stripe = fakeStripe();
  const customer = newId();
  const orders = waitingOrders(customer);
  const listings = orders.map((order) => ({
    _id: order.listing, pickupEnd: order.pickupEnd, quantityAvailable: 0, soldCount: 1,
  }));
  fakeStore({ orders, listings });

  const result = await payments.cancelPayment({ customer, intentId: 'pi_test1' });

  assert.equal(result.status, 'payment_failed');
  assert.deepEqual(stripe.calls.cancel, ['pi_test1']);
  for (const order of orders) {
    assert.equal(order.status, 'cancelled');
    assert.equal(order.cancelledBy, 'system');
    assert.equal(order.cancelReason, 'payment_not_completed');
    assert.equal(order.paymentStatus, 'payment_failed');
    assert.equal(order.paymentFailure, 'closed');
    assert.ok(new Order(order).validateSync() === undefined);
  }
  assert.deepEqual(listings.map((listing) => [listing.quantityAvailable, listing.soldCount]), [[1, 0], [1, 0]]);

  await payments.cancelPayment({ customer, intentId: 'pi_test1' });
  assert.deepEqual(listings.map((listing) => [listing.quantityAvailable, listing.soldCount]), [[1, 0], [1, 0]]);
});

test('closing the sheet just after paying keeps the orders: Stripe says it succeeded', async () => {
  const stripe = fakeStripe({ status: 'succeeded' });
  const customer = newId();
  const orders = waitingOrders(customer);
  fakeStore({ orders });

  const result = await payments.cancelPayment({ customer, intentId: 'pi_test1' });

  assert.equal(result.status, 'paid');
  assert.deepEqual(stripe.calls.cancel, ['pi_test1']);
  assert.deepEqual(orders.map((order) => order.status), ['pending', 'pending']);
});

test('the status check asks Stripe, so a missed webhook still shows the order as placed', async () => {
  const stripe = fakeStripe();
  const customer = newId();
  const orders = waitingOrders(customer);
  fakeStore({ orders });

  assert.equal((await payments.paymentStatus({ customer, intentId: 'pi_test1' })).status, 'awaiting_payment');
  stripe.state.status = 'succeeded';
  const after = await payments.paymentStatus({ customer, intentId: 'pi_test1' });
  assert.equal(after.status, 'paid');
  assert.deepEqual(after.orders.map((order) => order.status), ['pending', 'pending']);

  assert.ok((await payments.paymentStatus({ customer: newId(), intentId: 'pi_test1' })).problem, "another customer's payment");
  assert.ok((await payments.paymentStatus({ customer, intentId: 'not-an-id' })).problem);
});

test('GET and cancel payment are customer-only and answer with the orders', async () => {
  fakeStripe();
  const customer = makeUser('customer');
  const orders = waitingOrders(customer._id);
  fakeStore({ orders });
  assert.equal((await call('/api/payments/pi_test1')).status, 401);

  const vendorToken = signedInAs(makeUser('vendor'));
  assert.equal((await call('/api/payments/pi_test1', { token: vendorToken })).status, 403);
  mock.restoreAll();
  fakeStore({ orders });
  mock.method(notifications, 'inBackground', (task) => tasks.push(task));

  const token = signedInAs(customer);
  const status = await call('/api/payments/pi_test1', { token });
  assert.equal(status.status, 200);
  assert.equal(status.body.status, 'awaiting_payment');
  assert.equal(status.body.orders.length, 2);

  const cancelled = await call('/api/payments/pi_test1/cancel', { method: 'POST', token });
  assert.equal(cancelled.status, 200);
  assert.equal(cancelled.body.status, 'payment_failed');
  assert.equal((await call('/api/payments/pi_unknown', { token })).status, 404);
});

test('every minute, checkouts unpaid for 15 minutes are cancelled; newer ones are left alone', async () => {
  const stripe = fakeStripe();
  const customer = newId();
  const old = waitingOrders(customer, 1, { paymentExpiresAt: new Date(Date.now() - MINUTE) });
  const fresh = waitingOrders(customer, 1, { paymentIntentId: 'pi_test2' });
  fakeStore({ orders: [...old, ...fresh], listings: [] });

  await payments.sweep();

  assert.deepEqual(stripe.calls.cancel, ['pi_test1']);
  assert.equal(old[0].status, 'cancelled');
  assert.equal(old[0].paymentStatus, 'payment_failed');
  assert.equal(old[0].paymentFailure, 'timed_out');
  assert.equal(fresh[0].status, 'awaiting_payment');
});

// ---- Why it failed -----------------------------------------------------------------------------

test('a payment closed after a refused card is saved as declined, from Stripe or from the app', async () => {
  const stripe = fakeStripe();
  stripe.state.lastError = { code: 'card_declined', decline_code: 'generic_decline' };
  const customer = newId();
  const orders = waitingOrders(customer, 1);
  fakeStore({ orders, listings: [] });
  await payments.cancelPayment({ customer, intentId: 'pi_test1' });
  assert.equal(orders[0].paymentFailure, 'declined');

  const stripe2 = fakeStripe();
  const second = waitingOrders(customer, 1);
  fakeStore({ orders: second, listings: [] });
  await payments.cancelPayment({ customer, intentId: 'pi_test1', declined: true });
  assert.equal(stripe2.calls.cancel.length, 1);
  assert.equal(second[0].paymentFailure, 'declined');
});

test("the cancel route takes the app's declined flag", async () => {
  fakeStripe();
  const customer = makeUser('customer');
  const orders = waitingOrders(customer._id, 1);
  fakeStore({ orders, listings: [] });
  const token = signedInAs(customer);

  const cancelled = await call('/api/payments/pi_test1/cancel', { method: 'POST', token, body: { declined: true } });

  assert.equal(cancelled.status, 200);
  assert.equal(cancelled.body.orders[0].paymentFailure, 'declined');
});

test('the sweep marks a checkout paid when Stripe says it was paid after all', async () => {
  fakeStripe({ status: 'succeeded' });
  const old = waitingOrders(newId(), 1, { paymentExpiresAt: new Date(Date.now() - MINUTE) });
  fakeStore({ orders: old });

  await payments.sweep();

  assert.equal(old[0].status, 'pending');
  assert.equal(old[0].paymentStatus, 'paid');
});

test('the sweep refunds a cancelled card order that is still marked paid, once', async () => {
  const stripe = fakeStripe();
  const orders = waitingOrders(newId(), 2).map((order, index) => ({
    ...order,
    status: 'cancelled',
    cancelledBy: 'vendor',
    paymentStatus: index === 0 ? 'paid' : 'refunded',
    paymentExpiresAt: undefined,
  }));
  fakeStore({ orders });

  await payments.sweep();
  await payments.settled();

  assert.equal(stripe.calls.refunds.length, 1, 'only the one that missed its refund');
  assert.equal(stripe.calls.refunds[0].params.metadata.orderId, String(orders[0]._id));
  assert.equal(orders[0].paymentStatus, 'refunded');
  assert.equal(orders[1].paymentStatus, 'refunded');

  await payments.sweep();
  await payments.settled();
  assert.equal(stripe.calls.refunds.length, 1, 'a second sweep changes nothing');
});

test('the sweep does nothing while card payments are off', async () => {
  const find = mock.method(Order, 'find', async () => []);
  await payments.sweep();
  assert.equal(find.mock.callCount(), 0);
});

// ---- Hidden while unpaid -----------------------------------------------------------------------

test("an order still being paid for is left out of My Orders; one never paid shows in All and History, not Cancelled", async () => {
  const orderService = require('../src/services/orderService');
  const customer = newId();
  const waiting = waitingOrders(customer, 1)[0];
  const failed = { ...waitingOrders(customer, 1)[0], status: 'cancelled', paymentStatus: 'payment_failed' };
  const cancelledPaid = { ...waitingOrders(customer, 1)[0], status: 'cancelled', paymentStatus: 'refunded' };
  fakeStore({ orders: [waiting, failed, cancelledPaid] });

  const ids = (list) => list.orders.map((order) => String(order._id)).sort();
  const all = await orderService.listOrders({ customer, tab: 'all', page: 1, pageSize: 20 });
  assert.deepEqual(ids(all), [String(failed._id), String(cancelledPaid._id)].sort());
  const history = await orderService.listOrders({ customer, tab: 'history', page: 1, pageSize: 20 });
  assert.deepEqual(ids(history), [String(failed._id), String(cancelledPaid._id)].sort());
  const cancelled = await orderService.listOrders({ customer, tab: 'cancelled', page: 1, pageSize: 20 });
  assert.deepEqual(ids(cancelled), [String(cancelledPaid._id)]);
});

// ---- Orders that can't go ahead -----------------------------------------------------------------

test('a payment for an order that can no longer go ahead is refunded, and the vendor is not alerted', async () => {
  const cases = [
    { store: (order) => ({ listings: [{ _id: order.listing, status: 'removed', removedReason: 'Food safety concern' }] }), reason: 'listing_removed', note: 'Food safety concern' },
    { store: (order) => ({ gone: [order.listing] }), reason: 'no_longer_available', note: 'This item is no longer available' },
    { store: (order) => ({ gone: [order.vendor] }), reason: 'no_longer_available', note: 'This stall is no longer available' },
    { store: (order) => ({ suspendedStalls: [order.vendor] }), reason: 'no_longer_available', note: 'This stall is no longer available' },
    { extra: { pickupEnd: new Date(Date.now() - MINUTE) }, store: () => ({}), reason: 'no_longer_available', note: 'Pickup ended before the payment went through' },
  ];
  for (const { store, extra, reason, note } of cases) {
    const stripe = fakeStripe({ status: 'succeeded' });
    const placed = mock.method(notifications, 'orderPlaced', async () => []);
    const told = mock.method(notifications, 'saveSpoonCancelled', async () => []);
    tasks.length = 0;
    const customer = newId();
    const [order] = waitingOrders(customer, 1, extra);
    fakeStore({ orders: [order], ...store(order) });

    assert.deepEqual(await payments.markPaid('pi_test1'), [], note);
    assert.deepEqual(await payments.markPaid('pi_test1'), [], 'a repeated event changes nothing');
    await payments.settled();
    await Promise.all(tasks.map((task) => task()));

    assert.equal(order.status, 'cancelled', note);
    assert.equal(order.cancelledBy, 'admin');
    assert.equal(order.cancelReason, reason);
    assert.equal(order.cancelNote, note);
    assert.equal(order.paymentStatus, 'refunded');
    assert.equal(stripe.calls.refunds.length, 1, 'refunded once');
    assert.equal(placed.mock.callCount(), 0);
    assert.equal(told.mock.callCount(), 1);
    assert.equal(told.mock.calls[0].arguments[1], note);
    assert.equal(new Order(order).validateSync()?.errors.cancelReason, undefined);
    const status = await payments.paymentStatus({ customer, intentId: 'pi_test1' });
    assert.equal(status.status, 'payment_failed', 'the app does not say Order Placed');
  }
});

test('in a paid cart, only the item that can no longer go ahead is refunded', async () => {
  const stripe = fakeStripe({ status: 'succeeded' });
  const customer = newId();
  const [bad, good] = waitingOrders(customer, 2);
  const listing = { _id: bad.listing, status: 'removed', removedReason: 'Food safety concern', pickupEnd: bad.pickupEnd, soldCount: 3, quantityAvailable: 0 };
  fakeStore({ orders: [bad, good], listings: [listing] });

  const paid = await payments.markPaid('pi_test1');
  await payments.settled();

  assert.deepEqual(paid.map((order) => String(order._id)), [String(good._id)]);
  assert.equal(good.status, 'pending');
  assert.equal(bad.status, 'cancelled');
  assert.equal(listing.quantityAvailable, bad.quantity, 'its stock came back');
  assert.equal(stripe.calls.refunds.length, 1);
  assert.equal(stripe.calls.refunds[0].params.amount, Math.round(bad.totalPrice * 100));
  const status = await payments.paymentStatus({ customer, intentId: 'pi_test1' });
  assert.equal(status.status, 'paid');
  assert.deepEqual(status.orders.map((order) => String(order._id)), [String(good._id)]);
});

test('an order for a stall whose suspension waits for its orders still goes ahead once paid', async () => {
  fakeStripe({ status: 'succeeded' });
  const [order] = waitingOrders(newId(), 1);
  fakeStore({ orders: [order], listings: [{ _id: order.listing, status: 'active', vendorSuspended: true }] });

  assert.equal((await payments.markPaid('pi_test1')).length, 1);
  assert.equal(order.status, 'pending');
});

test('removing a listing stops its unpaid checkouts; one paid meanwhile is refunded', async () => {
  const stripe = fakeStripe();
  const [open] = waitingOrders(newId(), 1);
  const [other] = waitingOrders(newId(), 1, { paymentIntentId: 'pi_test2' });
  fakeStore({ orders: [open, other], listings: [{ _id: open.listing, status: 'removed' }] });
  await payments.stopUnpaidFor(open.listing);
  assert.deepEqual(stripe.calls.cancel, ['pi_test1']);
  assert.equal(open.status, 'cancelled');
  assert.equal(open.paymentStatus, 'payment_failed');
  assert.equal(other.status, 'awaiting_payment');

  const paidStripe = fakeStripe({ status: 'succeeded' });
  const [paid] = waitingOrders(newId(), 1);
  fakeStore({ orders: [paid], listings: [{ _id: paid.listing, status: 'removed', removedReason: 'Food safety concern' }] });
  await payments.stopUnpaidFor(paid.listing);
  await payments.settled();
  assert.equal(paid.status, 'cancelled');
  assert.equal(paid.paymentStatus, 'refunded');
  assert.equal(paidStripe.calls.refunds.length, 1);
});

test('a card order is held for 15 minutes, or until the first pickup in the checkout ends', () => {
  const now = new Date('2026-06-01T04:00:00Z');
  const after = (minutes) => new Date(now.getTime() + minutes * MINUTE);

  assert.deepEqual(payments.paymentFields('card', [after(60), after(90)], now).paymentExpiresAt, after(15));
  assert.deepEqual(payments.paymentFields('card', [after(60), after(5)], now).paymentExpiresAt, after(5));
  assert.equal(payments.paymentFields('pay_at_pickup', [after(5)], now).paymentExpiresAt, undefined);
});

test('an order still being paid for counts as active, so its listing, stall and account cannot change under it', () => {
  const { activeOrderFilter } = require('../src/services/accountService');
  const [order] = waitingOrders(newId(), 1);
  assert.equal(matches(order, activeOrderFilter({ listing: order.listing })), true);
  assert.equal(matches({ ...order, status: 'cancelled' }, activeOrderFilter({ listing: order.listing })), false);
});

test('stock held by an unpaid checkout goes to the finished round when the listing was relisted meanwhile', async () => {
  fakeStripe();
  const customer = newId();
  const [order] = waitingOrders(customer, 1);
  const relisted = { _id: order.listing, status: 'active', pickupEnd: hoursFromNow(48), soldCount: 0, quantityAvailable: 9 };
  const record = { listing: order.listing, pickupEnd: order.pickupEnd, sold: 5, leftover: 0 };
  fakeStore({ orders: [order], listings: [relisted], records: [record] });

  await payments.cancelPayment({ customer, intentId: 'pi_test1' });

  assert.equal(relisted.quantityAvailable, 9);
  assert.equal(record.sold, 5 - order.quantity);
  assert.equal(record.leftover, order.quantity);
});
