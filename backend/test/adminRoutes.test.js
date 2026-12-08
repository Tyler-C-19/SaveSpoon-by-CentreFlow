// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');

const User = require('../src/models/User');
const Listing = require('../src/models/Listing');
const Order = require('../src/models/Order');
const adminSummaryService = require('../src/services/adminSummaryService');
const { signToken } = require('../src/services/tokenService');
const { call } = require('./testServer');

beforeEach(() => mock.restoreAll());

function signedInAs(role, name = 'Test') {
  const user = new User({ name, email: `${role}-${name}@example.com`, role, emailVerified: true });
  mock.method(User, 'findById', async () => user);
  return { token: signToken(user.id), user };
}

function mockFigures() {
  mock.method(User, 'aggregate', async () => [{ _id: 'customer', count: 2 }]);
  mock.method(User, 'countDocuments', async () => 1);
  mock.method(Listing, 'countDocuments', async () => 5);
  mock.method(Order, 'countDocuments', async () => 4);
  mock.method(Order, 'findOne', () => ({ sort: () => ({ lean: async () => null }) }));
  return mock.method(Order, 'aggregate', async (pipeline) => {
    if (pipeline[1]?.$group._id === '$status') return [{ _id: 'completed', count: 1, quantity: 2, value: 7.5 }];
    if (pipeline[0].$match.status === 'cancelled') return [{ _id: { by: 'vendor' }, count: 1 }];
    return [];
  });
}

const ROUTES = [
  ['GET', '/api/admin/overview'], ['GET', '/api/admin/health'], ['GET', '/api/admin/summary'], ['POST', '/api/admin/summary'],
];

test('admin routes need an admin token', async () => {
  for (const [method, url] of ROUTES) {
    assert.equal((await call(url, { method })).status, 401);
    for (const role of ['customer', 'vendor']) {
      const { token } = signedInAs(role);
      assert.equal((await call(url, { method, token })).status, 403);
      mock.restoreAll();
    }
  }
});

test('an admin gets the overview for the chosen range without anything being written', async () => {
  const { token } = signedInAs('admin');
  mockFigures();
  const writes = [
    mock.method(Order, 'updateMany'), mock.method(Listing, 'updateMany'), mock.method(User, 'updateMany'),
  ];

  const week = await call('/api/admin/overview', { token });
  assert.equal(week.status, 200);
  assert.equal(week.body.range, '1w');
  assert.equal(week.body.users.customers, 2);
  assert.equal(week.body.listings.onSaleNow, 5);
  assert.equal(week.body.orders.today, 4);
  assert.deepEqual(week.body.impact, { mealsSaved: 2, completedValue: 7.5 });
  assert.equal(week.body.cancellations.byVendor, 1);
  assert.equal(week.body.orders.series.length, 7);

  const day = await call('/api/admin/overview?range=1d', { token });
  assert.equal(day.body.orders.unit, 'hour');
  assert.equal(day.body.orders.series.length, 24);
  assert.ok(writes.every((write) => write.mock.callCount() === 0));
});

test('an unknown range is refused', async () => {
  const { token } = signedInAs('admin');
  const res = await call('/api/admin/overview?range=2w', { token });
  assert.equal(res.status, 400);
  assert.equal(res.body.error, 'Choose a range of 1d, 1w, 1m, 6m or all.');
  assert.equal((await call('/api/admin/summary', { method: 'POST', token, body: { range: 'year' } })).status, 400);
});

test('an admin gets the server status, and the public health check is unchanged', async () => {
  const { token } = signedInAs('admin');
  const res = await call('/api/admin/health', { token });
  assert.equal(res.status, 200);
  assert.equal(res.body.status, 'ok');
  assert.equal(res.body.database.connected, false);

  const pub = await call('/api/health');
  assert.equal(pub.status, 200);
  assert.deepEqual(pub.body, { status: 'ok' });
});

test('the last saved AI summary is returned, even after logging in again', async () => {
  const { token } = signedInAs('admin');
  const latest = { summary: 'Orders are steady.', range: '1w', generatedBy: 'Test' };
  mock.method(adminSummaryService, 'getLatest', async () => latest);

  const res = await call('/api/admin/summary', { token });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body, { latest });
});

test('a new AI summary uses the chosen range and is saved with who made it', async () => {
  const { token, user } = signedInAs('admin', 'Summary');
  mockFigures();
  const summarise = mock.method(adminSummaryService, 'summarise', async () => 'Orders are steady.');
  const save = mock.method(adminSummaryService, 'saveLatest', async (entry) => ({ summary: entry.text, range: entry.range }));

  const res = await call('/api/admin/summary', { method: 'POST', token, body: { range: '1m' } });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body.latest, { summary: 'Orders are steady.', range: '1m' });
  assert.equal(summarise.mock.calls[0].arguments[0].range, '1m');
  const [entry] = save.mock.calls[0].arguments;
  assert.equal(entry.admin.id, user.id);
  assert.equal(typeof entry.figuresAt, 'string');
});

test('a failed AI summary returns a clear message and saves nothing', async () => {
  const { token } = signedInAs('admin', 'Failed');
  mockFigures();
  mock.method(console, 'error', () => {});
  mock.method(adminSummaryService, 'summarise', async () => { throw new Error('down'); });
  const save = mock.method(adminSummaryService, 'saveLatest', async () => null);

  const res = await call('/api/admin/summary', { method: 'POST', token });
  assert.equal(res.status, 503);
  assert.equal(res.body.error, 'The AI summary is unavailable right now. Try again later.');
  assert.equal(save.mock.callCount(), 0);
});

test('each admin can ask for 10 AI summaries an hour', async () => {
  const { token } = signedInAs('admin', 'Limit');
  mockFigures();
  mock.method(adminSummaryService, 'summarise', async () => 'Fine.');
  mock.method(adminSummaryService, 'saveLatest', async () => ({ summary: 'Fine.' }));

  for (let i = 0; i < 10; i += 1) {
    assert.equal((await call('/api/admin/summary', { method: 'POST', token })).status, 200);
  }
  const blocked = await call('/api/admin/summary', { method: 'POST', token });
  assert.equal(blocked.status, 429);
  assert.equal(blocked.body.error, "You've reached the AI summary limit. Try again in 60 min.");
});
