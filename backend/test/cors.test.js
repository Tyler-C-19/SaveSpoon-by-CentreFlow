process.env.JWT_SECRET = 'test-secret';

const { test, afterEach } = require('node:test');
const assert = require('node:assert/strict');

const APP_PATH = require.resolve('../src/app');

function loadApp(origins) {
  if (origins === undefined) delete process.env.CORS_ORIGINS;
  else process.env.CORS_ORIGINS = origins;
  delete require.cache[APP_PATH];
  return require(APP_PATH);
}

afterEach(() => delete process.env.CORS_ORIGINS);

async function request(app, { origin, method = 'GET', headers = {} } = {}) {
  const server = app.listen(0);
  await new Promise((resolve) => server.once('listening', resolve));
  try {
    const res = await fetch(`http://127.0.0.1:${server.address().port}/api/health`, {
      method,
      headers: { ...(origin ? { Origin: origin } : {}), ...headers },
    });
    return { status: res.status, allowed: res.headers.get('access-control-allow-origin') };
  } finally {
    server.closeAllConnections();
    await new Promise((resolve) => server.close(resolve));
  }
}

test('by default only the admin dashboard and the local dashboard are allowed', async () => {
  const app = loadApp(undefined);
  assert.equal((await request(app, { origin: 'https://admin.savespoon.com' })).allowed, 'https://admin.savespoon.com');
  assert.equal((await request(app, { origin: 'http://localhost:5173' })).allowed, 'http://localhost:5173');
  assert.equal((await request(app, { origin: 'https://example.com' })).allowed, null);
  assert.equal((await request(app, { origin: 'https://savespoon.com' })).allowed, null);
});

test('preflight requests from other sites get no permission', async () => {
  const app = loadApp(undefined);
  const preflight = { method: 'OPTIONS', headers: { 'Access-Control-Request-Method': 'POST' } };
  assert.equal((await request(app, { origin: 'https://admin.savespoon.com', ...preflight })).allowed, 'https://admin.savespoon.com');
  assert.equal((await request(app, { origin: 'https://example.com', ...preflight })).allowed, null);
});

test('requests without an origin, such as from the app, still work', async () => {
  const app = loadApp(undefined);
  assert.equal((await request(app)).status, 200);
});

test('CORS_ORIGINS replaces the default list', async () => {
  const app = loadApp(' https://one.example , https://two.example ');
  assert.equal((await request(app, { origin: 'https://two.example' })).allowed, 'https://two.example');
  assert.equal((await request(app, { origin: 'https://admin.savespoon.com' })).allowed, null);
});
