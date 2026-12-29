// These tests check the pickup day rule with fixed times and never connect to the shared database.
const { test } = require('node:test');
const assert = require('node:assert/strict');

const { listingError, relistError, listingEditError } = require('../src/validators/listingValidators');
const { dayOf, dayStart, weekdayOf } = require('../src/services/malaysiaDays');

// Monday 14 December 2026, 11:30 PM in Malaysia (3:30 PM UTC, the server's clock).
const lateMonday = new Date('2026-12-14T15:30:00Z');
const myt = (text) => new Date(`${text}+08:00`).toISOString();

const listing = (pickupStart, pickupEnd) => ({
  title: 'Nasi Lemak',
  category: 'Rice',
  isHalal: true,
  originalPrice: 8,
  discountedPrice: 4.5,
  quantityAvailable: 6,
  pickupStart,
  pickupEnd,
});

test('Malaysia days follow UTC+8, not the server clock', () => {
  assert.equal(dayOf(new Date('2026-12-14T15:59:59Z')), dayOf(new Date('2026-12-14T00:00:00Z')));
  assert.equal(dayOf(new Date('2026-12-14T16:00:00Z')), dayOf(new Date('2026-12-14T00:00:00Z')) + 1);
  assert.equal(dayStart(dayOf(lateMonday)).toISOString(), '2026-12-13T16:00:00.000Z');
  assert.equal(weekdayOf(dayOf(lateMonday)), 1);
  assert.equal(weekdayOf(dayOf(new Date('2026-12-20T04:00:00Z'))), 7);
});

test('a pickup later today or any time tomorrow is accepted', () => {
  assert.equal(listingError(listing(myt('2026-12-14T23:35'), myt('2026-12-14T23:59')), lateMonday), null);
  assert.equal(listingError(listing(myt('2026-12-15T00:00'), myt('2026-12-15T02:00')), lateMonday), null);
  assert.equal(listingError(listing(myt('2026-12-15T17:00'), myt('2026-12-15T23:59')), lateMonday), null);
});

test('a pickup that already started today is accepted while it has not ended', () => {
  assert.equal(listingError(listing(myt('2026-12-14T22:00'), myt('2026-12-14T23:45')), lateMonday), null);
});

test('a pickup the day after tomorrow is refused', () => {
  assert.equal(
    listingError(listing(myt('2026-12-16T09:00'), myt('2026-12-16T11:00')), lateMonday),
    'Pickup must be today or tomorrow.'
  );
});

test('a pickup crossing midnight is refused', () => {
  assert.equal(
    listingError(listing(myt('2026-12-14T23:30'), myt('2026-12-15T01:00')), lateMonday),
    'Pickup must start and end on the same day.'
  );
});

test('the day rule uses Malaysia time when UTC is still on the previous day', () => {
  const earlyTuesday = new Date('2026-12-14T16:30:00Z');
  assert.equal(listingError(listing(myt('2026-12-16T09:00'), myt('2026-12-16T11:00')), earlyTuesday), null);
  assert.equal(
    listingError(listing(myt('2026-12-17T09:00'), myt('2026-12-17T11:00')), earlyTuesday),
    'Pickup must be today or tomorrow.'
  );
});

test('relisting and editing use the same day rule', () => {
  const tomorrow = { quantityAvailable: 5, pickupStart: myt('2026-12-15T17:00'), pickupEnd: myt('2026-12-15T19:00') };
  assert.equal(relistError(tomorrow, lateMonday), null);
  assert.equal(
    relistError({ ...tomorrow, pickupStart: myt('2026-12-16T17:00'), pickupEnd: myt('2026-12-16T19:00') }, lateMonday),
    'Pickup must be today or tomorrow.'
  );
  const edit = { ...listing(myt('2026-12-15T17:00'), myt('2026-12-15T19:00')), expectedQuantity: 6 };
  assert.equal(listingEditError(edit, lateMonday), null);
});

test('descriptions may be up to 200 characters', () => {
  const body = listing(myt('2026-12-15T17:00'), myt('2026-12-15T19:00'));
  assert.equal(listingError({ ...body, description: 'A'.repeat(200) }, lateMonday), null);
  assert.equal(
    listingError({ ...body, description: 'A'.repeat(201) }, lateMonday),
    'Description must be 200 characters or fewer.'
  );
});

test('item names may be up to 50 characters', () => {
  const body = listing(myt('2026-12-15T17:00'), myt('2026-12-15T19:00'));
  assert.equal(listingError({ ...body, title: 'A'.repeat(50) }, lateMonday), null);
  assert.equal(listingError({ ...body, title: 'A'.repeat(51) }, lateMonday), 'Item name must be 2 to 50 characters.');
});
