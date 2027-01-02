const crypto = require('node:crypto');
const mongoose = require('mongoose');
const Listing = require('../models/Listing');
const Vendor = require('../models/Vendor');
const Order = require('../models/Order');
const notifications = require('./notificationService');
const { withPickupCodes } = require('./pickupCodeService');
const { onSaleFilter } = require('./onSale');
const { oneAtATime } = require('./oneAtATime');
const { rateUntil } = require('./ratingService');

const LISTING_GONE = 'LISTING_GONE';
const SOLD_OUT = 'SOLD_OUT';
const PICKUP_ENDED = 'PICKUP_ENDED';
const NOT_ENOUGH_STOCK = 'NOT_ENOUGH_STOCK';

const GONE = { status: 404, code: LISTING_GONE, error: 'This item is no longer available.' };

const soldOut = (title) => ({
  status: 409,
  code: SOLD_OUT,
  error: `Sorry, ${title} has just sold out.`,
});

const pickupEnded = (title) => ({
  status: 409,
  code: PICKUP_ENDED,
  error: `Pickup for ${title} has ended.`,
});

const notEnoughStock = (title, available) => ({
  status: 409,
  code: NOT_ENOUGH_STOCK,
  available,
  error: `Only ${available} ${title} left. Choose ${available} or fewer and try again.`,
});

const roundMoney = (value) => Math.round(value * 100) / 100;

// What the orders come to without the cancelled ones; all of them if every one is cancelled.
function ordersTotal(orders) {
  const kept = orders.filter((order) => order.status !== 'cancelled');
  return roundMoney((kept.length ? kept : orders).reduce((sum, order) => sum + order.totalPrice, 0));
}

const isDuplicateKey = (err) => err?.code === 11000;

function unavailableProblem(listing, now = new Date()) {
  if (!listing || !['active', 'sold_out'].includes(listing.status) || listing.vendorSuspended === true) return GONE;
  if (listing.pickupEnd <= now) return pickupEnded(listing.title);
  if (listing.status === 'sold_out' || listing.quantityAvailable <= 0) return soldOut(listing.title);
  return null;
}

function reservationProblem(listing, now = new Date()) {
  return unavailableProblem(listing, now)
    || notEnoughStock(listing.title, listing.quantityAvailable);
}

async function findLiveListing(listingId) {
  if (!mongoose.isValidObjectId(listingId)) return {};
  const listing = await Listing.findById(listingId);
  if (!listing) return {};
  const vendor = await Vendor.findById(listing.vendor);
  return vendor ? { listing, vendor } : {};
}

// Stock and the sales count change in one atomic update, so concurrent orders can't oversell.
function reserveStock(listingId, quantity, now = new Date()) {
  return Listing.findOneAndUpdate(
    { _id: listingId, ...onSaleFilter(now, { $gte: quantity }) },
    { $inc: { quantityAvailable: -quantity, soldCount: quantity } },
    { returnDocument: 'after' }
  );
}

function releaseStock(listingId, quantity) {
  return Listing.updateOne(
    { _id: listingId },
    { $inc: { quantityAvailable: quantity, soldCount: -quantity } }
  );
}

function orderFields({ customer, listing, vendor, quantity, requestId, checkoutId }) {
  return {
    customer,
    vendor: vendor._id,
    listing: listing._id,
    requestId,
    checkoutId,
    itemName: listing.title,
    category: listing.category,
    imageThumbUrl: listing.imageThumbUrl ?? undefined,
    stallName: vendor.stallName,
    pickupAddress: vendor.address,
    pickupStart: listing.pickupStart,
    pickupEnd: listing.pickupEnd,
    quantity,
    unitPrice: listing.discountedPrice,
    originalUnitPrice: listing.originalPrice,
    totalPrice: roundMoney(listing.discountedPrice * quantity),
  };
}

// Pay at Pickup unless the customer chose card, which the server checks again here.
function placeOrder(request) {
  return oneAtATime(`order:${request.customer}`, () => placeOneOrder(request));
}

async function placeOneOrder({ customer, listingId, quantity, requestId, paymentMethod = 'pay_at_pickup' }) {
  const payments = require('./paymentService');
  const earlier = await Order.findOne({ customer, requestId });
  if (earlier) return { order: earlier, repeated: true, payment: await payments.resumePayment([earlier]) };

  const { listing, vendor } = await findLiveListing(listingId);
  if (!listing) return { problem: GONE };

  const card = paymentMethod === 'card';
  if (card) {
    const problem = payments.cardProblem({ vendors: [vendor], total: roundMoney(listing.discountedPrice * quantity) });
    if (problem) return { problem: { status: 409, code: payments.CARD_UNAVAILABLE, error: problem } };
  }

  const reserved = await reserveStock(listing._id, quantity);
  if (!reserved) {
    return { problem: reservationProblem(await Listing.findById(listing._id)) };
  }

  let order;
  try {
    order = await Order.create({
      ...orderFields({ customer, listing, vendor, quantity, requestId }),
      ...payments.paymentFields(paymentMethod, [listing.pickupEnd]),
    });
  } catch (err) {
    await releaseStock(listing._id, quantity);
    if (!isDuplicateKey(err)) throw err;
    const found = await Order.findOne({ customer, requestId });
    return { order: found, repeated: true, payment: await payments.resumePayment([found]) };
  }
  if (!card) return { order };

  try {
    return { order, payment: await payments.startPayment({ customer, orders: [order], requestId }) };
  } catch (err) {
    console.error('Starting a card payment failed:', err.message);
    await Order.deleteOne({ _id: order._id, status: 'awaiting_payment' });
    await releaseStock(listing._id, quantity);
    return { problem: { status: 502, code: payments.CARD_FAILED, error: payments.CARD_START_ERROR } };
  }
}

const ORDER_TABS = ['all', 'upcoming', 'history', 'cancelled'];
const OPEN_STATUSES = ['pending', 'confirmed'];
const ORDER_AGAIN_SIZE = 6;
// How many past items are checked for Order Again before giving up.
const ORDER_AGAIN_LOOKBACK = 50;

const ORDER_FIELDS = 'itemName category imageThumbUrl stallName pickupAddress pickupStart pickupEnd quantity unitPrice originalUnitPrice totalPrice status checkoutId createdAt cancelledAt cancelledBy cancelReason cancelNote confirmedAt arriveAround arriveChanges pickupCode paymentMethod paymentStatus paymentFailure paymentIntentId refundedAt cardBrand cardLast4 completedAt rating';
const CARD_FIELDS = 'title description category isHalal originalPrice discountedPrice quantityAvailable soldCount pickupStart pickupEnd allergens otherAllergens imageUrl imageThumbUrl status createdAt vendor location';

// Upcoming: still to collect. History: finished, cancelled, or the pickup window has passed.
function orderTabQuery(tab, customer, now = new Date()) {
  if (tab === 'upcoming') {
    return {
      filter: { customer, status: { $in: OPEN_STATUSES }, pickupEnd: { $gt: now } },
      sort: { pickupStart: 1, pickupEnd: 1, _id: 1 },
    };
  }
  if (tab === 'cancelled') {
    // A failed card payment isn't a cancelled order; it stays in All and History.
    return {
      filter: { customer, status: 'cancelled', paymentStatus: { $ne: 'payment_failed' } },
      sort: { createdAt: -1, _id: -1 },
    };
  }
  if (tab === 'history') {
    return {
      filter: {
        customer,
        $or: [{ status: { $nin: OPEN_STATUSES } }, { pickupEnd: { $lte: now } }],
      },
      sort: { createdAt: -1, _id: -1 },
    };
  }
  return { filter: { customer }, sort: { createdAt: -1, _id: -1 } };
}

const SHOWN_FIELDS = ORDER_FIELDS.split(' ');

// A checkout's orders from one stall form one bundle; an order placed on its own is a bundle of one.
function bundleKey(order) {
  return order.checkoutId ? `${order.vendor}:${order.checkoutId}` : `order:${order._id}`;
}

// Customers never get a vendor's ID, so the key the app sees is a hash of it.
function publicBundleKey(key) {
  return crypto.createHash('sha256').update(String(key)).digest('base64url').slice(0, 16);
}

function shownOrder(order) {
  const shown = { _id: order._id, listingId: order.listing };
  for (const field of SHOWN_FIELDS) if (order[field] !== undefined) shown[field] = order[field];
  shown.rateUntil = rateUntil(order);
  return shown;
}

function bundleView(key, orders) {
  const [first] = orders;
  return {
    key: publicBundleKey(key),
    stallName: first.stallName,
    checkoutId: first.checkoutId ?? null,
    totalPrice: ordersTotal(orders),
    orders,
  };
}

// Bundles are paged as a whole, so one bundle never splits across pages.
function bundlePipeline(tab, customer, { page = 1, pageSize = 20, now = new Date() } = {}) {
  const { filter } = orderTabQuery(tab, customer, now);
  return [
    // A card order still being paid for isn't placed yet; one never paid shows as Payment Failed.
    { $match: { ...filter, $nor: [{ status: 'awaiting_payment' }] } },
    { $sort: { createdAt: 1, _id: 1 } },
    {
      $group: {
        _id: {
          $cond: [
            { $ifNull: ['$checkoutId', false] },
            { $concat: [{ $toString: '$vendor' }, ':', '$checkoutId'] },
            { $concat: ['order:', { $toString: '$_id' }] },
          ],
        },
        orders: { $push: '$$ROOT' },
        firstPickup: { $min: '$pickupStart' },
        lastPlaced: { $max: '$createdAt' },
      },
    },
    { $sort: tab === 'upcoming' ? { firstPickup: 1, _id: 1 } : { lastPlaced: -1, _id: -1 } },
    { $skip: (page - 1) * pageSize },
    { $limit: pageSize + 1 },
  ];
}

async function listOrders({ customer, tab, page, pageSize, now = new Date() }) {
  const found = await Order.aggregate(bundlePipeline(tab, customer, { page, pageSize, now }));
  const rows = found.slice(0, pageSize);
  const coded = await withPickupCodes(rows.flatMap((row) => row.orders), now);
  const byId = new Map(coded.map((order) => [String(order._id), shownOrder(order)]));
  const bundles = rows.map((row) =>
    bundleView(row._id, row.orders.map((order) => byId.get(String(order._id))))
  );
  return {
    bundles,
    orders: bundles.flatMap((bundle) => bundle.orders),
    hasMore: found.length > pageSize,
  };
}

// The bundle an order belongs to, with each order's cancel deadline, for the bundle page.
async function findOwnBundle(customer, orderId, now = new Date()) {
  if (!mongoose.isValidObjectId(orderId)) return null;
  const order = await Order.findOne({ _id: orderId, customer }, 'vendor checkoutId status', { lean: true });
  if (!order || order.status === 'awaiting_payment') return null;
  const members = order.checkoutId
    ? await Order.find(
      {
        customer,
        vendor: order.vendor,
        checkoutId: order.checkoutId,
        $nor: [{ status: 'awaiting_payment' }],
      },
      `${ORDER_FIELDS} vendor customer listing`,
      { sort: { createdAt: 1, _id: 1 }, lean: true }
    )
    : await Order.find({ _id: order._id, customer }, `${ORDER_FIELDS} vendor customer listing`, { lean: true });
  if (!members.length) return null;
  const coded = await withPickupCodes(members, now);
  const orders = coded.map((member) => {
    const shown = shownOrder(member);
    shown.cancelUntil = cancelUntil(member, now);
    shown.arrivalSavesLeft = arrivalSavesLeft(member);
    return shown;
  });
  return bundleView(bundleKey(order), orders);
}

function findOwnOrder(customer, orderId) {
  if (!mongoose.isValidObjectId(orderId)) return null;
  return Order.findOne({ _id: orderId, customer }, `${ORDER_FIELDS} listing`, { lean: true });
}

// Listings the customer ordered before that can be ordered now, most recently ordered first.
async function orderAgainListings(customer, now = new Date()) {
  const ordered = await Order.aggregate([
    { $match: { customer } },
    { $group: { _id: '$listing', lastOrdered: { $max: '$createdAt' } } },
    { $sort: { lastOrdered: -1, _id: 1 } },
    { $limit: ORDER_AGAIN_LOOKBACK },
  ]);
  if (ordered.length === 0) return [];

  const ids = ordered.map((item) => String(item._id));
  const listings = await Listing.find(
    { _id: { $in: ids }, ...onSaleFilter(now) },
    CARD_FIELDS,
    { lean: true }
  );
  const vendors = await Vendor.find(
    { _id: { $in: listings.map((listing) => listing.vendor) } },
    'stallName acceptsCard',
    { lean: true }
  );
  const stalls = new Map(vendors.map((vendor) => [String(vendor._id), vendor]));

  return listings
    .filter((listing) => stalls.has(String(listing.vendor)))
    .sort((a, b) => ids.indexOf(String(a._id)) - ids.indexOf(String(b._id)))
    .slice(0, ORDER_AGAIN_SIZE)
    .map(({ vendor, location, ...listing }) => ({
      ...listing,
      location: location?.coordinates,
      stallName: stalls.get(String(vendor)).stallName,
      acceptsCard: stalls.get(String(vendor)).acceptsCard === true,
    }));
}

const CANCEL_GRACE_MS = 5 * 60 * 1000;
const CANCEL_LIMIT = 5;
const CANCEL_LIMIT_WINDOW_MS = 24 * 60 * 60 * 1000;
const CANCEL_LIMIT_CODE = 'CANCEL_LIMIT';

const ORDER_NOT_FOUND_PROBLEM = { status: 404, error: "We couldn't find this order." };

// Open orders can be cancelled before pickup starts, or within a few minutes of ordering,
// but never once pickup has ended.
function cancellableFilter(now = new Date()) {
  return {
    status: { $in: OPEN_STATUSES },
    pickupEnd: { $gt: now },
    $or: [
      { pickupStart: { $gt: now } },
      { createdAt: { $gt: new Date(now.getTime() - CANCEL_GRACE_MS) } },
    ],
  };
}

function cancelUntil(order, now = new Date()) {
  if (!OPEN_STATUSES.includes(order.status)) return null;
  const start = order.pickupStart && new Date(order.pickupStart).getTime();
  const end = order.pickupEnd && new Date(order.pickupEnd).getTime();
  const placed = order.createdAt && new Date(order.createdAt).getTime();
  if (!start || !end) return null;
  const until = Math.min(Math.max(start, placed ? placed + CANCEL_GRACE_MS : 0), end);
  return until > now.getTime() ? new Date(until) : null;
}

// A newly placed order with its cancel deadline, for the Order Placed page.
function withCancelUntil(order, now = new Date()) {
  if (!order) return order;
  const plain = order.toObject ? order.toObject() : order;
  return { ...plain, cancelUntil: cancelUntil(plain, now), arrivalSavesLeft: arrivalSavesLeft(plain) };
}

// Newly placed orders for the Order Placed page, with their pickup codes.
async function placedOrders(orders, now = new Date()) {
  return (await withPickupCodes(orders, now)).map((order) => withCancelUntil(order, now));
}

function cancelClosedProblem(order, now = new Date()) {
  if (order.status === 'cancelled') {
    return { status: 409, code: 'ALREADY_CANCELLED', error: 'This order is already cancelled.' };
  }
  if (order.status === 'completed') {
    return { status: 409, code: 'ORDER_COMPLETED', error: 'This order has already been collected.' };
  }
  if (new Date(order.pickupEnd) <= now) {
    return { status: 409, code: PICKUP_ENDED, error: 'Pickup for this order has ended.' };
  }
  return {
    status: 409,
    code: 'PICKUP_STARTED',
    error: 'Pickup has started, so this order can no longer be cancelled.',
  };
}

function waitLabel(ms) {
  const minutes = Math.max(1, Math.ceil(ms / 60000));
  if (minutes < 60) return minutes === 1 ? '1 minute' : `${minutes} minutes`;
  const hours = Math.ceil(minutes / 60);
  return hours === 1 ? '1 hour' : `${hours} hours`;
}

// Orders cancelled together share one cancelledAt, so a whole checkout counts once.
async function cancelLimitProblem(customer, now = new Date()) {
  const since = new Date(now.getTime() - CANCEL_LIMIT_WINDOW_MS);
  const recent = await Order.aggregate([
    { $match: { customer, cancelledBy: 'customer', cancelledAt: { $gt: since } } },
    { $group: { _id: '$cancelledAt' } },
    { $sort: { _id: -1 } },
    { $limit: CANCEL_LIMIT },
  ]);
  if (recent.length < CANCEL_LIMIT) return null;
  const freeAt = new Date(recent[CANCEL_LIMIT - 1]._id).getTime() + CANCEL_LIMIT_WINDOW_MS;
  return {
    status: 429,
    code: CANCEL_LIMIT_CODE,
    error: `You can cancel up to ${CANCEL_LIMIT} times in 24 hours. Try again in about ${waitLabel(freeAt - now.getTime())}.`,
  };
}

// Stock goes back only to the round the order came from, so a later round is never changed.
function returnStock(order) {
  return Listing.updateOne(
    { _id: order.listing, pickupEnd: order.pickupEnd, soldCount: { $gte: order.quantity } },
    { $inc: { quantityAvailable: order.quantity, soldCount: -order.quantity } }
  );
}

async function cancelOne({ customer, orderId, reason, now }) {
  const changes = { status: 'cancelled', cancelledAt: now, cancelledBy: 'customer' };
  if (reason) changes.cancelReason = reason;
  // Matching only cancellable orders means a repeated request can't return stock twice.
  const cancelled = await Order.findOneAndUpdate(
    { _id: orderId, customer, ...cancellableFilter(now) },
    { $set: changes },
    { returnDocument: 'after' }
  );
  if (cancelled) {
    await returnStock(cancelled);
    // A card order paid online is refunded in full.
    await require('./paymentService').refundOrder(cancelled);
  }
  return cancelled;
}

function publicOrder(order) {
  const { customer, vendor, listing, requestId, pickupCode, ...rest } = order.toObject ? order.toObject() : order;
  // refundOrder sets the new payment status on the document after it was read.
  if (order.paymentStatus !== undefined) rest.paymentStatus = order.paymentStatus;
  return rest;
}

async function cancelOrder({
  customer, orderId, reason, wholeCheckout = false, wholeBundle = false, now = new Date(),
}) {
  if (!mongoose.isValidObjectId(orderId)) return { problem: ORDER_NOT_FOUND_PROBLEM };
  const order = await Order.findOne({ _id: orderId, customer });
  if (!order) return { problem: ORDER_NOT_FOUND_PROBLEM };
  if (!cancelUntil(order, now)) return { problem: cancelClosedProblem(order, now) };

  const limited = await cancelLimitProblem(customer, now);
  if (limited) return { problem: limited };

  const first = await cancelOne({ customer, orderId: order._id, reason, now });
  if (!first) {
    const latest = (await Order.findOne({ _id: order._id, customer })) ?? order;
    return { problem: cancelClosedProblem(latest, now) };
  }

  const cancelled = [first];
  const skipped = [];
  if ((wholeCheckout || wholeBundle) && order.checkoutId) {
    const others = await Order.find({
      customer,
      checkoutId: order.checkoutId,
      ...(wholeCheckout ? {} : { vendor: order.vendor }),
      _id: { $ne: order._id },
      status: { $in: OPEN_STATUSES },
      pickupEnd: { $gt: now },
    });
    for (const other of others) {
      const done = await cancelOne({ customer, orderId: other._id, reason, now });
      if (done) cancelled.push(done);
      else skipped.push(other);
    }
  }
  notifications.inBackground(() => notifications.orderCancelled(cancelled));
  return { cancelled: cancelled.map(publicOrder), skipped: skipped.map(publicOrder) };
}

const CHECKOUT_ITEM_FIELDS = 'itemName quantity stallName status createdAt pickupStart pickupEnd';

// Adds when the order can be cancelled until, and the other open orders from its checkout.
async function withCancelInfo(found, customer, now = new Date()) {
  const [order] = await withPickupCodes([found], now);
  const until = cancelUntil(order, now);
  let checkoutOrders = [];
  if (until && order.checkoutId) {
    const others = await Order.find(
      {
        customer,
        checkoutId: order.checkoutId,
        _id: { $ne: order._id },
        status: { $in: OPEN_STATUSES },
        pickupEnd: { $gt: now },
      },
      CHECKOUT_ITEM_FIELDS,
      { sort: { createdAt: 1, _id: 1 }, lean: true }
    );
    checkoutOrders = others.map((other) => ({
      _id: other._id,
      itemName: other.itemName,
      quantity: other.quantity,
      stallName: other.stallName,
      canCancel: Boolean(cancelUntil(other, now)),
    }));
  }
  // The other open orders the same pickup QR covers (same checkout, same stall).
  let sameQrOrders = [];
  if (order.pickupCode && order.checkoutId) {
    const sharing = await Order.find(
      {
        customer,
        pickupCode: order.pickupCode,
        _id: { $ne: order._id },
        status: { $in: OPEN_STATUSES },
        pickupEnd: { $gt: now },
      },
      'itemName quantity',
      { sort: { createdAt: 1, _id: 1 }, lean: true }
    );
    sameQrOrders = sharing.map(({ _id, itemName, quantity }) => ({ _id, itemName, quantity }));
  }
  const { listing, ...shown } = order;
  return {
    ...shown,
    listingId: listing,
    cancelUntil: until,
    rateUntil: rateUntil(order),
    checkoutOrders,
    sameQrOrders,
    otherCancellable: checkoutOrders.filter((other) => other.canCancel).length,
    arrivalSavesLeft: arrivalSavesLeft(order),
  };
}

const ARRIVAL_SAVES = 3;
const ARRIVAL_LIMIT_CODE = 'ARRIVAL_LIMIT';
const ARRIVAL_LIMIT_ERROR = "Your arrival time can't be changed again.";
const MINUTE_MS = 60 * 1000;

function arrivalSavesLeft(order) {
  return Math.max(0, ARRIVAL_SAVES - (order.arriveChanges ?? 0));
}

const floorMinute = (date) => new Date(Math.floor(new Date(date).getTime() / MINUTE_MS) * MINUTE_MS);

// The earliest and latest arrival a customer can choose: from now (or pickup start) to pickup end.
function arrivalRange(order, now = new Date()) {
  const start = new Date(order.pickupStart);
  const earliest = floorMinute(now) > start ? floorMinute(now) : start;
  return { earliest, latest: new Date(order.pickupEnd) };
}

function arrivalClosedProblem(order, now = new Date()) {
  if (OPEN_STATUSES.includes(order.status) && new Date(order.pickupEnd) > now) return null;
  return {
    status: 409,
    code: 'ARRIVAL_CLOSED',
    error: "This order can't have an arrival time any more.",
  };
}

// Setting, changing and clearing each count as one save, up to ARRIVAL_SAVES in all.
async function setArrival({ customer, orderId, arriveAround, now = new Date() }) {
  if (!mongoose.isValidObjectId(orderId)) return { problem: ORDER_NOT_FOUND_PROBLEM };
  const order = await Order.findOne({ _id: orderId, customer });
  if (!order) return { problem: ORDER_NOT_FOUND_PROBLEM };
  const closed = arrivalClosedProblem(order, now);
  if (closed) return { problem: closed };

  const value = arriveAround === null ? null : floorMinute(arriveAround);
  const current = order.arriveAround ? new Date(order.arriveAround).getTime() : null;
  if ((value?.getTime() ?? null) === current) {
    return { order: publicOrder(order), arrivalSavesLeft: arrivalSavesLeft(order) };
  }

  if (value) {
    const { earliest, latest } = arrivalRange(order, now);
    if (value < earliest || value > latest) {
      return {
        problem: {
          status: 400,
          code: 'ARRIVAL_OUTSIDE',
          error: `Choose a time between ${notifications.timeLabel(earliest)} and ${notifications.timeLabel(latest)}.`,
        },
      };
    }
  }
  if (arrivalSavesLeft(order) === 0) {
    return { problem: { status: 409, code: ARRIVAL_LIMIT_CODE, error: ARRIVAL_LIMIT_ERROR } };
  }

  const changes = value ? { $set: { arriveAround: value } } : { $unset: { arriveAround: '' } };
  const updated = await Order.findOneAndUpdate(
    {
      _id: order._id,
      customer,
      status: { $in: OPEN_STATUSES },
      pickupEnd: { $gt: now },
      $or: [{ arriveChanges: { $exists: false } }, { arriveChanges: { $lt: ARRIVAL_SAVES } }],
    },
    { ...changes, $inc: { arriveChanges: 1 } },
    { returnDocument: 'after' }
  );
  if (!updated) {
    const latest = (await Order.findOne({ _id: order._id, customer })) ?? order;
    return {
      problem: arrivalClosedProblem(latest, now)
        ?? { status: 409, code: ARRIVAL_LIMIT_CODE, error: ARRIVAL_LIMIT_ERROR },
    };
  }
  const alsoSet = await setCheckoutArrival(updated, value, now);
  notifications.inBackground(() => notifications.stallOrdersChanged([updated.vendor]));
  return { order: publicOrder(updated), arrivalSavesLeft: arrivalSavesLeft(updated), alsoSet };
}

// The vendor sees one checkout's orders as one card, so one arrival time covers
// every open order from that vendor in the checkout. They share the save count;
// an order whose pickup window doesn't include the time is left as it was.
async function setCheckoutArrival(order, value, now = new Date()) {
  if (!order.checkoutId) return [];
  const others = await Order.find({
    _id: { $ne: order._id },
    customer: order.customer,
    vendor: order.vendor,
    checkoutId: order.checkoutId,
    status: { $in: OPEN_STATUSES },
    pickupEnd: { $gt: now },
  });
  const changed = [];
  for (const other of others) {
    if (value) {
      const { earliest, latest } = arrivalRange(other, now);
      if (value < earliest || value > latest) continue;
    }
    const changes = value ? { $set: { arriveAround: value } } : { $unset: { arriveAround: '' } };
    changes.$max = { arriveChanges: order.arriveChanges };
    await Order.updateOne({ _id: other._id }, changes);
    changed.push(String(other._id));
  }
  return changed;
}

module.exports = {
  ARRIVAL_SAVES,
  ARRIVAL_LIMIT_CODE,
  ARRIVAL_LIMIT_ERROR,
  arrivalRange,
  arrivalSavesLeft,
  setArrival,
  CANCEL_GRACE_MS,
  CANCEL_LIMIT,
  CANCEL_LIMIT_CODE,
  cancellableFilter,
  cancelUntil,
  withCancelUntil,
  placedOrders,
  cancelOrder,
  withCancelInfo,
  ORDER_TABS,
  ORDER_AGAIN_SIZE,
  orderTabQuery,
  bundlePipeline,
  publicBundleKey,
  listOrders,
  findOwnOrder,
  findOwnBundle,
  orderAgainListings,
  GONE,
  LISTING_GONE,
  SOLD_OUT,
  PICKUP_ENDED,
  NOT_ENOUGH_STOCK,
  unavailableProblem,
  reservationProblem,
  findLiveListing,
  reserveStock,
  releaseStock,
  returnStock,
  orderFields,
  placeOrder,
  isDuplicateKey,
  roundMoney,
  ordersTotal,
};
