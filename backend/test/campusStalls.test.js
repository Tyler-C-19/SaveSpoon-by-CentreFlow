// These tests check the campus sample stalls in memory and never connect to the shared database.
const { test } = require('node:test');
const assert = require('node:assert/strict');

const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const Listing = require('../src/models/Listing');
const { CAMPUS_PLACES } = require('../src/services/campusPlaces');
const { CAMPUS_STALLS, campusStallRecords, campusListings } = require('../seed/campusStalls');

const metresBetween = ([lng1, lat1], [lng2, lat2]) => {
  const scale = Math.cos((lat1 * Math.PI) / 180);
  return Math.hypot((lng2 - lng1) * 111320 * scale, (lat2 - lat1) * 111320);
};

test('campus stalls are valid accounts, stalls and listings with plain names', () => {
  const records = campusStallRecords();
  assert.equal(records.length, CAMPUS_STALLS.length);
  for (const { user, stall, items } of records) {
    const account = new User(user);
    assert.equal(account.validateSync(), undefined, user.email);
    assert.match(user.email, /^campus\.vendor\d{2}@savespoon\.test$/);
    const vendor = new Vendor({ ...stall, user: account._id });
    assert.equal(vendor.validateSync(), undefined, stall.stallName);
    assert.ok(stall.stallName.length <= 40);
    assert.doesNotMatch(stall.stallName, /test|demo|sample/i);
    for (const item of campusListings(vendor, items)) {
      const listing = new Listing({ ...item, pickupStart: new Date(), pickupEnd: new Date(Date.now() + 3600000) });
      assert.equal(listing.validateSync(), undefined, item.title);
      assert.doesNotMatch(item.title, /test|demo|sample/i);
    }
  }
});

test('each campus stall is a short walk from its place', () => {
  for (const [index, record] of campusStallRecords().entries()) {
    const place = CAMPUS_PLACES.find((item) => item.id === CAMPUS_STALLS[index].place);
    const metres = metresBetween(place.point, record.stall.location.coordinates);
    assert.ok(metres > 10 && metres < 150, `${record.stall.stallName} is ${Math.round(metres)} m away`);
  }
});

test('some campus stalls take card and some do not', () => {
  const cards = new Set(CAMPUS_STALLS.map((stall) => stall.acceptsCard));
  assert.deepEqual([...cards].sort(), [false, true]);
});
