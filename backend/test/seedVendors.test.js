// Checks the demo stall builder only. Nothing here connects to the shared database.
const { test } = require('node:test');
const mongoose = require('mongoose');
const assert = require('node:assert/strict');

const Vendor = require('../src/models/Vendor');
const AdminAction = require('../src/models/AdminAction');
const Order = require('../src/models/Order');
const Listing = require('../src/models/Listing');
const User = require('../src/models/User');
const { buildDemoData, DEMO_PREFIX, DEMO_EMAIL_PATTERN } = require('../seed/seedVendors');

const NOW = new Date('2026-12-14T04:00:00Z');
const ADMIN = { _id: new mongoose.Types.ObjectId(), name: 'Aisyah Rahman' };
const data = buildDemoData(NOW, ADMIN);

async function valid(Model, records) {
  for (const record of records) await new Model(record).validate();
}

test('the demo stalls cover every status, and every record is valid', async () => {
  const statuses = data.stalls.map((stall) => stall.verificationStatus);
  assert.equal(statuses.filter((status) => status === 'waiting').length, 5);
  assert.equal(statuses.filter((status) => status === 'verified').length, 5);
  assert.equal(statuses.filter((status) => status === 'rejected').length, 6);

  await valid(Vendor, data.stalls);
  await valid(AdminAction, data.actions);
  await valid(Order, data.orders);
  await valid(Listing, data.listings);
  await valid(User, [...data.customers, ...data.vendorUsers]);
});

test('every rejected stall has a reason, and the history ends at each stall\'s status', () => {
  for (const stall of data.stalls) {
    const history = data.actions.filter((entry) => entry.vendor === stall._id);
    const last = history[history.length - 1];
    assert.equal(last?.to ?? 'waiting', stall.verificationStatus);
    assert.equal(Boolean(stall.verificationReason), stall.verificationStatus === 'rejected', stall.stallName);
    for (let i = 1; i < history.length; i += 1) {
      assert.equal(history[i].from, history[i - 1].to);
      assert.ok(history[i].createdAt > history[i - 1].createdAt);
    }
  }
  const actions = new Set(data.actions.map((entry) => entry.action));
  assert.deepEqual([...actions].sort(), ['details_changed', 'reject', 'unverify', 'verify']);
  const reasons = new Set(data.actions.map((entry) => entry.reasonCode).filter(Boolean));
  assert.equal(reasons.size, 6);
});

test('nobody can log in as a demo account, and everything is in the past', () => {
  for (const user of [...data.customers, ...data.vendorUsers]) {
    assert.match(user.email, DEMO_EMAIL_PATTERN);
    assert.equal(user.passwordHash, undefined);
  }
  assert.ok(data.orders.every((order) => order.requestId.startsWith(DEMO_PREFIX)));
  assert.ok(data.orders.every((order) => order.pickupEnd < NOW && order.createdAt < NOW));
  assert.ok(data.listings.every((listing) => listing.status === 'expired' && listing.pickupEnd < NOW));
  assert.ok(data.actions.every((entry) => entry.createdAt < NOW));
});

test('the same run gives the same demo set', () => {
  const again = buildDemoData(NOW, ADMIN);
  assert.deepEqual(again.stalls.map((stall) => stall.location.coordinates), data.stalls.map((stall) => stall.location.coordinates));
  assert.equal(again.orders.length, data.orders.length);
});

test('every decision is by the real admin, and there are no demo admins', () => {
  for (const entry of data.actions) {
    if (entry.action === 'details_changed') assert.equal(entry.admin, undefined);
    else assert.deepEqual([entry.admin, entry.adminName], [ADMIN._id, 'Aisyah Rahman']);
  }
  assert.ok(!DEMO_EMAIL_PATTERN.test('demo.admin1@savespoon.test'));
  assert.ok(data.stalls.some((stall) => stall.stallName.startsWith('Mee Tarik') && stall.verificationStatus === 'verified'));
});
