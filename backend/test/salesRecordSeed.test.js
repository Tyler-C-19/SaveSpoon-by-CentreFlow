// Checks the sample sales records without connecting to the shared database.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const SalesRecord = require('../src/models/SalesRecord');
const { sampleListings } = require('../seed/sampleListings');
const { sampleSalesRecords, missingSampleRecords, SAMPLE_ROUNDS } = require('../seed/sampleSalesRecords');
const { periodRange } = require('../src/services/salesInsightsService');

const stalls = ['Warung Pak Din', 'Kafe Cendana', 'Roti Bakar Kak Ina'].map((stallName, index) => ({
  _id: new mongoose.Types.ObjectId(),
  stallName,
  address: `Cafeteria ${index + 1}, UTM Skudai`,
  location: { type: 'Point', coordinates: [103.6385, 1.559] },
}));
const listings = sampleListings(stalls).map((fields) => ({ _id: new mongoose.Types.ObjectId(), ...fields }));

test('each sample round becomes a valid sales record for an earlier day', () => {
  const records = sampleSalesRecords(listings, stalls);
  assert.equal(records.length, SAMPLE_ROUNDS.length);
  for (const record of records) {
    const listing = listings.find((item) => String(item._id) === String(record.listing));
    const stall = stalls.find((item) => String(item._id) === String(record.vendor));
    assert.equal(record.itemName, listing.title);
    assert.equal(record.stallName, stall.stallName);
    assert.equal(record.pickupAddress, stall.address);
    assert.equal(record.stockOffered, record.sold + record.leftover);
    assert.ok(record.pickupEnd < new Date(), 'earlier rounds have ended');
    assert.equal(new SalesRecord(record).validateSync(), undefined);
  }
});

test('the sample history is recent even for listings seeded on an earlier day', () => {
  const now = new Date();
  const seededEarlier = listings.map((item) => ({
    ...item,
    pickupStart: new Date(item.pickupStart.getTime() - 9 * 24 * 60 * 60 * 1000),
    pickupEnd: new Date(item.pickupEnd.getTime() - 9 * 24 * 60 * 60 * 1000),
  }));
  const { from } = periodRange('30d', now);
  for (const records of [sampleSalesRecords(listings, stalls, now), sampleSalesRecords(seededEarlier, stalls, now)]) {
    const recent = records.filter((record) => record.pickupStart >= from);
    assert.equal(recent.length, SAMPLE_ROUNDS.filter((round) => round.daysAgo < 30).length);
    assert.ok(records.every((record) => record.pickupStart < periodRange('today', now).from), 'all before today');
    // Every sample stall has some history, and one item has none (Mee Tarik).
    assert.equal(new Set(recent.map((record) => String(record.vendor))).size, 3);
    assert.ok(records.every((record) => record.itemName !== 'Mee Tarik'));
  }
});

test('running the sales-records seed again adds only the rounds not saved yet', () => {
  const records = sampleSalesRecords(listings, stalls);
  assert.deepEqual(missingSampleRecords(records, []), records);
  assert.deepEqual(missingSampleRecords(records, records), []);
  const saved = records.slice(0, 5).map(({ listing, pickupStart }) => ({ listing, pickupStart }));
  assert.equal(missingSampleRecords(records, saved).length, records.length - 5);
});
