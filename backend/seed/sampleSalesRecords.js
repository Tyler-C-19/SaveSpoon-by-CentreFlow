const DAY_MS = 24 * 60 * 60 * 1000;
const TIME_ZONE_OFFSET_MS = 8 * 60 * 60 * 1000;

// Earlier rounds of the sample listings, as if they had been relisted on previous days: about a
// month of sales history for the 3 sample stalls, plus one round older than 30 days.
// Mee Tarik has none on purpose, so Previously Sold's "Not sold before" shows too.
const SAMPLE_ROUNDS = [
  { title: 'Nasi Campur Set', daysAgo: 1, sold: 9, leftover: 1 },
  { title: 'Nasi Campur Set', daysAgo: 2, sold: 6, leftover: 4 },
  { title: 'Nasi Campur Set', daysAgo: 4, sold: 8, leftover: 2 },
  { title: 'Nasi Campur Set', daysAgo: 6, sold: 10, leftover: 0 },
  { title: 'Nasi Campur Set', daysAgo: 9, sold: 7, leftover: 3 },
  { title: 'Nasi Campur Set', daysAgo: 13, sold: 9, leftover: 1 },
  { title: 'Nasi Campur Set', daysAgo: 20, sold: 5, leftover: 5 },
  { title: 'Nasi Campur Set', daysAgo: 27, sold: 8, leftover: 2 },
  { title: 'Nasi Campur Set', daysAgo: 35, sold: 10, leftover: 0 },
  { title: 'Ayam Goreng Rice', daysAgo: 1, sold: 6, leftover: 2 },
  { title: 'Ayam Goreng Rice', daysAgo: 3, sold: 8, leftover: 0 },
  { title: 'Ayam Goreng Rice', daysAgo: 5, sold: 5, leftover: 3 },
  { title: 'Ayam Goreng Rice', daysAgo: 8, sold: 7, leftover: 1 },
  { title: 'Ayam Goreng Rice', daysAgo: 15, sold: 4, leftover: 4 },
  { title: 'Ayam Goreng Rice', daysAgo: 24, sold: 6, leftover: 2 },
  { title: 'Mee Goreng Mamak', daysAgo: 1, sold: 12, leftover: 0 },
  { title: 'Mee Goreng Mamak', daysAgo: 3, sold: 10, leftover: 2 },
  { title: 'Mee Goreng Mamak', daysAgo: 7, sold: 11, leftover: 1 },
  { title: 'Mee Goreng Mamak', daysAgo: 12, sold: 9, leftover: 3 },
  { title: 'Mee Goreng Mamak', daysAgo: 19, sold: 12, leftover: 0 },
  { title: 'Roti Jala (3 pcs) with Curry', daysAgo: 2, sold: 5, leftover: 5 },
  { title: 'Roti Jala (3 pcs) with Curry', daysAgo: 6, sold: 7, leftover: 3 },
  { title: 'Roti Jala (3 pcs) with Curry', daysAgo: 14, sold: 4, leftover: 6 },

  { title: 'Chicken Sandwich', daysAgo: 1, sold: 4, leftover: 2 },
  { title: 'Chicken Sandwich', daysAgo: 5, sold: 6, leftover: 0 },
  { title: 'Chicken Sandwich', daysAgo: 10, sold: 3, leftover: 3 },
  { title: 'Chicken Sandwich', daysAgo: 18, sold: 5, leftover: 1 },
  { title: 'Assorted Kuih Box', daysAgo: 2, sold: 8, leftover: 0 },
  { title: 'Assorted Kuih Box', daysAgo: 7, sold: 6, leftover: 2 },
  { title: 'Assorted Kuih Box', daysAgo: 16, sold: 7, leftover: 1 },
  { title: 'Assorted Kuih Box', daysAgo: 25, sold: 5, leftover: 3 },
];

// The Malaysia day a time falls on, as a day number.
const dayNumber = (date) => Math.floor((new Date(date).getTime() + TIME_ZONE_OFFSET_MS) / DAY_MS);

// Each round keeps its listing's pickup time of day, moved to `daysAgo` days before today, so the
// history stays recent even when the listings were seeded on an earlier day.
function sampleSalesRecords(listings, stalls, now = new Date()) {
  return SAMPLE_ROUNDS.map(({ title, daysAgo, sold, leftover }) => {
    const listing = listings.find((item) => item.title === title);
    const stall = stalls.find((item) => String(item._id) === String(listing.vendor));
    const shiftMs = (dayNumber(now) - dayNumber(listing.pickupStart) - daysAgo) * DAY_MS;
    const moved = (date) => new Date(new Date(date).getTime() + shiftMs);
    return {
      listing: listing._id,
      vendor: stall._id,
      stallName: stall.stallName,
      pickupAddress: stall.address,
      itemName: listing.title,
      category: listing.category,
      originalPrice: listing.originalPrice,
      discountedPrice: listing.discountedPrice,
      pickupStart: moved(listing.pickupStart),
      pickupEnd: moved(listing.pickupEnd),
      stockOffered: sold + leftover,
      sold,
      leftover,
      recordedAt: moved(listing.pickupEnd),
    };
  });
}

// The sample rounds not saved yet: a listing that already has a round on that Malaysia day counts
// as saved, so running the seed again adds nothing for those days.
function missingSampleRecords(records, existing) {
  const saved = new Set(existing.map((record) => `${record.listing}|${dayNumber(record.pickupStart)}`));
  return records.filter((record) => !saved.has(`${record.listing}|${dayNumber(record.pickupStart)}`));
}

module.exports = { sampleSalesRecords, missingSampleRecords, SAMPLE_ROUNDS };
