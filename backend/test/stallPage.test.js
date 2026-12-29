// These tests replace database calls with mocks and never connect to the shared database.
const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const { call } = require('./testServer');
const User = require('../src/models/User');
const Listing = require('../src/models/Listing');
const Vendor = require('../src/models/Vendor');
const SalesRecord = require('../src/models/SalesRecord');
const { signToken } = require('../src/services/tokenService');

const makeUser = (role) => new User({ name: 'Test', email: `${role}@example.com`, role, emailVerified: true });
const hoursFromNow = (hours) => new Date(Date.now() + hours * 60 * 60 * 1000);

const vendorDoc = (fields = {}) => new Vendor({
  user: new mongoose.Types.ObjectId(),
  stallName: 'Kafe Cendana',
  description: 'Mamak-style noodles and roti',
  address: 'Arked Meranti, UTM Skudai',
  phone: '012-3456782',
  location: { type: 'Point', coordinates: [103.6385, 1.559] },
  placeId: 'place-2',
  verificationStatus: 'verified',
  verificationChangedBy: new mongoose.Types.ObjectId(),
  photos: [{
    url: 'https://cdn/full.jpg', thumbUrl: 'https://cdn/thumb.jpg', imageId: 'savespoon/stall-photos/a',
    originalUrl: 'https://cdn/original.jpg', width: 1200, height: 900, crop: { x: 0, y: 0, width: 1, height: 1 },
  }],
  ...fields,
});

const listingDoc = (vendor, fields = {}) => new Listing({
  vendor: vendor._id,
  title: 'Mee Tarik',
  category: 'Noodles',
  isHalal: true,
  originalPrice: 9,
  discountedPrice: 5,
  quantityAvailable: 5,
  pickupStart: hoursFromNow(1),
  pickupEnd: hoursFromNow(3),
  location: { type: 'Point', coordinates: [103.6385, 1.559] },
  ...fields,
});

beforeEach(() => mock.restoreAll());

// `records` are the stall's earlier rounds and `rounds` its listings' current rounds (for the
// 30-day best sellers).
function setUp({ user = makeUser('customer'), listing, vendor, ownerPhoto, items = [], records = [], rounds = [] } = {}) {
  mock.method(User, 'findById', async (id) =>
    String(id) === String(user._id) ? user : { photoUrl: ownerPhoto }
  );
  mock.method(Listing, 'findById', async () => listing ?? null);
  mock.method(Vendor, 'findById', async () => vendor ?? null);
  const aggregate = mock.method(Listing, 'aggregate', async () => items);
  const findRecords = mock.method(SalesRecord, 'find', async () => records);
  mock.method(Listing, 'find', async () => rounds);
  return { token: signToken(user.id), aggregate, findRecords };
}

const daysAgo = (days) => new Date(Date.now() - days * 24 * 60 * 60 * 1000);
const record = (itemName, sold, days = 1) => ({
  listing: new mongoose.Types.ObjectId(), itemName, discountedPrice: 3, pickupStart: daysAgo(days), stockOffered: sold + 1, sold,
});
const round = (title, soldCount) => ({
  _id: new mongoose.Types.ObjectId(), title, discountedPrice: 3, pickupStart: hoursFromNow(-1), quantityAvailable: 2, soldCount,
});

const stallUrl = (listing) => `/api/listings/${listing?._id ?? new mongoose.Types.ObjectId()}/stall`;

test('the stall page returns 401 when not logged in and 403 for vendors', async () => {
  assert.equal((await call(stallUrl())).status, 401);
  const { token } = setUp({ user: makeUser('vendor') });
  assert.equal((await call(stallUrl(), { token })).status, 403);
});

test('the stall page shows public stall details and framed photos only', async () => {
  const vendor = vendorDoc();
  const listing = listingDoc(vendor);
  const { token } = setUp({ listing, vendor, ownerPhoto: 'https://cdn/face.jpg' });

  const res = await call(stallUrl(listing), { token });

  assert.equal(res.status, 200);
  assert.deepEqual(res.body.vendor, {
    stallName: 'Kafe Cendana',
    description: 'Mamak-style noodles and roti',
    address: 'Arked Meranti, UTM Skudai',
    phone: '012-3456782',
    photoUrl: 'https://cdn/face.jpg',
    location: [103.6385, 1.559],
    placeId: 'place-2',
    photos: [{ url: 'https://cdn/full.jpg', thumbUrl: 'https://cdn/thumb.jpg' }],
    verified: true,
    ratingAverage: null,
    ratingCount: 0,
  });
  const text = JSON.stringify(res.body);
  // Only the badge's yes or no: no status, reason, deciding admin or dates.
  for (const hidden of [String(vendor.user), String(vendor._id), String(vendor.verificationChangedBy), 'verification', 'savespoon/stall-photos/a', 'original.jpg', '@']) {
    assert.equal(text.includes(hidden), false, hidden);
  }
});

test('the stall page lists every available item of this stall, newest first', async () => {
  const vendor = vendorDoc();
  const listing = listingDoc(vendor);
  const { token, aggregate } = setUp({ listing, vendor });

  await call(stallUrl(listing), { token });

  const [pipeline] = aggregate.mock.calls[0].arguments;
  const [available, own] = pipeline;
  assert.equal(available.$match.status, 'active');
  assert.deepEqual(available.$match.quantityAvailable, { $gt: 0 });
  assert.ok(available.$match.pickupEnd.$gt instanceof Date);
  assert.equal(String(own.$match.vendor), String(vendor._id));
  // The listing used to open the page is included.
  assert.equal(own.$match._id, undefined);
  assert.deepEqual(pipeline.find((stage) => stage.$sort).$sort, { _listedAt: -1, _id: -1 });
  assert.equal(pipeline.find((stage) => stage.$limit).$limit, 100);
  const projection = pipeline.at(-1).$project;
  assert.equal(projection.vendor, undefined);
});

test('best sellers are the top 3 items on sale by 30-day sales, leaving out unsold items', async () => {
  const vendor = vendorDoc();
  const listing = listingDoc(vendor);
  const items = [
    { _id: 'a', title: 'Mee Tarik', soldCount: 0 },
    { _id: 'b', title: 'Mee Goreng Mamak', soldCount: 0 },
    { _id: 'c', title: 'Roti Jala', soldCount: 1 },
    { _id: 'd', title: 'Teh Tarik', soldCount: 7 },
    { _id: 'e', title: 'Roti Canai', soldCount: 2 },
    { _id: 'f', title: 'Kuey Teow Goreng' },
  ];
  const { token } = setUp({
    listing,
    vendor,
    items,
    // Earlier rounds count by name (case and spaces ignored); an item not on sale is left out.
    records: [record('Mee Goreng Mamak', 4), record(' roti  canai', 1), record('Nasi Lemak', 20)],
    rounds: [round('Teh Tarik', 7), round('Roti Canai', 2), round('Roti Jala', 1), round('Mee Tarik', 0)],
  });

  const res = await call(stallUrl(listing), { token });

  assert.deepEqual(res.body.bestSellers.map((item) => item._id), ['d', 'b', 'e']);
  assert.deepEqual(res.body.listings.map((item) => item._id), ['a', 'b', 'c', 'd', 'e', 'f']);
  assert.equal(res.body.bestSellers[0].sold, undefined, 'customers get no sales figures');
});

test('best sellers only count sales records from the last 30 days, never by customer', async () => {
  const vendor = vendorDoc();
  const listing = listingDoc(vendor);
  const { token, findRecords } = setUp({ listing, vendor, items: [{ _id: 'a', title: 'Mee Tarik' }] });

  await call(stallUrl(listing), { token });

  const [filter] = findRecords.mock.calls[0].arguments;
  assert.equal(String(filter.vendor), String(vendor._id));
  const from = filter.pickupStart.$gte.getTime();
  assert.ok(from <= daysAgo(29).getTime() && from > daysAgo(31).getTime(), 'starts 29-30 days back');
  assert.ok(filter.pickupStart.$lt > new Date(), 'ends with today');
});

test('a stall with nothing sold yet has no best sellers', async () => {
  const vendor = vendorDoc({ photos: [] });
  const listing = listingDoc(vendor);
  const { token } = setUp({ listing, vendor, items: [{ _id: 'a', soldCount: 0 }] });

  const res = await call(stallUrl(listing), { token });

  assert.deepEqual(res.body.bestSellers, []);
  assert.deepEqual(res.body.vendor.photos, []);
});

test('the stall page returns 404 when the listing or stall is gone', async () => {
  const vendor = vendorDoc();
  const listing = listingDoc(vendor);

  let { token } = setUp({ listing });
  assert.equal((await call(stallUrl(listing), { token })).status, 404);
  mock.restoreAll();

  ({ token } = setUp({ vendor }));
  assert.equal((await call(stallUrl(listing), { token })).status, 404);
  mock.restoreAll();

  ({ token } = setUp({}));
  const res = await call('/api/listings/not-an-id/stall', { token });
  assert.equal(res.status, 404);
});

test('a sold-out listing still opens its stall page', async () => {
  const vendor = vendorDoc();
  const listing = listingDoc(vendor, { quantityAvailable: 0 });
  const { token } = setUp({ listing, vendor });
  assert.equal((await call(stallUrl(listing), { token })).status, 200);
});

test('the vendor pane also returns the stall photos', async () => {
  const vendor = vendorDoc();
  const listing = listingDoc(vendor);
  const { token } = setUp({ listing, vendor });
  const res = await call(`/api/listings/${listing._id}/vendor`, { token });
  assert.deepEqual(res.body.vendor.photos, [{ url: 'https://cdn/full.jpg', thumbUrl: 'https://cdn/thumb.jpg' }]);
});
