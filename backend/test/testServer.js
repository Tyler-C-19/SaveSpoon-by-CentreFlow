// Shared helpers for tests that call the app. Everything uses mocks; nothing reaches the shared database.
process.env.JWT_SECRET = process.env.JWT_SECRET || 'test-secret';

const app = require('../src/app');
const { dayOf, dayStart } = require('../src/services/malaysiaDays');

// A resolved query that also supports .select(), like Mongoose.
function query(doc) {
  const promise = Promise.resolve(doc);
  promise.select = () => promise;
  return promise;
}

async function call(url, { method = 'GET', body, token, form } = {}) {
  const listener = app.listen(0);
  await new Promise((resolve) => listener.once('listening', resolve));
  try {
    const headers = token ? { Authorization: `Bearer ${token}` } : {};
    if (!form) headers['Content-Type'] = 'application/json';
    const res = await fetch(`http://127.0.0.1:${listener.address().port}${url}`, {
      method,
      headers,
      body: form ?? (body === undefined ? undefined : JSON.stringify(body)),
    });
    return { status: res.status, body: await res.json() };
  } finally {
    listener.closeAllConnections();
    await new Promise((resolve) => listener.close(resolve));
  }
}

// A time on a Malaysia day counted from today, so pickup windows stay valid at any hour.
function malaysiaAt(daysFromToday, hour, minute = 0) {
  return new Date(dayStart(dayOf(new Date()) + daysFromToday).getTime() + (hour * 60 + minute) * 60 * 1000);
}

const tomorrowAt = (hour, minute = 0) => malaysiaAt(1, hour, minute);

module.exports = { query, call, malaysiaAt, tomorrowAt };
