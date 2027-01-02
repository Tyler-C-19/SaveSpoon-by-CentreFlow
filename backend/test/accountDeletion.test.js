// These tests replace database and Cloudinary calls with mocks and never connect to the shared database.
const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const bcrypt = require('bcrypt');

const { query, call } = require('./testServer');
const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const Listing = require('../src/models/Listing');
const Order = require('../src/models/Order');
const Cart = require('../src/models/Cart');
const Favourite = require('../src/models/Favourite');
const Notification = require('../src/models/Notification');
const AdminAction = require('../src/models/AdminAction');
const photoService = require('../src/services/photoService');
const accountService = require('../src/services/accountService');
const payments = require('../src/services/paymentService');
const { signToken } = require('../src/services/tokenService');
const Report = require('../src/models/Report');
const ReportSummary = require('../src/models/ReportSummary');

const PASSWORD = 'secret123';
const HASH = bcrypt.hashSync(PASSWORD, 4);
const VENDOR = { _id: 'vendor-1', stallName: 'Warung Test' };

let deleted;
let counts;

function signedInAs(user) {
  mock.method(User, 'findById', () => query(user));
  return signToken(user.id);
}

const makeUser = (role, extra = {}) =>
  new User({ name: 'Test', email: `${role}@example.com`, role, emailVerified: true, passwordHash: HASH, ...extra });

beforeEach(() => {
  mock.restoreAll();
  payments.setClient(null);
  deleted = [];
  counts = { listings: 3, activeListings: 0, activeOrders: 0 };
  mock.method(Vendor, 'findOne', async () => VENDOR);
  mock.method(Listing, 'countDocuments', async (filter) => (filter.status ? counts.activeListings : counts.listings));
  mock.method(Order, 'countDocuments', async () => counts.activeOrders);
  mock.method(Listing, 'distinct', async () => []);
  mock.method(Listing, 'deleteMany', async (filter) => deleted.push(['listings', filter]));
  mock.method(AdminAction, 'updateMany', async (filter, update) => deleted.push(['history', filter, update]));
  mock.method(Vendor, 'deleteOne', async (filter) => deleted.push(['vendor', filter]));
  mock.method(Cart, 'deleteOne', async (filter) => deleted.push(['cart', filter]));
  mock.method(Favourite, 'deleteMany', async (filter) => deleted.push(['favourites', filter]));
  mock.method(Notification, 'deleteMany', async (filter) => deleted.push(['notifications', filter]));
  mock.method(User, 'deleteOne', async (filter) => deleted.push(['user', filter]));
  mock.method(photoService, 'remove', async (id) => deleted.push(['photo', id]));
  mock.method(User.prototype, 'save', async function save() { return this; });
  mock.method(console, 'error', () => {});
  mock.method(Report, 'updateMany', async () => ({}));
  mock.method(ReportSummary, 'deleteMany', async () => ({}));
});

test('a vendor deletion removes listings, profile, photo and user, and leaves orders', async () => {
  const user = makeUser('vendor', { photoId: 'photo-1' });
  const token = signedInAs(user);
  const orderDelete = mock.method(Order, 'deleteMany', async () => ({}));
  Listing.distinct.mock.mockImplementation(async (field) => (field === '_id' ? ['listing-1'] : []));

  const res = await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } });

  assert.equal(res.status, 200);
  // The history keeps the stall name, marked as deleted, and loses the details it changed.
  const deletedAt = deleted[2][2].$set.vendorDeletedAt;
  assert.ok(deletedAt instanceof Date);
  assert.deepEqual(deleted, [
    ['favourites', { listing: { $in: ['listing-1'] } }],
    ['listings', { vendor: 'vendor-1' }],
    ['history', { vendor: 'vendor-1' }, { $set: { vendorDeletedAt: deletedAt }, $unset: { changes: 1 } }],
    ['vendor', { _id: 'vendor-1' }],
    ['cart', { customer: user._id }],
    ['favourites', { customer: user._id }],
    ['notifications', { user: user._id }],
    ['history', { user: user._id }, { $set: { userDeletedAt: deleted[7][2].$set.userDeletedAt } }],
    ['user', { _id: user._id }],
    ['photo', 'photo-1'],
  ]);
  assert.ok(deleted[7][2].$set.userDeletedAt instanceof Date);
  assert.equal(orderDelete.mock.callCount(), 0);
});

test("a vendor deletion also deletes their listings' photos, but not sample photos", async () => {
  const token = signedInAs(makeUser('vendor'));
  Listing.distinct.mock.mockImplementation(async () => ['savespoon/listing-photos/a', 'savespoon/listing-photos/seed/kuih', null]);

  const res = await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } });

  assert.equal(res.status, 200);
  assert.deepEqual(deleted.filter(([what]) => what === 'photo'), [['photo', 'savespoon/listing-photos/a']]);
});

test('a customer deletion removes the cart, Favourites, notifications and user only, and marks their admin history', async () => {
  const user = makeUser('customer');
  const token = signedInAs(user);
  const vendorLookup = Vendor.findOne;
  vendorLookup.mock.mockImplementation(async () => null);

  const res = await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } });

  assert.equal(res.status, 200);
  assert.deepEqual(deleted, [
    ['cart', { customer: user._id }],
    ['favourites', { customer: user._id }],
    ['notifications', { user: user._id }],
    ['history', { user: user._id }, { $set: { userDeletedAt: deleted[3][2].$set.userDeletedAt } }],
    ['user', { _id: user._id }],
  ]);
  assert.equal(vendorLookup.mock.callCount(), 0);
});

// Deleting the Stripe customer also removes the saved cards kept at Stripe.
function fakeStripeCustomers(del = async (id) => ({ id, deleted: true })) {
  const removed = [];
  payments.setClient({
    customers: {
      del: async (id) => {
        removed.push(id);
        return del(id);
      },
    },
  });
  return removed;
}

test("a deletion also deletes the user's Stripe customer, after the user", async () => {
  const user = makeUser('customer', { stripeCustomerId: 'cus_test1' });
  const token = signedInAs(user);
  Vendor.findOne.mock.mockImplementation(async () => null);
  const removed = fakeStripeCustomers(async (id) => {
    deleted.push(['stripe customer', id]);
    return { id, deleted: true };
  });

  const res = await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } });

  assert.equal(res.status, 200);
  assert.deepEqual(removed, ['cus_test1']);
  assert.deepEqual(deleted.slice(-2), [['user', { _id: user._id }], ['stripe customer', 'cus_test1']]);
});

test('the Stripe customer ID is read for the deletion, since it is hidden by default', async () => {
  const user = makeUser('customer');
  const token = signedInAs(user);
  Vendor.findOne.mock.mockImplementation(async () => null);
  const selected = [];
  User.findById.mock.mockImplementation(() => {
    const found = query(user);
    found.select = (fields) => {
      selected.push(fields);
      return found;
    };
    return found;
  });

  const res = await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } });

  assert.equal(res.status, 200);
  assert.ok(selected.some((fields) => /\+stripeCustomerId/.test(fields)));
});

test('a Stripe error or a missing customer never blocks the deletion', async () => {
  for (const failure of [Object.assign(new Error('Stripe is down'), { statusCode: 500 }),
    Object.assign(new Error('No such customer'), { statusCode: 404, code: 'resource_missing' })]) {
    deleted = [];
    const user = makeUser('customer', { stripeCustomerId: 'cus_gone' });
    const token = signedInAs(user);
    Vendor.findOne.mock.mockImplementation(async () => null);
    fakeStripeCustomers(async () => { throw failure; });

    const res = await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } });

    assert.equal(res.status, 200);
    assert.deepEqual(deleted.at(-1), ['user', { _id: user._id }]);
  }
});

test('with card payments off, or no Stripe customer, the deletion still goes through', async () => {
  const saved = process.env.STRIPE_SECRET_KEY;
  delete process.env.STRIPE_SECRET_KEY;
  try {
    const user = makeUser('customer', { stripeCustomerId: 'cus_test1' });
    let token = signedInAs(user);
    Vendor.findOne.mock.mockImplementation(async () => null);
    assert.equal((await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } })).status, 200);

    const removed = fakeStripeCustomers();
    token = signedInAs(makeUser('customer'));
    assert.equal((await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } })).status, 200);
    assert.deepEqual(removed, []);
  } finally {
    if (saved !== undefined) process.env.STRIPE_SECRET_KEY = saved;
  }
});

test('a blocked deletion keeps the Stripe customer', async () => {
  const token = signedInAs(makeUser('customer', { stripeCustomerId: 'cus_test1' }));
  counts.activeOrders = 1;
  const removed = fakeStripeCustomers();

  const res = await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } });

  assert.equal(res.status, 409);
  assert.deepEqual(removed, []);
});

test('a wrong password deletes nothing', async () => {
  const token = signedInAs(makeUser('customer'));

  const res = await call('/api/users/me', { method: 'DELETE', token, body: { password: 'wrongpass1' } });

  assert.equal(res.status, 400);
  assert.equal(res.body.code, 'WRONG_PASSWORD');
  assert.match(res.body.error, /2 tries left/);
  assert.deepEqual(deleted, []);
});

test('three wrong passwords lock deletion for 15 minutes, even with the right one', async () => {
  const user = makeUser('customer');
  const token = signedInAs(user);

  for (const left of ['2 tries left', '1 try left']) {
    const res = await call('/api/users/me', { method: 'DELETE', token, body: { password: 'wrongpass1' } });
    assert.match(res.body.error, new RegExp(left));
  }
  const third = await call('/api/users/me', { method: 'DELETE', token, body: { password: 'wrongpass1' } });
  assert.equal(third.status, 429);
  assert.equal(third.body.code, 'TOO_MANY_TRIES');
  assert.match(third.body.error, /15 minutes/);

  const right = await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } });
  assert.equal(right.status, 429);
  assert.deepEqual(deleted, []);
});

test('a Google-only account confirms by typing DELETE', async () => {
  const token = signedInAs(makeUser('customer', { passwordHash: undefined, googleId: 'g-1' }));

  assert.equal((await call('/api/users/me', { method: 'DELETE', token, body: { confirm: 'delete' } })).status, 400);
  assert.deepEqual(deleted, []);

  const res = await call('/api/users/me', { method: 'DELETE', token, body: { confirm: 'DELETE' } });
  assert.equal(res.status, 200);
});

test('a vendor with active listings cannot delete', async () => {
  const token = signedInAs(makeUser('vendor'));
  counts.activeListings = 2;

  const res = await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } });

  assert.equal(res.status, 409);
  assert.equal(res.body.code, 'ACCOUNT_DELETE_BLOCKED');
  assert.match(res.body.error, /2 active listings/);
  assert.deepEqual(deleted, []);
});

test('a vendor with active orders cannot delete', async () => {
  const token = signedInAs(makeUser('vendor'));
  counts.activeOrders = 1;

  const res = await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } });

  assert.equal(res.status, 409);
  assert.match(res.body.error, /1 active order\b/);
  assert.deepEqual(deleted, []);
});

test('a customer with active orders cannot delete', async () => {
  const user = makeUser('customer');
  const token = signedInAs(user);
  counts.activeOrders = 2;
  const orderCount = Order.countDocuments;

  const res = await call('/api/users/me', { method: 'DELETE', token, body: { password: PASSWORD } });

  assert.equal(res.status, 409);
  assert.equal(orderCount.mock.calls[0].arguments[0].customer, user._id);
  assert.deepEqual(deleted, []);
});

test('the summary gives the counts for the warning popups', async () => {
  const token = signedInAs(makeUser('vendor'));
  counts.activeListings = 1;

  const res = await call('/api/users/me/summary', { token });

  assert.deepEqual(res.body, { listingCount: 3, activeListingCount: 1, activeOrderCount: 0 });
});

test('active orders are being paid for, pending or confirmed, with pickup still open', () => {
  const now = new Date('2026-11-08T10:00:00Z');
  assert.deepEqual(accountService.activeOrderFilter({ vendor: 'v1' }, now), {
    vendor: 'v1', status: { $in: ['awaiting_payment', 'pending', 'confirmed'] }, pickupEnd: { $gt: now },
  });
});

test('active listings are listed, in stock, still open for pickup and not from a suspended stall', () => {
  const now = new Date('2026-11-08T10:00:00Z');
  assert.deepEqual(accountService.activeListingFilter('v1', now), {
    vendor: 'v1', status: 'active', quantityAvailable: { $gt: 0 }, pickupEnd: { $gt: now }, vendorSuspended: { $ne: true },
  });
});

test('a deleted account can no longer use its token', async () => {
  const token = signToken('5f0000000000000000000001');
  mock.method(User, 'findById', () => query(null));
  assert.equal((await call('/api/users/me', { token })).status, 401);
});
