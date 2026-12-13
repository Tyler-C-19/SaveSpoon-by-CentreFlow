// Gemini and the database are replaced with mocks; nothing is sent to Google or saved.
const { test, beforeEach, afterEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const AdminSummary = require('../src/models/AdminSummary');
const {
  summarise, summaryFigures, parseSummary, saveLatest, getLatest, SummaryError,
} = require('../src/services/adminSummaryService');
const { buildOverview } = require('../src/services/adminStatsService');

const OVERVIEW = buildOverview({
  roles: [{ _id: 'customer', count: 5 }],
  newUsers: 1,
  listingsOnSale: 2,
  ordersToday: 1,
  statuses: [{ _id: 'completed', count: 2, quantity: 3, value: 12 }],
  series: [],
  cancels: [],
}, new Date('2026-12-07T04:00:00Z'), '1m');

const answer = (text) => ({ candidates: [{ content: { parts: [{ text }] } }] });
const lean = (doc) => ({ lean: async () => doc });

beforeEach(() => {
  mock.restoreAll();
  process.env.GEMINI_API_KEY = 'test-key';
});
afterEach(() => {
  delete process.env.GEMINI_API_KEY;
  delete process.env.GEMINI_MODEL;
});

test('only totals and the range are sent to Gemini', () => {
  const figures = summaryFigures({ ...OVERVIEW, extra: { email: 'someone@example.com' } });
  assert.deepEqual(Object.keys(figures).sort(), [
    'cancellations', 'completedOrderValueRM', 'insights', 'listingsOnSaleNow', 'mealsSaved', 'orders', 'previousPeriod', 'range', 'users',
  ]);
  assert.equal(figures.range, '1m');
  assert.equal(figures.orders.series.length, 30);
  assert.equal(JSON.stringify(figures).includes('@'), false);
});

test('the summary is requested with the figures and returned as plain text', async () => {
  const fetch = mock.method(globalThis, 'fetch', async () => ({
    ok: true,
    json: async () => answer('  Orders rose this month.\n\nMost cancels were changes of mind. '),
  }));

  assert.equal(await summarise(OVERVIEW), 'Orders rose this month.\nMost cancels were changes of mind.');
  const [url, options] = fetch.mock.calls[0].arguments;
  assert.ok(url.endsWith('/gemini-3.1-flash-lite:generateContent'));
  assert.equal(options.headers['x-goog-api-key'], 'test-key');
  const body = JSON.parse(options.body);
  assert.deepEqual(JSON.parse(body.contents[0].parts[0].text), summaryFigures(OVERVIEW));
  assert.equal(body.generationConfig.thinkingConfig.thinkingLevel, 'minimal');
});

test('a missing key, a failed request or an empty answer is an error', async () => {
  delete process.env.GEMINI_API_KEY;
  await assert.rejects(summarise(OVERVIEW), SummaryError);

  process.env.GEMINI_API_KEY = 'test-key';
  mock.method(globalThis, 'fetch', async () => ({ ok: false, status: 503 }));
  await assert.rejects(summarise(OVERVIEW), /503/);

  assert.throws(() => parseSummary({ candidates: [] }), SummaryError);
});

test('a busy answer from Gemini is tried once more, other errors are not', async () => {
  const replies = [{ ok: false, status: 503 }, { ok: true, status: 200, json: async () => answer('Trend: Steady.') }];
  const busy = mock.method(globalThis, 'fetch', async () => replies.shift());
  assert.equal(await summarise(OVERVIEW), 'Trend: Steady.');
  assert.equal(busy.mock.callCount(), 2);

  mock.restoreAll();
  const refused = mock.method(globalThis, 'fetch', async () => ({ ok: false, status: 400 }));
  await assert.rejects(summarise(OVERVIEW), /400/);
  assert.equal(refused.mock.callCount(), 1);
});

test('the answer keeps at most 3 points, without bullets or bold', () => {
  const text = '- **Trend:** Orders  rose 12%.\n\n* Watch: Cancels are up.\n• Next step: Check Roti House.\nExtra line.';
  assert.equal(parseSummary(answer(text)), 'Trend: Orders rose 12%.\nWatch: Cancels are up.\nNext step: Check Roti House.');
});

test('very long answers are cut short', () => {
  assert.equal(parseSummary(answer('a'.repeat(2000))).length, 700);
});

test('a new summary replaces the one saved before', async () => {
  const admin = { _id: new mongoose.Types.ObjectId(), name: 'SaveSpoon Admin' };
  const saved = { text: 'Steady.', range: '1w', figuresAt: new Date('2026-12-07T04:00:00Z'), createdByName: 'SaveSpoon Admin', updatedAt: new Date('2026-12-07T04:00:05Z') };
  const update = mock.method(AdminSummary, 'findOneAndUpdate', () => lean(saved));

  const result = await saveLatest({ text: 'Steady.', range: '1w', figuresAt: saved.figuresAt, admin });
  const [filter, fields, options] = update.mock.calls[0].arguments;
  assert.deepEqual(filter, { key: 'latest' });
  assert.equal(fields.createdBy, admin._id);
  assert.equal(options.upsert, true);
  assert.deepEqual(result, {
    summary: 'Steady.', range: '1w', figuresAt: saved.figuresAt, generatedAt: saved.updatedAt, generatedBy: 'SaveSpoon Admin',
  });
});

test('the latest summary is read back, or nothing when none was made', async () => {
  mock.method(AdminSummary, 'findOne', () => lean(null));
  assert.equal(await getLatest(), null);

  mock.restoreAll();
  mock.method(AdminSummary, 'findOne', () => lean({ text: 'Busy week.', range: '1w', figuresAt: new Date(), updatedAt: new Date() }));
  assert.equal((await getLatest()).summary, 'Busy week.');
});
