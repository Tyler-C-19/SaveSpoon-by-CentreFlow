const { orderFields } = require('../src/services/orderService');
const { dayOf, dayStart } = require('../src/services/malaysiaDays');

const DEMO_ORDER_PREFIX = 'demo-extra-';
const HOUR_MS = 60 * 60 * 1000;

const WEEKDAYS = [1, 2, 3, 4, 5];

// `day` 0 is today and 1 is tomorrow; `from` and `to` are Malaysian hours. Each soldCount
// is what the upcoming orders below hold.
const DEMO_LISTINGS = [
  {
    stall: 2, title: 'Kuih Petang Box', description: 'Box of 4 mixed kuih, made every weekday afternoon',
    category: 'Desserts', originalPrice: 5, discountedPrice: 3, quantityAvailable: 6, allergens: ['coconut', 'gluten'],
    day: 0, from: 14, to: 21, repeat: { days: WEEKDAYS, quantity: 6 },
  },
  {
    stall: 0, title: 'Ayam Goreng Lunch Box', description: 'Fried chicken, rice and sambal for tomorrow',
    category: 'Rice', originalPrice: 8, discountedPrice: 4.5, quantityAvailable: 9, soldCount: 1, allergens: ['egg'],
    day: 1, from: 11, to: 15,
  },
  {
    stall: 0, title: 'Kuey Teow Lunch Box', description: 'Fried flat noodles with egg for tomorrow',
    category: 'Noodles', originalPrice: 7, discountedPrice: 4, quantityAvailable: 6, soldCount: 2, allergens: ['egg', 'soy'],
    day: 1, from: 11, to: 15,
  },
  {
    stall: 1, title: 'Breakfast Sandwich Pack', description: 'Two chicken sandwiches for tomorrow morning',
    category: 'Snacks', originalPrice: 7, discountedPrice: 4, quantityAvailable: 7, allergens: ['gluten', 'egg', 'milk'],
    day: 1, from: 8, to: 12,
  },
];

// Placed by the first sample customer. Orders sharing a visit were placed together. The
// latest collected visit has no stars yet, so there is one to rate.
const DEMO_VISITS = [
  { visit: 'tomorrow', daysAgo: 0, items: [['Ayam Goreng Lunch Box', 1], ['Kuey Teow Lunch Box', 2]] },
  { visit: 'latest', daysAgo: 1, items: [['Kuey Teow Lunch Box', 1], ['Ayam Goreng Lunch Box', 1]] },
  { visit: 'kuih', daysAgo: 4, stars: 5, items: [['Kuih Petang Box', 2]] },
  { visit: 'lunch', daysAgo: 6, stars: 4, items: [['Ayam Goreng Lunch Box', 2]] },
  { visit: 'breakfast', daysAgo: 9, stars: 5, items: [['Breakfast Sandwich Pack', 1]] },
  { visit: 'cancelled', daysAgo: 12, cancelled: true, items: [['Kuih Petang Box', 1]] },
];

const windowOf = ({ day, from, to }, now) => {
  const start = dayStart(dayOf(now) + day).getTime();
  return { pickupStart: new Date(start + from * HOUR_MS), pickupEnd: new Date(start + to * HOUR_MS) };
};

// The demo listings a database doesn't have yet, matched by stall and title.
function missingDemoListings(stalls, existing, now = new Date()) {
  const has = new Set(existing.map((listing) => `${listing.vendor}:${listing.title}`));
  return DEMO_LISTINGS
    .filter(({ stall, title }) => !has.has(`${stalls[stall]._id}:${title}`))
    .map(({ stall, day, from, to, ...fields }) => ({
      ...fields,
      ...windowOf({ day, from, to }, now),
      vendor: stalls[stall]._id,
      location: stalls[stall].location,
      isHalal: true,
    }));
}

// Upcoming orders come only with listings added now, whose stock already allows for them.
function missingDemoOrders({ customer, stalls, listings, added, existing, now = new Date() }) {
  const done = new Set(existing.map((order) => order.requestId));
  const addedTitles = new Set(added.map((listing) => listing.title));
  const orders = [];
  for (const { visit, daysAgo, stars, cancelled, items } of DEMO_VISITS) {
    const lines = items.map(([title, quantity], index) => ({
      demo: DEMO_LISTINGS.find((listing) => listing.title === title),
      quantity,
      requestId: `${DEMO_ORDER_PREFIX}${visit}-${index + 1}`,
    }));
    if (lines.some(({ requestId }) => done.has(requestId))) continue;
    if (!daysAgo && !lines.every(({ demo }) => addedTitles.has(demo.title))) continue;
    for (const { demo, quantity, requestId } of lines) {
      const vendor = stalls[demo.stall];
      const listing = listings.find((item) => item.title === demo.title && String(item.vendor) === String(vendor._id));
      const checkoutId = lines.length > 1 ? `${DEMO_ORDER_PREFIX}${visit}` : undefined;
      const fields = {
        ...orderFields({ customer: customer._id, listing, vendor, quantity, requestId, checkoutId }),
        paymentMethod: 'pay_at_pickup',
        paymentStatus: 'due_at_pickup',
      };
      orders.push(daysAgo ? { ...fields, ...pastVisit(demo, { daysAgo, stars, cancelled }, now) } : fields);
    }
  }
  return orders;
}

function pastVisit(demo, { daysAgo, stars, cancelled }, now) {
  const { pickupStart, pickupEnd } = windowOf({ ...demo, day: -daysAgo }, now);
  const createdAt = new Date(pickupStart.getTime() - HOUR_MS);
  if (cancelled) {
    const cancelledAt = new Date(createdAt.getTime() + HOUR_MS / 2);
    return { pickupStart, pickupEnd, createdAt, status: 'cancelled', cancelledAt, cancelledBy: 'customer', cancelReason: 'changed_mind' };
  }
  const completedAt = new Date(pickupStart.getTime() + HOUR_MS);
  return {
    pickupStart, pickupEnd, createdAt, completedAt, confirmedAt: createdAt, status: 'completed',
    ...(stars ? { rating: stars, ratedAt: new Date(completedAt.getTime() + 2 * HOUR_MS) } : {}),
  };
}

module.exports = { missingDemoListings, missingDemoOrders, DEMO_LISTINGS, DEMO_VISITS, DEMO_ORDER_PREFIX };
