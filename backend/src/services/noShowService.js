const Order = require('../models/Order');

const MALAYSIA_OFFSET_MS = 8 * 60 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;
const RECENT_DAYS = 30;
const DAYS_SHOWN = 10;
const OPEN_STATUSES = ['pending', 'confirmed'];

// Midnight at the start of today, Malaysian time.
function startOfToday(now = new Date()) {
  const local = now.getTime() + MALAYSIA_OFFSET_MS;
  return new Date(local - (local % DAY_MS) - MALAYSIA_OFFSET_MS);
}

// A no-show is an order still waiting to be collected after its pickup day has ended. The vendor
// can mark it collected until then, so a late collection never counts.
function noShowFilter(customerId, now = new Date()) {
  return { customer: customerId, status: { $in: OPEN_STATUSES }, pickupEnd: { $lt: startOfToday(now) } };
}

const dayOf = (date) => new Date(new Date(date).getTime() + MALAYSIA_OFFSET_MS).toISOString().slice(0, 10);

// The latest days with no-shows, each with how many.
async function noShowsOf(customerId, now = new Date()) {
  const filter = noShowFilter(customerId, now);
  const [total, lastDays, days] = await Promise.all([
    Order.countDocuments(filter),
    Order.countDocuments({ ...filter, pickupEnd: { $lt: filter.pickupEnd.$lt, $gte: new Date(now.getTime() - RECENT_DAYS * DAY_MS) } }),
    Order.aggregate([
      { $match: filter },
      { $group: { _id: { $dateToString: { format: '%Y-%m-%d', date: '$pickupEnd', timezone: '+08:00' } }, count: { $sum: 1 } } },
      { $sort: { _id: -1 } },
      { $limit: DAYS_SHOWN },
    ]),
  ]);
  return { total, lastDays, days: RECENT_DAYS, dates: days.map((day) => ({ date: day._id, count: day.count })) };
}

module.exports = { startOfToday, noShowFilter, noShowsOf, dayOf, RECENT_DAYS };
