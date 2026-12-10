const { orderFields } = require('../src/services/orderService');

const SEED_REQUEST_PREFIX = 'seed-order-';

// Orders without daysAgo are for the current pickup window; their quantities must add up to
// each listing's soldCount in sampleListings.js. Orders with daysAgo are from earlier days.
// Orders sharing a checkout number were placed together; arriveIn is minutes after pickup opens.
const SAMPLE_ORDERS = [
  { customer: 0, title: 'Mee Goreng Mamak', quantity: 1, checkout: 1 },
  { customer: 0, title: 'Roti Jala (3 pcs) with Curry', quantity: 1, checkout: 1, arriveIn: 15 },
  { customer: 1, title: 'Mee Goreng Mamak', quantity: 2, status: 'confirmed', arriveIn: 30 },
  { customer: 0, title: 'Mee Goreng Mamak', quantity: 1 },
  { customer: 1, title: 'Assorted Kuih Box', quantity: 2 },
  { customer: 0, title: 'Assorted Kuih Box', quantity: 1, status: 'confirmed' },
  { customer: 0, title: 'Nasi Campur Set', quantity: 1, daysAgo: 1, status: 'completed' },
  { customer: 1, title: 'Chicken Sandwich', quantity: 2, daysAgo: 2 },
  { customer: 0, title: 'Ayam Goreng Rice', quantity: 1, daysAgo: 3, status: 'cancelled' },
];

const SEED_CHECKOUT_PREFIX = 'seed-checkout-';

const SAMPLE_CART_TITLES = ['Nasi Campur Set', 'Chicken Sandwich'];

const DAY_MS = 24 * 60 * 60 * 1000;
const HOUR_MS = 60 * 60 * 1000;
const MINUTE_MS = 60 * 1000;

// Today's extras: a confirmed status and an arrival time the customer chose.
function currentRound(fields, { status, arriveIn }) {
  const extra = {};
  if (status === 'confirmed') Object.assign(extra, { status, confirmedAt: new Date() });
  if (arriveIn != null) {
    Object.assign(extra, {
      arriveAround: new Date(fields.pickupStart.getTime() + arriveIn * MINUTE_MS),
      arriveChanges: 1,
    });
  }
  return { ...fields, ...extra };
}

function earlierDay(fields, daysAgo, status) {
  const pickupStart = new Date(fields.pickupStart.getTime() - daysAgo * DAY_MS);
  const createdAt = new Date(pickupStart.getTime() - HOUR_MS);
  const cancelled = status === 'cancelled'
    ? { cancelledAt: new Date(createdAt.getTime() + HOUR_MS / 2), cancelledBy: 'customer', cancelReason: 'changed_mind' }
    : {};
  return {
    ...fields,
    pickupStart,
    pickupEnd: new Date(fields.pickupEnd.getTime() - daysAgo * DAY_MS),
    createdAt,
    status: status ?? 'pending',
    ...cancelled,
  };
}

function sampleOrders(customers, listings, stalls) {
  const find = (title) => listings.find((listing) => listing.title === title);
  const stallOf = (listing) => stalls.find((stall) => String(stall._id) === String(listing.vendor));

  return SAMPLE_ORDERS.map(({ customer, title, quantity, daysAgo, status, checkout, arriveIn }, index) => {
    const listing = find(title);
    const fields = orderFields({
      customer: customers[customer]._id,
      listing,
      vendor: stallOf(listing),
      quantity,
      requestId: `${SEED_REQUEST_PREFIX}${index + 1}`,
      checkoutId: checkout ? `${SEED_CHECKOUT_PREFIX}${checkout}` : undefined,
    });
    return daysAgo ? earlierDay(fields, daysAgo, status) : currentRound(fields, { status, arriveIn });
  });
}

function sampleCart(customer, listings, stalls) {
  const items = SAMPLE_CART_TITLES.map((title) => {
    const listing = listings.find((item) => item.title === title);
    const stall = stalls.find((item) => String(item._id) === String(listing.vendor));
    return {
      listing: listing._id,
      quantity: 1,
      itemName: listing.title,
      stallName: stall.stallName,
      unitPriceWhenAdded: listing.discountedPrice,
    };
  });
  return { customer: customer._id, items };
}

module.exports = { sampleOrders, sampleCart, SEED_REQUEST_PREFIX, SEED_CHECKOUT_PREFIX, SAMPLE_ORDERS };
