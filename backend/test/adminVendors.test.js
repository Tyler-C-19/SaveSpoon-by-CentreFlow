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
const Report = require('../src/models/Report');
const notificationService = require('../src/services/notificationService');
const accountService = require('../src/services/accountService');
const { signToken } = require('../src/services/tokenService');
const { call } = require('./testServer');

beforeEach(() => mock.restoreAll());

const VENDOR_ID = new mongoose.Types.ObjectId().toString();
const OWNER_ID = new mongoose.Types.ObjectId();

function signedInAs(role, name = 'Test Admin') {
  const user = new User({ name, email: `${role}@example.com`, role, emailVerified: true });
  mock.method(User, 'findById', async () => user);
  return { token: signToken(user.id), user };
}

function stall(fields = {}) {
  return new Vendor({
    _id: VENDOR_ID, user: OWNER_ID, stallName: 'Warung Test', address: 'Cafeteria A', phone: '012-3456789',
    location: { type: 'Point', coordinates: [103.6, 1.5] }, ...fields,
  });
}

// Vendor.findById is awaited directly by decisions and chained (.populate().lean()) by the details view.
function mockFindById(current) {
  return mock.method(Vendor, 'findById', () => {
    const plain = () => (current() ? { ...current().toObject(), user: { name: 'Owner', email: 'owner@example.com' } } : null);
    const promise = Promise.resolve(current());
    promise.populate = () => ({ lean: async () => plain() });
    return promise;
  });
}

function mockFigures() {
  mock.method(Listing, 'aggregate', async () => [{ _id: VENDOR_ID, count: 2 }]);
  mock.method(Order, 'aggregate', async () => [{ _id: VENDOR_ID, count: 7 }]);
}

// Mocks one decision: the vendor in `status`, changed only when the status is allowed.
function mockDecision(status, { allowed }) {
  let current = stall({ verificationStatus: status });
  const update = mock.method(Vendor, 'findOneAndUpdate', async (filter, change) => {
    if (!allowed) return null;
    const before = current;
    current = stall({ ...before.toObject(), ...change.$set });
    for (const key of Object.keys(change.$unset ?? {})) current.set(key, undefined);
    return before;
  });
  mockFindById(() => current);
  mockFigures();
  const history = [];
  const create = mock.method(AdminAction, 'create', async (entry) => { history.push(entry); return entry; });
  mock.method(AdminAction, 'find', () => ({ sort: () => ({ limit: () => ({ lean: async () => [] }) }) }));
  const sent = [];
  mock.method(notificationService, 'inBackground', (task) => task());
  mock.method(notificationService, 'listingsChanged', async () => {});
  mock.method(notificationService, 'deliver', async (entries) => { sent.push(...entries); return entries; });
  return { update, create, history, sent, current: () => current };
}

const ROUTES = [
  ['GET', '/api/admin/tasks'], ['GET', '/api/admin/vendors'], ['GET', '/api/admin/vendors/version'], ['GET', `/api/admin/vendors/${VENDOR_ID}`],
  ['POST', `/api/admin/vendors/${VENDOR_ID}/verify`], ['POST', `/api/admin/vendors/${VENDOR_ID}/reject`],
  ['POST', `/api/admin/vendors/${VENDOR_ID}/unverify`],
];

test('verification routes need an admin token', async () => {
  for (const [method, url] of ROUTES) {
    assert.equal((await call(url, { method })).status, 401);
    for (const role of ['customer', 'vendor']) {
      const { token } = signedInAs(role);
      assert.equal((await call(url, { method, token })).status, 403);
      mock.restoreAll();
    }
  }
});

test('the vendor list filters by status, counts each status and puts the oldest waiting stall first', async () => {
  const { token } = signedInAs('admin');
  const old = { _id: 'v1', stallName: 'Old', createdAt: new Date('2026-11-01'), user: { name: 'A', email: 'a@x.com' }, location: { coordinates: [103.6, 1.5] } };
  const recent = { _id: 'v2', stallName: 'Recent', createdAt: new Date('2026-11-20'), verificationStatus: 'waiting' };
  const verified = { _id: 'v3', stallName: 'Verified', createdAt: new Date('2026-10-01'), verificationStatus: 'verified', verificationChangedAt: new Date('2026-11-25') };
  const find = mock.method(Vendor, 'find', () => ({ populate: () => ({ lean: async () => [verified, recent, old] }) }));
  mock.method(Vendor, 'aggregate', async () => [{ _id: 'waiting', count: 2 }, { _id: 'verified', count: 1 }]);
  mock.method(Listing, 'aggregate', async () => [{ _id: 'v1', count: 3 }]);
  mock.method(Order, 'aggregate', async () => [{ _id: 'v3', count: 9 }]);

  const res = await call('/api/admin/vendors', { token });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body.counts, { all: 3, waiting: 2, verified: 1, rejected: 0 });
  assert.deepEqual(res.body.vendors.map((row) => row.stallName), ['Old', 'Recent', 'Verified']);
  const [first] = res.body.vendors;
  assert.equal(first.status, 'waiting');
  assert.deepEqual(first.location, { lat: 1.5, lng: 103.6 });
  assert.equal(first.ownerName, 'A');
  assert.equal(first.listingsOnSale, 3);
  assert.equal(res.body.vendors[2].orders, 9);
  assert.deepEqual(find.mock.calls[0].arguments[0], {});

  await call('/api/admin/vendors?status=waiting', { token });
  assert.deepEqual(find.mock.calls[1].arguments[0], { verificationStatus: { $in: ['waiting', null] } });

  const bad = await call('/api/admin/vendors?status=pending', { token });
  assert.equal(bad.status, 400);
  assert.equal(bad.body.error, 'Choose a status of all, waiting, verified or rejected.');
});

test('verifying a waiting stall records who did it, tells the vendor and returns the new details', async () => {
  const { token, user } = signedInAs('admin', 'Admin One');
  const mocks = mockDecision(undefined, { allowed: true });

  const res = await call(`/api/admin/vendors/${VENDOR_ID}/verify`, { method: 'POST', token });
  assert.equal(res.status, 200);
  assert.equal(res.body.changed, true);
  assert.equal(res.body.vendor.status, 'verified');
  assert.equal(res.body.vendor.orders, 7);

  assert.deepEqual(mocks.update.mock.calls[0].arguments[0].verificationStatus, { $in: ['waiting', null, 'rejected'] });
  const [entry] = mocks.history;
  assert.equal(entry.action, 'verify');
  assert.equal(entry.from, 'waiting');
  assert.equal(entry.to, 'verified');
  assert.equal(entry.adminName, 'Admin One');
  assert.equal(String(entry.admin), user.id);
  assert.equal(entry.stallName, 'Warung Test');

  assert.equal(mocks.sent.length, 1);
  assert.equal(mocks.sent[0].type, 'verification');
  assert.equal(String(mocks.sent[0].user), String(OWNER_ID));
  assert.equal(mocks.sent[0].title, "You're now a Verified Vendor");
});

test('verifying twice changes nothing the second time', async () => {
  const { token } = signedInAs('admin');
  const mocks = mockDecision('verified', { allowed: false });

  const res = await call(`/api/admin/vendors/${VENDOR_ID}/verify`, { method: 'POST', token });
  assert.equal(res.status, 200);
  assert.equal(res.body.changed, false);
  assert.equal(mocks.create.mock.callCount(), 0);
  assert.equal(mocks.sent.length, 0);
});

test('rejecting needs a reason from the list, and Other needs it written', async () => {
  const { token } = signedInAs('admin');
  const mocks = mockDecision('waiting', { allowed: true });
  const url = `/api/admin/vendors/${VENDOR_ID}/reject`;

  for (const [body, error] of [
    [{}, 'Choose a reason.'],
    [{ reason: 'rude' }, 'Choose a reason.'],
    [{ reason: 'other' }, 'Write the reason.'],
    [{ reason: 'other', note: '   ' }, 'Write the reason.'],
    [{ reason: 'other', note: 'x'.repeat(201) }, 'Keep the reason to 200 characters.'],
    [{ reason: 'wrong_pin', note: 5 }, 'Write the reason as text.'],
  ]) {
    const res = await call(url, { method: 'POST', token, body });
    assert.equal(res.status, 400);
    assert.equal(res.body.error, error);
  }
  assert.equal(mocks.update.mock.callCount(), 0);

  const ok = await call(url, { method: 'POST', token, body: { reason: 'wrong_pin' } });
  assert.equal(ok.status, 200);
  assert.equal(ok.body.vendor.status, 'rejected');
  assert.equal(ok.body.vendor.reason, 'Pickup pin is wrong');
  assert.equal(mocks.history[0].reasonCode, 'wrong_pin');
  assert.equal(mocks.sent[0].title, 'Verification not approved');
  // The reason stays in the app, off the lock screen.
  assert.equal(mocks.sent[0].body, 'View the reason in My Profile and update your details.');
});

test('a verified stall loses its badge through Remove Badge, not Reject', async () => {
  const { token } = signedInAs('admin');
  mockDecision('verified', { allowed: false });
  const rejected = await call(`/api/admin/vendors/${VENDOR_ID}/reject`, { method: 'POST', token, body: { reason: 'wrong_pin' } });
  assert.equal(rejected.status, 409);
  assert.equal(rejected.body.error, 'This stall is verified. Remove its badge instead.');

  mock.restoreAll();
  signedInAs('admin');
  const mocks = mockDecision('verified', { allowed: true });
  const note = '  Customers said the stall was closed during pickup.  ';
  const removed = await call(`/api/admin/vendors/${VENDOR_ID}/unverify`, { method: 'POST', token, body: { reason: 'other', note } });
  assert.equal(removed.status, 200);
  assert.equal(removed.body.vendor.status, 'rejected');
  assert.equal(removed.body.vendor.reason, 'Customers said the stall was closed during pickup.');
  assert.equal(mocks.history[0].action, 'unverify');
  assert.equal(mocks.history[0].from, 'verified');
  assert.equal(mocks.sent[0].title, 'Your Verified badge was removed');
  // A written reason may not be something editing fixes, so the notice points to Re-verify.
  assert.equal(mocks.sent[0].body, 'View the reason in My Profile.');
});

test("a waiting stall can't lose a badge it doesn't have", async () => {
  const { token } = signedInAs('admin');
  mockDecision('waiting', { allowed: false });
  const res = await call(`/api/admin/vendors/${VENDOR_ID}/unverify`, { method: 'POST', token, body: { reason: 'wrong_pin' } });
  assert.equal(res.status, 409);
  assert.equal(res.body.error, "This stall isn't verified.");
});

test('a verified stall clears its old reason', async () => {
  const { token } = signedInAs('admin');
  const mocks = mockDecision('rejected', { allowed: true });
  const res = await call(`/api/admin/vendors/${VENDOR_ID}/verify`, { method: 'POST', token });
  assert.equal(res.status, 200);
  assert.deepEqual(mocks.update.mock.calls[0].arguments[1].$unset, { verificationReasonCode: 1, verificationReason: 1 });
  assert.equal(mocks.history[0].from, 'rejected');
});

const DETAILS_CHANGED = "The vendor changed this stall's details. Cancel, check the new details, then try again.";

// The version of the stall's details that the dashboard loads.
async function versionOf(fields = {}) {
  const { token } = signedInAs('admin');
  mockDecision('waiting', { allowed: false });
  mockFindById(() => stall(fields));
  const res = await call(`/api/admin/vendors/${VENDOR_ID}`, { token });
  mock.restoreAll();
  return res.body.vendor.detailsVersion;
}

test('the details version changes with the name, phone, address and pin only', async () => {
  const first = await versionOf();
  assert.match(first, /^[a-f0-9]{16}$/);
  assert.equal(await versionOf({ description: 'New words', acceptsCard: true, ratingAverage: 4, ratingCount: 2 }), first);
  for (const fields of [
    { stallName: 'Another Name' }, { phone: '013-1112222' }, { address: 'Arked Meranti' },
    { location: { type: 'Point', coordinates: [103.61, 1.5] } },
  ]) {
    assert.notEqual(await versionOf(fields), first);
  }
});

test('a decision on the current details goes through, and only while they stay the same', async () => {
  const detailsVersion = await versionOf();
  const { token } = signedInAs('admin');
  const mocks = mockDecision('waiting', { allowed: true });
  const res = await call(`/api/admin/vendors/${VENDOR_ID}/verify`, { method: 'POST', token, body: { detailsVersion } });
  assert.equal(res.status, 200);
  assert.equal(res.body.vendor.status, 'verified');
  assert.deepEqual(mocks.update.mock.calls[0].arguments[0], {
    _id: VENDOR_ID, verificationStatus: { $in: ['waiting', null, 'rejected'] },
    stallName: 'Warung Test', phone: '012-3456789', address: 'Cafeteria A', 'location.coordinates': [103.6, 1.5],
  });
});

test('a decision on details the vendor has since changed is refused', async () => {
  const detailsVersion = await versionOf({ address: 'Cafeteria B' });
  const { token } = signedInAs('admin');
  const mocks = mockDecision('waiting', { allowed: true });
  for (const [action, body] of [['verify', { detailsVersion }], ['reject', { detailsVersion, reason: 'wrong_pin' }]]) {
    const res = await call(`/api/admin/vendors/${VENDOR_ID}/${action}`, { method: 'POST', token, body });
    assert.equal(res.status, 409);
    assert.equal(res.body.error, DETAILS_CHANGED);
  }
  assert.equal(mocks.update.mock.callCount(), 0);
  assert.equal(mocks.create.mock.callCount(), 0);
  assert.equal(mocks.sent.length, 0);
});

test('details changed at the same moment as the decision refuse it too', async () => {
  const detailsVersion = await versionOf();
  const { token } = signedInAs('admin');
  const mocks = mockDecision('waiting', { allowed: false });
  const res = await call(`/api/admin/vendors/${VENDOR_ID}/verify`, { method: 'POST', token, body: { detailsVersion } });
  assert.equal(res.status, 409);
  assert.equal(res.body.error, DETAILS_CHANGED);
  assert.equal(mocks.create.mock.callCount(), 0);
});

test('an unknown or malformed vendor ID is 404', async () => {
  const { token } = signedInAs('admin');
  mock.method(Vendor, 'findOneAndUpdate', async () => null);
  mockFindById(() => null);
  for (const id of [new mongoose.Types.ObjectId().toString(), 'not-an-id']) {
    for (const url of [`/api/admin/vendors/${id}`, `/api/admin/vendors/${id}/verify`]) {
      const res = await call(url, { method: url.endsWith('verify') ? 'POST' : 'GET', token });
      assert.equal(res.status, 404);
      assert.equal(res.body.error, "This vendor doesn't exist any more.");
    }
  }
});

test('the vendor details include the newest history first', async () => {
  const { token } = signedInAs('admin');
  mockFindById(() => stall({ verificationStatus: 'verified' }));
  mockFigures();
  const at = new Date('2026-11-20T03:00:00Z');
  const find = mock.method(AdminAction, 'find', () => ({
    sort: (order) => {
      assert.deepEqual(order, { createdAt: -1 });
      return { limit: () => ({ lean: async () => [{ _id: 'a1', action: 'verify', from: 'waiting', to: 'verified', adminName: 'Admin One', createdAt: at }] }) };
    },
  }));

  const res = await call(`/api/admin/vendors/${VENDOR_ID}`, { token });
  assert.equal(res.status, 200);
  assert.equal(res.body.vendor.email, 'owner@example.com');
  assert.deepEqual(res.body.history, [{ id: 'a1', action: 'verify', from: 'waiting', to: 'verified', reason: null, changes: [], adminName: 'Admin One', stallName: null, vendorDeleted: false, at: at.toISOString() }]);
  assert.equal(String(find.mock.calls[0].arguments[0].vendor), VENDOR_ID);
});

test('admin tasks count the stalls waiting for verification and the open reports', async () => {
  const { token } = signedInAs('admin');
  const count = mock.method(Vendor, 'countDocuments', async () => 4);
  const reports = mock.method(Report, 'countDocuments', async () => 2);
  const res = await call('/api/admin/tasks', { token });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body, { total: 6, items: [{ type: 'vendors_waiting', count: 4 }, { type: 'reports_open', count: 2 }] });
  assert.deepEqual(count.mock.calls[0].arguments[0], { verificationStatus: { $in: ['waiting', null] } });
  assert.deepEqual(reports.mock.calls[0].arguments[0], { status: 'open' });
});

// The vendor's own edit (PUT /api/vendors/me).
function vendorEdit(current) {
  const user = new User({ name: 'Owner', email: 'owner@example.com', role: 'vendor', emailVerified: true });
  mock.method(User, 'findById', async () => user);
  mock.method(Vendor, 'findOne', async () => current);
  mock.method(accountService, 'countActiveOrders', async () => 0);
  mock.method(Listing, 'updateMany', async () => ({ modifiedCount: 0 }));
  const update = mock.method(Vendor, 'findOneAndUpdate', async (filter, change) => stall({ ...current.toObject(), ...change.$set }));
  const create = mock.method(AdminAction, 'create', async (entry) => entry);
  return { token: signToken(user.id), update, create };
}

const PROFILE = {
  stallName: 'Warung Test', phone: '012-3456789', address: 'Cafeteria A', description: 'Rice and more',
  location: { type: 'Point', coordinates: [103.6, 1.5] },
};

test('a verified vendor that renames the stall goes back to waiting, and the history says why', async () => {
  const { token, update, create } = vendorEdit(stall({ verificationStatus: 'verified', verificationReason: undefined }));
  const res = await call('/api/vendors/me', { method: 'PUT', token, body: { ...PROFILE, stallName: 'Warung Baru' } });
  assert.equal(res.status, 200);
  assert.equal(res.body.vendor.verificationStatus, 'waiting');
  const [, change] = update.mock.calls[0].arguments;
  assert.equal(change.$set.verificationStatus, 'waiting');
  assert.ok(change.$unset.verificationReason);
  const [entry] = create.mock.calls[0].arguments;
  assert.deepEqual({ action: entry.action, from: entry.from, to: entry.to, stallName: entry.stallName }, {
    action: 'details_changed', from: 'verified', to: 'waiting', stallName: 'Warung Baru',
  });
  assert.deepEqual(entry.changes, [{ field: 'stallName', from: 'Warung Test', to: 'Warung Baru' }]);
});

test('the history lists each checked detail that changed, old and new', async () => {
  const { token, create } = vendorEdit(stall({ verificationStatus: 'verified' }));
  await call('/api/vendors/me', {
    method: 'PUT',
    token,
    body: { ...PROFILE, phone: '013-1112222', address: 'Arked Meranti', location: { type: 'Point', coordinates: [103.61, 1.51] } },
  });
  assert.deepEqual(create.mock.calls[0].arguments[0].changes, [
    { field: 'phone', from: '012-3456789', to: '013-1112222' },
    { field: 'address', from: 'Cafeteria A', to: 'Arked Meranti' },
    { field: 'pin', from: '1.5, 103.6', to: '1.51, 103.61' },
  ]);
});

test('a rejected vendor that moves the pin, or a verified one that changes its phone, goes back to waiting', async () => {
  let edit = vendorEdit(stall({ verificationStatus: 'rejected', verificationReason: 'Pickup pin is wrong' }));
  const moved = await call('/api/vendors/me', { method: 'PUT', token: edit.token, body: { ...PROFILE, location: { type: 'Point', coordinates: [103.61, 1.51] } } });
  assert.equal(moved.body.vendor.verificationStatus, 'waiting');
  assert.equal(edit.create.mock.calls[0].arguments[0].from, 'rejected');

  mock.restoreAll();
  edit = vendorEdit(stall({ verificationStatus: 'verified' }));
  const phone = await call('/api/vendors/me', { method: 'PUT', token: edit.token, body: { ...PROFILE, phone: '012-9999999' } });
  assert.equal(phone.body.vendor.verificationStatus, 'waiting');
  assert.equal(edit.create.mock.calls[0].arguments[0].from, 'verified');
});

test('a description edit keeps a verified stall verified', async () => {
  const edit = vendorEdit(stall({ verificationStatus: 'verified' }));
  const res = await call('/api/vendors/me', { method: 'PUT', token: edit.token, body: { ...PROFILE, description: 'New words' } });
  assert.equal(res.body.vendor.verificationStatus, 'verified');
  assert.equal(edit.create.mock.callCount(), 0);
  assert.equal(edit.update.mock.calls[0].arguments[1].$set.verificationStatus, undefined);
});

test('a waiting vendor that edits the stall keeps its place in the queue, and the history shows the change', async () => {
  const { token, update, create } = vendorEdit(stall());
  const res = await call('/api/vendors/me', { method: 'PUT', token, body: { ...PROFILE, stallName: 'Another Name' } });
  assert.equal(res.status, 200);
  assert.equal(res.body.vendor.verificationStatus, 'waiting');
  // verificationChangedAt is when it joined the queue: unchanged, so it stays in line.
  assert.equal(update.mock.calls[0].arguments[1].$set.verificationChangedAt, undefined);
  const [entry] = create.mock.calls[0].arguments;
  assert.deepEqual({ from: entry.from, to: entry.to, changes: entry.changes }, {
    from: 'waiting', to: 'waiting', changes: [{ field: 'stallName', from: 'Warung Test', to: 'Another Name' }],
  });
});

test('a waiting vendor that only edits the description adds no history', async () => {
  const { token, create } = vendorEdit(stall());
  await call('/api/vendors/me', { method: 'PUT', token, body: { ...PROFILE, description: 'New words' } });
  assert.equal(create.mock.callCount(), 0);
});

// Re-verify (POST /api/vendors/me/reverify).
function reverify(current) {
  const user = new User({ name: 'Owner', email: 'owner@example.com', role: 'vendor', emailVerified: true });
  mock.method(User, 'findById', async () => user);
  let saved = current;
  const update = mock.method(Vendor, 'findOneAndUpdate', async (filter, change) => {
    if (!saved || statusOf(saved) !== 'rejected') return null;
    const before = saved;
    saved = stall({ ...before.toObject(), ...change.$set });
    for (const key of Object.keys(change.$unset)) saved.set(key, undefined);
    return before;
  });
  mock.method(Vendor, 'findOne', async () => saved);
  mock.method(Vendor, 'findById', async () => saved);
  const create = mock.method(AdminAction, 'create', async (entry) => entry);
  return { token: signToken(user.id), update, create };
}
const statusOf = (vendor) => vendor.verificationStatus || 'waiting';

test('a rejected vendor can ask to be re-verified, which puts the stall back to waiting', async () => {
  const { token, create } = reverify(stall({ verificationStatus: 'rejected', verificationReason: "Contact number doesn't work" }));
  const res = await call('/api/vendors/me/reverify', { method: 'POST', token });
  assert.equal(res.status, 200);
  assert.equal(res.body.vendor.verificationStatus, 'waiting');
  assert.equal(res.body.vendor.verificationReason, undefined);
  const [entry] = create.mock.calls[0].arguments;
  assert.deepEqual({ action: entry.action, from: entry.from, to: entry.to }, { action: 'reverify_requested', from: 'rejected', to: 'waiting' });
});

test('re-verify is once per rejection: after asking the stall waits, and a new rejection allows one more ask', async () => {
  const edit = reverify(stall({ verificationStatus: 'rejected', verificationRequestedAt: new Date(Date.now() - 60 * 1000) }));
  // No daily timer: a stall rejected again a minute after its last ask may ask once more.
  assert.equal((await call('/api/vendors/me/reverify', { method: 'POST', token: edit.token })).status, 200);
  const again = await call('/api/vendors/me/reverify', { method: 'POST', token: edit.token });
  assert.equal(again.status, 409);
  assert.equal(again.body.error, 'Your stall is already waiting to be checked.');
  assert.equal(edit.create.mock.callCount(), 1);
  assert.deepEqual(edit.update.mock.calls[0].arguments[0].verificationStatus, 'rejected');
});

test('re-verify is not for verified stalls', async () => {
  const edit = reverify(stall({ verificationStatus: 'verified' }));
  const res = await call('/api/vendors/me/reverify', { method: 'POST', token: edit.token });
  assert.equal(res.status, 409);
  assert.equal(res.body.error, 'Your stall is already verified.');
});

test('only vendors can ask to be re-verified', async () => {
  assert.equal((await call('/api/vendors/me/reverify', { method: 'POST' })).status, 401);
  const { token } = signedInAs('customer');
  assert.equal((await call('/api/vendors/me/reverify', { method: 'POST', token })).status, 403);
});

test('the vendors fingerprint changes when a stall is added or changed', async () => {
  const { token } = signedInAs('admin');
  let count = 16;
  let updatedAt = new Date('2026-11-29T01:00:00Z');
  mock.method(Vendor, 'countDocuments', async () => count);
  mock.method(Vendor, 'findOne', () => ({ sort: () => ({ select: () => ({ lean: async () => ({ updatedAt }) }) }) }));

  const first = await call('/api/admin/vendors/version', { token });
  assert.equal(first.status, 200);
  assert.equal(first.body.version, `16:${updatedAt.getTime()}`);
  assert.equal((await call('/api/admin/vendors/version', { token })).body.version, first.body.version);

  updatedAt = new Date('2026-11-29T01:00:05Z');
  const edited = await call('/api/admin/vendors/version', { token });
  assert.notEqual(edited.body.version, first.body.version);

  count = 15;
  assert.notEqual((await call('/api/admin/vendors/version', { token })).body.version, edited.body.version);
});
