// Card payments through Stripe, test mode only. Pay at Pickup needs none of this.
//
// A card checkout creates its orders as `awaiting_payment` (stock already taken, vendor not told)
// and one PaymentIntent for their total. Stripe's webhook, or the app asking for the status, marks
// them paid; then the vendor is told and the cart is emptied. An unpaid checkout is cancelled when
// the customer closes the payment sheet, after 15 minutes or when pickup ends, and its stock comes back once.
// An order that can no longer go ahead when its payment comes in is cancelled and refunded instead.
// Cancelling a paid order refunds that order only, once.
const Stripe = require('stripe');
const Order = require('../models/Order');
const Cart = require('../models/Cart');
const User = require('../models/User');
const Listing = require('../models/Listing');
const Vendor = require('../models/Vendor');
const notifications = require('./notificationService');

const CURRENCY = 'myr';
// Stripe's smallest charge in ringgit.
const MIN_CARD_TOTAL = 2;
const PAYMENT_HOLD_MS = 15 * 60 * 1000;
const SWEEP_EVERY_MS = 60 * 1000;

const CARD_UNAVAILABLE = 'CARD_UNAVAILABLE';
const CARD_FAILED = 'CARD_FAILED';
const CARD_OFF_ERROR = "Card payments aren't available right now. You can still pay at pickup.";
const CARD_MINIMUM_ERROR = 'Card payments start from RM 2.00.';
const CARD_START_ERROR = "We couldn't start the card payment. Try again, or choose Pay at Pickup.";
const PAYMENT_NOT_FOUND = { status: 404, error: "We couldn't find this payment." };
const CARD_NOT_FOUND = { status: 404, error: "We couldn't find this card." };
const CARDS_OFF = { status: 503, error: "Card payments aren't available right now." };
const SAVED_CARDS_LIMIT = 20;

let client = null;

// Tests swap in a fake so nothing reaches Stripe.
function setClient(fake) {
  client = fake;
}

function stripe() {
  if (client) return client;
  if (!process.env.STRIPE_SECRET_KEY) return null;
  client = new Stripe(process.env.STRIPE_SECRET_KEY);
  return client;
}

const isEnabled = () => Boolean(client || process.env.STRIPE_SECRET_KEY);

const toSen = (amount) => Math.round(amount * 100);

const roundMoney = (value) => Math.round(value * 100) / 100;

// Why card can't be used for these stalls and total, or null when it can. Pay at Pickup always can.
// A cart is one payment, so when only some of its stalls take card it says to order the others
// separately.
function cardProblem({ vendors, total }) {
  if (!isEnabled()) return CARD_OFF_ERROR;
  const stallKey = (vendor) => String(vendor?._id ?? vendor?.stallName);
  const stalls = [...new Map(vendors.map((vendor) => [stallKey(vendor), vendor])).values()];
  const without = stalls.filter((vendor) => !vendor?.acceptsCard);
  const someTakeCard = without.length < stalls.length;
  if (without.length === 1 && without[0]?.stallName) {
    const name = without[0].stallName;
    return someTakeCard
      ? `${name} only takes Pay at Pickup. To pay the other stalls by card, order ${name}'s items separately.`
      : `${name} only takes Pay at Pickup.`;
  }
  if (without.length) {
    return someTakeCard
      ? "Some stalls only take Pay at Pickup. To pay the others by card, order those stalls' items separately."
      : 'These stalls only take Pay at Pickup.';
  }
  if (total < MIN_CARD_TOTAL) return CARD_MINIMUM_ERROR;
  return null;
}

// The fields a new order gets for its payment method. Card orders are held for 15 minutes, or until
// the first pickup in the checkout ends.
function paymentFields(method, pickupEnds = [], now = new Date()) {
  if (method !== 'card') return { paymentMethod: 'pay_at_pickup', paymentStatus: 'due_at_pickup' };
  return {
    status: 'awaiting_payment',
    paymentMethod: 'card',
    paymentStatus: 'awaiting_payment',
    paymentExpiresAt: new Date(Math.min(now.getTime() + PAYMENT_HOLD_MS, ...pickupEnds.map((end) => new Date(end).getTime()))),
  };
}

function paymentView(intent, orders, saved = null) {
  return {
    intentId: intent.id,
    clientSecret: intent.client_secret,
    amount: roundMoney(orders.reduce((sum, order) => sum + order.totalPrice, 0)),
    expiresAt: orders[0]?.paymentExpiresAt ?? null,
    // For the sheet's saved cards; null when they couldn't be set up.
    customerId: saved?.customerId ?? null,
    ephemeralKey: saved?.ephemeralKey ?? null,
  };
}

// The user's Stripe customer, made the first time they pay by card. Only the user ID is sent.
async function stripeCustomer(userId) {
  const user = await User.findById(userId, '+stripeCustomerId');
  if (user?.stripeCustomerId) return user.stripeCustomerId;
  const created = await stripe().customers.create(
    { metadata: { userId: String(userId) } },
    { idempotencyKey: `customer-${userId}` }
  );
  await User.updateOne({ _id: userId, stripeCustomerId: { $exists: false } }, { $set: { stripeCustomerId: created.id } });
  return created.id;
}

// A short-lived key that lets this phone's payment sheet list and save the customer's cards.
async function savedCards(customerId) {
  if (!customerId) return null;
  try {
    const key = await stripe().ephemeralKeys.create({ customer: customerId }, { apiVersion: Stripe.API_VERSION });
    return { customerId, ephemeralKey: key.secret };
  } catch (err) {
    console.error('Setting up saved cards failed:', err.message);
    return null;
  }
}

async function customerOrNull(userId) {
  try {
    return await stripeCustomer(userId);
  } catch (err) {
    // Card payment still works without saved cards.
    console.error('Setting up a Stripe customer failed:', err.message);
    return null;
  }
}

function itemsLabel(orders) {
  const names = orders.map((order) => `${order.quantity} x ${order.itemName}`);
  const label = names.slice(0, 3).join(', ');
  return names.length > 3 ? `${label} and ${names.length - 3} more` : label;
}

// One PaymentIntent for the orders, made once per request even if the request is repeated.
async function startPayment({ customer, orders, requestId }) {
  const customerId = await customerOrNull(customer);
  // The sheet's saved-cards key is made alongside the PaymentIntent, not after it, so there is no
  // noticeable wait before the sheet.
  const keyMade = savedCards(customerId);
  const intent = await stripe().paymentIntents.create(
    {
      amount: toSen(orders.reduce((sum, order) => sum + order.totalPrice, 0)),
      currency: CURRENCY,
      ...(customerId ? { customer: customerId } : {}),
      // Stripe now picks the methods from the dashboard; no redirects keeps it to
      // methods paid inside the app's sheet, such as cards.
      automatic_payment_methods: { enabled: true, allow_redirects: 'never' },
      description: `SaveSpoon: ${itemsLabel(orders)}`.slice(0, 1000),
      metadata: { customer: String(customer), requestId: String(requestId), orders: String(orders.length) },
    },
    { idempotencyKey: `pay-${customer}-${requestId}` }
  );
  await Order.updateMany(
    { _id: { $in: orders.map((order) => order._id) } },
    { $set: { paymentIntentId: intent.id } }
  );
  for (const order of orders) order.paymentIntentId = intent.id;
  return paymentView(intent, orders, await keyMade);
}

// The payment for orders placed by a repeated request, so the app can show the sheet again.
async function resumePayment(orders) {
  const [first] = orders;
  if (first?.status !== 'awaiting_payment' || !first.paymentIntentId || !isEnabled()) return null;
  const intent = await stripe().paymentIntents.retrieve(first.paymentIntentId);
  const customerId = typeof intent.customer === 'string' ? intent.customer : intent.customer?.id;
  return paymentView(intent, orders, await savedCards(customerId));
}

function removeFromCart(customer, orders) {
  return Cart.updateOne(
    { customer },
    { $pull: { items: { listing: { $in: orders.map((order) => order.listing) } } } }
  );
}

// ---- Saved cards (My Profile > Payment) ----------------------------------------------------------
// Cards live in Stripe under the user's Stripe customer; SaveSpoon keeps no card details. Every call
// only ever touches the signed-in user's own customer.

async function ownCustomerId(userId) {
  const user = await User.findById(userId, '+stripeCustomerId');
  return user?.stripeCustomerId ?? null;
}

const cardView = (method) => ({
  id: method.id,
  brand: method.card?.brand ?? 'card',
  last4: method.card?.last4 ?? '',
  expMonth: method.card?.exp_month ?? null,
  expYear: method.card?.exp_year ?? null,
});

async function listCards(userId) {
  if (!isEnabled()) return { problem: CARDS_OFF };
  const customerId = await ownCustomerId(userId);
  if (!customerId) return { cards: [] };
  const found = await stripe().customers.listPaymentMethods(customerId, { type: 'card', limit: SAVED_CARDS_LIMIT });
  return { cards: found.data.map(cardView) };
}

// A SetupIntent for the payment sheet's setup mode, which saves a card without paying.
async function startCardSetup(userId) {
  if (!isEnabled()) return { problem: CARDS_OFF };
  const customerId = await stripeCustomer(userId);
  const setup = await stripe().setupIntents.create({
    customer: customerId,
    // Like payments: no redirect methods, so the card is added inside the app's sheet.
    automatic_payment_methods: { enabled: true, allow_redirects: 'never' },
    metadata: { userId: String(userId) },
  });
  const saved = await savedCards(customerId);
  return {
    setup: {
      setupIntentId: setup.id,
      clientSecret: setup.client_secret,
      customerId,
      ephemeralKey: saved?.ephemeralKey ?? null,
    },
  };
}

// Removes one of the user's own cards; anyone else's card reads as not found.
async function removeCard(userId, cardId) {
  if (!isEnabled()) return { problem: CARDS_OFF };
  if (typeof cardId !== 'string' || !/^pm_\w{1,250}$/.test(cardId)) return { problem: CARD_NOT_FOUND };
  const customerId = await ownCustomerId(userId);
  if (!customerId) return { problem: CARD_NOT_FOUND };
  let method;
  try {
    method = await stripe().paymentMethods.retrieve(cardId);
  } catch (err) {
    if (err?.statusCode === 404 || err?.code === 'resource_missing') return { problem: CARD_NOT_FOUND };
    throw err;
  }
  const owner = typeof method.customer === 'string' ? method.customer : method.customer?.id;
  if (owner !== customerId) return { problem: CARD_NOT_FOUND };
  await stripe().paymentMethods.detach(cardId);
  return { removed: cardId };
}

// Deletes a deleted account's Stripe customer, which also removes its saved cards. Quiet, like
// photo removal: a Stripe problem is logged and never blocks the account deletion.
async function removeCustomerQuietly(customerId) {
  if (!customerId) return;
  if (!isEnabled()) {
    console.error('Deleting a Stripe customer skipped: card payments are off.', customerId);
    return;
  }
  try {
    await stripe().customers.del(customerId);
  } catch (err) {
    if (err?.statusCode === 404 || err?.code === 'resource_missing') return;
    console.error('Deleting a Stripe customer failed:', err.message);
  }
}

// Refunds a payment in full when it arrives after its orders were already cancelled unpaid.
async function refundLatePayment(intentId) {
  try {
    await stripe().refunds.create({ payment_intent: intentId }, { idempotencyKey: `late-${intentId}` });
  } catch (err) {
    console.error('Refunding a late payment failed:', err.message);
  }
}

// The paying card's brand and last 4, from the PaymentIntent's payment method.
// Payment never waits on it: without them the order reads "Paid · Card Payment".
async function paidCard(intent) {
  try {
    let method = intent?.payment_method;
    if (typeof method === 'string') method = await stripe().paymentMethods.retrieve(method);
    const card = method?.card;
    if (!card?.last4) return {};
    return { cardBrand: String(card.brand ?? 'card'), cardLast4: String(card.last4) };
  } catch (err) {
    console.error('Reading the paying card failed:', err.message);
    return {};
  }
}

// Why each order can't go ahead although it was just paid for, by order ID. The rest are fine.
async function refusedOrders(orders, now) {
  const [listings, vendors] = await Promise.all([
    Listing.find({ _id: { $in: orders.map((order) => order.listing) } }, 'status removedReason'),
    Vendor.find({ _id: { $in: orders.map((order) => order.vendor) } }, 'user'),
  ]);
  const suspended = await User.find({ _id: { $in: vendors.map((vendor) => vendor.user) }, status: 'suspended' }, '_id');
  const listingOf = new Map(listings.map((listing) => [String(listing._id), listing]));
  const ownerOf = new Map(vendors.map((vendor) => [String(vendor._id), String(vendor.user)]));
  const suspendedIds = new Set(suspended.map((user) => String(user._id)));
  const refused = new Map();
  for (const order of orders) {
    const listing = listingOf.get(String(order.listing));
    const owner = ownerOf.get(String(order.vendor));
    if (listing?.status === 'removed') {
      refused.set(String(order._id), { cancelReason: 'listing_removed', cancelNote: listing.removedReason });
    } else if (!listing) {
      refused.set(String(order._id), { cancelReason: 'no_longer_available', cancelNote: 'This item is no longer available' });
    } else if (!owner || suspendedIds.has(owner)) {
      refused.set(String(order._id), { cancelReason: 'no_longer_available', cancelNote: 'This stall is no longer available' });
    } else if (new Date(order.pickupEnd) <= now) {
      refused.set(String(order._id), { cancelReason: 'no_longer_available', cancelNote: 'Pickup ended before the payment went through' });
    }
  }
  return refused;
}

// Paid, but it can't go ahead: cancelled without alerting the vendor, stock returned, refunded once.
async function refuseOrder(order, why, card, now) {
  const { returnForVendor } = require('./vendorOrderService');
  const done = await Order.findOneAndUpdate(
    { _id: order._id, status: 'awaiting_payment' },
    {
      $set: {
        status: 'cancelled', cancelledAt: now, cancelledBy: 'admin', ...why, paymentStatus: 'paid', paidAt: now, ...card,
      },
      $unset: { paymentExpiresAt: '' },
    },
    { returnDocument: 'after' }
  );
  if (!done) return;
  await returnForVendor(done);
  await refundOrder(done);
  notifications.inBackground(() => notifications.saveSpoonCancelled(
    [done], why.cancelNote, { listingRemoved: why.cancelReason === 'listing_removed' }
  ));
}

// Marking paid only moves orders still waiting, so a repeated event changes nothing. `intent` is
// Stripe's PaymentIntent when the caller has it, for the card's brand and last 4.
async function markPaid(intentId, now = new Date(), intent = null) {
  const waiting = await Order.find({ paymentIntentId: intentId, status: 'awaiting_payment' });
  const card = waiting.length && intent ? await paidCard(intent) : {};
  const refused = waiting.length ? await refusedOrders(waiting, now) : new Map();
  for (const order of waiting) {
    const why = refused.get(String(order._id));
    if (why) await refuseOrder(order, why, card, now);
  }
  const result = await Order.updateMany(
    { paymentIntentId: intentId, status: 'awaiting_payment' },
    { $set: { status: 'pending', paymentStatus: 'paid', paidAt: now, ...card }, $unset: { paymentExpiresAt: '' } }
  );
  const orders = await Order.find({ paymentIntentId: intentId });
  if (!result.modifiedCount) {
    const neverPaid = orders.length && orders.every((order) => order.paymentStatus === 'payment_failed');
    if (neverPaid) await refundLatePayment(intentId);
    return [];
  }
  const paid = orders.filter((order) => order.paymentStatus === 'paid' && order.status === 'pending');
  if (paid.length) {
    try {
      await removeFromCart(paid[0].customer, paid);
    } catch (err) {
      console.error('Emptying the cart after payment failed:', err.message);
    }
    notifications.inBackground(() => notifications.orderPlaced(paid));
  }
  return paid;
}

// Unpaid orders are cancelled one at a time, each returning its stock once. `failure` says why
// (declined, closed or timed_out) for the customer's My Orders.
async function cancelUnpaid(filter, now = new Date(), failure = 'closed') {
  const { returnForVendor } = require('./vendorOrderService');
  const waiting = await Order.find({ ...filter, status: 'awaiting_payment' });
  const cancelled = [];
  for (const order of waiting) {
    const done = await Order.findOneAndUpdate(
      { _id: order._id, status: 'awaiting_payment' },
      {
        $set: {
          status: 'cancelled',
          cancelledAt: now,
          cancelledBy: 'system',
          cancelReason: 'payment_not_completed',
          paymentStatus: 'payment_failed',
          paymentFailure: failure,
        },
        $unset: { paymentExpiresAt: '' },
      },
      { returnDocument: 'after' }
    );
    if (done) {
      await returnForVendor(done);
      cancelled.push(done);
    }
  }
  return cancelled;
}

// A PaymentIntent that had a card refused at some point (the sheet lets the customer retry).
const wasDeclined = (intent) => Boolean(intent?.last_payment_error);

// Stops the PaymentIntent. If Stripe says it was paid meanwhile, the orders are marked paid instead.
// `declined` tells whether a card was refused before it stopped.
async function stopIntent(intentId, now = new Date()) {
  try {
    const stopped = await stripe().paymentIntents.cancel(intentId);
    return { outcome: 'cancelled', declined: wasDeclined(stopped) };
  } catch (err) {
    let intent = null;
    try {
      intent = await stripe().paymentIntents.retrieve(intentId);
    } catch (retrieveErr) {
      console.error('Checking a payment failed:', retrieveErr.message);
    }
    if (intent?.status === 'succeeded') {
      await markPaid(intentId, now, intent);
      return { outcome: 'paid' };
    }
    if (intent?.status === 'canceled') return { outcome: 'cancelled', declined: wasDeclined(intent) };
    console.error('Cancelling a payment failed:', err.message);
    return { outcome: 'unknown' };
  }
}

// A listing was removed: its unpaid checkouts are stopped, so nobody can pay for it any more. One that
// was paid meanwhile is refunded when it is marked paid.
async function stopUnpaidFor(listingId, now = new Date()) {
  const waiting = await Order.find({ listing: listingId, status: 'awaiting_payment', paymentIntentId: { $exists: true } });
  for (const intentId of new Set(waiting.map((order) => order.paymentIntentId))) {
    const stop = await stopIntent(intentId, now);
    if (stop.outcome === 'cancelled') await cancelUnpaid({ paymentIntentId: intentId }, now, 'closed');
  }
}

function customerOrders(customer, intentId) {
  if (typeof intentId !== 'string' || !/^pi_\w{1,250}$/.test(intentId)) return [];
  return Order.find({ customer, paymentIntentId: intentId }, null, { sort: { createdAt: 1, _id: 1 } });
}

// Paid for but cancelled and refunded by SaveSpoon.
const wasRefused = (order) => order.status === 'cancelled' && order.cancelledBy === 'admin';

function overallStatus(orders) {
  if (orders.some((order) => order.status === 'awaiting_payment')) return 'awaiting_payment';
  if (orders.every((order) => order.paymentStatus === 'payment_failed' || wasRefused(order))) return 'payment_failed';
  return 'paid';
}

// What the app gets after paying: the orders that went ahead, or all of them when none did.
function answerFor(orders) {
  const placed = orders.filter((order) => !wasRefused(order));
  return { status: overallStatus(orders), orders: placed.length ? placed : orders };
}

// For the app after the payment sheet: asks Stripe too, so a missed webhook doesn't keep the
// customer waiting.
async function paymentStatus({ customer, intentId, now = new Date() }) {
  let orders = await customerOrders(customer, intentId);
  if (!orders.length) return { problem: PAYMENT_NOT_FOUND };
  if (overallStatus(orders) === 'awaiting_payment' && isEnabled()) {
    try {
      const intent = await stripe().paymentIntents.retrieve(intentId);
      if (intent.status === 'succeeded') {
        await markPaid(intentId, now, intent);
        orders = await customerOrders(customer, intentId);
      }
    } catch (err) {
      console.error('Checking a payment failed:', err.message);
    }
  }
  return answerFor(orders);
}

// The customer closed the payment sheet without paying. `declined`: the app saw the card refused.
async function cancelPayment({ customer, intentId, declined = false, now = new Date() }) {
  const orders = await customerOrders(customer, intentId);
  if (!orders.length) return { problem: PAYMENT_NOT_FOUND };
  if (overallStatus(orders) === 'awaiting_payment') {
    const stop = await stopIntent(intentId, now);
    if (stop.outcome === 'cancelled') {
      const failure = declined || stop.declined ? 'declined' : 'closed';
      await cancelUnpaid({ customer, paymentIntentId: intentId }, now, failure);
    }
  }
  return answerFor(await customerOrders(customer, intentId));
}

// Sample orders (seed) have made-up payment IDs that Stripe doesn't know.
const isSamplePayment = (intentId) => String(intentId).startsWith('pi_seed_');

async function sendRefund(order) {
  if (isSamplePayment(order.paymentIntentId)) {
    await Order.updateOne(
      { _id: order._id },
      { $set: { paymentStatus: 'refunded', refundId: `re_seed_${order._id}`, refundedAt: new Date() } }
    );
    return 'refunded';
  }
  try {
    const refund = await stripe().refunds.create(
      { payment_intent: order.paymentIntentId, amount: toSen(order.totalPrice), metadata: { orderId: String(order._id) } },
      { idempotencyKey: `refund-${order._id}` }
    );
    const set = { refundId: refund.id };
    if (refund.status === 'succeeded') Object.assign(set, { paymentStatus: 'refunded', refundedAt: new Date() });
    await Order.updateOne({ _id: order._id }, { $set: set });
    return set.paymentStatus ?? 'refund_pending';
  } catch (err) {
    // Left as refund_pending with no refund ID, so the next sweep tries again.
    console.error('Refunding an order failed:', err.message);
    return 'refund_pending';
  }
}

// Refunds run after the cancel has answered, so cancelling never waits on Stripe and
// the order shows Refund Pending until Stripe says it's done. Tests wait with settled().
const inFlight = new Set();

function track(promise) {
  inFlight.add(promise);
  promise.finally(() => inFlight.delete(promise)).catch(() => {});
  return promise;
}

async function settled() {
  while (inFlight.size) await Promise.allSettled([...inFlight]);
}

// Called after any cancel. Only a paid card order is refunded, and only the first call does it.
async function refundOrder(order) {
  if (order?.paymentMethod !== 'card' || order.paymentStatus !== 'paid' || !order.paymentIntentId) {
    return order?.paymentStatus ?? null;
  }
  const marked = await Order.findOneAndUpdate(
    { _id: order._id, paymentStatus: 'paid' },
    { $set: { paymentStatus: 'refund_pending' } },
    { returnDocument: 'after' }
  );
  if (!marked) return order.paymentStatus;
  order.paymentStatus = 'refund_pending';
  if (isSamplePayment(order.paymentIntentId)) {
    order.paymentStatus = await sendRefund(marked);
    return order.paymentStatus;
  }
  if (isEnabled()) track(sendRefund(marked));
  return order.paymentStatus;
}

// Refunds every paid order in the list, telling each order its new payment status.
async function refundOrders(orders) {
  for (const order of orders) await refundOrder(order);
  return orders;
}

async function refundChanged(refund) {
  const orderId = refund?.metadata?.orderId;
  if (!orderId) return;
  if (refund.status === 'succeeded') {
    await Order.updateOne(
      { _id: orderId, paymentStatus: { $in: ['paid', 'refund_pending'] } },
      { $set: { paymentStatus: 'refunded', refundId: refund.id, refundedAt: new Date() } }
    );
  } else if (refund.status === 'failed' || refund.status === 'canceled') {
    console.error(`Refund ${refund.id} for order ${orderId} ${refund.status}; refund it in the Stripe dashboard.`);
  }
}

// Each event can arrive more than once; every step above leaves a repeat unchanged.
async function handleEvent(event) {
  const object = event?.data?.object;
  switch (event?.type) {
    case 'payment_intent.succeeded':
      await markPaid(object.id, new Date(), object);
      break;
    case 'payment_intent.canceled':
      // Our own cancels have already run; this covers one made in the Stripe dashboard.
      await cancelUnpaid({ paymentIntentId: object.id }, new Date(), wasDeclined(object) ? 'declined' : 'closed');
      break;
    case 'refund.created':
    case 'refund.updated':
    case 'charge.refund.updated':
      await refundChanged(object);
      break;
    default:
      break;
  }
}

// Throws when the signature doesn't match, so forged events are refused.
function verifyEvent(rawBody, signature) {
  return stripe().webhooks.constructEvent(rawBody, signature, process.env.STRIPE_WEBHOOK_SECRET);
}

// Every minute: unpaid checkouts past their 15 minutes, refunds that didn't reach Stripe, and
// cancelled card orders that were never refunded.
async function sweep(now = new Date()) {
  if (!isEnabled()) return;
  const expired = await Order.find({ status: 'awaiting_payment', paymentExpiresAt: { $lte: now } });
  for (const intentId of new Set(expired.map((order) => order.paymentIntentId ?? ''))) {
    if (!intentId) {
      await cancelUnpaid(
        { status: 'awaiting_payment', paymentExpiresAt: { $lte: now }, paymentIntentId: { $exists: false } },
        now,
        'timed_out'
      );
      continue;
    }
    const stop = await stopIntent(intentId, now);
    if (stop.outcome === 'cancelled') await cancelUnpaid({ paymentIntentId: intentId }, now, 'timed_out');
  }
  const unsent = await Order.find({ paymentStatus: 'refund_pending', refundId: { $exists: false } });
  for (const order of unsent) await sendRefund(order);
  // A cancelled card order still marked paid missed its refund (it was cancelled through a backend
  // without card payments that shares this database). Refunded once.
  const missed = await Order.find({
    status: 'cancelled', paymentMethod: 'card', paymentStatus: 'paid', paymentIntentId: { $exists: true },
  });
  for (const order of missed) await refundOrder(order);
}

function startSweep() {
  const timer = setInterval(() => {
    sweep().catch((err) => console.error('Payment sweep failed:', err.message));
  }, SWEEP_EVERY_MS);
  timer.unref?.();
  return timer;
}

module.exports = {
  CURRENCY,
  MIN_CARD_TOTAL,
  PAYMENT_HOLD_MS,
  CARD_UNAVAILABLE,
  CARD_FAILED,
  CARD_OFF_ERROR,
  CARD_MINIMUM_ERROR,
  CARD_START_ERROR,
  setClient,
  isEnabled,
  toSen,
  cardProblem,
  paymentFields,
  startPayment,
  resumePayment,
  markPaid,
  cancelUnpaid,
  stopUnpaidFor,
  paymentStatus,
  cancelPayment,
  listCards,
  startCardSetup,
  removeCard,
  removeCustomerQuietly,
  refundOrder,
  refundOrders,
  settled,
  handleEvent,
  verifyEvent,
  sweep,
  startSweep,
};
