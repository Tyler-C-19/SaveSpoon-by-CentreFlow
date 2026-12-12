// Builds the sample history in memory only; nothing connects to the shared database.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const {
  buildHistoryCustomers, buildHistoryOrders, randomFrom, HISTORY_PREFIX, HISTORY_EMAIL_PATTERN, DAYS, CANCEL_REASONS,
} = require('../seed/seedHistory');

const NOW = new Date('2026-12-07T04:00:00Z');
const id = () => new mongoose.Types.ObjectId();
const stalls = [
  { _id: id(), stallName: 'Warung Pak Din', address: 'Cafeteria A' },
  { _id: id(), stallName: 'Kafe Cendana', address: 'Cafeteria B' },
];
const listings = [
  { _id: id(), vendor: stalls[0]._id, title: 'Nasi Campur Set', category: 'meals', discountedPrice: 6, originalPrice: 9, pickupStart: NOW, pickupEnd: NOW },
  { _id: id(), vendor: stalls[1]._id, title: 'Mee Goreng Mamak', category: 'meals', discountedPrice: 5, originalPrice: 7.5, pickupStart: NOW, pickupEnd: NOW },
];

function build() {
  const customers = buildHistoryCustomers(NOW).map((customer) => ({ ...customer, _id: id() }));
  return { customers, orders: buildHistoryOrders({ customers, listings, stalls, now: NOW, random: randomFrom(42) }) };
}

test('history customers joined over the period and can never log in', () => {
  const customers = buildHistoryCustomers(NOW);
  assert.equal(customers.length, 24);
  assert.ok(customers.every((customer) => HISTORY_EMAIL_PATTERN.test(customer.email)));
  assert.ok(customers.every((customer) => customer.role === 'customer' && customer.passwordHash === undefined));
  const earliest = Math.min(...customers.map((customer) => customer.createdAt.getTime()));
  assert.ok(earliest >= NOW.getTime() - (DAYS + 1) * 24 * 3600e3);
  assert.ok(customers.every((customer) => customer.createdAt < NOW));
});

test('the removal pattern never matches the main sample accounts', () => {
  for (const email of ['customer1@savespoon.test', 'vendor1@savespoon.test', 'history.customer01@example.com']) {
    assert.equal(HISTORY_EMAIL_PATTERN.test(email), false);
  }
});

test('history orders are all in the past, finished, and placed by customers who had joined', () => {
  const { customers, orders } = build();
  assert.ok(orders.length > 400 && orders.length < 1500, `got ${orders.length}`);
  const joinedAt = new Map(customers.map((customer) => [String(customer._id), customer.createdAt]));

  for (const order of orders) {
    assert.ok(order.requestId.startsWith(HISTORY_PREFIX));
    assert.ok(order.pickupEnd < NOW && order.createdAt < order.pickupStart);
    assert.ok(['completed', 'cancelled'].includes(order.status));
    assert.ok(joinedAt.get(String(order.customer)) < order.createdAt);
    assert.equal(order.totalPrice, Math.round(order.unitPrice * order.quantity * 100) / 100);
    if (order.status === 'cancelled' && order.cancelledBy === 'customer') assert.ok(CANCEL_REASONS.includes(order.cancelReason));
    if (order.cancelledBy === 'vendor') assert.equal(order.cancelReason, undefined);
  }
  assert.equal(new Set(orders.map((order) => order.requestId)).size, orders.length);
});

test('most history orders are completed, and the same seed gives the same history', () => {
  const { orders } = build();
  const completed = orders.filter((order) => order.status === 'completed').length / orders.length;
  assert.ok(completed > 0.78 && completed < 0.93, `completed share ${completed}`);
  assert.deepEqual(build().orders.map((order) => order.quantity), orders.map((order) => order.quantity));
});
