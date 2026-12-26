const mongoose = require('mongoose');
const Listing = require('../models/Listing');
const Vendor = require('../models/Vendor');
const SalesRecord = require('../models/SalesRecord');
const notifications = require('./notificationService');
const { dayOf, dayStart, weekdayOf } = require('./malaysiaDays');

const REPEATING_STATUSES = ['active', 'paused', 'sold_out', 'expired'];
const DUE_BATCH = 200;

function salesRecordFrom(listing, vendor) {
  const sold = listing.soldCount ?? 0;
  const leftover = Math.max(listing.quantityAvailable, 0);
  return {
    listing: listing._id,
    vendor: vendor._id,
    stallName: vendor.stallName,
    pickupAddress: vendor.address,
    itemName: listing.title,
    category: listing.category,
    originalPrice: listing.originalPrice,
    discountedPrice: listing.discountedPrice,
    pickupStart: listing.pickupStart,
    pickupEnd: listing.pickupEnd,
    stockOffered: sold + leftover,
    sold,
    leftover,
  };
}

// Saves the finished round as a sales record, then puts the same listing back on sale.
// Matching the old pickup end means two relists of the same round can't both succeed: null for the second.
async function relistRound(listing, vendor, round, now = new Date(), extraFilter = {}) {
  const before = await Listing.findOneAndUpdate(
    { _id: listing._id, pickupEnd: listing.pickupEnd, ...extraFilter },
    {
      $set: {
        quantityAvailable: round.quantityAvailable,
        pickupStart: new Date(round.pickupStart),
        pickupEnd: new Date(round.pickupEnd),
        soldCount: 0,
        status: round.paused === true ? 'paused' : 'active',
        listedAt: now,
      },
    },
    { returnDocument: 'before' }
  );
  if (!before) return null;

  try {
    await SalesRecord.create(salesRecordFrom(before, vendor));
  } catch (err) {
    await Listing.updateOne(
      { _id: before._id, listedAt: now },
      {
        $set: {
          quantityAvailable: before.quantityAvailable,
          pickupStart: before.pickupStart,
          pickupEnd: before.pickupEnd,
          soldCount: before.soldCount,
          status: before.status,
          listedAt: before.listedAt ?? before.createdAt,
        },
      }
    );
    throw err;
  }

  const relisted = await Listing.findById(listing._id);
  if (relisted) notifications.inBackground(() => notifications.favouriteBack(relisted, vendor, 'relisted'));
  return relisted;
}

// The next repeat round once the current one has ended: on the first repeat day after the current
// round's day that is today or tomorrow, at the same time of day. Null when none is due yet.
function nextRound(listing, now = new Date()) {
  const days = listing.repeat?.days ?? [];
  if (!days.length || listing.pickupEnd > now) return null;

  const start = new Date(listing.pickupStart);
  const length = new Date(listing.pickupEnd).getTime() - start.getTime();
  const lastDay = dayOf(start);
  const timeOfDay = start.getTime() - dayStart(lastDay).getTime();
  const today = dayOf(now);
  for (const day of [today, today + 1]) {
    if (day > lastDay && days.includes(weekdayOf(day))) {
      const pickupStart = new Date(dayStart(day).getTime() + timeOfDay);
      const pickupEnd = new Date(pickupStart.getTime() + length);
      if (pickupEnd > now) return { pickupStart, pickupEnd, quantityAvailable: listing.repeat.quantity };
    }
  }
  return null;
}

const stillRepeating = {
  repeat: { $exists: true },
  status: { $in: REPEATING_STATUSES },
  vendorSuspended: { $ne: true },
};

// Rounds are made when listings are read rather than by a timer, because the server sleeps when idle.
async function relistDue(match = {}, now = new Date()) {
  if (!service.isReady()) return 0;
  try {
    const found = await Listing.find({ ...stillRepeating, pickupEnd: { $lte: now }, ...match }).limit(DUE_BATCH);
    const due = found.map((listing) => ({ listing, round: nextRound(listing, now) })).filter(({ round }) => round);
    if (!due.length) return 0;

    const vendorIds = [...new Set(due.map(({ listing }) => String(listing.vendor)))];
    const vendors = new Map((await Vendor.find({ _id: { $in: vendorIds } })).map((v) => [String(v._id), v]));
    let made = 0;
    for (const { listing, round } of due) {
      const vendor = vendors.get(String(listing.vendor));
      if (vendor && (await relistRound(listing, vendor, round, now, stillRepeating))) made += 1;
    }
    return made;
  } catch (err) {
    console.error('Repeat listings could not be relisted:', err.message);
    return 0;
  }
}

let running = null;

// Every due listing; requests that arrive while a pass runs share it.
function relistAllDue(now = new Date()) {
  running ??= service.relistDue({}, now).finally(() => {
    running = null;
  });
  return running;
}

const service = {
  isReady: () => mongoose.connection.readyState === 1,
  salesRecordFrom,
  relistRound,
  nextRound,
  relistDue,
  relistAllDue,
  REPEATING_STATUSES,
};

module.exports = service;
