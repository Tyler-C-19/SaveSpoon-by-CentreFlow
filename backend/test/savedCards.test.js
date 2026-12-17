// Saved cards in the customer's My Profile. Stripe and the user lookup are
// faked; nothing reaches Stripe or the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, afterEach, mock } = require('node:test');
const assert = require('node:assert/strict');

const User = require('../src/models/User');
const payments = require('../src/services/paymentService');
const { signToken } = require('../src/services/tokenService');
const { call } = require('./testServer');
const { fakeStripe, noStripe } = require('./paymentFakes');

beforeEach(() => {
  mock.restoreAll();
  noStripe();
});
afterEach(() => noStripe());

const makeUser = (role, stripeCustomerId) => {
  const user = new User({ name: 'Test', email: `${role}@example.com`, role, emailVerified: true });
  if (stripeCustomerId) user.stripeCustomerId = stripeCustomerId;
  return user;
};

// The signed-in user, also returned by the service's own lookup of the Stripe customer.
function signedInAs(user) {
  mock.method(User, 'findById', () => Promise.resolve(user));
  return signToken(user.id);
}

test('the list shows only the signed-in customer\'s own cards, and none before their first card', async () => {
  const stripe = fakeStripe();
  stripe.state.cards = { pm_mine: 'cus_me', pm_theirs: 'cus_other' };

  let token = signedInAs(makeUser('customer', 'cus_me'));
  const mine = await call('/api/payments/cards', { token });
  assert.equal(mine.status, 200);
  assert.deepEqual(mine.body.cards, [{ id: 'pm_mine', brand: 'visa', last4: '4242', expMonth: 12, expYear: 2034 }]);

  mock.restoreAll();
  token = signedInAs(makeUser('customer'));
  const none = await call('/api/payments/cards', { token });
  assert.deepEqual(none.body.cards, []);
  assert.deepEqual(stripe.calls.listed, ['cus_me']);
});

test('adding a card starts a SetupIntent for the customer, making their Stripe customer if needed', async () => {
  const stripe = fakeStripe();
  const user = makeUser('customer');
  const token = signedInAs(user);

  const res = await call('/api/payments/cards/setup', { method: 'POST', token, body: {} });

  assert.equal(res.status, 201);
  assert.deepEqual(res.body.setup, {
    setupIntentId: 'seti_test1',
    clientSecret: 'seti_test1_secret_abc',
    customerId: 'cus_test1',
    ephemeralKey: 'ek_test_cus_test1',
  });
  const [params] = stripe.calls.setups;
  assert.equal(params.customer, 'cus_test1');
  assert.deepEqual(params.automatic_payment_methods, { enabled: true, allow_redirects: 'never' });
  // Only the user ID goes to Stripe.
  assert.deepEqual(stripe.calls.customers[0].params, { metadata: { userId: String(user._id) } });
});

test('a customer can remove their own card but not anyone else\'s', async () => {
  const stripe = fakeStripe();
  stripe.state.cards = { pm_mine: 'cus_me', pm_theirs: 'cus_other' };
  const token = signedInAs(makeUser('customer', 'cus_me'));

  const theirs = await call('/api/payments/cards/pm_theirs', { method: 'DELETE', token });
  assert.equal(theirs.status, 404);
  const unknown = await call('/api/payments/cards/pm_nope', { method: 'DELETE', token });
  assert.equal(unknown.status, 404);
  const bad = await call('/api/payments/cards/not-a-card', { method: 'DELETE', token });
  assert.equal(bad.status, 404);
  assert.deepEqual(stripe.calls.detach ?? [], []);

  const mine = await call('/api/payments/cards/pm_mine', { method: 'DELETE', token });
  assert.equal(mine.status, 200);
  assert.deepEqual(stripe.calls.detach, ['pm_mine']);
  assert.deepEqual(Object.keys(stripe.state.cards), ['pm_theirs']);
});

test('saved cards are for customers only, and need card payments switched on', async () => {
  fakeStripe();
  assert.equal((await call('/api/payments/cards')).status, 401);
  const vendorToken = signedInAs(makeUser('vendor', 'cus_v'));
  assert.equal((await call('/api/payments/cards', { token: vendorToken })).status, 403);
  assert.equal((await call('/api/payments/cards/setup', { method: 'POST', token: vendorToken, body: {} })).status, 403);
  assert.equal((await call('/api/payments/cards/pm_x', { method: 'DELETE', token: vendorToken })).status, 403);

  mock.restoreAll();
  noStripe();
  const saved = process.env.STRIPE_SECRET_KEY;
  delete process.env.STRIPE_SECRET_KEY;
  try {
    const token = signedInAs(makeUser('customer', 'cus_me'));
    assert.equal((await call('/api/payments/cards', { token })).status, 503);
  } finally {
    if (saved !== undefined) process.env.STRIPE_SECRET_KEY = saved;
  }
});

test('a Stripe outage while listing answers with a short error, not a crash', async () => {
  const stripe = fakeStripe();
  stripe.customers.listPaymentMethods = async () => {
    throw new Error('Stripe is down');
  };
  mock.method(console, 'error', () => {});
  const token = signedInAs(makeUser('customer', 'cus_me'));
  const res = await call('/api/payments/cards', { token });
  assert.equal(res.status, 502);
  assert.match(res.body.error, /saved cards/);
});
