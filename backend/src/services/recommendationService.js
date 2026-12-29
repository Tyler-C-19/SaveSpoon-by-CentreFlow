const Order = require('../models/Order');
const Favourite = require('../models/Favourite');
const Listing = require('../models/Listing');
const { createTaste } = require('./tasteService');
const { startOfDay } = require('./salesInsightsService');

const DAY_MS = 24 * 60 * 60 * 1000;
const HISTORY_DAYS = 60;
const ORDER_LIMIT = 50;
// Orders that count as placed: not cancelled and not waiting for a card payment.
const PLACED = ['pending', 'confirmed', 'completed'];
const COLLECTED = 'completed';

const taste = createTaste();

const unique = (values) => [...new Map(values.map((value) => [String(value), value])).values()];
const newest = (...dates) => dates.filter(Boolean).reduce((a, b) => (new Date(a) > new Date(b) ? a : b), null);

// What the score knows about the customer: favourites, stalls and categories they've collected from,
// food preferences and taste tags. [refreshTaste] works the tags out again when they're out of date.
async function scoreContext(user, { now = new Date(), refreshTaste = false, tasteTags = taste } = {}) {
  const since = new Date(now.getTime() - HISTORY_DAYS * DAY_MS);
  const [orders, favourites] = await Promise.all([
    Order.find({ customer: user._id, status: { $in: PLACED }, createdAt: { $gte: since } }, 'vendor category itemName status createdAt')
      .sort({ createdAt: -1 })
      .limit(ORDER_LIMIT),
    Favourite.find({ customer: user._id }, 'listing createdAt').sort({ createdAt: -1 }),
  ]);
  const collected = orders.filter((order) => order.status === COLLECTED);

  let tags = user.taste?.tags ?? [];
  if (refreshTaste) {
    tags = await tasteTags.tagsFor(user, {
      latest: newest(orders[0]?.createdAt, favourites[0]?.createdAt),
      loadNames: async () => {
        const saved = favourites.length
          ? await Listing.find({ _id: { $in: favourites.map((item) => item.listing) } }, 'title')
          : [];
        const titles = new Map(saved.map((listing) => [String(listing._id), listing.title]));
        return [
          ...orders.map((order) => ({ name: order.itemName, at: order.createdAt })),
          ...favourites.map((item) => ({ name: titles.get(String(item.listing)), at: item.createdAt })),
        ]
          .filter((item) => item.name)
          .sort((a, b) => new Date(b.at) - new Date(a.at))
          .map((item) => item.name);
      },
    });
  }

  return {
    favourites: favourites.map((item) => item.listing),
    stalls: unique(collected.map((order) => order.vendor)),
    categories: [...new Set(collected.map((order) => order.category).filter(Boolean))],
    prefs: { halalOnly: user.foodPrefs?.halalOnly === true, avoid: [...(user.foodPrefs?.avoid ?? [])] },
    tags,
  };
}

// Meals saved today per listing (Malaysia day), from orders placed today.
async function savedToday(now = new Date()) {
  const rows = await Order.aggregate([
    { $match: { status: { $in: PLACED }, createdAt: { $gte: startOfDay(now) } } },
    { $group: { _id: '$listing', saved: { $sum: '$quantity' } } },
    { $match: { saved: { $gt: 0 } } },
  ]);
  return { ids: rows.map((row) => row._id), counts: rows.map((row) => row.saved) };
}

module.exports = { scoreContext, savedToday, HISTORY_DAYS, PLACED };
