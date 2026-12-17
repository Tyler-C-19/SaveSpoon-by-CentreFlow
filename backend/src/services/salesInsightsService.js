const Listing = require('../models/Listing');
const Order = require('../models/Order');
const SalesRecord = require('../models/SalesRecord');
const { roundMoney } = require('./orderService');

// Days are Malaysia days (UTC+8); the server runs in UTC.
const TIME_ZONE_OFFSET_MS = 8 * 60 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;

// Today, the last 7 days and the last 30 days, each ending with today.
const PERIOD_DAYS = { today: 1, '7d': 7, '30d': 30 };
const BEST_SELLERS_LIMIT = 5;
// Orders that count as sold: placed and not cancelled, collected ones included.
const SOLD_STATUSES = ['pending', 'confirmed', 'completed'];
const COLLECTED = 'completed';

const RECORD_FIELDS = 'listing itemName discountedPrice pickupStart pickupEnd stockOffered sold';
const LISTING_FIELDS = 'title discountedPrice pickupStart pickupEnd quantityAvailable soldCount';

// The start of the Malaysia day `daysBack` days before the one `now` is in.
function startOfDay(now, daysBack = 0) {
  const local = now.getTime() + TIME_ZONE_OFFSET_MS;
  return new Date(local - (local % DAY_MS) - daysBack * DAY_MS - TIME_ZONE_OFFSET_MS);
}

// From the start of the period's first day to the end of today. A round counts on the day its
// pickup starts, so tomorrow's rounds (and their pre-orders) count tomorrow.
function periodRange(period, now = new Date()) {
  return { from: startOfDay(now, PERIOD_DAYS[period] - 1), to: startOfDay(now, -1) };
}

// The same item across rounds and listings: case and extra spaces ignored, like the same-name rule.
const itemKey = (name) => String(name ?? '').trim().replace(/\s+/g, ' ').toLowerCase();

const startedIn = ({ from, to }, date) => {
  const time = new Date(date).getTime();
  return time >= from.getTime() && time < to.getTime();
};

// Every selling round of the stall that started in the range: finished rounds saved as sales
// records, plus each listing's current round, because a round that ended but wasn't relisted yet
// lives only on its listing. Also returns all the stall's listings, to link items that still exist.
async function roundsFor(vendorId, range) {
  const [records, listings] = await Promise.all([
    SalesRecord.find({ vendor: vendorId, pickupStart: { $gte: range.from, $lt: range.to } }, RECORD_FIELDS),
    Listing.find({ vendor: vendorId }, LISTING_FIELDS),
  ]);
  const rounds = [
    ...records.map((record) => ({
      listing: String(record.listing),
      itemName: record.itemName,
      price: record.discountedPrice,
      pickupStart: new Date(record.pickupStart),
      pickupEnd: record.pickupEnd,
      offered: record.stockOffered,
      sold: record.sold,
    })),
    ...listings
      .filter((listing) => startedIn(range, listing.pickupStart))
      .map((listing) => {
        const sold = listing.soldCount ?? 0;
        return {
          listing: String(listing._id),
          itemName: listing.title,
          price: listing.discountedPrice,
          pickupStart: new Date(listing.pickupStart),
          pickupEnd: listing.pickupEnd,
          offered: sold + Math.max(listing.quantityAvailable ?? 0, 0),
          sold,
        };
      }),
  ].filter((round) => round.offered > 0);
  return { rounds, listings };
}

const sum = (rounds, value) => rounds.reduce((total, round) => total + value(round), 0);

// What a round took: what its orders paid, since the price can change while a round is on sale,
// plus the round's price for any units sold without an order (such as sample data).
const takings = (round) =>
  (round.paid ?? 0) + Math.max(round.sold - (round.paidUnits ?? 0), 0) * round.price;

// Each round's orders: how much they paid and for how many units.
function withOrders(rounds, orders) {
  const byRound = new Map();
  for (const order of orders) {
    if (!order.listing || !order.pickupEnd) continue;
    const key = `${order.listing}|${new Date(order.pickupEnd).getTime()}`;
    const found = byRound.get(key) ?? { paid: 0, paidUnits: 0 };
    found.paid += order.totalPrice ?? 0;
    found.paidUnits += order.quantity ?? 0;
    byRound.set(key, found);
  }
  return rounds.map((round) => {
    if (!round.pickupEnd) return round;
    const found = byRound.get(`${round.listing}|${new Date(round.pickupEnd).getTime()}`);
    return found ? { ...round, ...found } : round;
  });
}

function totals(rounds) {
  const itemsSold = sum(rounds, (round) => round.sold);
  const stockOffered = sum(rounds, (round) => round.offered);
  return {
    itemsSold,
    sales: roundMoney(sum(rounds, takings)),
    stockOffered,
    // Whole percent of the stock offered that sold; null when nothing was offered.
    soldShare: stockOffered > 0 ? Math.round((itemsSold / stockOffered) * 100) : null,
  };
}

// Items sold per item name across the rounds.
function soldByItem(rounds) {
  const byItem = new Map();
  for (const round of rounds) {
    const key = itemKey(round.itemName);
    const item = byItem.get(key) ?? { rounds: [], sold: 0, sales: 0 };
    item.rounds.push(round);
    item.sold += round.sold;
    item.sales += takings(round);
    byItem.set(key, item);
  }
  return byItem;
}

// Most sold first; ties go to more sales, then the item sold most recently, then A to Z. Each item
// links to its listing while one with that name still exists (the latest round's, if it does).
function bestSellers(rounds, listings, limit = BEST_SELLERS_LIMIT) {
  const listingIds = new Set(listings.map((listing) => String(listing._id)));
  const listingByKey = new Map(listings.map((listing) => [itemKey(listing.title), String(listing._id)]));
  return [...soldByItem(rounds).entries()]
    .filter(([, item]) => item.sold > 0)
    .map(([key, item]) => {
      const latest = item.rounds.reduce((a, b) => (b.pickupStart > a.pickupStart ? b : a));
      const lastSold = Math.max(...item.rounds.filter((round) => round.sold > 0).map((round) => round.pickupStart.getTime()));
      return {
        itemName: latest.itemName,
        sold: item.sold,
        sales: roundMoney(item.sales),
        listingId: listingIds.has(latest.listing) ? latest.listing : (listingByKey.get(key) ?? null),
        lastSold,
      };
    })
    .sort((a, b) => b.sold - a.sold || b.sales - a.sales || b.lastSold - a.lastSold || a.itemName.localeCompare(b.itemName))
    .slice(0, limit)
    .map(({ lastSold, ...item }) => item);
}

// Orders in the range as the vendor sees them: one checkout at the stall is one order, as the
// Orders tab groups them. Collected means every item in it was collected.
function orderCounts(orders) {
  const groups = new Map();
  for (const order of orders) {
    const key = order.checkoutId ?? String(order._id);
    groups.set(key, (groups.get(key) ?? true) && order.status === COLLECTED);
  }
  return { orders: groups.size, collected: [...groups.values()].filter(Boolean).length };
}

// The stall's figures for one period, with its best sellers. Never anything about customers.
async function salesSummary({ vendorId, period, now = new Date() }) {
  const range = periodRange(period, now);
  const [found, orders] = await Promise.all([
    roundsFor(vendorId, range),
    Order.find(
      { vendor: vendorId, pickupStart: { $gte: range.from, $lt: range.to }, status: { $in: SOLD_STATUSES } },
      'checkoutId status listing pickupEnd quantity totalPrice'
    ),
  ]);
  const rounds = withOrders(found.rounds, orders);
  const { listings } = found;
  return {
    period,
    from: range.from.toISOString(),
    to: range.to.toISOString(),
    ...totals(rounds),
    ...orderCounts(orders),
    bestSellers: bestSellers(rounds, listings),
  };
}

const oneDecimal = (value) => Math.round(value * 10) / 10;

// Earlier finished rounds of an item (by name) in the last 30 days: how many, and how much was
// offered and sold per round on average. The listing's current round isn't included.
async function previouslySold({ vendorId, listing, now = new Date() }) {
  const range = periodRange('30d', now);
  const key = itemKey(listing.title);
  const records = await SalesRecord.find(
    { vendor: vendorId, pickupStart: { $gte: range.from, $lt: range.to } },
    RECORD_FIELDS
  );
  const rounds = records.filter((record) => itemKey(record.itemName) === key && record.stockOffered > 0);
  if (!rounds.length) return { rounds: 0, averageSold: 0, averageOffered: 0, soldShare: null };
  const sold = rounds.reduce((total, record) => total + record.sold, 0);
  const offered = rounds.reduce((total, record) => total + record.stockOffered, 0);
  return {
    rounds: rounds.length,
    // A few sales over many rounds still reads as some sold, not none.
    averageSold: sold > 0 ? Math.max(0.1, oneDecimal(sold / rounds.length)) : 0,
    averageOffered: oneDecimal(offered / rounds.length),
    soldShare: Math.round((sold / offered) * 100),
  };
}

// Items sold in the last 30 days per item name, for ranking the stall page's best sellers.
async function soldLast30Days(vendorId, now = new Date()) {
  const { rounds } = await roundsFor(vendorId, periodRange('30d', now));
  return new Map([...soldByItem(rounds).entries()].map(([key, item]) => [key, item.sold]));
}

module.exports = {
  PERIOD_DAYS,
  BEST_SELLERS_LIMIT,
  startOfDay,
  periodRange,
  itemKey,
  salesSummary,
  previouslySold,
  soldLast30Days,
};
