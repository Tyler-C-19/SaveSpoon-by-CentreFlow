const crypto = require('node:crypto');
const Order = require('../models/Order');

// Letters and digits that are hard to mix up when read out or typed (no 0/O, 1/I/L, 2/Z, 5/S, 6/G, 8/B).
const ALPHABET = 'ACDEFHJKMNPQRTUVWXY3479';
const CODE_LENGTH = 6;
const CODE_TRIES = 5;
const OPEN_STATUSES = ['pending', 'confirmed'];

const isOpen = (order, now) =>
  OPEN_STATUSES.includes(order.status) && order.pickupEnd != null && new Date(order.pickupEnd) > now;

function newCode(randomInt = crypto.randomInt) {
  let code = '';
  for (let i = 0; i < CODE_LENGTH; i += 1) code += ALPHABET[randomInt(ALPHABET.length)];
  return code;
}

// The orders that share one code: a checkout's orders at one stall, or a single order.
function groupFilter(order) {
  return order.checkoutId
    ? { customer: order.customer, vendor: order.vendor, checkoutId: order.checkoutId }
    : { _id: order._id };
}

function groupKey(order) {
  return order.checkoutId ? `${order.vendor}:${order.checkoutId}` : `order:${order._id}`;
}

// A code no other open order at this stall is using.
async function freeCode(vendor, now) {
  for (let i = 0; i < CODE_TRIES; i += 1) {
    const code = newCode();
    const taken = await Order.exists({
      vendor,
      pickupCode: code,
      status: { $in: OPEN_STATUSES },
      pickupEnd: { $gt: now },
    });
    if (!taken) return code;
  }
  throw new Error('No free pickup code was found.');
}

// The group's first order holds the code, so two reads at once always end up with the same one.
async function codeForGroup(order, now) {
  const filter = groupFilter(order);
  const group = await Order.find(filter, 'pickupCode', { sort: { _id: 1 }, lean: true });
  const anchor = group[0] ?? order;
  let code = anchor.pickupCode;
  if (!code) {
    await Order.updateOne(
      { _id: anchor._id, pickupCode: { $exists: false } },
      { $set: { pickupCode: await freeCode(order.vendor, now) } }
    );
    code = (await Order.findOne({ _id: anchor._id }, 'pickupCode', { lean: true }))?.pickupCode;
  }
  if (!code) throw new Error('The pickup code could not be saved.');
  if (group.some((member) => member.pickupCode !== code)) {
    await Order.updateMany({ ...filter, pickupCode: { $exists: false } }, { $set: { pickupCode: code } });
  }
  return code;
}

// Open orders get their pickup code (made the first time it's needed); closed orders never show one.
async function withPickupCodes(orders, now = new Date()) {
  const plain = orders.map((order) => (order && order.toObject ? order.toObject() : order));
  const missing = plain.filter((order) => order && isOpen(order, now) && !order.pickupCode);
  if (missing.length) {
    const byId = new Map(missing.map((order) => [String(order._id), order]));
    const rows = await Order.find(
      { _id: { $in: missing.map((order) => order._id) } },
      'customer vendor checkoutId',
      { lean: true }
    );
    const codes = new Map();
    for (const row of rows) {
      const key = groupKey(row);
      if (!codes.has(key)) codes.set(key, await codeForGroup(row, now));
      const order = byId.get(String(row._id));
      if (order) order.pickupCode = codes.get(key);
    }
  }
  return plain.map((order) => {
    if (!order || isOpen(order, now) || order.pickupCode === undefined) return order;
    const { pickupCode, ...rest } = order;
    return rest;
  });
}

module.exports = { withPickupCodes, newCode, ALPHABET, CODE_LENGTH };
