const path = require('path');
require('dotenv').config({ path: path.join(__dirname, '..', '.env') });
const mongoose = require('mongoose');
const bcrypt = require('bcrypt');

const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const Listing = require('../src/models/Listing');
const Order = require('../src/models/Order');
const Cart = require('../src/models/Cart');
const SalesRecord = require('../src/models/SalesRecord');
const Favourite = require('../src/models/Favourite');
const Notification = require('../src/models/Notification');
const Report = require('../src/models/Report');
const { parseResetArgs, RESET_FLAG, CONFIRM_FLAG } = require('./resetGuard');
const { sampleSalesRecords, missingSampleRecords } = require('./sampleSalesRecords');
const { sampleFavourites } = require('./sampleFavourites');
const { sampleNotifications } = require('./sampleNotifications');
const { sampleReports } = require('./sampleReports');
const { sampleListings, STALL_NAMES } = require('./sampleListings');
const { sampleOrders, sampleCart, SEED_REQUEST_PREFIX } = require('./sampleOrders');
const { sampleSearchListings, sampleRefreshOps } = require('./sampleSearchListings');
const { campusStallRecords, campusListings } = require('./campusStalls');
const { planSampleRatings } = require('./sampleRatings');
const { missingDemoListings, missingDemoOrders, DEMO_LISTINGS, DEMO_ORDER_PREFIX } = require('./sampleDemo');
const { DAILY_LISTINGS, missingDailyListings } = require('./dailyListings');
const { refreshStallRating } = require('../src/services/ratingService');
const { applySeedImages, applySeedStallPhotos } = require('./sampleImages');
const { SAMPLE_ACCOUNTS, missingAccounts, missingStalls } = require('./sampleAccounts');
const photoService = require('../src/services/photoService');

const LISTINGS_FLAG = '--listings';
const SEARCH_SAMPLES_FLAG = '--search-samples';
const SALES_RECORDS_FLAG = '--sales-records';
const IMAGES_FLAG = '--images';
const RESTORE_ACCOUNTS_FLAG = '--restore-accounts';
const FAVOURITES_FLAG = '--favourites';
const NOTIFICATIONS_FLAG = '--notifications';
const REPORTS_FLAG = '--reports';
const REMOVE_REPORTS_FLAG = '--remove-reports';
const RATINGS_FLAG = '--ratings';
const DEMO_FLAG = '--demo';
const DRY_RUN_FLAG = '--dry-run';
const CUSTOMER_EMAILS = ['customer1@savespoon.test', 'customer2@savespoon.test'];
const VENDOR_EMAILS = ['vendor1@savespoon.test', 'vendor2@savespoon.test', 'vendor3@savespoon.test'];

async function addOrdersAndCart(customers, listings, stalls) {
  await Order.deleteMany({ requestId: { $regex: `^${SEED_REQUEST_PREFIX}` } });
  await Order.insertMany(sampleOrders(customers, listings, stalls));
  const { customer, items } = sampleCart(customers[0], listings, stalls);
  await Cart.findOneAndUpdate({ customer }, { $set: { items } }, { upsert: true });
}

// Sample photos for the given listings, and stall photos for the sample stalls
// (in seed order); skipped without Cloudinary keys.
async function addImages(listings, stalls = []) {
  if (!photoService.isConfigured()) {
    console.log('Cloudinary keys are missing, so no sample photos were added.');
    return;
  }
  let counts;
  let stallCounts;
  try {
    counts = await applySeedImages(listings, {
      photoService,
      updateListing: (id, fields) => Listing.updateOne({ _id: id }, { $set: fields }),
    });
    stallCounts = await applySeedStallPhotos(stalls, {
      photoService,
      updateVendor: (id, photos) => Vendor.updateOne({ _id: id }, { $set: { photos } }),
    });
  } catch (err) {
    console.log(`Sample photos failed (${err.message}); everything else is seeded. Try npm run seed -- --images later.`);
    return;
  }
  console.log(
    `Sample photos: ${counts.updated} listings updated, ${counts.uploaded} uploaded, `
      + `${counts.alreadyStored} already on Cloudinary.`
  );
  if (stallCounts.updated) console.log(`Sample stall photos: ${stallCounts.updated} stalls updated.`);
}

async function seededStalls() {
  // Found by login email, since vendors may have renamed their stalls.
  const users = await User.find({ email: { $in: VENDOR_EMAILS } });
  const found = await Vendor.find({ user: { $in: users.map((user) => user._id) } });
  return VENDOR_EMAILS.map((email) => {
    const user = users.find((item) => item.email === email);
    return user && found.find((vendor) => String(vendor.user) === String(user._id));
  });
}

// Adds sample photos to the existing seeded listings; nothing else changes.
async function seedImagesOnly() {
  await mongoose.connect(process.env.MONGODB_URI);
  const seeded = await seededStalls();
  const stalls = seeded.filter(Boolean);
  if (!stalls.length) {
    console.log('The seeded vendors are missing, so nothing changed.');
    return;
  }
  await addImages(await Listing.find({ vendor: { $in: stalls.map((stall) => stall._id) } }), seeded);
}

async function seedListingsOnly() {
  await mongoose.connect(process.env.MONGODB_URI);
  await Promise.all([Listing.init(), Order.init(), Cart.init()]);

  if ((await Listing.countDocuments()) > 0) {
    console.log('Listings already exist, so nothing changed.');
    return;
  }
  const found = await Vendor.find({ stallName: { $in: STALL_NAMES } });
  const stalls = STALL_NAMES.map((name) => found.find((vendor) => vendor.stallName === name));
  if (stalls.includes(undefined)) {
    console.log('The seeded vendors are missing, so nothing changed.');
    return;
  }
  const listings = await Listing.insertMany(sampleListings(stalls));
  await addImages(listings);

  const accounts = await User.find({ email: { $in: CUSTOMER_EMAILS } });
  const customers = CUSTOMER_EMAILS.map((email) => accounts.find((user) => user.email === email));
  if (customers.includes(undefined)) {
    console.log(`Seeded: ${listings.length} listings. The seeded customers are missing, so no orders were added.`);
    return;
  }
  await addOrdersAndCart(customers, listings, stalls);
  const records = await SalesRecord.insertMany(sampleSalesRecords(listings, stalls));
  console.log(`Seeded: ${listings.length} listings, 4 orders, ${records.length} sales records, 1 cart.`);
}

// Adds the campus stalls if they are missing (keeping any later changes), then restocks their items.
async function seedCampusStalls() {
  const after = { upsert: true, returnDocument: 'after' };
  const listings = [];
  for (const { user, stall, items } of campusStallRecords()) {
    const account = await User.findOneAndUpdate({ email: user.email }, { $setOnInsert: user }, after);
    const vendor = await Vendor.findOneAndUpdate(
      { user: account._id },
      { $setOnInsert: { ...stall, user: account._id, verificationChangedAt: new Date() } },
      after
    );
    listings.push(...campusListings(vendor, items));
  }
  const result = await Listing.bulkWrite(sampleRefreshOps(listings));
  console.log(`Campus stalls: ${result.upsertedCount} items added, ${result.matchedCount} refreshed.`);
}

async function seedSearchSamples() {
  await mongoose.connect(process.env.MONGODB_URI);
  await Promise.all([User.init(), Vendor.init(), Listing.init()]);
  await seedCampusStalls();

  const found = await Vendor.find({ stallName: { $in: STALL_NAMES } });
  const stalls = STALL_NAMES.map((name) => found.find((vendor) => vendor.stallName === name));
  if (stalls.includes(undefined)) {
    console.log('The seeded vendors are missing, so nothing changed.');
    return;
  }
  const samples = [...sampleListings(stalls), ...sampleSearchListings(stalls)];
  const result = await Listing.bulkWrite(sampleRefreshOps(samples));
  console.log(`Search samples: ${result.upsertedCount} added, ${result.matchedCount} refreshed. Other listings unchanged.`);
}

// Adds the sample sales records the seeded listings don't have yet (about a month of history).
async function seedSalesRecordsOnly() {
  await mongoose.connect(process.env.MONGODB_URI);
  await SalesRecord.init();

  const stalls = await seededStalls();
  if (stalls.includes(undefined)) {
    console.log('The seeded vendors are missing, so nothing changed.');
    return;
  }
  const listings = await Listing.find({ vendor: { $in: stalls.map((stall) => stall._id) } });
  let records;
  try {
    records = sampleSalesRecords(listings, stalls);
  } catch {
    console.log('The sample listings are missing, so nothing changed.');
    return;
  }
  const existing = await SalesRecord.find({ listing: { $in: records.map((record) => record.listing) } }, 'listing pickupStart');
  const missing = missingSampleRecords(records, existing);
  if (!missing.length) {
    console.log('Sample sales records already exist, so nothing changed.');
    return;
  }
  await SalesRecord.insertMany(missing);
  console.log(`Seeded: ${missing.length} sales records. Other data unchanged.`);
}

// Adds the sample Favourites to the seeded customers, once.
async function seedFavouritesOnly() {
  await mongoose.connect(process.env.MONGODB_URI);
  await Favourite.init();

  const accounts = await User.find({ email: { $in: CUSTOMER_EMAILS } });
  const customers = CUSTOMER_EMAILS.map((email) => accounts.find((user) => user.email === email));
  const stalls = await seededStalls();
  if (customers.includes(undefined) || stalls.includes(undefined)) {
    console.log('The seeded customers or vendors are missing, so nothing changed.');
    return;
  }
  if ((await Favourite.countDocuments({ customer: { $in: customers.map((user) => user._id) } })) > 0) {
    console.log('The seeded customers already have Favourites, so nothing changed.');
    return;
  }
  const listings = await Listing.find({ vendor: { $in: stalls.map((stall) => stall._id) } });
  const favourites = await Favourite.insertMany(sampleFavourites(customers, listings));
  console.log(`Seeded: ${favourites.length} Favourites. Other data unchanged.`);
}

// Adds the sample notifications to the seeded accounts' inboxes, once.
async function seedNotificationsOnly() {
  await mongoose.connect(process.env.MONGODB_URI);
  await Notification.init();

  const accounts = await User.find({ email: { $in: CUSTOMER_EMAILS } });
  const customers = CUSTOMER_EMAILS.map((email) => accounts.find((user) => user.email === email));
  const stalls = await seededStalls();
  if (customers.includes(undefined) || stalls.includes(undefined)) {
    console.log('The seeded customers or vendors are missing, so nothing changed.');
    return;
  }
  const users = [...customers.map((user) => user._id), ...stalls.map((stall) => stall.user)];
  if ((await Notification.countDocuments({ user: { $in: users } })) > 0) {
    console.log('The seeded accounts already have notifications, so nothing changed.');
    return;
  }
  const listings = await Listing.find({ vendor: { $in: stalls.map((stall) => stall._id) } });
  const notes = await Notification.insertMany(sampleNotifications(customers, listings, stalls));
  console.log(`Seeded: ${notes.length} notifications. Other data unchanged.`);
}

// Adds the sample reports (for the admin reports page) from the seeded accounts, once.
async function seedReportsOnly() {
  await mongoose.connect(process.env.MONGODB_URI);
  await Report.init();

  const accounts = await User.find({ email: { $in: CUSTOMER_EMAILS } });
  const customers = CUSTOMER_EMAILS.map((email) => accounts.find((user) => user.email === email));
  const stalls = await seededStalls();
  if (customers.includes(undefined) || stalls.includes(undefined)) {
    console.log('The seeded customers or vendors are missing, so nothing changed.');
    return;
  }
  const reporters = [...customers.map((user) => user._id), ...stalls.map((stall) => stall.user)];
  if ((await Report.countDocuments({ reporter: { $in: reporters } })) > 0) {
    console.log('The seeded accounts already have reports, so nothing changed.');
    return;
  }
  const listings = await Listing.find({ vendor: { $in: stalls.map((stall) => stall._id) } });
  const orders = await Order.find({ requestId: { $regex: `^${SEED_REQUEST_PREFIX}` } });
  const reports = await Report.insertMany(sampleReports(customers, listings, stalls, orders));
  console.log(`Seeded: ${reports.length} open reports. Other data unchanged.`);
}

// Deletes every report sent by the seeded accounts (the samples and any test reports), which also
// resets their 3-a-day report limit. Reports from other accounts stay.
async function removeSampleReports() {
  await mongoose.connect(process.env.MONGODB_URI);
  const users = await User.find({ email: { $in: [...CUSTOMER_EMAILS, ...VENDOR_EMAILS] } });
  const { deletedCount } = await Report.deleteMany({ reporter: { $in: users.map((user) => user._id) } });
  console.log(`Removed ${deletedCount} reports sent by the seeded accounts. Other data unchanged.`);
}

// The collected visits of every stall (a checkout from one stall, or an order on its own), leaving
// out the first seeded customer's, so the main test account's orders are never rated for it.
async function collectedVisits() {
  const tester = await User.findOne({ email: CUSTOMER_EMAILS[0] }, '_id');
  const rows = await Order.aggregate([
    { $match: { status: 'completed', ...(tester ? { customer: { $ne: tester._id } } : {}) } },
    {
      $group: {
        _id: {
          vendor: '$vendor',
          key: {
            $cond: [
              { $ifNull: ['$checkoutId', false] },
              { $concat: [{ $toString: '$customer' }, ':', '$checkoutId'] },
              { $concat: ['order:', { $toString: '$_id' }] },
            ],
          },
        },
        orderIds: { $push: '$_id' },
        rated: { $max: '$rating' },
        at: { $max: { $ifNull: ['$completedAt', '$pickupEnd'] } },
      },
    },
  ]);
  const vendors = await Vendor.find({ _id: { $in: [...new Set(rows.map((row) => String(row._id.vendor)))] } }, 'stallName');
  return vendors.map((vendor) => ({
    vendorId: vendor._id,
    stallName: vendor.stallName,
    visits: rows
      .filter((row) => String(row._id.vendor) === String(vendor._id))
      .map((row) => ({ key: row._id.key, orderIds: row.orderIds, rated: Boolean(row.rated), at: row.at })),
  }));
}

// Gives each stall a few sample star ratings on its collected orders, then works out every
// rated stall's average again. Only unrated orders change; nothing is deleted.
async function seedRatingsOnly() {
  await mongoose.connect(process.env.MONGODB_URI);
  const stalls = await collectedVisits();
  const plan = planSampleRatings(stalls);
  const byStall = new Map();
  for (const item of plan) byStall.set(String(item.vendorId), [...(byStall.get(String(item.vendorId)) ?? []), item]);
  for (const stall of stalls) {
    const items = byStall.get(String(stall.vendorId)) ?? [];
    if (items.length) console.log(`${stall.stallName}: ${items.length} ratings (${items.map((item) => item.stars).join(' ')})`);
  }
  if (process.argv.includes(DRY_RUN_FLAG)) {
    console.log(`Dry run: ${plan.length} sample ratings would be added. Nothing changed.`);
    return;
  }
  if (!plan.length) {
    console.log('Every stall already has its sample ratings, so nothing changed.');
    return;
  }
  await Order.bulkWrite(plan.map(({ orderIds, stars, ratedAt }) => ({
    updateMany: {
      filter: { _id: { $in: orderIds }, status: 'completed', rating: { $exists: false } },
      update: { $set: { rating: stars, ratedAt } },
    },
  })));
  for (const vendorId of byStall.keys()) await refreshStallRating(new mongoose.Types.ObjectId(vendorId));
  console.log(`Seeded: ${plan.length} sample ratings across ${byStall.size} stalls. Other data unchanged.`);
}

// Adds items every sample stall sells daily, tomorrow's pickups, a bundle, past orders and their ratings for a demo.
// Only what is missing is added; nothing already there is changed or deleted.
async function seedDemo() {
  await mongoose.connect(process.env.MONGODB_URI);
  const dryRun = process.argv.includes(DRY_RUN_FLAG);
  const customer = await User.findOne({ email: CUSTOMER_EMAILS[0] });
  const stalls = await seededStalls();
  if (!customer || stalls.includes(undefined)) {
    console.log('The seeded customers or vendors are missing, so nothing changed.');
    return;
  }
  const owners = await User.find({ email: { $in: Object.keys(DAILY_LISTINGS) } }, 'email');
  const vendors = await Vendor.find({ user: { $in: owners.map((user) => user._id) } });
  const dailyStalls = vendors.map((vendor) => ({
    vendor, email: owners.find((user) => String(user._id) === String(vendor.user)).email,
  }));
  const titles = [...DEMO_LISTINGS, ...Object.values(DAILY_LISTINGS).flat()].map((item) => item.title);
  const found = await Listing.find({ vendor: { $in: vendors.map((vendor) => vendor._id) }, title: { $in: titles } });
  const fresh = [...missingDailyListings(dailyStalls, found), ...missingDemoListings(stalls, found)]
    .map((fields) => new Listing(fields));
  const existing = await Order.find({ customer: customer._id, requestId: { $regex: `^${DEMO_ORDER_PREFIX}` } }, 'requestId');
  const orders = missingDemoOrders({ customer, stalls, listings: [...found, ...fresh], added: fresh, existing });

  for (const listing of fresh) {
    const { stallName } = vendors.find((vendor) => String(vendor._id) === String(listing.vendor));
    const repeats = listing.repeat ? `, repeats on ${listing.repeat.days.length} days a week` : '';
    console.log(`Listing: ${stallName}, ${listing.title}${repeats}`);
  }
  for (const order of orders) console.log(`Order: ${order.requestId}, ${order.quantity} x ${order.itemName}, ${order.status ?? 'pending'}`);
  if (dryRun) {
    console.log(`Dry run: ${fresh.length} listings and ${orders.length} orders would be added. Nothing changed.`);
    return;
  }
  if (!fresh.length && !orders.length) {
    console.log('The demo data is already there, so nothing changed.');
    return;
  }
  if (fresh.length) await Listing.insertMany(fresh);
  if (orders.length) await Order.insertMany(orders);
  await addImages(fresh);
  const rated = new Set(orders.filter((order) => order.rating).map((order) => String(order.vendor)));
  for (const vendorId of rated) await refreshStallRating(new mongoose.Types.ObjectId(vendorId));
  console.log(`Seeded: ${fresh.length} demo listings, ${orders.length} demo orders. Other data unchanged.`);
}

// Re-creates only the sample accounts that are gone, and any sample vendor's
// stall that is gone, with that stall's sample listings.
async function restoreAccounts() {
  await mongoose.connect(process.env.MONGODB_URI);
  await Promise.all([User.init(), Vendor.init(), Listing.init()]);

  const emails = SAMPLE_ACCOUNTS.map((account) => account.user.email);
  const existing = await User.find({ email: { $in: emails } });
  const missing = missingAccounts(existing.map((user) => user.email));
  const passwordHash = await bcrypt.hash('Password123', 10);
  const added = missing.length
    ? await User.insertMany(missing.map(({ user }) => ({ passwordHash, emailVerified: true, ...user })))
    : [];

  const users = [...existing, ...added];
  const stalls = await Vendor.find({ user: { $in: users.map((user) => user._id) } });
  const vendors = missingStalls(users, stalls);
  const restored = vendors.length
    ? await Vendor.insertMany(vendors.map(({ stall, userId }) => ({ user: userId, ...stall })))
    : [];

  // sampleListings takes the three stalls in seed order; only restored stalls get listings.
  const slots = [0, 1, 2].map((index) => {
    const position = vendors.findIndex((account) => account.index === index);
    return position === -1 ? { _id: null } : restored[position];
  });
  const fresh = sampleListings(slots).filter((listing) => listing.vendor);
  const listings = fresh.length ? await Listing.insertMany(fresh) : [];
  if (listings.length || restored.length) await addImages(listings, slots);

  if (!added.length && !restored.length) {
    console.log('Every sample account and stall exists, so nothing changed.');
    return;
  }
  if (added.length) console.log(`Restored accounts: ${added.map((user) => user.email).join(', ')}.`);
  if (restored.length) console.log(`Restored stalls: ${restored.map((stall) => stall.stallName).join(', ')}.`);
  console.log(`Added ${listings.length} sample listings. Other data unchanged.`);
  if (added.length) console.log('Test login password for restored accounts: Password123');
}

async function seed() {
  if (process.argv.includes(RESTORE_ACCOUNTS_FLAG)) {
    await restoreAccounts();
    return;
  }
  if (process.argv.includes(DEMO_FLAG)) {
    await seedDemo();
    return;
  }
  if (process.argv.includes(RATINGS_FLAG)) {
    await seedRatingsOnly();
    return;
  }
  if (process.argv.includes(FAVOURITES_FLAG)) {
    await seedFavouritesOnly();
    return;
  }
  if (process.argv.includes(NOTIFICATIONS_FLAG)) {
    await seedNotificationsOnly();
    return;
  }
  if (process.argv.includes(REMOVE_REPORTS_FLAG)) {
    await removeSampleReports();
    return;
  }
  if (process.argv.includes(REPORTS_FLAG)) {
    await seedReportsOnly();
    return;
  }
  if (process.argv.includes(IMAGES_FLAG)) {
    await seedImagesOnly();
    return;
  }
  if (process.argv.includes(SALES_RECORDS_FLAG)) {
    await seedSalesRecordsOnly();
    return;
  }
  if (process.argv.includes(SEARCH_SAMPLES_FLAG)) {
    await seedSearchSamples();
    return;
  }
  if (process.argv.includes(LISTINGS_FLAG)) {
    await seedListingsOnly();
    return;
  }

  const { reset, blocked } = parseResetArgs(process.argv);
  if (blocked) {
    console.log('Nothing changed. --reset wipes data for the WHOLE TEAM, so warn them first.');
    console.log(`To go ahead run: npm run seed -- ${RESET_FLAG} ${CONFIRM_FLAG}`);
    return;
  }

  await mongoose.connect(process.env.MONGODB_URI);
  await Promise.all([User.init(), Vendor.init(), Listing.init(), Order.init(), Cart.init(), SalesRecord.init(), Favourite.init(), Notification.init(), Report.init()]);

  const seededUsers = { role: { $ne: 'admin' } };
  if ((await User.countDocuments(seededUsers)) > 0 && !reset) {
    console.log('Database already has data, so nothing changed.');
    console.log(`To wipe and reseed run: npm run seed -- ${RESET_FLAG} ${CONFIRM_FLAG}`);
    return;
  }
  if (reset) {
    await Report.deleteMany({});
    await Notification.deleteMany({});
    await Favourite.deleteMany({});
    await Cart.deleteMany({});
    await Order.deleteMany({});
    await SalesRecord.deleteMany({});
    await Listing.deleteMany({});
    await Vendor.deleteMany({});
    await User.deleteMany(seededUsers);
    console.log('Old users, vendors, listings, orders, sales records, carts, Favourites, notifications and reports cleared.');
  }

  const passwordHash = await bcrypt.hash('Password123', 10);
  const account = (fields) => ({ passwordHash, emailVerified: true, ...fields });

  const [vendorUser1, vendorUser2, vendorUser3, customer1, customer2] = await User.insertMany(
    SAMPLE_ACCOUNTS.map(({ user }) => account(user))
  );

  const vendorUsers = [vendorUser1, vendorUser2, vendorUser3];
  const [stall1, stall2, stall3] = await Vendor.insertMany(
    SAMPLE_ACCOUNTS.filter((item) => item.stall).map(({ stall }, index) => ({ user: vendorUsers[index]._id, ...stall }))
  );

  const stalls = [stall1, stall2, stall3];
  const listings = await Listing.insertMany(sampleListings(stalls));
  await addImages(listings, stalls);
  await addOrdersAndCart([customer1, customer2], listings, stalls);
  const records = await SalesRecord.insertMany(sampleSalesRecords(listings, stalls));
  const favourites = await Favourite.insertMany(sampleFavourites([customer1, customer2], listings));
  const notes = await Notification.insertMany(sampleNotifications([customer1, customer2], listings, stalls));

  console.log(
    `Seeded: 5 users, 3 vendors, ${listings.length} listings, 4 orders, ${records.length} sales records, 1 cart, `
      + `${favourites.length} Favourites, ${notes.length} notifications.`
  );
  console.log('Test login password for every seeded account: Password123');
}

seed()
  .catch((err) => {
    console.error(err);
    process.exitCode = 1;
  })
  .finally(() => mongoose.disconnect());
