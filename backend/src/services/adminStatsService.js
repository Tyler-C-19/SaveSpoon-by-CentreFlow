const mongoose = require('mongoose');
const User = require('../models/User');
const Listing = require('../models/Listing');
const Order = require('../models/Order');
const { CANCEL_REASONS, HIDDEN_FROM_VENDOR } = require('../models/Order');
const { onSaleFilter } = require('./onSale');

const TIME_ZONE = 'Asia/Kuala_Lumpur';
const ZONE_OFFSET_MS = 8 * 60 * 60 * 1000;
const HOUR_MS = 60 * 60 * 1000;
const DAY_MS = 24 * HOUR_MS;
const ORDER_STATUSES = ['pending', 'confirmed', 'completed', 'cancelled'];
const PING_TIMEOUT_MS = 3000;

// Each range: how far back it goes and how the orders chart groups it.
const RANGES = {
  '1d': { unit: 'hour', buckets: 24 },
  '1w': { unit: 'day', buckets: 7 },
  '1m': { unit: 'day', buckets: 30 },
  '6m': { unit: 'week', buckets: 26 },
  all: { unit: 'month', buckets: null },
};
const DEFAULT_RANGE = '1w';

// Malaysia is UTC+8 with no daylight saving, so shifting by 8 hours gives local calendar fields.
const toLocal = (date) => new Date(date.getTime() + ZONE_OFFSET_MS);
const fromLocal = (local) => new Date(local.getTime() - ZONE_OFFSET_MS);

function bucketStart(date, unit) {
  const local = toLocal(date);
  if (unit === 'hour') return new Date(Math.floor(date.getTime() / HOUR_MS) * HOUR_MS);
  const day = Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), local.getUTCDate());
  if (unit === 'day') return fromLocal(new Date(day));
  if (unit === 'week') {
    const sinceMonday = (local.getUTCDay() + 6) % 7;
    return fromLocal(new Date(day - sinceMonday * DAY_MS));
  }
  return fromLocal(new Date(Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), 1)));
}

function addBuckets(start, unit, count) {
  if (unit === 'hour') return new Date(start.getTime() + count * HOUR_MS);
  if (unit === 'day') return new Date(start.getTime() + count * DAY_MS);
  if (unit === 'week') return new Date(start.getTime() + count * 7 * DAY_MS);
  const local = toLocal(start);
  return fromLocal(new Date(Date.UTC(local.getUTCFullYear(), local.getUTCMonth() + count, 1)));
}

function dayStart(now, daysBack = 0) {
  return addBuckets(bucketStart(now, 'day'), 'day', -daysBack);
}

function rangeStart(range, now, firstOrderAt) {
  const { unit, buckets } = RANGES[range];
  const current = bucketStart(now, unit);
  if (buckets) return addBuckets(current, unit, -(buckets - 1));
  return firstOrderAt ? bucketStart(firstOrderAt, unit) : current;
}

function bucketList(range, now, firstOrderAt) {
  const { unit } = RANGES[range];
  const last = bucketStart(now, unit);
  const list = [];
  for (let start = rangeStart(range, now, firstOrderAt); start <= last; start = addBuckets(start, unit, 1)) {
    list.push(start);
  }
  return list;
}

const countsById = (rows) => new Map(rows.map((row) => [row._id, row]));
const roundMoney = (value) => Math.round(value * 100) / 100;
const roundTo = (value, places) => Math.round(value * 10 ** places) / 10 ** places;
const sumOf = (rows, field) => rows.reduce((sum, row) => sum + (row[field] ?? 0), 0);

function seriesOf(rows, buckets, fields = ['count']) {
  const byStart = new Map(rows.map((row) => [new Date(row._id).getTime(), row]));
  return buckets.map((start) => {
    const row = byStart.get(start.getTime());
    return { start: start.toISOString(), ...Object.fromEntries(fields.map((field) => [field, row?.[field] ?? 0])) };
  });
}

function impactOf(statusRows) {
  const completed = statusRows.find((row) => row._id === 'completed');
  return { mealsSaved: completed?.quantity ?? 0, completedValue: roundMoney(completed?.value ?? 0) };
}

function insightsOf(statusRows, pickupHours) {
  const active = statusRows.filter((row) => row._id !== 'cancelled');
  const orders = sumOf(active, 'count');
  const total = sumOf(statusRows, 'count');
  const cancelled = statusRows.find((row) => row._id === 'cancelled')?.count ?? 0;
  return {
    averageOrderValue: orders ? roundMoney(sumOf(active, 'value') / orders) : 0,
    itemsPerOrder: orders ? roundTo(sumOf(active, 'quantity') / orders, 1) : 0,
    cancellationRate: total ? roundTo((cancelled / total) * 100, 1) : 0,
    busiestPickupHour: pickupHours[0]?._id ?? null,
  };
}

function buildOverview({
  roles, newUsers, listingsOnSale, ordersToday, statuses, series, cancels, firstOrderAt,
  userSeries = [], previousStatuses = null, previousNewUsers = null, topVendors = [], pickupHours = [],
}, now, range = DEFAULT_RANGE) {
  const roleCounts = countsById(roles);
  const statusRows = countsById(statuses);

  const byStatus = Object.fromEntries(ORDER_STATUSES.map((status) => [status, statusRows.get(status)?.count ?? 0]));

  const customerByReason = Object.fromEntries(CANCEL_REASONS.map((reason) => [reason, 0]));
  customerByReason.not_given = 0;
  let byVendor = 0;
  let bySaveSpoon = 0;
  for (const { _id: { by, reason }, count } of cancels) {
    if (by === 'vendor') byVendor += count;
    else if (by === 'admin' || by === 'system') bySaveSpoon += count;
    else if (CANCEL_REASONS.includes(reason)) customerByReason[reason] += count;
    else customerByReason.not_given += count;
  }

  const buckets = bucketList(range, now, firstOrderAt);
  return {
    generatedAt: now.toISOString(),
    range,
    rangeStart: range === 'all' ? null : buckets[0].toISOString(),
    users: {
      customers: roleCounts.get('customer')?.count ?? 0,
      vendors: roleCounts.get('vendor')?.count ?? 0,
      admins: roleCounts.get('admin')?.count ?? 0,
      newInRange: newUsers,
      series: seriesOf(userSeries, buckets),
    },
    listings: { onSaleNow: listingsOnSale },
    orders: {
      today: ordersToday,
      inRange: ORDER_STATUSES.reduce((sum, status) => sum + byStatus[status], 0),
      byStatus,
      unit: RANGES[range].unit,
      series: seriesOf(series, buckets, ['count', 'meals']),
    },
    impact: impactOf(statuses),
    previous: previousStatuses && {
      orders: sumOf(previousStatuses, 'count'),
      newUsers: previousNewUsers,
      ...impactOf(previousStatuses),
    },
    insights: insightsOf(statuses, pickupHours),
    topVendors: topVendors.map((row) => ({
      stallName: row.stallName,
      orders: row.orders,
      completed: row.completed,
      completedValue: roundMoney(row.completedValue),
    })),
    cancellations: {
      total: byStatus.cancelled,
      customerByReason,
      byVendor,
      bySaveSpoon,
    },
  };
}

const isRange = (value) => Object.hasOwn(RANGES, value);

// A card checkout still being paid for, or never paid, isn't an order.
const PLACED = { paymentStatus: { $nin: HIDDEN_FROM_VENDOR } };

async function getOverview(now = new Date(), range = DEFAULT_RANGE) {
  const { unit } = RANGES[range];
  let firstOrderAt = null;
  if (range === 'all') {
    const first = await Order.findOne(PLACED, { createdAt: 1 }).sort({ createdAt: 1 }).lean();
    firstOrderAt = first?.createdAt ?? null;
  }
  const start = range === 'all' ? null : rangeStart(range, now);
  const inRange = start ? { createdAt: { $gte: start } } : {};
  const previousStart = start && addBuckets(start, unit, -RANGES[range].buckets);
  const inPrevious = start && { createdAt: { $gte: previousStart, $lt: start } };
  const placedInRange = { ...PLACED, ...inRange };
  const people = { role: { $in: ['customer', 'vendor'] } };
  const byBucket = { $dateTrunc: { date: '$createdAt', unit, timezone: TIME_ZONE, startOfWeek: 'monday' } };
  const byStatusGroup = { $group: { _id: '$status', count: { $sum: 1 }, quantity: { $sum: '$quantity' }, value: { $sum: '$totalPrice' } } };
  const isCompleted = { $eq: ['$status', 'completed'] };

  const [
    roles, newUsers, listingsOnSale, ordersToday, statuses, series, cancels,
    userSeries, previousStatuses, previousNewUsers, topVendors, pickupHours,
  ] = await Promise.all([
    User.aggregate([{ $group: { _id: '$role', count: { $sum: 1 } } }]),
    User.countDocuments({ ...people, ...inRange }),
    Listing.countDocuments(onSaleFilter(now)),
    Order.countDocuments({ ...PLACED, createdAt: { $gte: dayStart(now) } }),
    Order.aggregate([{ $match: placedInRange }, byStatusGroup]),
    Order.aggregate([
      { $match: placedInRange },
      { $group: { _id: byBucket, count: { $sum: 1 }, meals: { $sum: { $cond: [isCompleted, '$quantity', 0] } } } },
    ]),
    Order.aggregate([
      { $match: { ...placedInRange, status: 'cancelled' } },
      { $group: { _id: { by: '$cancelledBy', reason: '$cancelReason' }, count: { $sum: 1 } } },
    ]),
    User.aggregate([{ $match: { ...people, ...inRange } }, { $group: { _id: byBucket, count: { $sum: 1 } } }]),
    inPrevious ? Order.aggregate([{ $match: { ...PLACED, ...inPrevious } }, byStatusGroup]) : null,
    inPrevious ? User.countDocuments({ ...people, ...inPrevious }) : null,
    Order.aggregate([
      { $match: placedInRange },
      {
        $group: {
          _id: '$vendor',
          stallName: { $last: '$stallName' },
          orders: { $sum: 1 },
          completed: { $sum: { $cond: [isCompleted, 1, 0] } },
          completedValue: { $sum: { $cond: [isCompleted, '$totalPrice', 0] } },
        },
      },
      { $sort: { orders: -1, completedValue: -1 } },
      { $limit: 5 },
    ]),
    Order.aggregate([
      { $match: { ...placedInRange, status: { $ne: 'cancelled' } } },
      { $group: { _id: { $hour: { date: '$pickupStart', timezone: TIME_ZONE } }, count: { $sum: 1 } } },
      { $sort: { count: -1, _id: 1 } },
      { $limit: 1 },
    ]),
  ]);
  return buildOverview({
    roles, newUsers, listingsOnSale, ordersToday, statuses, series, cancels, firstOrderAt,
    userSeries, previousStatuses, previousNewUsers, topVendors, pickupHours,
  }, now, range);
}

async function pingDatabase(connection) {
  if (connection.readyState !== 1 || !connection.db) return { connected: false, pingMs: null };
  const started = process.hrtime.bigint();
  try {
    await Promise.race([
      connection.db.admin().command({ ping: 1 }),
      new Promise((resolve, reject) => setTimeout(() => reject(new Error('timeout')), PING_TIMEOUT_MS).unref()),
    ]);
    return { connected: true, pingMs: Math.round(Number(process.hrtime.bigint() - started) / 1e6) };
  } catch {
    return { connected: false, pingMs: null };
  }
}

const toMb = (bytes) => Math.round(bytes / (1024 * 1024));

async function getServerHealth({ connection = mongoose.connection, now = new Date() } = {}) {
  const uptimeSeconds = Math.round(process.uptime());
  const memory = process.memoryUsage();
  return {
    status: 'ok',
    checkedAt: now.toISOString(),
    startedAt: new Date(now.getTime() - uptimeSeconds * 1000).toISOString(),
    uptimeSeconds,
    database: await pingDatabase(connection),
    memory: { usedMb: toMb(memory.rss), heapUsedMb: toMb(memory.heapUsed) },
    commit: process.env.RENDER_GIT_COMMIT ? process.env.RENDER_GIT_COMMIT.slice(0, 7) : null,
  };
}

module.exports = {
  getOverview,
  buildOverview,
  getServerHealth,
  bucketStart,
  bucketList,
  dayStart,
  isRange,
  RANGES,
  DEFAULT_RANGE,
};
