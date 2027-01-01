// These tests replace database calls with mocks and never connect to the shared database.
const { test, beforeEach, afterEach, mock } = require('node:test');
const assert = require('node:assert/strict');

const User = require('../src/models/User');
const Listing = require('../src/models/Listing');
const Order = require('../src/models/Order');
const {
  getOverview, buildOverview, getServerHealth, bucketStart, bucketList, dayStart, isRange,
} = require('../src/services/adminStatsService');

beforeEach(() => mock.restoreAll());
afterEach(() => delete process.env.RENDER_GIT_COMMIT);

const NOW = new Date('2026-12-07T04:30:00Z'); // Monday 7 Dec, 12:30 PM in Malaysia
const EMPTY = { roles: [], newUsers: 0, listingsOnSale: 0, ordersToday: 0, statuses: [], series: [], cancels: [] };
const connected = (command) => ({ readyState: 1, db: { admin: () => ({ command }) } });
const iso = (date) => date.toISOString();

function mockQueries({ firstOrderAt = null } = {}) {
  const calls = {
    userCount: mock.method(User, 'countDocuments', async () => 0),
    orderCount: mock.method(Order, 'countDocuments', async () => 0),
    listingCount: mock.method(Listing, 'countDocuments', async () => 0),
    orderAggregate: mock.method(Order, 'aggregate', async () => []),
  };
  mock.method(User, 'aggregate', async () => []);
  mock.method(Order, 'findOne', () => ({ sort: () => ({ lean: async () => (firstOrderAt ? { createdAt: firstOrderAt } : null) }) }));
  return calls;
}

test('buckets start on Malaysian hours, days, Monday weeks and months', () => {
  assert.equal(iso(bucketStart(NOW, 'hour')), '2026-12-07T04:00:00.000Z');
  assert.equal(iso(bucketStart(NOW, 'day')), '2026-12-06T16:00:00.000Z');
  assert.equal(iso(bucketStart(new Date('2026-12-06T15:59:00Z'), 'day')), '2026-12-05T16:00:00.000Z');
  assert.equal(iso(bucketStart(new Date('2026-12-06T10:00:00Z'), 'week')), '2026-11-29T16:00:00.000Z');
  assert.equal(iso(bucketStart(NOW, 'week')), '2026-12-06T16:00:00.000Z');
  assert.equal(iso(bucketStart(NOW, 'month')), '2026-11-30T16:00:00.000Z');
  assert.equal(iso(dayStart(NOW, 6)), '2026-11-30T16:00:00.000Z');
});

test('each range has the right number of chart buckets', () => {
  assert.equal(bucketList('1d', NOW).length, 24);
  assert.equal(bucketList('1w', NOW).length, 7);
  assert.equal(bucketList('1m', NOW).length, 30);
  assert.equal(bucketList('6m', NOW).length, 26);
  assert.equal(bucketList('all', NOW, null).length, 1);
  const months = bucketList('all', NOW, new Date('2026-10-15T00:00:00Z'));
  assert.deepEqual(months.map(iso), ['2026-09-30T16:00:00.000Z', '2026-10-31T16:00:00.000Z', '2026-11-30T16:00:00.000Z']);
});

test('only the five ranges are accepted', () => {
  for (const range of ['1d', '1w', '1m', '6m', 'all']) assert.equal(isRange(range), true);
  for (const range of ['7d', '', 'toString', '__proto__']) assert.equal(isRange(range), false);
});

test('the overview fills every bucket and status, even with no data', () => {
  const result = buildOverview(EMPTY, NOW, '1w');
  assert.equal(result.range, '1w');
  assert.equal(result.rangeStart, '2026-11-30T16:00:00.000Z');
  assert.deepEqual(result.orders.byStatus, { pending: 0, confirmed: 0, completed: 0, cancelled: 0 });
  assert.equal(result.orders.unit, 'day');
  assert.equal(result.orders.series.length, 7);
  assert.ok(result.orders.series.every((bucket) => bucket.count === 0 && bucket.meals === 0));
  assert.deepEqual(result.impact, { mealsSaved: 0, completedValue: 0 });
  assert.deepEqual(result.cancellations.customerByReason, {
    changed_mind: 0, ordered_by_mistake: 0, cannot_make_pickup: 0, other: 0, not_given: 0,
  });
  assert.equal(buildOverview(EMPTY, NOW, 'all').rangeStart, null);
});

test('the overview adds up users, orders, meals saved and cancellations', () => {
  const result = buildOverview({
    roles: [{ _id: 'customer', count: 12 }, { _id: 'vendor', count: 4 }, { _id: 'admin', count: 1 }],
    newUsers: 3,
    listingsOnSale: 9,
    ordersToday: 2,
    statuses: [
      { _id: 'pending', count: 2, quantity: 3, value: 10 },
      { _id: 'completed', count: 5, quantity: 8, value: 40.1 + 0.2 },
      { _id: 'cancelled', count: 4, quantity: 4, value: 20 },
    ],
    series: [{ _id: new Date('2026-12-06T16:00:00Z'), count: 2, meals: 3 }, { _id: new Date('2026-12-04T16:00:00Z'), count: 3, meals: 5 }],
    cancels: [
      { _id: { by: 'customer', reason: 'changed_mind' }, count: 2 },
      { _id: { by: 'customer' }, count: 1 },
      { _id: { by: 'vendor' }, count: 1 },
      { _id: { by: 'admin', reason: 'listing_removed' }, count: 2 },
    ],
  }, NOW, '1w');

  const { series: userSeries, ...users } = result.users;
  assert.deepEqual(users, { customers: 12, vendors: 4, admins: 1, newInRange: 3 });
  assert.equal(userSeries.length, 7);
  assert.equal(result.listings.onSaleNow, 9);
  assert.equal(result.orders.today, 2);
  assert.equal(result.orders.inRange, 11);
  assert.deepEqual(result.orders.series.map((bucket) => bucket.count), [0, 0, 0, 0, 3, 0, 2]);
  assert.deepEqual(result.orders.series.map((bucket) => bucket.meals), [0, 0, 0, 0, 5, 0, 3]);
  assert.deepEqual(result.impact, { mealsSaved: 8, completedValue: 40.3 });
  assert.equal(result.cancellations.total, 4);
  assert.equal(result.cancellations.customerByReason.changed_mind, 2);
  assert.equal(result.cancellations.customerByReason.not_given, 1);
  assert.equal(result.cancellations.byVendor, 1);
  assert.equal(result.cancellations.bySaveSpoon, 2, 'not counted as a customer who gave no reason');
});

test('a range limits orders, sign-ups and cancellations to its period', async () => {
  const { userCount, orderCount, listingCount, orderAggregate } = mockQueries();

  await getOverview(NOW, '1m');
  const start = '2026-11-07T16:00:00.000Z';
  assert.equal(iso(userCount.mock.calls[0].arguments[0].createdAt.$gte), start);
  assert.equal(iso(orderCount.mock.calls[0].arguments[0].createdAt.$gte), '2026-12-06T16:00:00.000Z');
  assert.deepEqual(listingCount.mock.calls[0].arguments[0], {
    status: 'active', quantityAvailable: { $gt: 0 }, pickupEnd: { $gt: NOW }, vendorSuspended: { $ne: true },
  });

  const pipelines = orderAggregate.mock.calls.map((entry) => entry.arguments[0]);
  const current = pipelines.filter((pipeline) => pipeline[0].$match.createdAt.$lt === undefined);
  assert.equal(current.length, 5);
  assert.ok(current.every((pipeline) => iso(pipeline[0].$match.createdAt.$gte) === start));
  const grouped = pipelines.find((pipeline) => pipeline[1].$group._id.$dateTrunc);
  assert.deepEqual(grouped[1].$group._id.$dateTrunc, {
    date: '$createdAt', unit: 'day', timezone: 'Asia/Kuala_Lumpur', startOfWeek: 'monday',
  });
  assert.ok(pipelines.some((pipeline) => pipeline[0].$match.status === 'cancelled'));
});

test('the previous period is the same length just before the range', async () => {
  const { userCount, orderAggregate } = mockQueries();

  const result = await getOverview(NOW, '1w');
  const previous = orderAggregate.mock.calls.map((entry) => entry.arguments[0]).find((pipeline) => pipeline[0].$match.createdAt.$lt);
  assert.equal(iso(previous[0].$match.createdAt.$gte), '2026-11-23T16:00:00.000Z');
  assert.equal(iso(previous[0].$match.createdAt.$lt), '2026-11-30T16:00:00.000Z');
  assert.equal(iso(userCount.mock.calls[1].arguments[0].createdAt.$lt), '2026-11-30T16:00:00.000Z');
  assert.deepEqual(result.previous, { orders: 0, newUsers: 0, mealsSaved: 0, completedValue: 0 });
});

test('all time has no start date, no previous period and groups by month from the first order', async () => {
  const { userCount, orderAggregate } = mockQueries({ firstOrderAt: new Date('2026-11-02T00:00:00Z') });

  const result = await getOverview(NOW, 'all');
  assert.equal(userCount.mock.calls.length, 1);
  assert.equal(userCount.mock.calls[0].arguments[0].createdAt, undefined);
  assert.ok(orderAggregate.mock.calls.every((entry) => entry.arguments[0][0].$match.createdAt === undefined));
  assert.equal(result.previous, null);
  assert.equal(result.orders.unit, 'month');
  assert.equal(result.orders.series.length, 2);
});

test('insights, top vendors and the sign-up trend are worked out from the figures', () => {
  const result = buildOverview({
    ...EMPTY,
    statuses: [
      { _id: 'completed', count: 3, quantity: 6, value: 30 },
      { _id: 'pending', count: 1, quantity: 1, value: 6 },
      { _id: 'cancelled', count: 1, quantity: 2, value: 10 },
    ],
    previousStatuses: [{ _id: 'completed', count: 2, quantity: 2, value: 9.5 }],
    previousNewUsers: 4,
    userSeries: [{ _id: new Date('2026-12-06T16:00:00Z'), count: 2 }],
    topVendors: [{ _id: 'v1', stallName: 'Warung Pak Din', orders: 4, completed: 3, completedValue: 30.004 }],
    pickupHours: [{ _id: 12, count: 3 }],
  }, NOW, '1w');

  assert.deepEqual(result.insights, { averageOrderValue: 9, itemsPerOrder: 1.8, cancellationRate: 20, busiestPickupHour: 12 });
  assert.deepEqual(result.previous, { orders: 2, newUsers: 4, mealsSaved: 2, completedValue: 9.5 });
  assert.deepEqual(result.topVendors, [{ stallName: 'Warung Pak Din', orders: 4, completed: 3, completedValue: 30 }]);
  assert.deepEqual(result.users.series.map((bucket) => bucket.count), [0, 0, 0, 0, 0, 0, 2]);

  const empty = buildOverview(EMPTY, NOW, '1w');
  assert.deepEqual(empty.insights, { averageOrderValue: 0, itemsPerOrder: 0, cancellationRate: 0, busiestPickupHour: null });
  assert.deepEqual(empty.topVendors, []);
});

test('a connected database reports its ping time', async () => {
  const command = mock.fn(async () => ({ ok: 1 }));
  const health = await getServerHealth({ connection: connected(command) });
  assert.deepEqual(command.mock.calls[0].arguments, [{ ping: 1 }]);
  assert.equal(health.database.connected, true);
  assert.equal(typeof health.database.pingMs, 'number');
  assert.equal(typeof health.uptimeSeconds, 'number');
  assert.equal(typeof health.memory.usedMb, 'number');
  assert.ok(Date.parse(health.startedAt) <= Date.parse(health.checkedAt));
});

test('a failed ping or closed connection shows the database as not connected', async () => {
  const failed = await getServerHealth({ connection: connected(async () => { throw new Error('down'); }) });
  assert.deepEqual(failed.database, { connected: false, pingMs: null });

  const closed = await getServerHealth({ connection: { readyState: 0 } });
  assert.deepEqual(closed.database, { connected: false, pingMs: null });
});

test('the deployed commit shows in short form when Render provides it', async () => {
  assert.equal((await getServerHealth({ connection: { readyState: 0 } })).commit, null);
  process.env.RENDER_GIT_COMMIT = '0ffb33d1234567890abcdef';
  assert.equal((await getServerHealth({ connection: { readyState: 0 } })).commit, '0ffb33d');
});

test('card checkouts never paid for, or still being paid, are not counted as orders', async () => {
  const { orderCount, orderAggregate } = mockQueries();

  await getOverview(NOW, '1w');

  const filters = [orderCount.mock.calls[0].arguments[0], ...orderAggregate.mock.calls.map((entry) => entry.arguments[0][0].$match)];
  assert.ok(filters.length > 5);
  for (const filter of filters) {
    assert.deepEqual(filter.paymentStatus, { $nin: ['awaiting_payment', 'payment_failed'] });
  }
});
