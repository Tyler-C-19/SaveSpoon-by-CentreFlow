// These tests replace database calls with mocks and never connect to the shared database.
const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');

const { query, call } = require('./testServer');
const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const { signToken } = require('../src/services/tokenService');

const URL = '/api/users/me/food-preferences';

let user;
let updates;

function signedInAs(role, extra = {}) {
  user = new User({ name: 'Test Person', email: `${role}@example.com`, role, emailVerified: true, ...extra });
  mock.method(User, 'findById', () => query(user));
  return signToken(user.id);
}

beforeEach(() => {
  mock.restoreAll();
  updates = [];
  mock.method(Vendor, 'findOne', async () => null);
  mock.method(User, 'findOneAndUpdate', async (filter, change) => {
    updates.push({ filter, change });
    user.set(change.$set);
    return user;
  });
});

test('food preferences are for customers only', async () => {
  for (const method of ['GET', 'PUT']) {
    const body = method === 'PUT' ? {} : undefined;
    assert.equal((await call(URL, { method, body })).status, 401, method);
    for (const role of ['vendor', 'admin']) {
      const token = signedInAs(role);
      assert.equal((await call(URL, { method, token, body })).status, 403, `${method} ${role}`);
    }
  }
});

test('a new customer has no preferences', async () => {
  const token = signedInAs('customer');
  const res = await call(URL, { token });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body.foodPrefs, { halalOnly: false, avoid: [] });
});

test('saving keeps halal and the allergens in list order, without repeats', async () => {
  const token = signedInAs('customer');
  const res = await call(URL, { method: 'PUT', token, body: { halalOnly: true, avoid: ['peanut', 'egg', 'peanut'] } });

  assert.equal(res.status, 200);
  assert.deepEqual(res.body.foodPrefs, { halalOnly: true, avoid: ['egg', 'peanut'] });
  assert.deepEqual(updates[0].filter, { _id: user._id });
  assert.deepEqual(updates[0].change, { $set: { foodPrefs: { halalOnly: true, avoid: ['egg', 'peanut'] } } });
});

test('clearing every preference is allowed', async () => {
  const token = signedInAs('customer', { foodPrefs: { halalOnly: true, avoid: ['milk'] } });
  const res = await call(URL, { method: 'PUT', token, body: { halalOnly: false, avoid: [] } });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body.foodPrefs, { halalOnly: false, avoid: [] });
});

test('unknown or missing values are refused without saving', async () => {
  const token = signedInAs('customer');
  for (const body of [
    {},
    { halalOnly: 'yes', avoid: [] },
    { halalOnly: true },
    { halalOnly: true, avoid: 'egg' },
    { halalOnly: true, avoid: ['peanuts'] },
    { halalOnly: true, avoid: [{ $ne: null }] },
  ]) {
    const res = await call(URL, { method: 'PUT', token, body });
    assert.equal(res.status, 400, JSON.stringify(body));
    assert.ok(res.body.error);
  }
  assert.equal(updates.length, 0);
});

test('the profile includes the preferences but never the taste tags', async () => {
  const token = signedInAs('customer', {
    foodPrefs: { halalOnly: true, avoid: ['fish'] },
    taste: { tags: ['nasi lemak'], source: 'ai', basedOn: new Date() },
  });
  const res = await call('/api/users/me', { token });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body.user.foodPrefs, { halalOnly: true, avoid: ['fish'] });
  assert.equal(res.body.user.taste, undefined);
});
