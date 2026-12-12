// These tests replace database and email calls with mocks and never connect to the shared database or send email.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, afterEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const bcrypt = require('bcryptjs');

const User = require('../src/models/User');
const emailService = require('../src/services/emailService');
const alerts = require('../src/services/adminAlertService');
const { MAX_FAILED } = require('../src/controllers/adminController');
const { query } = require('./testServer');
const app = require('../src/app');

const PASSWORD = 'Secret123';
const passwordHash = bcrypt.hashSync(PASSWORD, 4);
const CHROME_WINDOWS = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36';

let sent;
beforeEach(() => {
  mock.restoreAll();
  sent = [];
  process.env.RESEND_API_KEY = 'test-key';
  mock.method(emailService, 'sendAlertEmail', async (to, subject, text) => { sent.push({ to, subject, text }); });
});
afterEach(() => { delete process.env.RESEND_API_KEY; });

const nextTick = () => new Promise((resolve) => setImmediate(resolve));

function makeUser(role, email) {
  const user = new User({ name: 'Admin One', email, role, passwordHash, emailVerified: true });
  mock.method(user, 'save', async () => user);
  mock.method(User, 'findOne', () => query(user));
  return user;
}

async function login(body, ip = '203.0.113.9') {
  const server = app.listen(0);
  await new Promise((resolve) => server.once('listening', resolve));
  try {
    const res = await fetch(`http://127.0.0.1:${server.address().port}/api/admin/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'User-Agent': CHROME_WINDOWS, 'X-Forwarded-For': `${ip}, 10.0.0.1` },
      body: JSON.stringify(body),
    });
    return res.status;
  } finally {
    server.closeAllConnections();
    await new Promise((resolve) => server.close(resolve));
  }
}

test('browsers are named in plain words', () => {
  assert.equal(alerts.browserLabel(CHROME_WINDOWS), 'Chrome on Windows');
  assert.equal(alerts.browserLabel('Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Version/18.0 Mobile/15E148 Safari/604.1'), 'Safari on iOS');
  assert.equal(alerts.browserLabel('Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 Chrome/131.0 Mobile Safari/537.36'), 'Chrome on Android');
  assert.equal(alerts.browserLabel('Mozilla/5.0 (Windows NT 10.0) AppleWebKit/537.36 Chrome/131.0 Safari/537.36 Edg/131.0'), 'Edge on Windows');
  assert.equal(alerts.browserLabel('Mozilla/5.0 (Macintosh; Intel Mac OS X 14.0; rv:133.0) Gecko/20100101 Firefox/133.0'), 'Firefox on macOS');
  assert.equal(alerts.browserLabel(''), 'Unknown browser');
  assert.equal(alerts.browserLabel('curl/8.0'), 'curl/8.0');
});

test('the sign-in email gives the time, IP address and browser', () => {
  const req = { get: (name) => ({ 'x-forwarded-for': '203.0.113.9, 10.0.0.1', 'user-agent': CHROME_WINDOWS })[name] };
  const email = alerts.buildSignInAlert({ name: 'Admin One' }, req, new Date('2026-12-12T12:30:00Z'));
  assert.equal(email.subject, 'New sign-in to the SaveSpoon admin dashboard');
  assert.match(email.text, /^Hi Admin One,/);
  assert.match(email.text, /When: 12 Dec 2026, 20:30 \(Malaysia time\)/);
  assert.match(email.text, /IP address: 203\.0\.113\.9\n/);
  assert.match(email.text, /Browser: Chrome on Windows/);
});

test('each admin sign-in sends one email to that admin', async () => {
  makeUser('admin', 'admin1@example.com');
  assert.equal(await login({ email: 'admin1@example.com', password: PASSWORD }), 200);
  await nextTick();
  assert.equal(sent.length, 1);
  assert.equal(sent[0].to, 'admin1@example.com');
  assert.match(sent[0].text, /IP address: 203\.0\.113\.9/);
});

test('an admin account locked after 5 failed tries gets one lock email', async () => {
  makeUser('admin', 'locked@example.com');
  for (let i = 0; i < MAX_FAILED; i += 1) {
    await login({ email: 'locked@example.com', password: 'wrong' });
  }
  await nextTick();
  assert.equal(sent.length, 1);
  assert.equal(sent[0].subject, 'Your SaveSpoon admin account is locked for 15 minutes');
  assert.match(sent[0].text, /After 5 failed sign-in tries/);
  assert.match(sent[0].text, /Browser: Chrome on Windows/);

  assert.equal(await login({ email: 'locked@example.com', password: PASSWORD }), 429);
  await nextTick();
  assert.equal(sent.length, 1);
});

test('customer and vendor accounts never get admin alerts', async () => {
  for (const role of ['customer', 'vendor']) {
    makeUser(role, `${role}-alert@example.com`);
    await login({ email: `${role}-alert@example.com`, password: PASSWORD });
    for (let i = 0; i < MAX_FAILED; i += 1) await login({ email: `${role}-alert@example.com`, password: 'wrong' });
    mock.restoreAll();
    mock.method(emailService, 'sendAlertEmail', async (to, subject, text) => { sent.push({ to, subject, text }); });
  }
  await nextTick();
  assert.equal(sent.length, 0);
});

test('nothing is sent when no email service is set up, and a failed email never fails the sign-in', async () => {
  delete process.env.RESEND_API_KEY;
  makeUser('admin', 'quiet@example.com');
  assert.equal(await login({ email: 'quiet@example.com', password: PASSWORD }), 200);
  await nextTick();
  assert.equal(sent.length, 0);

  process.env.RESEND_API_KEY = 'test-key';
  mock.method(console, 'error', () => {});
  emailService.sendAlertEmail.mock.mockImplementation(async () => { throw new Error('down'); });
  assert.equal(await login({ email: 'quiet@example.com', password: PASSWORD }), 200);
  await nextTick();
  await nextTick();
  assert.equal(console.error.mock.callCount(), 1);
});
