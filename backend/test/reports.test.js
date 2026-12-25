// These tests replace database and Cloudinary calls with mocks and never connect to the shared database.
const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const { call } = require('./testServer');
const User = require('../src/models/User');
const Listing = require('../src/models/Listing');
const Vendor = require('../src/models/Vendor');
const Order = require('../src/models/Order');
const Report = require('../src/models/Report');
const ReportSummary = require('../src/models/ReportSummary');
const photoService = require('../src/services/photoService');
const reportService = require('../src/services/reportService');
const { REASONS, DAILY_LIMIT, DAY_MS } = require('../src/models/reportOptions');
const { signToken } = require('../src/services/tokenService');
const { sampleReports, SAMPLE_REPORTS } = require('../seed/sampleReports');

const id = () => new mongoose.Types.ObjectId();
const makeUser = (role, name = 'Aisyah') => new User({ name, email: `${role}@example.com`, role, emailVerified: true });

const STALL = { _id: id(), user: id(), stallName: 'Kafe Cendana' };
const LISTING = {
  _id: id(), vendor: STALL._id, title: 'Mee Tarik',
  imageUrl: 'https://cdn/framed.jpg', imageId: 'savespoon/listings/mee-tarik',
};

let saved;
let state;

beforeEach(() => {
  mock.restoreAll();
  saved = [];
  state = { listing: LISTING, stall: STALL, order: null, ordered: false, open: false, recent: [], owner: null };
  mock.method(Listing, 'findById', async () => state.listing);
  mock.method(Vendor, 'findById', async () => state.stall);
  mock.method(Vendor, 'findOne', async () => state.owner);
  mock.method(Order, 'findById', async () => state.order);
  mock.method(Order, 'exists', async () => (state.ordered ? { _id: id() } : null));
  mock.method(Report, 'exists', async () => (state.open ? { _id: id() } : null));
  mock.method(Report, 'find', async () => state.recent);
  mock.method(Report, 'create', async (doc) => {
    saved.push(doc);
    return { _id: id(), type: doc.type, status: 'open', createdAt: new Date() };
  });
  mock.method(photoService, 'isConfigured', () => true);
  mock.method(photoService, 'copy', async () => ({ id: 'savespoon/reports/copy-1', originalUrl: 'https://cdn/copy.jpg' }));
  mock.method(console, 'error', () => {});
});

// The signed-in user; any other user looked up is the customer on the order.
function signedIn(user) {
  mock.method(User, 'findById', async (userId) =>
    (String(userId) === String(user._id) ? user : state.customer ?? null));
  return signToken(user.id);
}

const send = (user, body) => call('/api/reports', { method: 'POST', token: signedIn(user), body });

test('reporting needs a login, and admins cannot report', async () => {
  assert.equal((await call('/api/reports', { method: 'POST', body: {} })).status, 401);
  const res = await send(makeUser('admin'), { type: 'listing', listingId: String(LISTING._id), reason: 'other' });
  assert.equal(res.status, 403);
});

test('a bad type, reason or details gives 400', async () => {
  const customer = makeUser('customer');
  const listingId = String(LISTING._id);
  const cases = [
    [{ type: 'recipe', listingId, reason: 'other', details: 'x' }, 'Choose what to report.'],
    [{ type: 'listing', listingId, reason: 'closed_at_pickup' }, 'Choose a reason.'],
    [{ type: 'listing', listingId, reason: 'other' }, 'Tell us what happened.'],
    [{ type: 'listing', listingId, reason: 'other', details: '   ' }, 'Tell us what happened.'],
    [{ type: 'listing', listingId, reason: 'unsafe_food', details: 'x'.repeat(501) }, 'Keep the details to 500 characters.'],
    [{ type: 'listing', listingId, reason: 'unsafe_food', details: 42 }, 'Details must be text.'],
  ];
  for (const [body, error] of cases) {
    const res = await send(customer, body);
    assert.equal(res.status, 400, JSON.stringify(body));
    assert.equal(res.body.error, error);
  }
  assert.equal(saved.length, 0);
});

test('customers report food, photos and stalls; vendors report customers', async () => {
  const listingId = String(LISTING._id);
  assert.equal((await send(makeUser('vendor'), { type: 'listing', listingId, reason: 'unsafe_food' })).status, 403);
  assert.equal((await send(makeUser('vendor'), { type: 'vendor', listingId, reason: 'fake_stall' })).status, 403);
  assert.equal((await send(makeUser('customer'), { type: 'user', orderId: String(id()), reason: 'fake_orders' })).status, 403);
  assert.equal(saved.length, 0);
});

test('a listing report keeps who sent it, what they saw and whether they ordered there', async () => {
  const customer = makeUser('customer');
  state.ordered = true;

  const res = await send(customer, {
    type: 'listing', listingId: String(LISTING._id), reason: 'allergen_halal_wrong', details: '  Has peanuts.  ',
  });

  assert.equal(res.status, 201);
  assert.equal(res.body.message, "Listing report sent. Thanks, we'll look into it.");
  assert.deepEqual(Object.keys(res.body.report).sort(), ['createdAt', 'id', 'status', 'type']);
  const [doc] = saved;
  assert.equal(String(doc.reporter), String(customer._id));
  assert.equal(doc.reporterRole, 'customer');
  assert.equal(doc.reporterName, 'Aisyah');
  assert.equal(doc.targetKey, `listing:${LISTING._id}`);
  assert.equal(String(doc.listing), String(LISTING._id));
  assert.equal(String(doc.vendor), String(STALL._id));
  assert.equal(doc.details, 'Has peanuts.');
  assert.equal(doc.hasOrdered, true);
  assert.deepEqual(doc.snapshot, {
    listingTitle: 'Mee Tarik', stallName: 'Kafe Cendana', photoUrl: undefined, photoId: undefined,
  });
  assert.equal(doc.evidence, undefined);
  assert.equal(photoService.copy.mock.callCount(), 0);
  const [filter] = Order.exists.mock.calls[0].arguments;
  assert.equal(String(filter.customer), String(customer._id));
  assert.equal(String(filter.vendor), String(STALL._id));
});

test('an unknown or malformed listing gives 404', async () => {
  const customer = makeUser('customer');
  state.listing = null;
  let res = await send(customer, { type: 'listing', listingId: String(id()), reason: 'unsafe_food' });
  assert.equal(res.status, 404);
  assert.equal(res.body.error, 'This listing is no longer available.');
  res = await send(customer, { type: 'vendor', listingId: 'not-an-id', reason: 'closed_at_pickup' });
  assert.equal(res.status, 404);
  assert.equal(saved.length, 0);
});

test('a stall is reported through its listing, so the app never needs a vendor ID', async () => {
  const res = await send(makeUser('customer'), { type: 'vendor', listingId: String(LISTING._id), reason: 'closed_at_pickup' });

  assert.equal(res.status, 201);
  const [doc] = saved;
  assert.equal(doc.targetKey, `vendor:${STALL._id}`);
  assert.equal(doc.listing, undefined);
  assert.equal(String(doc.vendor), String(STALL._id));
  assert.equal(doc.hasOrdered, false);

  state.stall = null;
  const gone = await send(makeUser('customer'), { type: 'vendor', listingId: String(LISTING._id), reason: 'closed_at_pickup' });
  assert.equal(gone.status, 404);
  assert.equal(gone.body.error, 'This stall is no longer available.');
});

test('a photo report keeps a copy of the photo as it was shown', async () => {
  const res = await send(makeUser('customer'), {
    type: 'listing_photo', listingId: String(LISTING._id), reason: 'wrong_food',
  });

  assert.equal(res.status, 201);
  const [doc] = saved;
  assert.equal(doc.targetKey, `listing_photo:${LISTING._id}:${LISTING.imageId}`);
  assert.equal(doc.snapshot.photoUrl, 'https://cdn/framed.jpg');
  assert.equal(doc.snapshot.photoId, LISTING.imageId);
  assert.deepEqual(doc.evidence, { url: 'https://cdn/copy.jpg', id: 'savespoon/reports/copy-1' });
  assert.deepEqual(photoService.copy.mock.calls[0].arguments, ['https://cdn/framed.jpg', { folder: 'savespoon/reports' }]);
});

test('a photo report is still sent when the copy fails or Cloudinary is not set up', async () => {
  photoService.copy.mock.mockImplementation(async () => { throw new Error('Cloudinary down'); });
  let res = await send(makeUser('customer'), { type: 'listing_photo', listingId: String(LISTING._id), reason: 'offensive' });
  assert.equal(res.status, 201);
  assert.equal(saved[0].evidence, undefined);

  photoService.isConfigured.mock.mockImplementation(() => false);
  res = await send(makeUser('customer'), { type: 'listing_photo', listingId: String(LISTING._id), reason: 'offensive' });
  assert.equal(res.status, 201);
  assert.equal(photoService.copy.mock.callCount(), 1);
});

test('a listing without a photo has no photo to report', async () => {
  state.listing = { ...LISTING, imageId: undefined, imageUrl: null };
  const res = await send(makeUser('customer'), { type: 'listing_photo', listingId: String(LISTING._id), reason: 'wrong_food' });
  assert.equal(res.status, 404);
  assert.equal(res.body.error, 'This listing has no photo to report.');
});

test('customers can report from their own orders, even after the listing is gone', async () => {
  const customer = makeUser('customer');
  state.order = {
    _id: id(), customer: customer._id, vendor: STALL._id, listing: LISTING._id,
    itemName: 'Mee Tarik (old name)', stallName: 'Kafe Cendana',
  };
  state.listing = null;

  const res = await send(customer, { type: 'listing', orderId: String(state.order._id), reason: 'unsafe_food' });

  assert.equal(res.status, 201);
  const [doc] = saved;
  assert.equal(String(doc.order), String(state.order._id));
  assert.equal(doc.hasOrdered, true);
  assert.equal(doc.targetKey, `listing:${LISTING._id}`);
  assert.equal(doc.snapshot.listingTitle, 'Mee Tarik (old name)');
  assert.equal(Order.exists.mock.callCount(), 0);
});

test("a customer cannot report through someone else's order", async () => {
  state.order = { _id: id(), customer: id(), vendor: STALL._id, listing: LISTING._id };
  const res = await send(makeUser('customer'), { type: 'vendor', orderId: String(state.order._id), reason: 'closed_at_pickup' });
  assert.equal(res.status, 403);
  assert.equal(res.body.error, 'You can only report your own orders.');

  state.order = null;
  const missing = await send(makeUser('customer'), { type: 'vendor', orderId: String(id()), reason: 'closed_at_pickup' });
  assert.equal(missing.status, 404);
  assert.equal(saved.length, 0);
});

test('a vendor reports a customer from one of their own orders, without a customer ID', async () => {
  const vendor = makeUser('vendor', 'Pak Din');
  const customerId = id();
  state.owner = { _id: STALL._id, stallName: 'Kafe Cendana' };
  state.customer = { _id: customerId, name: 'Hafiz' };
  state.order = { _id: id(), customer: customerId, vendor: STALL._id, listing: LISTING._id, itemName: 'Mee Tarik' };

  const res = await send(vendor, { type: 'user', orderId: String(state.order._id), reason: 'did_not_collect' });

  assert.equal(res.status, 201);
  const [doc] = saved;
  assert.equal(doc.reporterRole, 'vendor');
  assert.equal(doc.targetKey, `user:${customerId}`);
  assert.equal(String(doc.customer), String(customerId));
  assert.equal(doc.vendor, undefined);
  assert.equal(doc.hasOrdered, true);
  assert.deepEqual(doc.snapshot, { customerName: 'Hafiz', listingTitle: 'Mee Tarik', stallName: 'Kafe Cendana' });
});

test("a vendor cannot report a customer from another stall's order, or one who is gone", async () => {
  const vendor = makeUser('vendor');
  state.owner = { _id: id(), stallName: 'Other Stall' };
  state.order = { _id: id(), customer: id(), vendor: STALL._id };
  let res = await send(vendor, { type: 'user', orderId: String(state.order._id), reason: 'fake_orders' });
  assert.equal(res.status, 403);

  state.owner = { _id: STALL._id, stallName: 'Kafe Cendana' };
  state.customer = null;
  res = await send(vendor, { type: 'user', orderId: String(state.order._id), reason: 'fake_orders' });
  assert.equal(res.status, 404);
  assert.equal(res.body.error, "This customer's account no longer exists.");

  res = await send(vendor, { type: 'user', reason: 'fake_orders' });
  assert.equal(res.status, 404);
  assert.equal(saved.length, 0);
});

test("the Report Customer sheet gets the customer's full name, only for the vendor's own order", async () => {
  const vendor = makeUser('vendor', 'Pak Din');
  const customerId = id();
  state.owner = { _id: STALL._id, stallName: 'Kafe Cendana' };
  state.customer = { _id: customerId, name: 'Muhammad Hafiz bin Ahmad' };
  state.order = { _id: id(), customer: customerId, vendor: STALL._id, itemName: 'Mee Tarik' };
  const url = `/api/reports/customer/${state.order._id}`;

  const res = await call(url, { token: signedIn(vendor) });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body, { name: 'Muhammad Hafiz bin Ahmad' });

  assert.equal((await call(url)).status, 401);
  assert.equal((await call(url, { token: signedIn(makeUser('customer')) })).status, 403);
  state.owner = { _id: id(), stallName: 'Other Stall' };
  assert.equal((await call(url, { token: signedIn(vendor) })).status, 403);
  state.order = null;
  assert.equal((await call(url, { token: signedIn(vendor) })).status, 404);
});

test('a second open report on the same thing gives 409', async () => {
  state.open = true;
  const res = await send(makeUser('customer'), { type: 'listing', listingId: String(LISTING._id), reason: 'unsafe_food' });
  assert.equal(res.status, 409);
  assert.equal(res.body.code, 'ALREADY_REPORTED');
  assert.equal(res.body.error, "You've already reported this. We'll look into it.");
  const [filter] = Report.exists.mock.calls[0].arguments;
  assert.equal(filter.targetKey, `listing:${LISTING._id}`);
  assert.equal(filter.status, 'open');
  assert.equal(saved.length, 0);
});

test('two reports sent at the same moment still give 409, from the unique index', async () => {
  Report.create.mock.mockImplementation(async () => { throw Object.assign(new Error('dup'), { code: 11000 }); });
  const res = await send(makeUser('customer'), { type: 'listing', listingId: String(LISTING._id), reason: 'unsafe_food' });
  assert.equal(res.status, 409);
});

test(`after ${DAILY_LIMIT} reports in 24 hours the next gives 429 with when to try again`, async () => {
  const now = Date.now();
  state.recent = [
    { createdAt: new Date(now - 20 * 60 * 60 * 1000) },
    { createdAt: new Date(now - 2 * 60 * 60 * 1000) },
    { createdAt: new Date(now - 60 * 1000) },
  ];
  const res = await send(makeUser('customer'), { type: 'listing', listingId: String(LISTING._id), reason: 'unsafe_food' });

  assert.equal(res.status, 429);
  assert.equal(res.body.code, 'REPORT_LIMIT');
  assert.equal(res.body.error, 'You can only send 3 reports a day. You can send another in 4 hours.');
  const [filter, , options] = Report.find.mock.calls[0].arguments;
  assert.ok(Math.abs(filter.createdAt.$gte.getTime() - (now - DAY_MS)) < 5000);
  assert.deepEqual(options, { sort: { createdAt: 1 }, limit: DAILY_LIMIT });

  state.recent = state.recent.slice(1);
  assert.equal((await send(makeUser('customer'), { type: 'listing', listingId: String(LISTING._id), reason: 'unsafe_food' })).status, 201);
});

test('the limit is checked after the duplicate check, so a repeat does not look like a limit', async () => {
  state.open = true;
  state.recent = [{ createdAt: new Date() }, { createdAt: new Date() }, { createdAt: new Date() }];
  const res = await send(makeUser('customer'), { type: 'listing', listingId: String(LISTING._id), reason: 'unsafe_food' });
  assert.equal(res.status, 409);
});

test('account deletion keeps reports, marking the reporter and anything about them as deleted, and drops their AI summaries', async () => {
  const update = mock.method(Report, 'updateMany', async () => ({}));
  const forget = mock.method(ReportSummary, 'deleteMany', async () => ({}));
  const userId = id();
  const vendorId = id();
  const at = new Date('2026-12-12T10:00:00Z');

  await reportService.markAccountDeleted({ userId, vendorId }, at);

  assert.deepEqual(update.mock.calls[0].arguments, [
    { reporter: userId, reporterDeletedAt: { $exists: false } },
    { $set: { reporterDeletedAt: at } },
  ]);
  assert.deepEqual(update.mock.calls[1].arguments, [
    { $or: [{ type: 'user', customer: userId }, { vendor: vendorId }], targetDeletedAt: { $exists: false } },
    { $set: { targetDeletedAt: at } },
  ]);

  assert.deepEqual(forget.mock.calls[0].arguments[0], { $or: [{ kind: 'customer', target: userId }, { kind: 'stall', target: vendorId }] });

  await reportService.markAccountDeleted({ userId }, at);
  assert.deepEqual(update.mock.calls[3].arguments[0].$or, [{ type: 'user', customer: userId }]);
  assert.deepEqual(forget.mock.calls[1].arguments[0], { $or: [{ kind: 'customer', target: userId }] });
});

test('the thank-you names what was reported', () => {
  assert.equal(reportService.sentMessage('listing_photo'), "Photo report sent. Thanks, we'll look into it.");
  assert.equal(reportService.sentMessage('vendor'), "Stall report sent. Thanks, we'll look into it.");
  assert.equal(reportService.sentMessage('user'), "Customer report sent. Thanks, we'll look into it.");
});

test('every reason the app can send is a known one', () => {
  assert.deepEqual(Object.keys(REASONS).sort(), ['listing', 'listing_photo', 'user', 'vendor']);
  for (const reasons of Object.values(REASONS)) assert.ok(reasons.includes('other'));
});

test('the sample reports are valid open reports, one per target', () => {
  const customers = [makeUser('customer', 'Customer One'), makeUser('customer', 'Customer Two')];
  const stalls = [
    { _id: id(), user: id(), stallName: 'Warung Pak Din' },
    { _id: id(), user: id(), stallName: 'Kafe Cendana' },
  ];
  const listings = [
    { _id: id(), vendor: stalls[0]._id, title: 'Mee Goreng Mamak' },
    { _id: id(), vendor: stalls[1]._id, title: 'Assorted Kuih Box', imageId: 'kuih', imageUrl: 'https://cdn/kuih.jpg' },
    { _id: id(), vendor: stalls[1]._id, title: 'Chicken Sandwich' },
  ];
  const orders = [
    { _id: id(), customer: customers[0]._id, listing: listings[0]._id },
    { _id: id(), customer: customers[1]._id, listing: listings[1]._id },
  ];

  const docs = sampleReports(customers, listings, stalls, orders);

  assert.equal(docs.length, SAMPLE_REPORTS.length);
  assert.deepEqual(docs.map((doc) => doc.type).sort(), ['listing', 'listing_photo', 'user', 'vendor']);
  assert.equal(new Set(docs.map((doc) => `${doc.reporter}:${doc.targetKey}`)).size, docs.length);
  for (const doc of docs) {
    assert.ok(REASONS[doc.type].includes(doc.reason));
    const report = new Report(doc);
    assert.equal(report.validateSync(), undefined);
    assert.equal(report.status, 'open');
  }
  const byVendor = docs.find((doc) => doc.type === 'user');
  assert.equal(String(byVendor.reporter), String(stalls[1].user));
  assert.equal(String(byVendor.order), String(orders[1]._id));
});
