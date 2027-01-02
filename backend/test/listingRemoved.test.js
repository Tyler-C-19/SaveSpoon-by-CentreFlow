// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const Listing = require('../src/models/Listing');
const SalesRecord = require('../src/models/SalesRecord');
const Favourite = require('../src/models/Favourite');
const Order = require('../src/models/Order');
const orderService = require('../src/services/orderService');
const { signToken } = require('../src/services/tokenService');
const { call, tomorrowAt } = require('./testServer');

const inHours = (hours) => new Date(Date.now() + hours * 60 * 60 * 1000);
const vendorUser = new User({ name: 'Pak Din', email: 'vendor@example.com', role: 'vendor', emailVerified: true });
const vendor = { _id: new mongoose.Types.ObjectId(), user: vendorUser._id, stallName: 'Warung Pak Din' };
const ADMIN_ID = new mongoose.Types.ObjectId();

const removedListing = (overrides = {}) => new Listing({
  vendor: vendor._id,
  title: 'Nasi Lemak',
  category: 'Rice',
  isHalal: true,
  originalPrice: 8,
  discountedPrice: 4.5,
  quantityAvailable: 5,
  pickupStart: inHours(-1),
  pickupEnd: inHours(2),
  location: { type: 'Point', coordinates: [103.6385, 1.559] },
  status: 'removed',
  removedFrom: 'active',
  removedReasonCode: 'food_safety',
  removedReason: 'Food safety concern',
  removedAt: new Date(),
  removedBy: ADMIN_ID,
  ...overrides,
});

const REMOVED = { error: 'SaveSpoon removed this listing: Food safety concern.', code: 'LISTING_REMOVED' };

beforeEach(() => mock.restoreAll());

function ownListing(listing) {
  mock.method(User, 'findById', () => Promise.resolve(vendorUser));
  mock.method(Vendor, 'findOne', async () => vendor);
  mock.method(Listing, 'findOne', async () => listing);
  mock.method(Listing, 'findById', async () => listing);
  mock.method(Listing, 'findOneAndUpdate', async () => null);
  mock.method(SalesRecord, 'aggregate', async () => []);
  mock.method(Order, 'countDocuments', async () => 0);
  return signToken(vendorUser.id);
}

test('a removed listing is a separate status from the vendor\'s own cancelled one', () => {
  const statuses = Listing.schema.path('status').enumValues;
  assert.ok(statuses.includes('removed'));
  assert.ok(statuses.includes('cancelled'));
  assert.ok(!Listing.VENDOR_STATUSES.includes('removed'));
  assert.equal(removedListing().validateSync(), undefined);
});

test('the vendor cannot change stock, turn on, edit, relist or re-photo a removed listing', async () => {
  const listing = removedListing();
  const token = ownListing(listing);
  const edit = {
    title: 'Nasi Lemak', category: 'Rice', isHalal: true, originalPrice: 8, discountedPrice: 4.5,
    quantityAvailable: 5, expectedQuantity: 5, pickupStart: listing.pickupStart.toISOString(),
    pickupEnd: listing.pickupEnd.toISOString(), allergens: [], otherAllergens: [],
  };
  const attempts = [
    ['PATCH', 'stock', { quantity: 3, expectedQuantity: 5 }],
    ['PATCH', 'availability', { paused: false }],
    ['PATCH', '', edit],
    ['POST', 'relist', { quantityAvailable: 5, pickupStart: tomorrowAt(17).toISOString(), pickupEnd: tomorrowAt(19).toISOString() }],
    ['PATCH', 'photo', { crop: { x: 0, y: 0, width: 1, height: 1 } }],
    ['DELETE', 'photo', undefined],
  ];
  for (const [method, path, body] of attempts) {
    const url = `/api/listings/${listing.id}${path ? `/${path}` : ''}`;
    const res = await call(url, { method, token, body });
    assert.equal(res.status, 409, `${method} ${path}`);
    assert.deepEqual(res.body, REMOVED, `${method} ${path}`);
  }
});

test('the vendor can still delete a removed listing', async () => {
  const listing = removedListing();
  const token = ownListing(listing);
  mock.method(SalesRecord, 'create', async (record) => record);
  mock.method(Listing, 'deleteOne', async () => ({ deletedCount: 1 }));
  mock.method(Favourite, 'deleteMany', async () => ({}));

  const res = await call(`/api/listings/${listing.id}`, { method: 'DELETE', token });
  assert.equal(res.status, 200);
  assert.equal(res.body.deleted, true);
});

test('the vendor sees the removal reason and that the stall is hidden, but not which admin removed it', async () => {
  const listing = removedListing({ vendorSuspended: true });
  const token = ownListing(listing);
  mock.method(Listing, 'find', () => ({ sort: async () => [listing] }));

  const res = await call('/api/listings/mine', { token });
  assert.equal(res.status, 200);
  const [shown] = res.body.listings;
  assert.equal(shown.status, 'removed');
  assert.equal(shown.removedReason, 'Food safety concern');
  assert.equal(shown.removedBy, undefined);
  assert.equal(shown.vendorSuspended, true);
});

test('customers can no longer see or order a removed listing', async () => {
  const listing = removedListing();
  assert.equal(orderService.unavailableProblem(listing), orderService.GONE);

  const customer = new User({ name: 'Siti', email: 'siti@example.com', role: 'customer', emailVerified: true });
  mock.method(User, 'findById', () => Promise.resolve(customer));
  mock.method(Listing, 'findById', async () => listing);
  mock.method(Vendor, 'findById', async () => vendor);
  const res = await call(`/api/listings/${listing.id}`, { token: signToken(customer.id) });
  assert.equal(res.status, 404);
  assert.equal(res.body.error, 'This item is no longer available.');
});

test('a removed reason written with a full stop is not doubled', async () => {
  const listing = removedListing({ removedReasonCode: 'other', removedReason: 'Photo shows another stall.' });
  const token = ownListing(listing);
  const res = await call(`/api/listings/${listing.id}/availability`, { method: 'PATCH', token, body: { paused: true } });
  assert.equal(res.body.error, 'SaveSpoon removed this listing: Photo shows another stall.');
});
