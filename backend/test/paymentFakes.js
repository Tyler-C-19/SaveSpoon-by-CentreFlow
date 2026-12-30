// Shared fakes for the payment tests: an in-memory order store behind the Mongoose calls
// the services make, and a fake Stripe client. Nothing reaches the shared database or Stripe.
const { mock } = require('node:test');
const mongoose = require('mongoose');

const Order = require('../src/models/Order');
const Listing = require('../src/models/Listing');
const Cart = require('../src/models/Cart');
const SalesRecord = require('../src/models/SalesRecord');
const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const payments = require('../src/services/paymentService');

const isPlainObject = (value) => value && typeof value === 'object'
  && !(value instanceof Date) && !(value instanceof mongoose.Types.ObjectId) && !Array.isArray(value);

const same = (a, b) => {
  if (a instanceof Date || b instanceof Date) return a != null && b != null && new Date(a).getTime() === new Date(b).getTime();
  return String(a) === String(b);
};

function opMatches(value, op, arg) {
  switch (op) {
    case '$in': return arg.some((item) => same(item, value));
    case '$nin': return !arg.some((item) => same(item, value));
    case '$ne': return !same(value, arg);
    case '$exists': return (value !== undefined) === Boolean(arg);
    case '$gt': return value != null && new Date(value) > new Date(arg);
    case '$gte': return value != null && (typeof arg === 'number' ? value >= arg : new Date(value) >= new Date(arg));
    case '$lt': return value != null && new Date(value) < new Date(arg);
    case '$lte': return value != null && new Date(value) <= new Date(arg);
    default: throw new Error(`Unsupported ${op}`);
  }
}

function matches(row, filter) {
  return Object.entries(filter ?? {}).every(([key, cond]) => {
    if (key === '$or') return cond.some((part) => matches(row, part));
    if (key === '$nor') return !cond.some((part) => matches(row, part));
    if (key === '$and') return cond.every((part) => matches(row, part));
    const value = row[key];
    if (isPlainObject(cond)) return Object.entries(cond).every(([op, arg]) => opMatches(value, op, arg));
    if (cond === undefined) return value === undefined;
    return same(value, cond);
  });
}

function apply(row, update) {
  Object.assign(row, update.$set ?? {});
  for (const key of Object.keys(update.$unset ?? {})) delete row[key];
  for (const [key, by] of Object.entries(update.$inc ?? {})) row[key] = (row[key] ?? 0) + by;
}

// Orders, listings, sales records and carts in memory. Returns the arrays so tests can look inside.
// An order's listing and stall are there and fine unless listed in `listings`, `gone` or `suspendedStalls`.
function fakeStore({ orders = [], listings = [], records = [], carts = [], gone = [], suspendedStalls = [] } = {}) {
  const pick = (rows, filter) => rows.filter((row) => matches(row, filter));
  mock.method(Order, 'find', async (filter) => pick(orders, filter).map((row) => ({ ...row })));
  // My Orders' bundles: a checkout's orders at one stall together.
  mock.method(Order, 'aggregate', async ([first]) => {
    const groups = new Map();
    for (const row of pick(orders, first.$match)) {
      const key = row.checkoutId ? `${row.vendor}:${row.checkoutId}` : `order:${row._id}`;
      if (!groups.has(key)) groups.set(key, []);
      groups.get(key).push({ ...row });
    }
    return [...groups].map(([_id, rows]) => ({ _id, orders: rows }));
  });
  mock.method(Order, 'findOne', async (filter) => {
    const found = pick(orders, filter)[0];
    return found ? { ...found } : null;
  });
  mock.method(Order, 'findOneAndUpdate', async (filter, update) => {
    const found = pick(orders, filter)[0];
    if (!found) return null;
    apply(found, update);
    return { ...found };
  });
  mock.method(Order, 'updateMany', async (filter, update) => {
    const found = pick(orders, filter);
    for (const row of found) apply(row, update);
    return { matchedCount: found.length, modifiedCount: found.length };
  });
  mock.method(Order, 'updateOne', async (filter, update) => {
    const found = pick(orders, filter)[0];
    if (found) apply(found, update);
    return { matchedCount: found ? 1 : 0, modifiedCount: found ? 1 : 0 };
  });
  mock.method(Order, 'deleteOne', async (filter) => {
    const index = orders.findIndex((row) => matches(row, filter));
    if (index >= 0) orders.splice(index, 1);
    return { deletedCount: index >= 0 ? 1 : 0 };
  });
  const updater = (rows) => async (filter, update) => {
    const found = pick(rows, filter)[0];
    if (found) apply(found, update);
    return { matchedCount: found ? 1 : 0 };
  };
  mock.method(Listing, 'updateOne', updater(listings));
  const without = (ids, removed) => ids.filter((id) => !removed.some((other) => same(other, id)));
  mock.method(Listing, 'find', async ({ _id }) => without(_id.$in, gone)
    .map((id) => listings.find((row) => same(row._id, id)) ?? { _id: id, status: 'active' }));
  // Each stall's owner has the stall's own ID here.
  mock.method(Vendor, 'find', async ({ _id }) => without(_id.$in, gone).map((id) => ({ _id: id, user: id })));
  mock.method(User, 'find', async ({ _id, status }) => _id.$in
    .filter((id) => status === 'suspended' && suspendedStalls.some((other) => same(other, id))).map((id) => ({ _id: id })));
  mock.method(SalesRecord, 'updateOne', updater(records));
  mock.method(Cart, 'updateOne', async (filter, update) => {
    const cart = carts.find((row) => same(row.customer, filter.customer));
    const gone = (update.$pull?.items?.listing?.$in ?? []).map(String);
    if (cart) cart.items = cart.items.filter((item) => !gone.includes(String(item.listing)));
    return { matchedCount: cart ? 1 : 0 };
  });
  return { orders, listings, records, carts };
}

// A fake Stripe client. `state.status` is what the PaymentIntent reports; set it to 'succeeded'
// to play a customer who paid.
function fakeStripe({
  status = 'requires_payment_method', refundStatus = 'succeeded', failCreate = false, failRefund = false, failCustomer = false,
} = {}) {
  const calls = { create: [], retrieve: [], cancel: [], refunds: [], customers: [], keys: [], savedCustomer: [] };
  // Saving the new Stripe customer ID on the user.
  mock.method(User, 'updateOne', async (filter, update) => {
    calls.savedCustomer.push({ filter, update });
    return { matchedCount: 1 };
  });
  let made = 0;
  const state = { status, refundStatus, cards: {} };
  const stripe = {
    state,
    calls,
    paymentIntents: {
      async create(params, options) {
        calls.create.push({ params, options });
        if (failCreate) throw new Error('Stripe is down');
        made += 1;
        return { id: `pi_test${made}`, client_secret: `pi_test${made}_secret_abc`, status: state.status, amount: params.amount };
      },
      async retrieve(id) {
        calls.retrieve.push(id);
        // `state.paymentMethod`: the card it was paid with, a key of `state.cards`.
        return { id, client_secret: `${id}_secret_abc`, status: state.status, payment_method: state.paymentMethod ?? null };
      },
      async cancel(id) {
        calls.cancel.push(id);
        if (state.status === 'succeeded') throw new Error('This PaymentIntent has already succeeded.');
        state.status = 'canceled';
        // `state.lastError`: a card was refused in the sheet before it was closed.
        return { id, status: 'canceled', last_payment_error: state.lastError ?? null };
      },
    },
    customers: {
      async create(params, options) {
        calls.customers.push({ params, options });
        if (failCustomer) throw new Error('Stripe is down');
        return { id: `cus_test${calls.customers.length}` };
      },
      async listPaymentMethods(customerId) {
        calls.listed = [...(calls.listed ?? []), customerId];
        return {
          data: Object.entries(state.cards)
            .filter(([, owner]) => owner === customerId)
            .map(([id]) => ({ id, customer: customerId, card: { brand: 'visa', last4: '4242', exp_month: 12, exp_year: 2034 } })),
        };
      },
    },
    // Saved cards: `state.cards` maps a card ID to the customer it belongs to.
    paymentMethods: {
      async retrieve(id) {
        calls.cardRetrieve = [...(calls.cardRetrieve ?? []), id];
        if (!(id in state.cards)) {
          const err = new Error('No such PaymentMethod');
          err.statusCode = 404;
          throw err;
        }
        return { id, customer: state.cards[id], card: { brand: 'visa', last4: '4242', exp_month: 12, exp_year: 2034 } };
      },
      async detach(id) {
        calls.detach = [...(calls.detach ?? []), id];
        delete state.cards[id];
        return { id, customer: null };
      },
    },
    setupIntents: {
      async create(params) {
        calls.setups = [...(calls.setups ?? []), params];
        return { id: 'seti_test1', client_secret: 'seti_test1_secret_abc' };
      },
    },
    ephemeralKeys: {
      async create(params, options) {
        calls.keys.push({ params, options });
        return { secret: `ek_test_${params.customer}` };
      },
    },
    refunds: {
      async create(params, options) {
        calls.refunds.push({ params, options });
        if (failRefund) throw new Error('Stripe is down');
        return { id: `re_test${calls.refunds.length}`, status: state.refundStatus, metadata: params.metadata };
      },
    },
    webhooks: {
      constructEvent(rawBody, signature, secret) {
        if (signature !== 'good-signature' || secret !== process.env.STRIPE_WEBHOOK_SECRET) {
          throw new Error('No signatures found matching the expected signature for payload.');
        }
        return JSON.parse(Buffer.isBuffer(rawBody) ? rawBody.toString('utf8') : String(rawBody));
      },
    },
  };
  payments.setClient(stripe);
  return stripe;
}

function noStripe() {
  payments.setClient(null);
}

module.exports = { fakeStore, fakeStripe, noStripe, matches };
