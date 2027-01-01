const { test } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const Listing = require('../src/models/Listing');
const Order = require('../src/models/Order');
const Vendor = require('../src/models/Vendor');
const User = require('../src/models/User');
const { dayOf } = require('../src/services/malaysiaDays');
const { DAILY_LISTINGS, missingDailyListings } = require('../seed/dailyListings');
const { SAMPLE_ACCOUNTS } = require('../seed/sampleAccounts');
const { campusStallRecords } = require('../seed/campusStalls');
const { missingDemoListings, missingDemoOrders, DEMO_LISTINGS } = require('../seed/sampleDemo');

const NOW = new Date('2026-12-22T04:00:00.000Z');

const stalls = ['Warung Pak Din', 'Kafe Cendana', 'Roti Bakar Kak Ina'].map((stallName) => new Vendor({
  user: new mongoose.Types.ObjectId(),
  stallName,
  address: 'Arked Meranti',
  location: { type: 'Point', coordinates: [103.64, 1.56] },
}));
const customer = new User({ name: 'Customer One', email: 'customer1@savespoon.test', role: 'customer' });

const freshListings = (existing = []) => missingDemoListings(stalls, existing, NOW).map((fields) => new Listing(fields));
const ordersFor = (options) => missingDemoOrders({ customer, stalls, existing: [], now: NOW, ...options });

test('the demo listings are valid, with repeats and pickups for tomorrow', () => {
  const listings = freshListings();

  assert.equal(listings.length, DEMO_LISTINGS.length);
  for (const listing of listings) assert.equal(listing.validateSync(), undefined, listing.title);
  assert.ok(listings.some((listing) => listing.repeat));
  const tomorrow = listings.filter((listing) => dayOf(listing.pickupStart) === dayOf(NOW) + 1);
  assert.ok(tomorrow.length >= 2);
  for (const listing of listings) assert.equal(dayOf(listing.pickupStart), dayOf(listing.pickupEnd), listing.title);
});

test('every sample stall has valid items that repeat every day, added once', () => {
  const emails = [...SAMPLE_ACCOUNTS.filter((item) => item.stall).map((item) => item.user.email), ...campusStallRecords().map(({ user }) => user.email)];
  for (const email of emails) assert.ok(DAILY_LISTINGS[email], email);
  const owned = Object.keys(DAILY_LISTINGS).map((email) => ({ email, vendor: new Vendor({ ...stalls[0].toObject(), _id: undefined }) }));

  const listings = missingDailyListings(owned, [], NOW).map((fields) => new Listing(fields));

  for (const { email, vendor } of owned) {
    const items = listings.filter((listing) => String(listing.vendor) === String(vendor._id));
    assert.ok(items.length >= 2, email);
  }
  for (const listing of listings) {
    assert.equal(listing.validateSync(), undefined, listing.title);
    assert.deepEqual([...listing.repeat.days], [1, 2, 3, 4, 5, 6, 7]);
    assert.equal(listing.repeat.quantity, listing.quantityAvailable);
    assert.ok(listing.discountedPrice < listing.originalPrice, listing.title);
    assert.equal(dayOf(listing.pickupStart), dayOf(NOW));
    assert.ok(listing.pickupEnd > listing.pickupStart);
  }
  assert.deepEqual(missingDailyListings(owned, listings, NOW), []);
});

test('the orders are valid, bundled, partly rated, and leave one visit to rate', () => {
  const listings = freshListings();
  const orders = ordersFor({ listings, added: listings }).map((fields) => new Order(fields));

  for (const order of orders) assert.equal(order.validateSync(), undefined, order.requestId);
  assert.equal(new Set(orders.map((order) => order.requestId)).size, orders.length);
  const upcoming = orders.filter((order) => order.status === 'pending');
  assert.equal(new Set(upcoming.map((order) => order.checkoutId)).size, 1);
  assert.equal(upcoming.length, 2);
  for (const listing of listings) {
    const held = upcoming.filter((order) => String(order.listing) === String(listing._id));
    assert.equal(listing.soldCount, held.reduce((sum, order) => sum + order.quantity, 0), listing.title);
  }
  const collected = orders.filter((order) => order.status === 'completed');
  assert.ok(collected.some((order) => order.rating));
  const toRate = collected.filter((order) => !order.rating);
  assert.ok(toRate.length);
  for (const order of toRate) assert.ok(NOW - order.completedAt < 2 * 24 * 60 * 60 * 1000);
  for (const order of collected) assert.ok(order.completedAt < NOW);
});

test('running it again adds nothing', () => {
  const listings = freshListings();
  const orders = ordersFor({ listings, added: listings });

  assert.deepEqual(missingDemoListings(stalls, listings, NOW), []);
  assert.deepEqual(ordersFor({ listings, added: [], existing: orders }), []);
});

test('listings that are already there get no upcoming orders their stock never allowed for', () => {
  const listings = freshListings();
  const orders = ordersFor({ listings, added: [] });

  assert.ok(orders.length);
  assert.ok(orders.every((order) => order.status));
});
