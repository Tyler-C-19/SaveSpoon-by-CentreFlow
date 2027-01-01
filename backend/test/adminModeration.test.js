// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const Listing = require('../src/models/Listing');
const Order = require('../src/models/Order');
const AdminAction = require('../src/models/AdminAction');
const Notification = require('../src/models/Notification');
const notificationService = require('../src/services/notificationService');
const emailService = require('../src/services/emailService');
const pushService = require('../src/services/pushService');
const moderation = require('../src/services/moderationService');
const vendorOrderService = require('../src/services/vendorOrderService');
const paymentService = require('../src/services/paymentService');
const { signToken } = require('../src/services/tokenService');
const { call } = require('./testServer');

beforeEach(() => mock.restoreAll());

const ADMIN = new User({ name: 'Admin One', email: 'admin@example.com', role: 'admin', emailVerified: true });
const TARGET_ID = new mongoose.Types.ObjectId();
const STALL_ID = new mongoose.Types.ObjectId();
const LISTING_ID = new mongoose.Types.ObjectId();
const NOW = new Date('2026-12-14T04:00:00Z');

// A lean-style chain: .select().lean(), .sort().skip().limit().lean() and friends all end in `value`.
function chain(value) {
  const result = Promise.resolve(value);
  for (const name of ['select', 'sort', 'skip', 'limit', 'populate']) result[name] = () => result;
  result.lean = async () => value;
  return result;
}

function signedInAs(user, target = null) {
  mock.method(User, 'findById', (id) => chain(String(id) === user.id ? user : target?.(id) ?? null));
  return signToken(user.id);
}

function customer(fields = {}) {
  return new User({ _id: TARGET_ID, name: 'Siti', email: 'siti@example.com', role: 'customer', emailVerified: true, ...fields });
}

function quietSideEffects() {
  const emails = [];
  mock.method(emailService, 'sendAccountSuspendedEmail', async (...args) => emails.push(['suspended', ...args]));
  mock.method(emailService, 'sendAccountRestoredEmail', async (...args) => emails.push(['restored', ...args]));
  const pushes = [];
  mock.method(pushService, 'sendToTokens', async (tokens, message) => { pushes.push([tokens, message]); return []; });
  const sent = [];
  mock.method(notificationService, 'inBackground', (task) => task());
  mock.method(notificationService, 'listingsChanged', async () => {});
  mock.method(notificationService, 'deliver', async (entries) => { sent.push(...entries); return entries; });
  const actions = [];
  mock.method(AdminAction, 'create', async (entry) => { actions.push(entry); return entry; });
  mock.method(AdminAction, 'find', () => chain([]));
  return { emails, sent, actions, pushes };
}

const ROUTES = [
  ['GET', '/api/admin/users'], ['GET', `/api/admin/users/${TARGET_ID}`],
  ['POST', `/api/admin/users/${TARGET_ID}/suspend`], ['POST', `/api/admin/users/${TARGET_ID}/unsuspend`],
  ['GET', '/api/admin/listings'], ['GET', `/api/admin/listings/${LISTING_ID}`],
  ['POST', `/api/admin/listings/${LISTING_ID}/remove`], ['POST', `/api/admin/listings/${LISTING_ID}/restore`],
];

test('user and listing moderation routes need an admin token', async () => {
  for (const [method, url] of ROUTES) {
    assert.equal((await call(url, { method })).status, 401);
    for (const role of ['customer', 'vendor']) {
      const token = signedInAs(new User({ name: 'Someone', email: `${role}@example.com`, role, emailVerified: true }));
      assert.equal((await call(url, { method, token })).status, 403);
      mock.restoreAll();
    }
  }
});

test('the user list filters by role and status, searches names, emails, phones and stall names, and pages by 30', async () => {
  const token = signedInAs(ADMIN);
  const people = Array.from({ length: 31 }, (_, index) => ({
    _id: new mongoose.Types.ObjectId(), name: `Person ${index}`, email: `p${index}@example.com`, role: index === 0 ? 'vendor' : 'customer',
    createdAt: new Date('2026-12-01'), passwordHash: 'hash',
  }));
  const find = mock.method(User, 'find', () => chain(people));
  const count = mock.method(User, 'countDocuments', async () => 45);
  const owner = new mongoose.Types.ObjectId();
  mock.method(Vendor, 'find', (filter) => chain(filter.stallName
    ? [{ _id: STALL_ID, user: owner }]
    : [{ user: people[0]._id, stallName: 'Warung Siti' }]));

  const res = await call('/api/admin/users?role=customer&status=suspended&q=si(t', { token });
  assert.equal(res.status, 200);
  assert.equal(res.body.users.length, 30);
  assert.equal(res.body.hasMore, true);
  assert.equal(res.body.total, 45);
  assert.equal(res.body.users[0].stallName, 'Warung Siti');
  assert.equal(res.body.users[0].passwordHash, undefined);
  assert.equal(res.body.users[1].status, 'active');

  const [match] = find.mock.calls[0].arguments;
  assert.equal(match.role, 'customer');
  assert.deepEqual(match.status, { $in: ['suspended', 'suspension_scheduled'] });
  assert.equal(match.$or[0].name.source, 'si\\(t');
  assert.deepEqual(match.$or[3], { _id: { $in: [owner] } });
  assert.deepEqual(count.mock.calls[0].arguments[0], match);

  await call('/api/admin/users?status=active', { token });
  assert.deepEqual(find.mock.calls[1].arguments[0], { status: { $nin: ['suspended', 'suspension_scheduled'] } });

  for (const bad of ['role=admin', 'status=gone', 'page=0', `q=${'x'.repeat(51)}`]) {
    assert.equal((await call(`/api/admin/users?${bad}`, { token })).status, 400, bad);
  }
});

test('user details show sign-in methods, counts and history, never secrets', async () => {
  const target = { ...customer({ googleId: 'g-1' }).toObject(), passwordHash: 'hash', createdAt: new Date('2026-11-01') };
  const token = signedInAs(ADMIN, () => target);
  mock.method(User, 'find', () => chain([]));
  const counted = mock.method(Order, 'countDocuments', async (filter) => ({ completed: 4, cancelled: 1 }[filter.status] ?? 6));
  mock.method(Order, 'findOne', () => chain({ pickupEnd: new Date('2026-12-14T07:30:00Z') }));
  quietSideEffects();

  const res = await call(`/api/admin/users/${TARGET_ID}`, { token });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body.user.signIn, ['password', 'google']);
  assert.equal(res.body.user.passwordHash, undefined);
  assert.equal(res.body.user.googleId, undefined);
  assert.equal(res.body.stall, null);
  assert.deepEqual(res.body.counts, {
    orders: 6, ordersCompleted: 4, ordersCancelled: 1, activeOrders: 6, lastPickupEnd: '2026-12-14T07:30:00.000Z', listings: 0, listingsOnSale: 0,
  });
  const filters = counted.mock.calls.map((made) => made.arguments[0]);
  assert.deepEqual(filters[0].paymentStatus, { $ne: 'payment_failed' }, 'a failed payment is not an order placed');
  assert.equal(filters[0].status, undefined);
  assert.deepEqual(filters.find((filter) => filter.status === 'cancelled').paymentStatus, { $ne: 'payment_failed' });
  assert.deepEqual(res.body.reasons.map(([code]) => code), ['no_shows', 'payment_abuse', 'abuse', 'fake_account', 'other']);

  assert.equal((await call('/api/admin/users/not-an-id', { token })).status, 404);
});

function mockSuspension(target, { activeOrders = 0 } = {}) {
  let current = target;
  const orders = { active: activeOrders };
  const token = signedInAs(ADMIN, () => current);
  const update = mock.method(User, 'findOneAndUpdate', async (filter, change, options) => {
    const before = current;
    current = { ...current.toObject?.() ?? current, ...change.$set };
    for (const key of Object.keys(change.$unset ?? {})) delete current[key];
    current = new User(current);
    return options?.returnDocument === 'before' ? before : current;
  });
  mock.method(User, 'find', () => chain([ADMIN]));
  mock.method(Order, 'countDocuments', async (filter) => (filter.status ? orders.active : 0));
  mock.method(Order, 'findOne', () => chain({ pickupEnd: new Date('2026-12-14T07:30:00Z') }));
  mock.method(Listing, 'countDocuments', async () => 2);
  const listings = mock.method(Listing, 'updateMany', async () => ({}));
  return { token, update, listings, orders, current: () => current, ...quietSideEffects() };
}

test('suspending needs a reason, and "Other" needs a note', async () => {
  const { token, update } = mockSuspension(customer());
  for (const [body, error] of [
    [{}, 'Choose a reason.'],
    [{ reason: 'verify' }, 'Choose a reason.'],
    [{ reason: 'other' }, 'Write the reason.'],
    [{ reason: 'other', note: 'x'.repeat(201) }, 'Keep the reason to 200 characters.'],
  ]) {
    const res = await call(`/api/admin/users/${TARGET_ID}/suspend`, { method: 'POST', token, body });
    assert.equal(res.status, 400);
    assert.equal(res.body.error, error);
  }
  assert.equal(update.mock.callCount(), 0);
});

test('a customer cannot be suspended for a vendor reason, nor a vendor for a customer one', async () => {
  let { token, update } = mockSuspension(customer());
  let res = await call(`/api/admin/users/${TARGET_ID}/suspend`, { method: 'POST', token, body: { reason: 'unsafe_food' } });
  assert.equal(res.status, 400);
  assert.equal(res.body.error, 'Choose a reason.');
  assert.equal(update.mock.callCount(), 0);
  mock.restoreAll();

  mock.method(Vendor, 'findOne', () => chain({ _id: STALL_ID, stallName: 'Warung Pak Din' }));
  ({ token, update } = mockSuspension(customer({ role: 'vendor' })));
  res = await call(`/api/admin/users/${TARGET_ID}/suspend`, { method: 'POST', token, body: { reason: 'no_shows' } });
  assert.equal(res.status, 400);
  res = await call(`/api/admin/users/${TARGET_ID}/suspend`, { method: 'POST', token, body: { reason: 'unsafe_food' } });
  assert.equal(res.status, 200);
  assert.equal(res.body.user.suspendedReason, 'Unsafe or spoiled food');
  assert.equal(res.body.reasons[0][0], 'unsafe_food');
});

test('suspending a customer records who did it, stops pushes, signs their phones out and emails the reason', async () => {
  const { token, update, listings, actions, emails, pushes } = mockSuspension(customer({ deviceTokens: ['phone-1'] }));

  const res = await call(`/api/admin/users/${TARGET_ID}/suspend`, { method: 'POST', token, body: { reason: 'no_shows' } });
  assert.equal(res.status, 200);
  assert.equal(res.body.user.status, 'suspended');
  assert.equal(res.body.user.suspendedReason, 'Repeated no-shows');

  const [filter, change] = update.mock.calls[0].arguments;
  assert.deepEqual(filter, { _id: TARGET_ID, role: { $ne: 'admin' }, status: { $ne: 'suspended' } });
  assert.equal(change.$set.status, 'suspended');
  assert.equal(change.$set.suspendedReasonCode, 'no_shows');
  assert.equal(String(change.$set.suspendedBy), ADMIN.id);
  assert.deepEqual(change.$unset, { deviceTokens: 1, suspensionScheduledAt: 1 });
  assert.equal(listings.mock.callCount(), 0);
  assert.deepEqual(pushes, [[['phone-1'], { silent: true, data: { type: 'account_suspended' } }]]);

  assert.equal(actions.length, 1);
  assert.equal(actions[0].targetType, 'user');
  assert.equal(actions[0].action, 'suspend');
  assert.equal(actions[0].userName, 'Siti');
  assert.equal(actions[0].adminName, 'Admin One');
  assert.equal(actions[0].vendor, undefined);
  await new Promise((resolve) => setImmediate(resolve));
  assert.deepEqual(emails, [['suspended', 'siti@example.com', 'Siti', 'Repeated no-shows', 'support@savespoon.com']]);
});

test("suspending a vendor hides the stall's listings, and unsuspending brings them back", async () => {
  const vendor = customer({ role: 'vendor', name: 'Pak Din' });
  mock.method(Vendor, 'findOne', () => chain({ _id: STALL_ID, stallName: 'Warung Pak Din', verificationStatus: 'verified' }));
  const { token, listings, actions } = mockSuspension(vendor);

  const res = await call(`/api/admin/users/${TARGET_ID}/suspend`, { method: 'POST', token, body: { reason: 'other', note: 'Sold spoiled food.' } });
  assert.equal(res.status, 200);
  assert.deepEqual(listings.mock.calls[0].arguments, [{ vendor: STALL_ID }, { $set: { vendorSuspended: true } }]);
  assert.equal(actions[0].reason, 'Sold spoiled food.');
  assert.equal(actions[0].stallName, 'Warung Pak Din');

  const back = await call(`/api/admin/users/${TARGET_ID}/unsuspend`, { method: 'POST', token, body: { note: 'Appeal accepted' } });
  assert.equal(back.status, 200);
  assert.equal(back.body.user.status, 'active');
  assert.equal(back.body.user.suspendedReason, null);
  assert.deepEqual(listings.mock.calls[1].arguments, [{ vendor: STALL_ID }, { $unset: { vendorSuspended: 1 } }]);
  assert.equal(actions[1].action, 'unsuspend');
  assert.equal(actions[1].reason, 'Appeal accepted');
});

test('an account with active orders is not suspended yet, and the admin is told when the last pickup ends', async () => {
  const { token, update } = mockSuspension(customer(), { activeOrders: 2 });
  const res = await call(`/api/admin/users/${TARGET_ID}/suspend`, { method: 'POST', token, body: { reason: 'abuse' } });
  assert.equal(res.status, 409);
  assert.equal(res.body.code, 'ACTIVE_ORDERS');
  assert.equal(res.body.activeOrderCount, 2);
  assert.equal(res.body.lastPickupEnd, '2026-12-14T07:30:00.000Z');
  assert.equal(res.body.error, 'This account has 2 active orders. You can suspend it once pickup has ended for all of them.');
  assert.equal(update.mock.callCount(), 0);
});

test('admins cannot be suspended, and suspending twice or unsuspending an active account changes nothing', async () => {
  const other = new User({ _id: TARGET_ID, name: 'Admin Two', email: 'two@example.com', role: 'admin' });
  let { token, update } = mockSuspension(other);
  let res = await call(`/api/admin/users/${TARGET_ID}/suspend`, { method: 'POST', token, body: { reason: 'abuse' } });
  assert.equal(res.status, 403);
  assert.equal(res.body.error, "Admin accounts can't be suspended.");
  assert.equal(update.mock.callCount(), 0);
  mock.restoreAll();

  ({ token, update } = mockSuspension(customer({ status: 'suspended' })));
  res = await call(`/api/admin/users/${TARGET_ID}/suspend`, { method: 'POST', token, body: { reason: 'abuse' } });
  assert.equal(res.status, 409);
  mock.restoreAll();

  ({ token } = mockSuspension(customer()));
  mock.method(User, 'findOneAndUpdate', async () => null);
  res = await call(`/api/admin/users/${TARGET_ID}/unsuspend`, { method: 'POST', token, body: {} });
  assert.equal(res.status, 409);
  assert.equal(res.body.error, "This account isn't suspended.");
});

test('the listing list filters by where listings stand and by stall, and labels each one', async () => {
  const token = signedInAs(ADMIN);
  const later = new Date(Date.now() + 3600000);
  const rows = [
    { _id: new mongoose.Types.ObjectId(), vendor: STALL_ID, title: 'Nasi Lemak', status: 'active', quantityAvailable: 3, pickupEnd: later },
    { _id: new mongoose.Types.ObjectId(), vendor: STALL_ID, title: 'Roti', status: 'removed', removedReason: 'Food safety concern', quantityAvailable: 3, pickupEnd: later },
    { _id: new mongoose.Types.ObjectId(), vendor: STALL_ID, title: 'Kuih', status: 'active', vendorSuspended: true, quantityAvailable: 3, pickupEnd: later },
  ];
  const aggregate = mock.method(Listing, 'aggregate', async () => rows);
  mock.method(Listing, 'countDocuments', async () => 3);
  mock.method(Vendor, 'find', () => chain([{ _id: STALL_ID, stallName: 'Warung Pak Din', user: TARGET_ID }]));

  const res = await call(`/api/admin/listings?status=all&stall=${STALL_ID}`, { token });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body.listings.map((row) => row.state), ['on_sale', 'removed', 'stall_suspended']);
  assert.equal(res.body.listings[1].removedReason, 'Food safety concern');
  assert.equal(res.body.listings[0].stallName, 'Warung Pak Din');
  assert.equal(res.body.listings[0].ownerId, String(TARGET_ID));
  assert.deepEqual(aggregate.mock.calls[0].arguments[0][0].$match, { vendor: STALL_ID });

  await call('/api/admin/listings?status=removed&q=nasi', { token });
  const removedMatch = aggregate.mock.calls[1].arguments[0][0].$match;
  assert.equal(removedMatch.status, 'removed');
  assert.equal(removedMatch.$and[0].$or[0].title.source, 'nasi');

  await call('/api/admin/listings?status=off_sale', { token });
  const offMatch = aggregate.mock.calls[2].arguments[0][0].$match;
  assert.deepEqual(offMatch.status, { $ne: 'removed' });
  assert.deepEqual(offMatch.vendorSuspended, { $ne: true });
  assert.equal(offMatch.$nor[0].status, 'active');

  assert.equal((await call('/api/admin/listings?status=paused', { token })).status, 400);
  assert.equal((await call('/api/admin/listings?stall=nope', { token })).status, 400);
});

test('each listing gets one word for where it stands', () => {
  const later = new Date(NOW.getTime() + 3600000);
  const state = (fields) => moderation.listingState({ status: 'active', quantityAvailable: 2, pickupEnd: later, ...fields }, NOW);
  assert.equal(state({}), 'on_sale');
  assert.equal(state({ status: 'removed' }), 'removed');
  assert.equal(state({ vendorSuspended: true }), 'stall_suspended');
  assert.equal(state({ pickupEnd: NOW }), 'pickup_ended');
  assert.equal(state({ status: 'paused' }), 'turned_off');
  assert.equal(state({ quantityAvailable: 0 }), 'sold_out');
  assert.equal(state({ status: 'cancelled' }), 'cancelled');
});

function mockListing(fields = {}) {
  let current = new Listing({
    _id: LISTING_ID, vendor: STALL_ID, title: 'Nasi Lemak', category: 'Rice', isHalal: true, originalPrice: 8, discountedPrice: 5,
    quantityAvailable: 4, pickupStart: new Date(), pickupEnd: new Date(Date.now() + 3600000), status: 'paused',
    location: { type: 'Point', coordinates: [103.6, 1.5] }, ...fields,
  });
  const token = signedInAs(ADMIN);
  mock.method(User, 'find', () => chain([ADMIN]));
  mock.method(Listing, 'findById', (id) => {
    const result = Promise.resolve(current);
    result.lean = async () => current.toObject();
    return result;
  });
  const update = mock.method(Listing, 'findOneAndUpdate', async (filter, change) => {
    if (filter.status !== current.status) return null;
    current = new Listing({ ...current.toObject(), ...change.$set });
    for (const key of Object.keys(change.$unset ?? {})) current.set(key, undefined);
    return current;
  });
  mock.method(Vendor, 'findById', () => chain({ _id: STALL_ID, stallName: 'Warung Pak Din', user: TARGET_ID }));
  mock.method(Order, 'countDocuments', async () => 1);
  const cancelled = { orders: [] };
  const cancel = mock.method(vendorOrderService, 'cancelForRemovedListing', async () => cancelled.orders);
  const stop = mock.method(paymentService, 'stopUnpaidFor', async () => {});
  return { token, update, cancel, stop, cancelled, current: () => current, ...quietSideEffects() };
}

test('removing a listing keeps its status to restore, logs it and tells the vendor why', async () => {
  const { token, update, actions, sent, cancel, stop, cancelled } = mockListing();
  cancelled.orders = [{ _id: 'o1' }, { _id: 'o2' }];

  const res = await call(`/api/admin/listings/${LISTING_ID}/remove`, { method: 'POST', token, body: { reason: 'food_safety' } });
  assert.equal(res.status, 200);
  assert.equal(res.body.listing.state, 'removed');
  assert.equal(res.body.listing.removedReason, 'Food safety concern');
  assert.equal(res.body.listing.removedBy, 'Admin One');
  assert.equal(res.body.activeOrders, 1);

  const [filter, change] = update.mock.calls[0].arguments;
  assert.deepEqual(filter, { _id: LISTING_ID, status: 'paused' });
  assert.equal(change.$set.removedFrom, 'paused');
  assert.equal(change.$set.status, 'removed');

  assert.equal(actions[0].targetType, 'listing');
  assert.equal(actions[0].action, 'remove_listing');
  assert.equal(actions[0].listingTitle, 'Nasi Lemak');
  assert.equal(actions[0].stallName, 'Warung Pak Din');
  assert.equal(actions[0].vendor, undefined);
  assert.equal(String(stop.mock.calls[0].arguments[0]), String(LISTING_ID), 'its unpaid checkouts are stopped');
  assert.deepEqual(cancel.mock.calls[0].arguments[0].listingId, LISTING_ID);
  assert.equal(cancel.mock.calls[0].arguments[0].note, 'Food safety concern');
  assert.equal(res.body.cancelledOrders, 2);
  assert.deepEqual(sent, [{
    user: TARGET_ID, type: 'listing_removed', title: 'Listing removed by SaveSpoon',
    body: 'Your listing Nasi Lemak was removed: Food safety concern. 2 active orders for it were cancelled, and the customers were told.',
    listingId: String(LISTING_ID),
  }]);

  const again = await call(`/api/admin/listings/${LISTING_ID}/remove`, { method: 'POST', token, body: { reason: 'food_safety' } });
  assert.equal(again.status, 409);
  assert.equal(again.body.error, 'This listing is already removed.');
});

test('restoring a listing puts back the status it had and tells the vendor', async () => {
  const { token, actions, sent, current } = mockListing({
    status: 'removed', removedFrom: 'active', removedReason: 'Duplicate listing', removedReasonCode: 'duplicate',
  });

  const res = await call(`/api/admin/listings/${LISTING_ID}/restore`, { method: 'POST', token, body: { note: 'Checked again' } });
  assert.equal(res.status, 200);
  assert.equal(current().status, 'active');
  assert.equal(current().removedReason, undefined);
  assert.equal(actions[0].action, 'restore_listing');
  assert.equal(actions[0].reason, 'Checked again');
  assert.equal(sent[0].type, 'listing_restored');
  assert.equal(sent[0].body, 'Nasi Lemak is back on SaveSpoon.');

  const again = await call(`/api/admin/listings/${LISTING_ID}/restore`, { method: 'POST', token, body: {} });
  assert.equal(again.status, 409);
});

test('removing or restoring a listing tells every app to drop or show it at once', async () => {
  const { token } = mockListing();
  const changes = mock.method(notificationService, 'listingsChanged', async () => {});

  await call(`/api/admin/listings/${LISTING_ID}/remove`, { method: 'POST', token, body: { reason: 'duplicate' } });
  await call(`/api/admin/listings/${LISTING_ID}/restore`, { method: 'POST', token, body: {} });

  assert.equal(changes.mock.callCount(), 2);
});

test('a listing removed before its old status was kept comes back turned off', async () => {
  const { token, current } = mockListing({ status: 'removed' });
  const res = await call(`/api/admin/listings/${LISTING_ID}/restore`, { method: 'POST', token, body: {} });
  assert.equal(res.status, 200);
  assert.equal(current().status, 'paused');
});

test('account and listing records need no vendor, but verification records still do', () => {
  const userRecord = new AdminAction({ targetType: 'user', action: 'suspend', user: TARGET_ID, reasonCode: 'abuse' });
  assert.equal(userRecord.validateSync(), undefined);
  const listingRecord = new AdminAction({ targetType: 'listing', action: 'remove_listing', listing: LISTING_ID, reasonCode: 'food_safety' });
  assert.equal(listingRecord.validateSync(), undefined);

  const oldRecord = new AdminAction({ action: 'verify' });
  const errors = oldRecord.validateSync().errors;
  assert.ok(errors.vendor && errors.from && errors.to);
  const verified = new AdminAction({ action: 'verify', vendor: STALL_ID, from: 'waiting', to: 'verified' });
  assert.equal(verified.validateSync(), undefined);
});

test('with active orders, a suspension can wait for them: the stall is hidden now and nothing is emailed yet', async () => {
  const vendor = customer({ role: 'vendor', name: 'Pak Din', deviceTokens: ['phone-1'] });
  mock.method(Vendor, 'findOne', () => chain({ _id: STALL_ID, stallName: 'Warung Pak Din' }));
  const { token, listings, actions, emails, pushes, current, sent } = mockSuspension(vendor, { activeOrders: 2 });

  const res = await call(`/api/admin/users/${TARGET_ID}/suspend`, {
    method: 'POST', token, body: { reason: 'unsafe_food', whenOrdersEnd: true },
  });
  assert.equal(res.status, 200);
  assert.equal(current().status, 'suspension_scheduled');
  assert.equal(current().suspendedReason, 'Unsafe or spoiled food');
  assert.ok(current().suspensionScheduledAt instanceof Date);
  assert.equal(res.body.user.status, 'suspension_scheduled');
  assert.deepEqual(listings.mock.calls[0].arguments, [{ vendor: STALL_ID }, { $set: { vendorSuspended: true } }]);
  assert.equal(actions[0].action, 'schedule_suspension');
  await new Promise((resolve) => setImmediate(resolve));
  assert.deepEqual(emails, []);
  assert.deepEqual(pushes, []);
  assert.deepEqual(sent, [{
    user: TARGET_ID,
    type: 'account_notice',
    title: 'Your account will be suspended',
    body: 'Reason: Unsafe or spoiled food.\n\nSaveSpoon is suspending your account once your current orders are completed. '
      + 'Your listings are hidden for now. Please complete your existing orders as planned.\n\n'
      + 'If you think this is a mistake, email support@savespoon.com to appeal.',
  }]);

  const again = await call(`/api/admin/users/${TARGET_ID}/suspend`, {
    method: 'POST', token, body: { reason: 'unsafe_food', whenOrdersEnd: true },
  });
  assert.equal(again.status, 409);
});

test('a scheduled suspension takes effect once the last active order is over', async () => {
  const scheduled = customer({
    status: 'suspension_scheduled', suspendedReasonCode: 'no_shows', suspendedReason: 'Repeated no-shows',
    suspendedBy: ADMIN._id, deviceTokens: ['phone-1'],
  });
  const { orders, actions, emails, pushes, current } = mockSuspension(scheduled, { activeOrders: 1 });

  const waiting = await moderation.applyDueSuspension(current());
  assert.equal(waiting.status, 'suspension_scheduled');
  assert.equal(actions.length, 0);

  orders.active = 0;
  const done = await moderation.applyDueSuspension(current());
  assert.equal(done.status, 'suspended');
  assert.equal(actions[0].action, 'suspend');
  assert.equal(actions[0].reason, 'Repeated no-shows');
  assert.deepEqual(pushes, [[['phone-1'], { silent: true, data: { type: 'account_suspended' } }]]);
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(emails[0][0], 'suspended');
});

test('a scheduled account that has finished its orders is suspended on its next request', async () => {
  const scheduled = customer({ status: 'suspension_scheduled', suspendedReasonCode: 'abuse', suspendedReason: 'Abusive behaviour' });
  mockSuspension(scheduled);
  mock.method(User, 'findById', (id) => chain(String(id) === String(TARGET_ID) ? scheduled : null));
  const res = await call('/api/auth/me', { token: signToken(String(TARGET_ID)) });
  assert.equal(res.status, 401);
  assert.equal(res.body.code, 'ACCOUNT_SUSPENDED');
});

test('while a suspension waits, the customer cannot order and the vendor cannot add listings', async () => {
  for (const [role, method, url] of [
    ['customer', 'POST', '/api/orders'],
    ['customer', 'POST', '/api/cart/checkout'],
    ['vendor', 'POST', '/api/listings'],
  ]) {
    const user = new User({ name: 'Someone', email: `${role}@example.com`, role, emailVerified: true, status: 'suspension_scheduled' });
    mock.method(User, 'findById', () => chain(user));
    mock.method(Order, 'countDocuments', async () => 1);
    mock.method(Vendor, 'findOne', () => chain({ _id: STALL_ID }));
    const res = await call(url, { method, token: signToken(user.id), body: {} });
    assert.equal(res.status, 403, url);
    assert.equal(res.body.code, 'SUSPENSION_SCHEDULED', url);
    mock.restoreAll();
  }
});

test('cancelling a scheduled suspension brings the stall back and sends no email', async () => {
  const scheduled = customer({ role: 'vendor', status: 'suspension_scheduled', suspendedReason: 'Unsafe or spoiled food' });
  mock.method(Vendor, 'findOne', () => chain({ _id: STALL_ID, stallName: 'Warung Pak Din' }));
  const { token, listings, actions, emails, sent } = mockSuspension(scheduled, { activeOrders: 1 });

  const res = await call(`/api/admin/users/${TARGET_ID}/unsuspend`, { method: 'POST', token, body: {} });
  assert.equal(res.status, 200);
  assert.equal(res.body.user.status, 'active');
  assert.deepEqual(listings.mock.calls[0].arguments, [{ vendor: STALL_ID }, { $unset: { vendorSuspended: 1 } }]);
  assert.equal(actions[0].action, 'cancel_suspension');
  await new Promise((resolve) => setImmediate(resolve));
  assert.deepEqual(emails, []);
  assert.equal(sent[0].title, 'Your account is no longer being suspended');
  assert.equal(sent[0].body, 'Your listings are back on SaveSpoon, and you can add new ones again.');
});

test('a removal for food safety always cancels its orders; other reasons only when asked', async () => {
  let { token, cancel } = mockListing();
  await call(`/api/admin/listings/${LISTING_ID}/remove`, { method: 'POST', token, body: { reason: 'food_safety', cancelOrders: false } });
  assert.equal(cancel.mock.callCount(), 1);
  mock.restoreAll();

  ({ token, cancel } = mockListing());
  await call(`/api/admin/listings/${LISTING_ID}/remove`, { method: 'POST', token, body: { reason: 'duplicate' } });
  assert.equal(cancel.mock.callCount(), 0);
  mock.restoreAll();

  ({ token, cancel } = mockListing());
  await call(`/api/admin/listings/${LISTING_ID}/remove`, { method: 'POST', token, body: { reason: 'duplicate', cancelOrders: true } });
  assert.equal(cancel.mock.callCount(), 1);
});

test("a removed listing's open orders are cancelled by SaveSpoon, refunded and the customers told why", async () => {
  const now = new Date('2026-12-14T04:00:00Z');
  const order = (id, fields = {}) => new Order({
    _id: new mongoose.Types.ObjectId(), customer: TARGET_ID, vendor: STALL_ID, listing: LISTING_ID, itemName: 'Nasi Lemak',
    stallName: 'Warung Pak Din', quantity: 2, unitPrice: 4, originalUnitPrice: 8, totalPrice: 8,
    pickupStart: now, pickupEnd: new Date(now.getTime() + 3600000), status: 'pending', ...fields,
  });
  const orders = [order('a'), order('b', { paymentMethod: 'card', paymentStatus: 'paid' })];
  mock.method(Order, 'find', async () => orders);
  const updates = mock.method(Order, 'findOneAndUpdate', async (filter, change) => {
    const found = orders.find((item) => String(item._id) === String(filter._id));
    return new Order({ ...found.toObject(), ...change.$set });
  });
  const stock = mock.method(Listing, 'updateOne', async () => ({ matchedCount: 1 }));
  const refunds = mock.method(paymentService, 'refundOrder', async () => {});
  const tasks = [];
  mock.method(notificationService, 'inBackground', (task) => tasks.push(task));
  const delivered = [];
  mock.method(Notification, 'insertMany', async (docs) => { delivered.push(...docs); return docs; });
  mock.method(notificationService, 'stallOrdersChanged', async () => {});
  mock.method(User, 'find', () => chain([]));

  const cancelled = await vendorOrderService.cancelForRemovedListing({ listingId: LISTING_ID, note: 'Food safety concern', now });
  assert.equal(cancelled.length, 2);
  const [, change] = updates.mock.calls[0].arguments;
  assert.deepEqual(change.$set, {
    status: 'cancelled', cancelledAt: now, cancelledBy: 'admin', cancelReason: 'listing_removed', cancelNote: 'Food safety concern',
  });
  assert.equal(stock.mock.callCount(), 2);
  assert.equal(refunds.mock.callCount(), 2);

  for (const task of tasks) await task();
  assert.equal(delivered[0].title, '2 orders cancelled by SaveSpoon');
  assert.match(delivered[0].body, /^Your order of 2 x Nasi Lemak and 2 x Nasi Lemak from Warung Pak Din was cancelled because SaveSpoon removed the listing: Food safety concern\./);
  assert.match(delivered[0].body, /RM 8\.00 will be refunded to your card\.$/);
});
