// The one rule for a listing a customer can order now. Every customer-facing query and check uses it.
function onSaleFilter(now = new Date(), stock = { $gt: 0 }) {
  return { status: 'active', quantityAvailable: stock, pickupEnd: { $gt: now }, vendorSuspended: { $ne: true } };
}

function isOnSale(listing, now = new Date()) {
  return Boolean(listing)
    && listing.status === 'active'
    && listing.quantityAvailable > 0
    && listing.pickupEnd > now
    && listing.vendorSuspended !== true;
}

module.exports = { onSaleFilter, isOnSale };
