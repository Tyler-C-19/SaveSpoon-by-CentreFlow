const Order = require('../models/Order');
const Listing = require('../models/Listing');
const { onSaleFilter } = require('./onSale');

// A card order still being paid for counts too: it becomes a normal order once paid.
const ACTIVE_ORDER_STATUSES = ['awaiting_payment', 'pending', 'confirmed'];

// Not finished, with a pickup window that hasn't closed.
function activeOrderFilter(owner, now = new Date()) {
  return { ...owner, status: { $in: ACTIVE_ORDER_STATUSES }, pickupEnd: { $gt: now } };
}

// One a customer could still order.
function activeListingFilter(vendorId, now = new Date()) {
  return { vendor: vendorId, ...onSaleFilter(now) };
}

function countActiveOrders(owner) {
  return Order.countDocuments(activeOrderFilter(owner));
}

// Active orders still being paid for, which the vendor's own order list doesn't show yet.
function countUnpaidOrders(owner) {
  return Order.countDocuments({ ...activeOrderFilter(owner), status: 'awaiting_payment' });
}

function countActiveListings(vendorId) {
  return Listing.countDocuments(activeListingFilter(vendorId));
}

function countListings(vendorId) {
  return Listing.countDocuments({ vendor: vendorId });
}

module.exports = {
  ACTIVE_ORDER_STATUSES, activeOrderFilter, activeListingFilter, countActiveOrders, countUnpaidOrders, countActiveListings,
  countListings,
};
