const HOUR_MS = 60 * 60 * 1000;

// Sample open reports for the admin reports page. Customers report food, a photo and a stall;
// a vendor reports a customer from one of their orders. No photo copies are made here.
const SAMPLE_REPORTS = [
  {
    customer: 0, type: 'listing', listing: 'Mee Goreng Mamak', reason: 'not_as_described', hoursAgo: 5,
    details: 'The portion was about half of what the photo shows.', fromOrder: true,
  },
  { customer: 1, type: 'listing_photo', listing: 'Assorted Kuih Box', reason: 'wrong_food', hoursAgo: 26 },
  {
    customer: 0, type: 'vendor', listing: 'Chicken Sandwich', reason: 'closed_at_pickup', hoursAgo: 50,
    details: 'The stall was closed when I arrived during the pickup time.',
  },
  { vendorOf: 'Assorted Kuih Box', customer: 1, type: 'user', reason: 'did_not_collect', hoursAgo: 3 },
];

function sampleReports(customers, listings, stalls, orders, now = Date.now()) {
  const find = (title) => listings.find((listing) => listing.title === title);
  const stallOf = (listing) => stalls.find((stall) => listing && String(stall._id) === String(listing.vendor));
  const orderOf = (customer, listing) => orders.find(
    (order) => String(order.customer) === String(customer._id) && String(order.listing) === String(listing._id)
  );

  const docs = [];
  for (const sample of SAMPLE_REPORTS) {
    const customer = customers[sample.customer];
    const listing = find(sample.listing ?? sample.vendorOf);
    const stall = stallOf(listing);
    if (!customer || !stall) continue;
    const order = orderOf(customer, listing);
    const createdAt = new Date(now - sample.hoursAgo * HOUR_MS);
    const common = { reason: sample.reason, details: sample.details, createdAt, updatedAt: createdAt };

    if (sample.type === 'user') {
      if (!order) continue;
      docs.push({
        ...common,
        reporter: stall.user,
        reporterRole: 'vendor',
        reporterName: stall.stallName,
        type: 'user',
        targetKey: `user:${customer._id}`,
        customer: customer._id,
        order: order._id,
        hasOrdered: true,
        snapshot: { customerName: customer.name, listingTitle: listing.title, stallName: stall.stallName },
      });
      continue;
    }

    const photo = sample.type === 'listing_photo';
    if (photo && !listing.imageId) continue;
    docs.push({
      ...common,
      reporter: customer._id,
      reporterRole: 'customer',
      reporterName: customer.name,
      type: sample.type,
      targetKey: {
        listing: `listing:${listing._id}`,
        listing_photo: `listing_photo:${listing._id}:${listing.imageId}`,
        vendor: `vendor:${stall._id}`,
      }[sample.type],
      listing: sample.type === 'vendor' ? undefined : listing._id,
      vendor: stall._id,
      order: sample.fromOrder ? order?._id : undefined,
      hasOrdered: Boolean(order),
      snapshot: {
        listingTitle: listing.title,
        stallName: stall.stallName,
        photoUrl: photo ? listing.imageUrl : undefined,
        photoId: photo ? listing.imageId : undefined,
      },
    });
  }
  return docs;
}

module.exports = { sampleReports, SAMPLE_REPORTS };
