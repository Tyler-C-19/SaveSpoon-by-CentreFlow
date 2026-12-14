const path = require('path');
require('dotenv').config({ path: path.join(__dirname, '..', '.env') });
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const Listing = require('../src/models/Listing');
const Order = require('../src/models/Order');
const { CANCEL_REASONS } = require('../src/models/Order');
const { orderFields } = require('../src/services/orderService');
const { dayStart } = require('../src/services/adminStatsService');

// Past orders for the admin dashboard, kept apart from the main seed so they can be removed on their own.
const HISTORY_PREFIX = 'seed-history-';
const HISTORY_EMAIL_PATTERN = /^history\.customer\d+@savespoon\.test$/;
const HISTORY_CUSTOMERS = 24;
const DAYS = 182;
const HOUR_MS = 60 * 60 * 1000;
const ZONE_OFFSET_MS = 8 * HOUR_MS;
const VENDOR_EMAILS = ['vendor1@savespoon.test', 'vendor2@savespoon.test', 'vendor3@savespoon.test'];
const PICKUP_HOURS = [11, 12, 12, 12, 13, 13, 15, 17, 18, 18, 19, 19, 20];
const REASON_WEIGHTS = { changed_mind: 4, cannot_make_pickup: 3, ordered_by_mistake: 2, other: 1 };

// Small seeded random generator, so the same run gives the same history.
function randomFrom(seed) {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6D2B79F5) >>> 0;
    let value = state;
    value = Math.imul(value ^ (value >>> 15), value | 1);
    value ^= value + Math.imul(value ^ (value >>> 7), value | 61);
    return ((value ^ (value >>> 14)) >>> 0) / 4294967296;
  };
}

const pick = (random, items) => items[Math.floor(random() * items.length)];

function weighted(random, weights) {
  const entries = Object.entries(weights);
  let roll = random() * entries.reduce((sum, [, weight]) => sum + weight, 0);
  for (const [key, weight] of entries) {
    roll -= weight;
    if (roll < 0) return key;
  }
  return entries[entries.length - 1][0];
}

const historyEmail = (number) => `history.customer${String(number).padStart(2, '0')}@savespoon.test`;

// Customers who joined over the period, more of them recently. They have no password, so nobody can log in as them.
function buildHistoryCustomers(now, random = randomFrom(7)) {
  return Array.from({ length: HISTORY_CUSTOMERS }, (_, index) => {
    const share = 1 - (index / HISTORY_CUSTOMERS) ** 0.7;
    const daysBack = Math.max(1, Math.round(DAYS * share));
    return {
      name: `Sample Student ${index + 1}`,
      email: historyEmail(index + 1),
      role: 'customer',
      emailVerified: true,
      createdAt: new Date(dayStart(now, daysBack).getTime() + (9 + random() * 10) * HOUR_MS),
    };
  });
}

function buildHistoryOrders({ customers, listings, stalls, now, random = randomFrom(42) }) {
  const stallOf = (listing) => stalls.find((stall) => String(stall._id) === String(listing.vendor));
  const orders = [];

  for (let daysBack = DAYS; daysBack >= 1; daysBack -= 1) {
    const day = dayStart(now, daysBack);
    const weekday = new Date(day.getTime() + ZONE_OFFSET_MS).getUTCDay();
    const weekend = weekday === 0 || weekday === 6;
    const growth = 0.6 + 0.8 * (1 - daysBack / DAYS);
    const count = Math.round((weekend ? 1.5 : 5) * growth + random() * 3);
    const joined = customers.filter((customer) => customer.createdAt < day);
    if (joined.length === 0) continue;

    for (let index = 0; index < count; index += 1) {
      const listing = pick(random, listings);
      const quantity = 1 + (random() < 0.3 ? 1 : 0) + (random() < 0.1 ? 1 : 0);
      const pickupStart = new Date(day.getTime() + pick(random, PICKUP_HOURS) * HOUR_MS);
      const createdAt = new Date(pickupStart.getTime() - (1 + random() * 3) * HOUR_MS);
      const fields = orderFields({
        customer: pick(random, joined)._id,
        listing,
        vendor: stallOf(listing),
        quantity,
        requestId: `${HISTORY_PREFIX}${orders.length + 1}`,
      });

      const order = { ...fields, pickupStart, pickupEnd: new Date(pickupStart.getTime() + HOUR_MS), createdAt, updatedAt: createdAt };
      if (random() < 0.86) {
        order.status = 'completed';
      } else {
        const byVendor = random() < 0.15;
        order.status = 'cancelled';
        order.cancelledAt = new Date(createdAt.getTime() + HOUR_MS / 2);
        order.cancelledBy = byVendor ? 'vendor' : 'customer';
        if (!byVendor) order.cancelReason = weighted(random, REASON_WEIGHTS);
      }
      orders.push(order);
    }
  }
  return orders;
}

async function removeHistory() {
  const orders = await Order.deleteMany({ requestId: { $regex: `^${HISTORY_PREFIX}` } });
  const users = await User.deleteMany({ email: HISTORY_EMAIL_PATTERN, role: 'customer' });
  console.log(`Removed ${orders.deletedCount} sample history orders and ${users.deletedCount} history customers.`);
}

async function addHistory(now = new Date()) {
  if (await Order.exists({ requestId: { $regex: `^${HISTORY_PREFIX}` } })) {
    console.log('Sample history is already there, so nothing changed. Run with --remove first to rebuild it.');
    return;
  }

  const vendorUsers = await User.find({ email: { $in: VENDOR_EMAILS } });
  const stalls = await Vendor.find({ user: { $in: vendorUsers.map((user) => user._id) } });
  const listings = await Listing.find({ vendor: { $in: stalls.map((stall) => stall._id) } });
  if (stalls.length === 0 || listings.length === 0) {
    console.log('The sample vendors or their listings are missing, so nothing changed. Run npm run seed first.');
    return;
  }

  const wanted = buildHistoryCustomers(now);
  const existing = await User.find({ email: { $in: wanted.map((user) => user.email) } });
  const missing = wanted.filter((user) => !existing.some((found) => found.email === user.email));
  const created = missing.length ? await User.insertMany(missing) : [];
  const customers = [...existing, ...created];

  const orders = buildHistoryOrders({ customers, listings, stalls, now });
  await Order.insertMany(orders);
  const completed = orders.filter((order) => order.status === 'completed').length;
  console.log(
    `Added ${orders.length} past orders (${completed} completed, ${orders.length - completed} cancelled) `
    + `over ${DAYS} days, and ${created.length} history customers. Remove them with: npm run seed-history -- --remove`
  );
}

async function run(args = process.argv.slice(2)) {
  await mongoose.connect(process.env.MONGODB_URI);
  if (args.includes('--remove')) await removeHistory();
  else await addHistory();
}

if (require.main === module) {
  run()
    .catch((err) => {
      console.error(err.message);
      process.exitCode = 1;
    })
    .finally(() => mongoose.disconnect());
}

module.exports = {
  buildHistoryCustomers,
  buildHistoryOrders,
  randomFrom,
  HISTORY_PREFIX,
  HISTORY_EMAIL_PATTERN,
  DAYS,
  CANCEL_REASONS,
};
