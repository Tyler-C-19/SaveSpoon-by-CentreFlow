const mongoose = require('mongoose');
const Order = require('../models/Order');
const Listing = require('../models/Listing');
const User = require('../models/User');
const SalesRecord = require('../models/SalesRecord');
const notifications = require('./notificationService');
const payments = require('./paymentService');
const { roundMoney, ordersTotal, PICKUP_ENDED } = require('./orderService');

const { HIDDEN_FROM_VENDOR } = Order;

const VENDOR_TABS = ['all', 'upcoming', 'history'];
const OPEN_STATUSES = ['pending', 'confirmed'];
const TIME_ZONE_OFFSET_MS = 8 * 60 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;

const ORDER_NOT_FOUND = { status: 404, error: "We couldn't find this order." };
const NO_ORDER_FOR_CODE = {
  status: 404,
  code: 'NO_ORDER_FOR_CODE',
  error: 'No open order with this code at your stall.',
};

const PUBLIC_FIELDS = [
  '_id', 'listing', 'checkoutId', 'itemName', 'category', 'imageThumbUrl', 'stallName', 'pickupAddress',
  'pickupStart', 'pickupEnd', 'quantity', 'unitPrice', 'totalPrice', 'status', 'createdAt', 'confirmedAt',
  'cancelledAt', 'cancelledBy', 'cancelReason', 'cancelNote', 'arriveAround', 'paymentMethod', 'paymentStatus',
];

const isOpen = (order, now) => OPEN_STATUSES.includes(order.status) && new Date(order.pickupEnd) > now;

const toId = (value) => new mongoose.Types.ObjectId(String(value));

// A short reference for talking about an order, e.g. "#A1B2C3".
function orderRef(id) {
  return `#${String(id).slice(-6).toUpperCase()}`;
}

function firstName(name) {
  return String(name ?? '').trim().split(/\s+/)[0] || 'Customer';
}

function publicOrder(order, now = new Date()) {
  const plain = order.toObject ? order.toObject() : order;
  const picked = {};
  for (const field of PUBLIC_FIELDS) {
    if (plain[field] !== undefined) picked[field] = plain[field];
  }
  return {
    ...picked,
    ref: orderRef(plain._id),
    canConfirm: plain.status === 'pending' && new Date(plain.pickupEnd) > now,
    canCancel: isOpen(plain, now),
  };
}

async function customerNames(orders) {
  const ids = [...new Set(orders.map((order) => String(order.customer)))];
  if (!ids.length) return new Map();
  const users = await User.find({ _id: { $in: ids } }).select('name');
  return new Map(users.map((user) => [String(user._id), firstName(user.name)]));
}

// Upcoming: still to collect. History: finished, cancelled, or the pickup window has passed.
function vendorTabMatch(tab, vendorId, now = new Date(), listingId = null) {
  const match = { vendor: toId(vendorId) };
  if (listingId) match.listing = toId(listingId);
  if (tab === 'upcoming') {
    match.status = { $in: OPEN_STATUSES };
    match.pickupEnd = { $gt: now };
  } else if (tab === 'history') {
    match.$or = [{ status: { $nin: OPEN_STATUSES } }, { pickupEnd: { $lte: now } }];
  }
  return match;
}

// Orders from one checkout are shown together, so the stall sees what one customer collects.
function vendorGroupPipeline(tab, vendorId, { now = new Date(), listingId = null, page = 1, pageSize = 20 } = {}) {
  return [
    { $match: vendorTabMatch(tab, vendorId, now, listingId) },
    // Card orders still being paid for, or never paid, aren't the vendor's orders.
    { $match: { paymentStatus: { $nin: HIDDEN_FROM_VENDOR } } },
    { $sort: { pickupStart: 1, createdAt: 1, _id: 1 } },
    {
      $group: {
        _id: { $ifNull: ['$checkoutId', { $toString: '$_id' }] },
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

function groupView(key, orders, names, now) {
  const [first] = orders;
  return {
    key,
    customerName: names.get(String(first.customer)) ?? 'Customer',
    totalPrice: ordersTotal(orders),
    orders: orders.map((order) => publicOrder(order, now)),
  };
}

async function listVendorOrders({ vendorId, tab, listingId, page, pageSize, now = new Date() }) {
  const found = await Order.aggregate(vendorGroupPipeline(tab, vendorId, { now, listingId, page, pageSize }));
  const rows = found.slice(0, pageSize);
  const names = await customerNames(rows.flatMap((row) => row.orders));
  return {
    groups: rows.map((row) => groupView(row._id, row.orders, names, now)),
    hasMore: found.length > pageSize,
  };
}

async function findVendorOrder(vendorId, orderId) {
  if (!mongoose.isValidObjectId(orderId)) return null;
  const order = await Order.findOne({ _id: orderId, vendor: vendorId });
  return order && !HIDDEN_FROM_VENDOR.includes(order.paymentStatus) ? order : null;
}

function groupOrders(vendorId, order) {
  if (!order.checkoutId) return [order];
  return Order.find(
    { vendor: vendorId, checkoutId: order.checkoutId },
    null,
    { sort: { pickupStart: 1, createdAt: 1, _id: 1 } }
  );
}

const itemKey = (order) => `${order.listing}:${new Date(order.pickupEnd).getTime()}`;

// Open orders for the same items and pickup round outside the given orders, for "Sold out".
async function sameItemOrders(vendorId, orders, now = new Date()) {
  const open = orders.filter((order) => isOpen(order, now));
  if (!open.length) return [];
  const keys = new Set(open.map(itemKey));
  const ids = new Set(orders.map((order) => String(order._id)));
  const found = await Order.find({
    vendor: vendorId,
    listing: { $in: [...new Set(open.map((order) => String(order.listing)))] },
    status: { $in: OPEN_STATUSES },
    pickupEnd: { $gt: now },
  });
  return found.filter((order) => keys.has(itemKey(order)) && !ids.has(String(order._id)));
}

// The order with the rest of its checkout from this stall.
async function vendorOrderDetails({ vendorId, orderId, now = new Date() }) {
  const order = await findVendorOrder(vendorId, orderId);
  if (!order) return { problem: ORDER_NOT_FOUND };
  const orders = await groupOrders(vendorId, order);
  const names = await customerNames(orders);
  const others = await sameItemOrders(vendorId, orders, now);
  const group = groupView(order.checkoutId ?? String(order._id), orders, names, now);
  group.orders = group.orders.map((item) => ({
    ...item,
    otherOpenForItem: others.filter((other) => itemKey(other) === itemKey(item)).length,
  }));
  return { group, orderId: String(order._id) };
}

function endOfToday(now = new Date()) {
  const local = now.getTime() + TIME_ZONE_OFFSET_MS;
  return new Date(local - (local % DAY_MS) + DAY_MS - TIME_ZONE_OFFSET_MS);
}

function listingFilter(listingId) {
  return listingId ? { listing: listingId } : {};
}

// When an order is wanted: the customer's arrival time if they gave one, otherwise the start of
// its pickup window.
function wantedAt(order) {
  return new Date(order.arriveAround ?? order.pickupStart).getTime();
}

// What today's open orders add up to, per item: "3 x Nasi Campur Set". Soonest wanted first (an
// item is as soon as its earliest order), then most first, then A to Z. Each item also
// says when its portions are wanted: `times` lists how many from when, soonest first,
// with `arrival` true for a customer's arrival time and false for the pickup window opening.
// Times only, never who ordered.
function itemsToPrepare(orders) {
  const byItem = new Map();
  for (const order of orders) {
    const key = String(order.listing ?? order.itemName);
    const item = byItem.get(key) ?? { itemName: order.itemName, quantity: 0, wanted: Infinity, times: new Map() };
    item.quantity += order.quantity;
    const at = wantedAt(order);
    item.wanted = Math.min(item.wanted, at);
    const arrival = order.arriveAround != null;
    const slot = `${at}|${arrival}`;
    const time = item.times.get(slot) ?? { quantity: 0, at, arrival };
    time.quantity += order.quantity;
    item.times.set(slot, time);
    byItem.set(key, item);
  }
  return [...byItem.values()]
    .sort((a, b) => a.wanted - b.wanted || b.quantity - a.quantity || a.itemName.localeCompare(b.itemName))
    .map(({ itemName, quantity, times }) => ({
      itemName,
      quantity,
      times: [...times.values()]
        .sort((a, b) => a.at - b.at || Number(a.arrival) - Number(b.arrival))
        .map((time) => ({ quantity: time.quantity, at: new Date(time.at).toISOString(), arrival: time.arrival })),
    }));
}

// Open orders to collect before the end of today, and every pending order still to confirm.
async function todaySummary({ vendorId, listingId = null, now = new Date() }) {
  const open = await Order.find(
    { vendor: vendorId, ...listingFilter(listingId), status: { $in: OPEN_STATUSES }, pickupEnd: { $gt: now } },
    'status totalPrice pickupStart arriveAround listing itemName quantity paymentMethod'
  );
  const end = endOfToday(now);
  const today = open.filter((order) => new Date(order.pickupStart) < end);
  // "To collect" is the money still to take at the stall, so card orders (already paid) don't add to it.
  const dueAtPickup = today.filter((order) => order.paymentMethod !== 'card');
  return {
    toCollect: today.length,
    value: roundMoney(dueAtPickup.reduce((sum, order) => sum + order.totalPrice, 0)),
    // Only sent when true: the Cancel All dialog then says card payments are refunded.
    ...(today.some((order) => order.paymentMethod === 'card') ? { paidByCard: true } : {}),
    pending: open.filter((order) => order.status === 'pending').length,
    toPrepare: itemsToPrepare(today),
  };
}

function closedProblem(order, now = new Date()) {
  if (order.status === 'cancelled') {
    return { status: 409, code: 'ALREADY_CANCELLED', error: 'This order was cancelled.' };
  }
  if (order.status === 'completed') {
    return { status: 409, code: 'ORDER_COMPLETED', error: 'This order has already been collected.' };
  }
  if (new Date(order.pickupEnd) <= now) {
    return { status: 409, code: PICKUP_ENDED, error: 'Pickup for this order has ended.' };
  }
  return null;
}

// The stall may be signed in on more than one phone: its other open pages reload too.
function tellStallPhones(vendorId) {
  notifications.inBackground(() => notifications.stallOrdersChanged([vendorId]));
}

function confirmOne(vendorId, orderId, now) {
  return Order.findOneAndUpdate(
    { _id: orderId, vendor: vendorId, status: 'pending', pickupEnd: { $gt: now } },
    { $set: { status: 'confirmed', confirmedAt: now } },
    { returnDocument: 'after' }
  );
}

async function confirmEach(vendorId, orders, now) {
  const confirmed = [];
  for (const order of orders) {
    const done = await confirmOne(vendorId, order._id, now);
    if (done) confirmed.push(done);
  }
  if (confirmed.length) {
    notifications.inBackground(() => notifications.orderConfirmed(confirmed));
    tellStallPhones(vendorId);
  }
  return confirmed;
}

// Confirming twice is harmless: an order that is already confirmed is simply left as it is.
async function confirmOrder({ vendorId, orderId, wholeGroup = false, now = new Date() }) {
  const order = await findVendorOrder(vendorId, orderId);
  if (!order) return { problem: ORDER_NOT_FOUND };
  const targets = wholeGroup
    ? (await groupOrders(vendorId, order)).filter((item) => item.status === 'pending' && isOpen(item, now))
    : [order];
  const confirmed = await confirmEach(vendorId, targets.filter((item) => item.status === 'pending'), now);
  if (!confirmed.length && !wholeGroup) {
    const latest = (await findVendorOrder(vendorId, order._id)) ?? order;
    const problem = closedProblem(latest, now);
    if (problem) return { problem };
  }
  return { confirmed: confirmed.map((item) => publicOrder(item, now)) };
}

async function confirmAllPending({ vendorId, listingId = null, now = new Date() }) {
  const pending = await Order.find(
    { vendor: vendorId, ...listingFilter(listingId), status: 'pending', pickupEnd: { $gt: now } },
    null,
    { sort: { pickupStart: 1, _id: 1 } }
  );
  const confirmed = await confirmEach(vendorId, pending, now);
  return { confirmed: confirmed.map((item) => publicOrder(item, now)) };
}

// The order a scanned or typed pickup code opens, searching this stall only. A code is
// only unique among a stall's open orders, so an open order wins, then the latest one still to
// collect after its pickup ended, then the latest collected or cancelled one, to say so.
async function findByCode({ vendorId, code, now = new Date() }) {
  const found = await Order.find(
    { vendor: vendorId, pickupCode: code, paymentStatus: { $nin: HIDDEN_FROM_VENDOR } },
    'status pickupEnd',
    { sort: { pickupEnd: -1, _id: -1 }, limit: 20 }
  );
  const order = found.find((item) => isOpen(item, now))
    ?? found.find((item) => OPEN_STATUSES.includes(item.status))
    ?? found.find((item) => item.status === 'completed')
    ?? found[0];
  if (!order) return { problem: NO_ORDER_FOR_CODE };
  if (!OPEN_STATUSES.includes(order.status)) return { problem: closedProblem(order, now) ?? NO_ORDER_FOR_CODE };
  return { orderId: String(order._id), pickupEnded: !isOpen(order, now) };
}

function collectOne(vendorId, orderId, now) {
  return Order.findOneAndUpdate(
    { _id: orderId, vendor: vendorId, status: { $in: OPEN_STATUSES } },
    { $set: { status: 'completed', completedAt: now } },
    { returnDocument: 'after' }
  );
}

// Mark Collected: from pending or confirmed, before, during or after the pickup window
// (the app warns once it has ended). Collecting twice is harmless: nothing changes the second time.
async function collectOrder({ vendorId, orderId, wholeGroup = false, now = new Date() }) {
  const order = await findVendorOrder(vendorId, orderId);
  if (!order) return { problem: ORDER_NOT_FOUND };
  const targets = wholeGroup ? await groupOrders(vendorId, order) : [order];
  const collected = [];
  for (const target of targets.filter((item) => OPEN_STATUSES.includes(item.status))) {
    const done = await collectOne(vendorId, target._id, now);
    if (done) collected.push(done);
  }
  if (!collected.length && !wholeGroup) {
    const latest = (await findVendorOrder(vendorId, order._id)) ?? order;
    if (latest.status === 'cancelled') return { problem: closedProblem(latest, now) };
  }
  if (collected.length) {
    notifications.inBackground(() => notifications.pickupVerified(collected));
    tellStallPhones(vendorId);
  }
  return { collected: collected.map((item) => publicOrder(item, now)) };
}

// Stock goes back to the round the order came from. "Sold out" reverses the sale but leaves
// nothing to order. An earlier round's sales record is corrected instead of today's stock.
async function returnForVendor(order, reason) {
  const soldOut = reason === 'sold_out';
  const current = await Listing.updateOne(
    { _id: order.listing, pickupEnd: order.pickupEnd, soldCount: { $gte: order.quantity } },
    soldOut
      ? { $inc: { soldCount: -order.quantity }, $set: { quantityAvailable: 0 } }
      : { $inc: { quantityAvailable: order.quantity, soldCount: -order.quantity } }
  );
  if (current.matchedCount) return 'listing';
  const record = await SalesRecord.updateOne(
    { listing: order.listing, pickupEnd: order.pickupEnd, sold: { $gte: order.quantity } },
    soldOut
      ? { $inc: { sold: -order.quantity, stockOffered: -order.quantity } }
      : { $inc: { sold: -order.quantity, leftover: order.quantity } }
  );
  return record.matchedCount ? 'record' : null;
}

// Matching only open orders means a repeated request can't return stock twice.
async function vendorCancelOne(vendorId, orderId, reason, now) {
  const cancelled = await Order.findOneAndUpdate(
    { _id: orderId, vendor: vendorId, status: { $in: OPEN_STATUSES }, pickupEnd: { $gt: now } },
    { $set: { status: 'cancelled', cancelledAt: now, cancelledBy: 'vendor', cancelReason: reason } },
    { returnDocument: 'after' }
  );
  if (cancelled) {
    await returnForVendor(cancelled, reason);
    // A card order paid online is refunded in full.
    await payments.refundOrder(cancelled);
  }
  return cancelled;
}

async function cancelForVendor({
  vendorId, orderId, reason, wholeGroup = false, alsoSameItem = false, now = new Date(),
}) {
  const order = await findVendorOrder(vendorId, orderId);
  if (!order) return { problem: ORDER_NOT_FOUND };
  const closed = closedProblem(order, now);
  if (closed) return { problem: closed };

  const targets = wholeGroup
    ? (await groupOrders(vendorId, order)).filter((item) => isOpen(item, now))
    : [order];
  if (reason === 'sold_out' && alsoSameItem) targets.push(...(await sameItemOrders(vendorId, targets, now)));

  const cancelled = [];
  for (const target of targets) {
    const done = await vendorCancelOne(vendorId, target._id, reason, now);
    if (done) cancelled.push(done);
  }
  if (!cancelled.length) {
    const latest = (await findVendorOrder(vendorId, order._id)) ?? order;
    return { problem: closedProblem(latest, now) ?? ORDER_NOT_FOUND };
  }
  notifications.inBackground(() => notifications.vendorCancelled(cancelled));
  tellStallPhones(vendorId);
  return { cancelled: cancelled.map((item) => publicOrder(item, now)) };
}

// SaveSpoon removed the listing: every open order for it is cancelled, its stock returned and any
// card payment refunded, like a stall's own cancel. Customers are told why.
async function cancelForRemovedListing({ listingId, note, now = new Date() }) {
  const open = await Order.find({ listing: listingId, status: { $in: OPEN_STATUSES }, pickupEnd: { $gt: now } });
  const cancelled = [];
  for (const order of open) {
    const done = await Order.findOneAndUpdate(
      { _id: order._id, status: { $in: OPEN_STATUSES }, pickupEnd: { $gt: now } },
      { $set: { status: 'cancelled', cancelledAt: now, cancelledBy: 'admin', cancelReason: 'listing_removed', cancelNote: note } },
      { returnDocument: 'after' }
    );
    if (!done) continue;
    await returnForVendor(done, 'listing_removed');
    await payments.refundOrder(done);
    cancelled.push(done);
  }
  if (cancelled.length) {
    notifications.inBackground(() => notifications.saveSpoonCancelled(cancelled, note));
    notifications.inBackground(() => notifications.stallOrdersChanged([...new Set(cancelled.map((order) => String(order.vendor)))]));
  }
  return cancelled;
}

// Cancel All on the Orders tab: every open order to collect today (the ones the
// summary counts), with one reason for all. Each customer is told, like a single cancel.
async function cancelAllToday({ vendorId, listingId = null, reason, now = new Date() }) {
  const open = await Order.find(
    { vendor: vendorId, ...listingFilter(listingId), status: { $in: OPEN_STATUSES }, pickupEnd: { $gt: now } },
    null,
    { sort: { pickupStart: 1, _id: 1 } }
  );
  const end = endOfToday(now);
  const cancelled = [];
  for (const order of open.filter((item) => new Date(item.pickupStart) < end)) {
    const done = await vendorCancelOne(vendorId, order._id, reason, now);
    if (done) cancelled.push(done);
  }
  if (cancelled.length) {
    notifications.inBackground(() => notifications.vendorCancelled(cancelled));
    tellStallPhones(vendorId);
  }
  return { cancelled: cancelled.map((item) => publicOrder(item, now)) };
}

module.exports = {
  VENDOR_TABS,
  orderRef,
  firstName,
  publicOrder,
  vendorTabMatch,
  vendorGroupPipeline,
  listVendorOrders,
  vendorOrderDetails,
  endOfToday,
  todaySummary,
  itemsToPrepare,
  confirmOrder,
  confirmAllPending,
  cancelAllToday,
  returnForVendor,
  cancelForVendor,
  cancelForRemovedListing,
  findByCode,
  collectOrder,
};
