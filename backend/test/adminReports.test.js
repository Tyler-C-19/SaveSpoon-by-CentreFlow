// These tests replace database calls with mocks and never connect to the shared database.
process.env.JWT_SECRET = 'test-secret';

const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const Listing = require('../src/models/Listing');
const Order = require('../src/models/Order');
const Report = require('../src/models/Report');
const AdminAction = require('../src/models/AdminAction');
const notificationService = require('../src/services/notificationService');
const pushService = require('../src/services/pushService');
const emailService = require('../src/services/emailService');
const moderation = require('../src/services/moderationService');
const suspension = require('../src/services/suspensionService');
const verification = require('../src/services/verificationService');
const { signToken } = require('../src/services/tokenService');
const { call } = require('./testServer');

beforeEach(() => mock.restoreAll());

const ADMIN = new User({ name: 'Admin One', email: 'admin@example.com', role: 'admin', emailVerified: true });
const REPORT_ID = new mongoose.Types.ObjectId();
const OTHER_ID = new mongoose.Types.ObjectId();
const STALL_ID = new mongoose.Types.ObjectId();
const OWNER_ID = new mongoose.Types.ObjectId();
const LISTING_ID = new mongoose.Types.ObjectId();
const CUSTOMER_ID = new mongoose.Types.ObjectId();
const REPORTER_ID = new mongoose.Types.ObjectId();
const CREATED = new Date('2026-12-10T04:00:00Z');

function chain(value) {
  const result = Promise.resolve(value);
  for (const name of ['select', 'sort', 'skip', 'limit', 'populate']) result[name] = () => result;
  result.lean = async () => value;
  return result;
}

const people = new Map();

function signedIn(user = ADMIN) {
  mock.method(User, 'findById', (id) => chain(String(id) === user.id ? user : people.get(String(id)) ?? null));
  return signToken(user.id);
}

function listingReport(fields = {}) {
  return {
    _id: REPORT_ID, reporter: REPORTER_ID, reporterRole: 'customer', reporterName: 'Aina', type: 'listing',
    targetKey: `listing:${LISTING_ID}`, listing: LISTING_ID, vendor: STALL_ID, hasOrdered: true,
    snapshot: { listingTitle: 'Nasi Lemak', stallName: 'Warung Siti' }, reason: 'unsafe_food',
    details: 'Smelled off', status: 'open', createdAt: CREATED, ...fields,
  };
}

function customerReport(fields = {}) {
  return {
    _id: REPORT_ID, reporter: OWNER_ID, reporterRole: 'vendor', reporterName: 'Siti', type: 'user',
    targetKey: `user:${CUSTOMER_ID}`, customer: CUSTOMER_ID, hasOrdered: true,
    snapshot: { customerName: 'Ali Bakar', listingTitle: 'Nasi Lemak', stallName: 'Warung Siti' },
    reason: 'did_not_collect', status: 'open', createdAt: CREATED, ...fields,
  };
}

function quiet() {
  const sent = [];
  mock.method(notificationService, 'inBackground', (task) => task());
  mock.method(notificationService, 'listingsChanged', async () => {});
  mock.method(notificationService, 'deliver', async (entries) => { sent.push(...entries); return entries; });
  mock.method(pushService, 'sendToTokens', async () => []);
  mock.method(emailService, 'sendAccountSuspendedEmail', async () => {});
  const actions = [];
  mock.method(AdminAction, 'create', async (entry) => { actions.push(entry); return entry; });
  mock.method(AdminAction, 'find', () => chain([]));
  mock.method(suspension, 'countActiveOrdersOf', async () => 0);
  mock.method(suspension, 'lastActivePickup', async () => null);
  mock.method(Order, 'countDocuments', async () => 0);
  return { sent, actions };
}

// The lookups a report page makes: the listing is gone, the stall and customer are found.
function lookupsFor({ listings = [] } = {}) {
  mock.method(Listing, 'find', () => chain(listings));
  mock.method(Vendor, 'find', (filter) => chain(filter.stallName
    ? [{ _id: STALL_ID }]
    : [{ _id: STALL_ID, stallName: 'Warung Siti', address: 'Arked Meranti', createdAt: CREATED, user: OWNER_ID }]));
  mock.method(User, 'find', (filter) => chain(filter.name
    ? [{ _id: CUSTOMER_ID }]
    : [{ _id: CUSTOMER_ID, name: 'Ali Bakar', email: 'ali@example.com', createdAt: CREATED, status: 'active' }]));
}

const ROUTES = [
  ['GET', '/api/admin/reports'], ['GET', `/api/admin/reports/${REPORT_ID}`],
  ['POST', `/api/admin/reports/${REPORT_ID}/resolve`], ['POST', `/api/admin/reports/${REPORT_ID}/dismiss`],
];

test('report review routes need an admin token', async () => {
  for (const [method, url] of ROUTES) {
    assert.equal((await call(url, { method })).status, 401);
    for (const role of ['customer', 'vendor']) {
      const token = signedIn(new User({ name: 'Someone', email: `${role}@example.com`, role, emailVerified: true }));
      assert.equal((await call(url, { method, token })).status, 403);
      mock.restoreAll();
    }
  }
});

test('the report list filters by status and type, searches names and live stall or customer names, and pages by 30', async () => {
  const token = signedIn();
  const reports = Array.from({ length: 31 }, (_, index) => listingReport({ _id: new mongoose.Types.ObjectId(), createdAt: new Date(CREATED - index) }));
  const find = mock.method(Report, 'find', () => chain(reports));
  const count = mock.method(Report, 'countDocuments', async () => 31);
  lookupsFor();

  const res = await call('/api/admin/reports?status=open&type=listing&q=sit(i', { token });
  assert.equal(res.status, 200);
  assert.equal(res.body.reports.length, 30);
  assert.equal(res.body.hasMore, true);
  assert.equal(res.body.total, 31);
  const [row] = res.body.reports;
  assert.equal(row.reasonLabel, 'Unsafe or spoiled food');
  assert.equal(row.typeLabel, 'Listing');
  assert.equal(row.subject, 'Nasi Lemak');
  assert.equal(row.reporterRole, 'customer');
  assert.equal(row.listingState, 'deleted');
  assert.deepEqual(row.target, {
    kind: 'stall', id: String(STALL_ID), name: 'Warung Siti', address: 'Arked Meranti', email: null, joinedAt: CREATED.toISOString(), deleted: false,
  });

  const [match] = find.mock.calls[0].arguments;
  assert.equal(match.status, 'open');
  assert.equal(match.type, 'listing');
  assert.equal(match.$or[0]['snapshot.listingTitle'].source, 'sit\\(i');
  assert.deepEqual(match.$or[4], { vendor: { $in: [STALL_ID] } });
  assert.deepEqual(match.$or[5], { customer: { $in: [CUSTOMER_ID] } });
  assert.deepEqual(count.mock.calls[0].arguments[0], match);

  await call('/api/admin/reports', { token });
  assert.deepEqual(find.mock.calls[1].arguments[0], {});

  for (const bad of ['status=closed', 'type=order', 'page=0', `q=${'x'.repeat(51)}`]) {
    assert.equal((await call(`/api/admin/reports?${bad}`, { token })).status, 400, bad);
  }
});

test('a customer report row tells same-name customers apart by email', async () => {
  const token = signedIn();
  mock.method(Report, 'find', () => chain([customerReport()]));
  mock.method(Report, 'countDocuments', async () => 1);
  lookupsFor();

  const res = await call('/api/admin/reports?type=user', { token });
  const [row] = res.body.reports;
  assert.equal(row.target.kind, 'customer');
  assert.equal(row.target.email, 'ali@example.com');
  assert.equal(row.target.address, null);
  assert.equal(row.listingState, null);
});

test('report details say "deleted" for a listing that no longer exists and group by the stall ID', async () => {
  people.set(String(REPORTER_ID), { name: 'Aina', email: 'aina@example.com' });
  const token = signedIn();
  mock.method(Report, 'findById', () => chain(listingReport()));
  const older = listingReport({ _id: OTHER_ID, type: 'vendor', reason: 'closed_at_pickup', status: 'resolved', outcome: 'warned' });
  const find = mock.method(Report, 'find', () => chain([older]));
  const count = mock.method(Report, 'countDocuments', async () => 0);
  mock.method(Listing, 'findById', () => chain(null));
  mock.method(Vendor, 'findById', () => chain({
    _id: STALL_ID, stallName: 'Warung Siti', address: 'Arked Meranti', createdAt: CREATED, verificationStatus: 'verified',
    user: { _id: OWNER_ID, name: 'Siti', email: 'siti@example.com', status: 'active' },
  }));
  mock.method(Order, 'findById', () => chain(null));
  lookupsFor();
  quiet();

  const res = await call(`/api/admin/reports/${REPORT_ID}`, { token });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body.listing, { id: String(LISTING_ID), title: 'Nasi Lemak', state: 'deleted', removedReason: null, imageUrl: null });
  assert.equal(res.body.report.listingState, 'deleted');
  assert.equal(res.body.report.details, 'Smelled off');
  assert.equal(res.body.reporter.email, 'aina@example.com');
  assert.equal(res.body.stall.ownerId, String(OWNER_ID));
  assert.equal(res.body.stall.verificationStatus, 'verified');
  assert.equal(res.body.customer, null);
  assert.equal(res.body.others[0].outcomeLabel, 'Warning');
  assert.deepEqual(res.body.outcomes.map(([code]) => code), ['warned', 'listing_removed', 'account_suspended', 'other']);

  const [others] = find.mock.calls[0].arguments;
  assert.equal(String(others.vendor), String(STALL_ID));
  assert.deepEqual(others.type, { $ne: 'user' });
  assert.equal(count.mock.calls[0].arguments[0].status, 'open');

  assert.equal((await call('/api/admin/reports/nope', { token })).status, 404);
  people.clear();
});

test('a customer report offers no stall outcomes', async () => {
  const token = signedIn();
  mock.method(Report, 'findById', () => chain(customerReport()));
  mock.method(Report, 'find', () => chain([]));
  mock.method(Report, 'countDocuments', async () => 0);
  mock.method(Order, 'findById', () => chain(null));
  lookupsFor();
  quiet();

  const res = await call(`/api/admin/reports/${REPORT_ID}`, { token });
  assert.equal(res.status, 200);
  assert.equal(res.body.customer.deleted, true);
  assert.deepEqual(res.body.outcomes, [['warned', 'Issue Warning'], ['account_suspended', 'Suspend Customer Account'], ['other', 'Other Action']]);
});

function closing(report, { others = [], listingStatus = 'removed' } = {}) {
  let current = { ...report };
  mock.method(Report, 'findById', () => chain(current));
  const update = mock.method(Report, 'findOneAndUpdate', (filter, change) => {
    if (current.status !== filter.status) return chain(null);
    current = { ...current, ...change.$set };
    return chain(current);
  });
  const find = mock.method(Report, 'find', (filter) => chain(filter.status === 'open' ? others : []));
  const updateMany = mock.method(Report, 'updateMany', async () => ({ modifiedCount: others.length }));
  mock.method(Report, 'countDocuments', async () => others.length);
  mock.method(Listing, 'findById', () => chain({ _id: LISTING_ID, title: 'Nasi Lemak', status: listingStatus, pickupEnd: new Date('2099-01-01') }));
  mock.method(Vendor, 'findById', () => chain({
    _id: STALL_ID, stallName: 'Warung Siti', verificationStatus: 'verified', user: { _id: OWNER_ID, name: 'Siti', role: 'vendor', status: 'active' },
  }));
  mock.method(Order, 'findById', () => chain(null));
  lookupsFor();
  return { update, find, updateMany };
}

test('resolving checks the outcome and note', async () => {
  const token = signedIn();
  closing(customerReport());
  quiet();
  const url = `/api/admin/reports/${REPORT_ID}/resolve`;
  for (const [body, message] of [
    [{}, 'Choose an outcome.'],
    [{ outcome: 'listing_removed' }, 'Choose an outcome.'],
    [{ outcome: 'warned' }, 'Write the warning to send.'],
    [{ outcome: 'other', note: '  ' }, 'Write what was done.'],
    [{ outcome: 'account_suspended', note: 'x'.repeat(201) }, 'Keep the note to 200 characters.'],
    [{ outcome: 'account_suspended', note: 5 }, 'Write the note as text.'],
  ]) {
    const res = await call(url, { method: 'POST', token, body });
    assert.equal(res.status, 400, JSON.stringify(body));
    assert.equal(res.body.error, message);
  }
});

test('resolving a report closes it once, records who and tells the reporter without details', async () => {
  const token = signedIn();
  const { update } = closing(listingReport());
  const { sent } = quiet();

  const res = await call(`/api/admin/reports/${REPORT_ID}/resolve`, { method: 'POST', token, body: { outcome: 'listing_removed', note: ' Removed it ' } });
  assert.equal(res.status, 200);
  assert.equal(res.body.closed, 1);
  assert.equal(res.body.report.status, 'resolved');
  assert.equal(res.body.report.outcomeLabel, 'Listing removed');
  assert.equal(res.body.report.resolvedByName, 'Admin One');
  assert.equal(res.body.report.note, 'Removed it');

  const [filter, change] = update.mock.calls[0].arguments;
  assert.equal(filter.status, 'open');
  assert.equal(String(change.$set.resolvedBy), ADMIN.id);
  assert.ok(change.$set.resolvedAt instanceof Date);

  assert.equal(sent.length, 1);
  assert.equal(String(sent[0].user), String(REPORTER_ID));
  assert.equal(sent[0].type, 'report_update');
  assert.equal(sent[0].title, 'Report reviewed');
  assert.equal(sent[0].body, "We've reviewed your report about Nasi Lemak and taken action.\n\nThanks for helping keep SaveSpoon safe.");

  const again = await call(`/api/admin/reports/${REPORT_ID}/resolve`, { method: 'POST', token, body: { outcome: 'other', note: 'x' } });
  assert.equal(again.status, 409);
  assert.equal(again.body.error, 'This report was already handled. Open it again to see what happened.');
});

test('closing can also close the target\'s other open reports and tells each reporter who still has an account', async () => {
  const token = signedIn();
  const others = [
    listingReport({ _id: OTHER_ID, reporter: new mongoose.Types.ObjectId(), type: 'vendor', snapshot: { stallName: 'Warung Siti' } }),
    listingReport({ _id: new mongoose.Types.ObjectId(), reporterDeletedAt: CREATED }),
  ];
  const { updateMany, find } = closing(listingReport(), { others });
  const { sent } = quiet();

  const res = await call(`/api/admin/reports/${REPORT_ID}/dismiss`, { method: 'POST', token, body: { note: 'Checked the stall', closeOthers: true } });
  assert.equal(res.status, 200);
  assert.equal(res.body.closed, 3);
  const [ids, change] = updateMany.mock.calls[0].arguments;
  assert.deepEqual(ids._id.$in, others.map((other) => other._id));
  assert.equal(ids.status, 'open');
  assert.equal(change.$set.status, 'dismissed');
  assert.equal(change.$set.outcome, undefined);
  assert.equal(String(find.mock.calls[0].arguments[0].vendor), String(STALL_ID));

  assert.equal(sent.length, 2);
  assert.equal(sent[1].body, "We've reviewed your report about Warung Siti and didn't find a problem this time.\n\nThanks for letting us know.");
});

test('resolving as Listing removed removes the listing with the reason the vendor sees, linked to the report', async () => {
  const token = signedIn();
  closing(listingReport(), { listingStatus: 'active' });
  const { sent } = quiet();
  const remove = mock.method(moderation, 'removeListing', async () => ({
    status: 200, cancelledOrders: 2, notice: { user: OWNER_ID, type: 'listing_removed', title: 'Listing removed by SaveSpoon', body: 'x' },
  }));

  const res = await call(`/api/admin/reports/${REPORT_ID}/resolve`, {
    method: 'POST', token, body: { outcome: 'listing_removed', action: { reason: 'food_safety', cancelOrders: false } },
  });
  assert.equal(res.status, 200);
  assert.equal(res.body.done, 'Listing removed. 2 active orders were cancelled, and the customers were told.');
  const [args] = remove.mock.calls[0].arguments;
  assert.equal(args.id, String(LISTING_ID));
  assert.equal(args.reasonCode, 'food_safety');
  assert.equal(String(args.reportId), String(REPORT_ID));
  assert.ok(sent.some((entry) => entry.type === 'listing_removed'));
  assert.ok(sent.some((entry) => entry.type === 'report_update'));
});

test('a refused action leaves the report open', async () => {
  const token = signedIn();
  const { update } = closing(listingReport(), { listingStatus: 'active' });
  quiet();
  mock.method(moderation, 'removeListing', async () => ({ status: 400, error: 'Choose a reason.' }));
  const res = await call(`/api/admin/reports/${REPORT_ID}/resolve`, { method: 'POST', token, body: { outcome: 'listing_removed' } });
  assert.equal(res.status, 400);
  assert.equal(res.body.error, 'Choose a reason.');
  assert.equal(update.mock.callCount(), 0);
});

test('an action already done is only recorded', async () => {
  const token = signedIn();
  closing(listingReport(), { listingStatus: 'removed' });
  quiet();
  const remove = mock.method(moderation, 'removeListing', async () => ({ status: 200 }));
  const res = await call(`/api/admin/reports/${REPORT_ID}/resolve`, { method: 'POST', token, body: { outcome: 'listing_removed' } });
  assert.equal(res.status, 200);
  assert.equal(remove.mock.callCount(), 0);
  assert.equal(res.body.report.outcomeLabel, 'Listing removed');
});

test('resolving as Badge removed takes the stall\'s badge away', async () => {
  const token = signedIn();
  closing(listingReport({ type: 'vendor' }));
  quiet();
  const decide = mock.method(verification, 'decide', async () => ({ status: 200, notice: null }));
  const res = await call(`/api/admin/reports/${REPORT_ID}/resolve`, { method: 'POST', token, body: { outcome: 'badge_removed', action: { reason: 'other', note: 'Fake stall' } } });
  assert.equal(res.status, 200);
  assert.equal(res.body.done, 'Verified badge removed. The vendor was told why.');
  const [args] = decide.mock.calls[0].arguments;
  assert.deepEqual([args.id, args.action, args.reasonCode, args.note], [String(STALL_ID), 'unverify', 'other', 'Fake stall']);
});

test('resolving as Account suspended suspends the account, or schedules it when orders are active', async () => {
  const token = signedIn();
  closing(listingReport({ type: 'vendor' }));
  quiet();
  const suspend = mock.method(suspension, 'suspendUser', async () => ({ status: 200 }));
  let res = await call(`/api/admin/reports/${REPORT_ID}/resolve`, { method: 'POST', token, body: { outcome: 'account_suspended', action: { reason: 'abuse' } } });
  assert.equal(res.body.done, 'Account suspended. They were signed out and emailed.');
  const [args] = suspend.mock.calls[0].arguments;
  assert.deepEqual([args.id, args.reasonCode, args.whenOrdersEnd, String(args.reportId)], [String(OWNER_ID), 'abuse', true, String(REPORT_ID)]);

  mock.restoreAll();
  signedIn();
  closing(listingReport({ type: 'vendor' }));
  quiet();
  mock.method(suspension, 'countActiveOrdersOf', async () => 2);
  mock.method(suspension, 'suspendUser', async () => ({ status: 200 }));
  res = await call(`/api/admin/reports/${REPORT_ID}/resolve`, { method: 'POST', token, body: { outcome: 'account_suspended', action: { reason: 'abuse' } } });
  assert.equal(res.body.done, 'Suspension scheduled: it starts once their current orders are completed.');
});

test('the panel says what each action outcome would do', async () => {
  const token = signedIn();
  closing(listingReport(), { listingStatus: 'active' });
  quiet();
  mock.method(Order, 'countDocuments', async () => 3);
  const res = await call(`/api/admin/reports/${REPORT_ID}`, { token });
  assert.deepEqual(res.body.resolveWith.listing_removed, { needed: true, activeOrders: 3 });
  assert.equal(res.body.resolveWith.badge_removed, undefined);
  assert.equal(res.body.resolveWith.account_suspended.needed, true);
  assert.equal(res.body.resolveWith.account_suspended.role, 'vendor');
  assert.ok(res.body.resolveWith.account_suspended.reasons.some(([code]) => code === 'unsafe_food'));
  assert.equal(res.body.outcomes.some(([code]) => code === 'suspension_scheduled'), false);
});

test('dismissing needs a note', async () => {
  const token = signedIn();
  closing(listingReport());
  quiet();
  const res = await call(`/api/admin/reports/${REPORT_ID}/dismiss`, { method: 'POST', token, body: {} });
  assert.equal(res.status, 400);
  assert.equal(res.body.error, 'Write why the report is dismissed.');
});

test('a warning goes to the stall owner, is logged against the report and ends with the appeal line', async () => {
  const token = signedIn();
  closing(listingReport({ type: 'vendor', reason: 'closed_at_pickup' }));
  const { sent, actions } = quiet();

  const res = await call(`/api/admin/reports/${REPORT_ID}/resolve`, {
    method: 'POST', token, body: { outcome: 'warned', note: 'Stall was closed during pickup time.' },
  });
  assert.equal(res.status, 200);
  assert.equal(actions.length, 1);
  assert.equal(actions[0].action, 'warn');
  assert.equal(actions[0].targetType, 'user');
  assert.equal(String(actions[0].user), String(OWNER_ID));
  assert.equal(String(actions[0].report), String(REPORT_ID));
  assert.equal(actions[0].stallName, 'Warung Siti');

  const warning = sent.find((entry) => entry.type === 'account_notice');
  assert.equal(String(warning.user), String(OWNER_ID));
  assert.equal(warning.title, 'Account warning');
  assert.equal(
    warning.body,
    "Reason: Stall was closed during pickup time.\n\nPlease follow SaveSpoon's rules. If this happens again, your account may be suspended."
      + '\n\nIf you think this is a mistake, email support@savespoon.com to appeal.'
  );
});

test('a deleted account can\'t be warned', async () => {
  const token = signedIn();
  closing(customerReport({ targetDeletedAt: CREATED }));
  quiet();
  const res = await call(`/api/admin/reports/${REPORT_ID}/resolve`, { method: 'POST', token, body: { outcome: 'warned', note: 'Collect your orders.' } });
  assert.equal(res.status, 409);
  assert.equal(res.body.error, "This account was deleted, so it can't be warned.");
});

test('suspending or removing from a report links the action to it, and a bad report ID is refused', async () => {
  const customer = new User({ _id: CUSTOMER_ID, name: 'Ali Bakar', email: 'ali@example.com', role: 'customer', emailVerified: true });
  const listing = new Listing({
    _id: LISTING_ID, vendor: STALL_ID, title: 'Nasi Lemak', status: 'active', originalPrice: 5, discountedPrice: 3,
    quantityAvailable: 3, pickupStart: new Date('2099-01-01T08:00:00Z'), pickupEnd: new Date('2099-01-01T10:00:00Z'), category: 'meal',
  });
  people.set(String(CUSTOMER_ID), customer);
  const token = signedIn();
  const { actions } = quiet();
  mock.method(Vendor, 'findOne', () => chain(null));
  mock.method(Vendor, 'findById', () => chain({ _id: STALL_ID, stallName: 'Warung Siti', user: OWNER_ID }));
  mock.method(Order, 'countDocuments', async () => 0);
  mock.method(Order, 'find', () => chain([]));
  mock.method(User, 'findOneAndUpdate', async () => customer);
  mock.method(User, 'updateOne', async () => ({}));
  mock.method(Listing, 'findById', () => chain(listing));
  mock.method(Listing, 'findOneAndUpdate', async () => listing);
  mock.method(Listing, 'updateMany', async () => ({}));

  const suspended = await call(`/api/admin/users/${CUSTOMER_ID}/suspend`, { method: 'POST', token, body: { reason: 'no_shows', report: String(REPORT_ID) } });
  assert.equal(suspended.status, 200);
  assert.equal(actions[0].action, 'suspend');
  assert.equal(String(actions[0].report), String(REPORT_ID));

  const removed = await call(`/api/admin/listings/${LISTING_ID}/remove`, { method: 'POST', token, body: { reason: 'misleading', report: String(REPORT_ID) } });
  assert.equal(removed.status, 200);
  assert.equal(actions[1].action, 'remove_listing');
  assert.equal(String(actions[1].report), String(REPORT_ID));

  for (const url of [`/api/admin/users/${CUSTOMER_ID}/suspend`, `/api/admin/listings/${LISTING_ID}/remove`]) {
    const res = await call(url, { method: 'POST', token, body: { reason: 'other', note: 'x', report: 'not-an-id' } });
    assert.equal(res.status, 400);
    assert.equal(res.body.error, 'Open the report again and retry.');
  }
  people.clear();
});
