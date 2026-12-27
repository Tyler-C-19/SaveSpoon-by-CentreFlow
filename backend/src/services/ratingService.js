const mongoose = require('mongoose');
const Order = require('../models/Order');
const Vendor = require('../models/Vendor');
const notifications = require('./notificationService');

const MIN_STARS = 1;
const MAX_STARS = 5;
const RATING_DAYS = 3;
const RATING_WINDOW_MS = RATING_DAYS * 24 * 60 * 60 * 1000;

const STARS_ERROR = `Choose ${MIN_STARS} to ${MAX_STARS} stars.`;
const NOT_COLLECTED = 'NOT_COLLECTED';
const RATING_CLOSED = 'RATING_CLOSED';
const OWN_STALL = 'OWN_STALL';
const ALREADY_RATED = 'ALREADY_RATED';

const NOT_FOUND_PROBLEM = { status: 404, error: "We couldn't find this order." };
const NOT_COLLECTED_PROBLEM = {
  status: 409,
  code: NOT_COLLECTED,
  error: 'You can rate this stall once your order is collected.',
};
const RATING_CLOSED_PROBLEM = {
  status: 409,
  code: RATING_CLOSED,
  error: `Ratings can only be given for ${RATING_DAYS} days after collection.`,
};
const ALREADY_RATED_PROBLEM = { status: 409, code: ALREADY_RATED, error: "You've already rated this order." };
const OWN_STALL_PROBLEM = { status: 403, code: OWN_STALL, error: "You can't rate your own stall." };

const isStars = (value) => Number.isInteger(value) && value >= MIN_STARS && value <= MAX_STARS;

// Until when a collected order can be rated. A rating is given once and can't be changed.
function rateUntil(order) {
  if (order?.status !== 'completed' || !order.completedAt) return null;
  return new Date(new Date(order.completedAt).getTime() + RATING_WINDOW_MS);
}

// One visit is a checkout's orders from one stall, or an order placed on its own.
const visitKey = {
  $cond: [
    { $ifNull: ['$checkoutId', false] },
    { $concat: [{ $toString: '$customer' }, ':', '$checkoutId'] },
    { $concat: ['order:', { $toString: '$_id' }] },
  ],
};

function stallRatingPipeline(vendor) {
  return [
    { $match: { vendor, status: 'completed', rating: { $gte: MIN_STARS } } },
    { $group: { _id: visitKey, stars: { $max: '$rating' } } },
    { $group: { _id: null, average: { $avg: '$stars' }, count: { $sum: 1 } } },
  ];
}

async function refreshStallRating(vendor) {
  const [summary] = await Order.aggregate(stallRatingPipeline(vendor));
  if (!summary?.count) {
    await Vendor.updateOne({ _id: vendor }, { $set: { ratingCount: 0 }, $unset: { ratingAverage: 1 } });
    return { ratingAverage: null, ratingCount: 0 };
  }
  const rating = { ratingAverage: Math.round(summary.average * 10) / 10, ratingCount: summary.count };
  await Vendor.updateOne({ _id: vendor }, { $set: rating });
  return rating;
}

// What customers and the stall itself see: the average and how many ratings, never who rated.
const stallRating = (vendor) => ({
  ratingAverage: vendor?.ratingAverage ?? null,
  ratingCount: vendor?.ratingCount ?? 0,
});

async function rateOrder({ customer, orderId, stars, now = new Date() }) {
  if (!mongoose.isValidObjectId(orderId)) return { problem: NOT_FOUND_PROBLEM };
  const order = await Order.findOne({ _id: orderId, customer }, 'vendor checkoutId status', { lean: true });
  if (!order || order.status === 'awaiting_payment') return { problem: NOT_FOUND_PROBLEM };

  const visitFilter = order.checkoutId
    ? { customer, vendor: order.vendor, checkoutId: order.checkoutId, status: 'completed' }
    : { _id: order._id, customer, status: 'completed' };
  const collected = await Order.find(visitFilter, 'status completedAt rating', { lean: true });
  if (!collected.length) return { problem: NOT_COLLECTED_PROBLEM };
  if (collected.some((visit) => visit.rating)) return { problem: ALREADY_RATED_PROBLEM };

  const until = collected
    .map(rateUntil)
    .filter(Boolean)
    .reduce((latest, date) => (!latest || date > latest ? date : latest), null);
  if (!until || until <= now) return { problem: RATING_CLOSED_PROBLEM };

  if (await Vendor.exists({ _id: order.vendor, user: customer })) return { problem: OWN_STALL_PROBLEM };

  const orderIds = collected.map(({ _id }) => _id);
  const { modifiedCount } = await Order.updateMany(
    { _id: { $in: orderIds }, customer, rating: { $exists: false } },
    { $set: { rating: stars, ratedAt: now } }
  );
  if (!modifiedCount) return { problem: ALREADY_RATED_PROBLEM };
  await refreshStallRating(order.vendor);
  // Open screens follow at once: the stall's Vendor Home, the customer's other phones.
  notifications.inBackground(() => notifications.stallOrdersChanged([order.vendor]));
  notifications.inBackground(() => notifications.resync([customer]));
  return { rating: stars, ratedAt: now, rateUntil: until, orderIds };
}

module.exports = {
  MIN_STARS,
  MAX_STARS,
  RATING_DAYS,
  RATING_WINDOW_MS,
  STARS_ERROR,
  NOT_COLLECTED,
  RATING_CLOSED,
  OWN_STALL,
  ALREADY_RATED,
  isStars,
  rateUntil,
  stallRatingPipeline,
  refreshStallRating,
  stallRating,
  rateOrder,
};
