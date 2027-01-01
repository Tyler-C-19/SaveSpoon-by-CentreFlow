// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const bcrypt = require('bcrypt');
const jwt = require('jsonwebtoken');

const app = require('../src/app');
const User = require('../src/models/User');
const { MAX_FAILED } = require('../src/controllers/adminController');
const { query, call } = require('./testServer');

const PASSWORD = 'Secret123';
const passwordHash = bcrypt.hashSync(PASSWORD, 4);
const BAD_LOGIN = 'Incorrect email or password.';

// Each test uses its own email, because failed tries are counted per email.
function makeUser(role, email, fields = {}) {
  const user = new User({ name: 'Test Admin', email, role, passwordHash, emailVerified: true, ...fields });
  mock.method(user, 'save', async () => user);
  return user;
}

beforeEach(() => mock.restoreAll());

function login(body) {
  return call('/api/admin/login', { method: 'POST', body });
}

async function postFrom(server, route, ip) {
  const res = await fetch(`http://127.0.0.1:${server.address().port}${route}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-Forwarded-For': ip },
    body: '{}',
  });
  return { status: res.status, body: await res.json(), retryAfter: res.headers.get('retry-after') };
}

test('an admin signs in and gets an 8 hour token', async () => {
  const admin = makeUser('admin', 'admin@example.com');
  mock.method(User, 'findOne', () => query(admin));

  const res = await login({ email: 'Admin@Example.com', password: PASSWORD });
  assert.equal(res.status, 200);
  assert.equal(res.body.expiresIn, 8 * 60 * 60);
  assert.deepEqual(res.body.admin, { name: 'Test Admin', email: 'admin@example.com' });

  const payload = jwt.verify(res.body.token, 'test-secret');
  assert.equal(payload.sub, admin.id);
  assert.equal(payload.exp - payload.iat, 8 * 60 * 60);
});

test('customers and vendors with the right password get the same error as a wrong password', async () => {
  for (const role of ['customer', 'vendor']) {
    mock.method(User, 'findOne', () => query(makeUser(role, `${role}-right@example.com`)));
    const res = await login({ email: `${role}-right@example.com`, password: PASSWORD });
    assert.equal(res.status, 401);
    assert.deepEqual(res.body, { error: BAD_LOGIN });
    mock.restoreAll();
  }
});

test('a wrong password or unknown email gets the usual error', async () => {
  mock.method(User, 'findOne', () => query(makeUser('admin', 'wrong@example.com')));
  const wrong = await login({ email: 'wrong@example.com', password: 'Wrong1234' });
  assert.equal(wrong.status, 401);
  assert.deepEqual(wrong.body, { error: BAD_LOGIN });

  mock.restoreAll();
  mock.method(User, 'findOne', () => query(null));
  const unknown = await login({ email: 'nobody@example.com', password: PASSWORD });
  assert.equal(unknown.status, 401);
  assert.deepEqual(unknown.body, { error: BAD_LOGIN });
});

test('a missing email or password is rejected before any lookup', async () => {
  const findOne = mock.method(User, 'findOne', () => query(null));
  for (const body of [{}, { email: 'admin@example.com' }, { password: PASSWORD }, { email: 5, password: PASSWORD }]) {
    assert.equal((await login(body)).status, 400);
  }
  assert.equal(findOne.mock.callCount(), 0);
});

test('5 failed tries lock an admin account for 15 minutes, even with the right password', async () => {
  const admin = makeUser('admin', 'locked-admin@example.com');
  mock.method(User, 'findOne', () => query(admin));

  for (let i = 1; i < MAX_FAILED; i += 1) {
    assert.equal((await login({ email: admin.email, password: 'Wrong1234' })).status, 401);
  }
  const fifth = await login({ email: admin.email, password: 'Wrong1234' });
  assert.equal(fifth.status, 429);
  assert.equal(fifth.body.error, 'Too many failed tries. Try again in 15 min.');

  const right = await login({ email: admin.email, password: PASSWORD });
  assert.equal(right.status, 429);
  assert.equal(right.body.token, undefined);
  assert.ok(admin.passwordLockedUntil > new Date());
});

test('an admin lock saved in the database still applies after a restart', async () => {
  const admin = makeUser('admin', 'stored-lock@example.com', { passwordLockedUntil: new Date(Date.now() + 10 * 60 * 1000) });
  mock.method(User, 'findOne', () => query(admin));

  const res = await login({ email: admin.email, password: PASSWORD });
  assert.equal(res.status, 429);
  assert.equal(res.body.error, 'Too many failed tries. Try again in 10 min.');
});

test('unknown emails lock with the same message, so a lock never shows an account exists', async () => {
  mock.method(User, 'findOne', () => query(null));
  let last;
  for (let i = 0; i < MAX_FAILED; i += 1) last = await login({ email: 'ghost@example.com', password: 'Wrong1234' });
  assert.equal(last.status, 429);
  assert.equal(last.body.error, 'Too many failed tries. Try again in 15 min.');
});

test('failed admin logins never change a customer account', async () => {
  const customer = makeUser('customer', 'customer-safe@example.com');
  mock.method(User, 'findOne', () => query(customer));

  for (let i = 0; i < MAX_FAILED; i += 1) await login({ email: customer.email, password: 'Wrong1234' });
  assert.equal(customer.save.mock.callCount(), 0);
  assert.equal(customer.passwordLockedUntil, undefined);
});

test('a successful login clears earlier failed tries', async () => {
  const admin = makeUser('admin', 'reset@example.com');
  mock.method(User, 'findOne', () => query(admin));

  await login({ email: admin.email, password: 'Wrong1234' });
  assert.equal(admin.passwordAttempts, 1);
  assert.equal((await login({ email: admin.email, password: PASSWORD })).status, 200);
  assert.equal(admin.passwordAttempts, 0);
  for (let i = 1; i < MAX_FAILED; i += 1) {
    assert.equal((await login({ email: admin.email, password: 'Wrong1234' })).status, 401);
  }
});

test('admin login allows 10 requests per IP an hour with its own count', async () => {
  app.set('trust proxy', 1);
  const server = app.listen(0);
  await new Promise((resolve) => server.once('listening', resolve));
  try {
    const startedAt = Date.now();
    for (let i = 0; i < 10; i += 1) {
      assert.equal((await postFrom(server, '/api/admin/login', '203.0.113.40')).status, 400);
    }
    const blocked = await postFrom(server, '/api/admin/login', '203.0.113.40');
    assert.equal(blocked.status, 429);
    // The whole hour, less the time the ten requests took.
    const shortest = Math.ceil((3600000 - (Date.now() - startedAt)) / 1000);
    assert.ok(Number(blocked.retryAfter) >= shortest && Number(blocked.retryAfter) <= 3600);
    assert.equal(blocked.body.error, 'Too many requests from this network. Try again in 60 min.');
    assert.equal((await postFrom(server, '/api/admin/login', '198.51.100.40')).status, 400);
    assert.equal((await postFrom(server, '/api/auth/login', '203.0.113.40')).status, 400);
  } finally {
    server.closeAllConnections();
    await new Promise((resolve) => server.close(resolve));
  }
});
