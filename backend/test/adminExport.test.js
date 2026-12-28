// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const Listing = require('../src/models/Listing');
const Report = require('../src/models/Report');
const moderation = require('../src/services/moderationService');
const { signToken } = require('../src/services/tokenService');
const { call } = require('./testServer');

beforeEach(() => mock.restoreAll());

const ADMIN = new User({ name: 'Admin One', email: 'admin@example.com', role: 'admin', emailVerified: true });
const STALL_ID = new mongoose.Types.ObjectId();
const LISTING_ID = new mongoose.Types.ObjectId();
const CREATED = new Date('2026-12-10T04:00:00Z');

// A lean-style chain that remembers the limit it was given.
function chain(value, seen = {}) {
  const result = Promise.resolve(value);
  for (const name of ['select', 'sort', 'skip', 'populate']) result[name] = () => result;
  result.limit = (count) => {
    seen.limit = count;
    return result;
  };
  result.lean = async () => value;
  return result;
}

function signedInAs(user) {
  mock.method(User, 'findById', (id) => chain(String(id) === user.id ? user : null));
  return signToken(user.id);
}

function person(index, fields = {}) {
  return {
    _id: new mongoose.Types.ObjectId(), name: `Person ${index}`, email: `p${index}@example.com`, phone: '0123456789',
    role: 'customer', createdAt: CREATED, passwordHash: 'hash', ...fields,
  };
}

test('export routes need an admin token', async () => {
  for (const url of ['/api/admin/users/export', '/api/admin/reports/export']) {
    assert.equal((await call(url)).status, 401, url);
    for (const role of ['customer', 'vendor']) {
      const token = signedInAs(new User({ name: 'Someone', email: `${role}@example.com`, role, emailVerified: true }));
      assert.equal((await call(url, { token })).status, 403, `${url} as ${role}`);
      mock.restoreAll();
    }
  }
});

test('the user export returns every account the filters match, not one page, with stalls, their checks and no secrets', async () => {
  const token = signedInAs(ADMIN);
  const people = Array.from({ length: 75 }, (_, index) => person(index, index === 0 ? { role: 'vendor' } : {}));
  const seen = {};
  const find = mock.method(User, 'find', () => chain(people, seen));
  mock.method(Vendor, 'find', () => chain([{ user: people[0]._id, stallName: 'Warung Siti', verificationStatus: 'verified' }]));

  const res = await call('/api/admin/users/export?role=all&status=suspended', { token });
  assert.equal(res.status, 200);
  assert.equal(res.body.users.length, 75);
  assert.equal(res.body.total, 75);
  assert.equal(res.body.truncated, false);
  assert.equal(res.body.users[0].stallName, 'Warung Siti');
  assert.equal(res.body.users[0].stallVerification, 'verified');
  assert.equal(res.body.users[1].stallVerification, null);
  assert.equal(res.body.users[0].passwordHash, undefined);
  assert.equal(seen.limit, moderation.EXPORT_LIMIT + 1);
  assert.deepEqual(find.mock.calls[0].arguments[0], { role: { $in: ['customer', 'vendor'] }, status: { $in: ['suspended', 'suspension_scheduled'] } });

  await call('/api/admin/users/export?role=vendor&status=active', { token });
  assert.deepEqual(find.mock.calls[1].arguments[0], { role: 'vendor', status: { $nin: ['suspended', 'suspension_scheduled'] } });
});

test('the user export leaves out admins, ignores search text and says when it stopped at the limit', async () => {
  const token = signedInAs(ADMIN);
  const people = Array.from({ length: moderation.EXPORT_LIMIT + 1 }, (_, index) => person(index));
  const find = mock.method(User, 'find', () => chain(people));
  mock.method(Vendor, 'find', () => chain([]));

  const res = await call('/api/admin/users/export?q=siti', { token });
  assert.equal(res.status, 200);
  assert.equal(res.body.users.length, moderation.EXPORT_LIMIT);
  assert.equal(res.body.truncated, true);
  assert.deepEqual(find.mock.calls[0].arguments[0], { role: { $in: ['customer', 'vendor'] } });

  for (const bad of ['role=admin', 'status=gone']) {
    assert.equal((await call(`/api/admin/users/export?${bad}`, { token })).status, 400, bad);
  }
});

test("the report export includes the reporter's details and the decision, filtered by status and type", async () => {
  const token = signedInAs(ADMIN);
  const reports = [
    {
      _id: new mongoose.Types.ObjectId(), reporter: new mongoose.Types.ObjectId(), reporterRole: 'customer', reporterName: 'Aina',
      type: 'listing', targetKey: `listing:${LISTING_ID}`, listing: LISTING_ID, vendor: STALL_ID,
      snapshot: { listingTitle: 'Nasi Lemak', stallName: 'Warung Siti' }, reason: 'unsafe_food', details: 'Smelled off',
      status: 'resolved', outcome: 'warning_sent', note: 'Spoke to the stall.', resolvedByName: 'Admin One',
      resolvedAt: new Date('2026-12-11T04:00:00Z'), createdAt: CREATED,
    },
  ];
  const seen = {};
  const find = mock.method(Report, 'find', () => chain(reports, seen));
  mock.method(Listing, 'find', () => chain([]));
  mock.method(Vendor, 'find', () => chain([{ _id: STALL_ID, stallName: 'Warung Siti', address: 'Cafeteria B' }]));
  mock.method(User, 'find', () => chain([]));

  const res = await call('/api/admin/reports/export?status=resolved&type=listing', { token });
  assert.equal(res.status, 200);
  assert.equal(res.body.total, 1);
  assert.equal(res.body.truncated, false);
  const [row] = res.body.reports;
  assert.equal(row.details, 'Smelled off');
  assert.equal(row.note, 'Spoke to the stall.');
  assert.equal(row.resolvedByName, 'Admin One');
  assert.equal(row.resolvedAt, '2026-12-11T04:00:00.000Z');
  assert.equal(row.target.name, 'Warung Siti');
  assert.deepEqual(find.mock.calls[0].arguments[0], { status: 'resolved', type: 'listing' });
  assert.equal(seen.limit, moderation.EXPORT_LIMIT + 1);

  await call('/api/admin/reports/export', { token });
  assert.deepEqual(find.mock.calls[1].arguments[0], {});

  for (const bad of ['status=closed', 'type=stall']) {
    assert.equal((await call(`/api/admin/reports/export?${bad}`, { token })).status, 400, bad);
  }
});
