const path = require('path');
require('dotenv').config({ path: path.join(__dirname, '..', '.env') });
const mongoose = require('mongoose');

const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const Listing = require('../src/models/Listing');
const Order = require('../src/models/Order');
const Notification = require('../src/models/Notification');
const AdminAction = require('../src/models/AdminAction');
const { VERIFICATION_REASONS } = require('../src/models/verificationOptions');
const { orderFields } = require('../src/services/orderService');
const { randomFrom } = require('./seedHistory');
const { point } = require('./sampleAccounts');

// Demo stalls for the dashboard's Vendors page: every verification status and path, with a short history.
// Kept apart from the main seed so it can be removed or reset on its own. Nobody can log in as these accounts.
const DEMO_PREFIX = 'seed-demo-';
const DEMO_EMAIL_PATTERN = /^demo\.(vendor|customer)\d+@savespoon\.test$/;
const LEGACY_DEMO_ADMIN_PATTERN = /^demo\.admin\d+@savespoon\.test$/;
const SAMPLE_VERIFIED_EMAILS = ['vendor1@savespoon.test', 'vendor2@savespoon.test'];
const DAY_MS = 24 * 60 * 60 * 1000;
const HOUR_MS = 60 * 60 * 1000;
const UTM = [103.6385, 1.5590];

const DEMO_CUSTOMERS = 4;

// joined and each event are days ago. Events: [daysAgo, action, reason code, written reason].
// Every decision is made by the team's own admin account (the first one created).
const DEMO_STALLS = [
  { stallName: 'Nasi Kandar Kolej 9', owner: 'Encik Rahim', address: 'Kolej 9, UTM Skudai', item: ['Nasi Kandar Ayam', 'Rice', 9, 6], joined: 0.1, events: [], orders: 0 },
  { stallName: 'Bubble Tea Arked Meranti', owner: 'Ms Tan', address: 'Arked Meranti, UTM Skudai', item: ['Brown Sugar Milk Tea', 'Drinks', 7, 4.5], joined: 0.25, events: [], orders: 0 },
  { stallName: 'Mee Rebus Mak Su', owner: 'Mak Su', address: 'Arked Cengal, UTM Skudai', item: ['Mee Rebus', 'Noodles', 6, 4], joined: 3, events: [], orders: 1 },
  { stallName: 'Dapur Siswa', owner: 'Puan Rosnah', address: 'Kolej Tun Fatimah, UTM Skudai', item: ['Nasi Goreng Kampung', 'Rice', 7, 4.5], joined: 6, events: [], orders: 2 },
  {
    stallName: 'Ayam Penyet Pak Wan', owner: 'Pak Wan', address: 'Arked Lestari, UTM Skudai', item: ['Ayam Penyet', 'Rice', 10, 6.5], joined: 20,
    events: [[18, 'reject', 'phone_not_working'], [2, 'details_changed']], orders: 1,
  },
  { stallName: 'Kopitiam Lingkaran', owner: 'Mr Lim', address: 'Lingkaran Ilmu, UTM Skudai', item: ['Kaya Toast Set', 'Snacks', 6.5, 4], joined: 40, events: [[38, 'verify']], orders: 12 },
  { stallName: 'Western Corner Perdana', owner: 'Abang Hafiz', address: 'Kolej Perdana, UTM Skudai', item: ['Chicken Chop', 'Other', 13, 8], joined: 35, events: [[33, 'verify']], orders: 9 },
  {
    stallName: 'Yong Tau Foo Arked Cengal', owner: 'Auntie Mei', address: 'Arked Cengal, UTM Skudai', item: ['Yong Tau Foo Set', 'Noodles', 9, 5.5], joined: 42,
    events: [[40, 'verify'], [10, 'details_changed'], [9, 'verify']], orders: 10,
  },
  { stallName: 'Mee Tarik Pak Hassan', owner: 'Pak Hassan', address: 'Kolej Tun Dr Ismail, UTM Skudai', item: ['Mee Tarik Sup Daging', 'Noodles', 11, 7], joined: 22, events: [[21, 'verify']], orders: 8 },
  { stallName: 'Kuih Muih Cik Lah', owner: 'Cik Lah', address: 'Kolej Rahman Putra, UTM Skudai', item: ['Kuih Box (6 pcs)', 'Desserts', 6, 3.5], joined: 15, events: [[14, 'verify']], orders: 5 },
  { stallName: 'Burger Bakar Abang Joe', owner: 'Abang Joe', address: 'Near Dewan Sultan Iskandar, UTM Skudai', item: ['Burger Bakar', 'Snacks', 8, 5], joined: 12, events: [[11, 'reject', 'incomplete_details']], orders: 0 },
  { stallName: 'Sate Pak Mat', owner: 'Pak Mat', address: 'Arked Angkasa, UTM Skudai', item: ['Sate Ayam (10 sticks)', 'Other', 12, 7], joined: 9, events: [[8, 'reject', 'cannot_confirm_stall']], orders: 0 },
  { stallName: 'Chapati Hut', owner: 'Mr Raj', address: 'Kolej Tuanku Canselor, UTM Skudai', item: ['Chapati Set', 'Other', 7, 4], joined: 7, events: [[5, 'reject', 'wrong_pin']], orders: 0 },
  {
    stallName: 'Nasi Ayam Ah Seng', owner: 'Ah Seng', address: 'Arked Meranti, UTM Skudai', item: ['Nasi Ayam Hainan', 'Rice', 8, 5], joined: 25,
    events: [[24, 'reject', 'other', 'The stall name matches another stall on campus. Use your own stall name.']], orders: 0,
  },
  { stallName: 'Laksa Johor Mak Teh', owner: 'Mak Teh', address: 'Taman Universiti, Skudai', item: ['Laksa Johor', 'Noodles', 9, 5.5], joined: 10, events: [[9, 'reject', 'not_campus_vendor']], orders: 0 },
  {
    stallName: 'Roti John Kolej Tun Razak', owner: 'Encik Azman', address: 'Kolej Tun Razak, UTM Skudai', item: ['Roti John', 'Snacks', 7, 4.5], joined: 30,
    events: [[28, 'verify'], [4, 'unverify', 'other', 'Customers said the stall was closed during its pickup times.']], orders: 6,
  },
];

const TO = { verify: 'verified', reject: 'rejected', unverify: 'rejected', details_changed: 'waiting' };
const pad = (number) => String(number).padStart(2, '0');
const id = () => new mongoose.Types.ObjectId();
const daysAgo = (now, days) => new Date(now.getTime() - days * DAY_MS);

function reasonOf(code, note) {
  if (!code) return undefined;
  return code === 'other' ? note : VERIFICATION_REASONS[code];
}

// The whole demo set as plain records with their IDs, so nothing needs looking up while inserting.
function buildDemoData(now, admin, random = randomFrom(22)) {
  const customers = Array.from({ length: DEMO_CUSTOMERS }, (_, index) => ({
    _id: id(), name: `Demo Student ${index + 1}`, email: `demo.customer${pad(index + 1)}@savespoon.test`, role: 'customer',
    emailVerified: true, createdAt: daysAgo(now, 50 - index * 5),
  }));

  const vendorUsers = [];
  const stalls = [];
  const actions = [];
  const listings = [];
  const orders = [];

  DEMO_STALLS.forEach((demo, index) => {
    const joinedAt = daysAgo(now, demo.joined);
    const user = {
      _id: id(), name: demo.owner, email: `demo.vendor${pad(index + 1)}@savespoon.test`, role: 'vendor',
      phone: `012-55501${pad(index + 1)}`, emailVerified: true, createdAt: joinedAt,
    };
    const location = point(UTM[0] + (random() - 0.5) * 0.012, UTM[1] + (random() - 0.5) * 0.012);
    const stall = {
      _id: id(), user: user._id, stallName: demo.stallName, address: demo.address, phone: user.phone,
      description: `${demo.item[0]} and more, near ${demo.address.split(',')[0]}.`, location, createdAt: joinedAt, updatedAt: joinedAt,
      verificationStatus: 'waiting',
    };

    for (const [days, action, reasonCode, note] of demo.events) {
      const at = new Date(daysAgo(now, days).getTime() + (9 + random() * 8) * HOUR_MS);
      const by = action === 'details_changed' ? null : admin;
      const reason = reasonOf(reasonCode, note);
      actions.push({
        _id: id(), action, admin: by?._id, adminName: by?.name, vendor: stall._id, stallName: stall.stallName,
        from: stall.verificationStatus, to: TO[action], reasonCode, reason, createdAt: at,
      });
      stall.verificationStatus = TO[action];
      stall.verificationChangedAt = at;
      stall.verificationChangedBy = by?._id;
      stall.verificationReasonCode = reasonCode;
      stall.verificationReason = reason;
    }

    if (demo.orders > 0) {
      const [title, category, originalPrice, discountedPrice] = demo.item;
      const pickupStart = new Date(daysAgo(now, 1).getTime() + 17 * HOUR_MS);
      const listing = {
        _id: id(), vendor: stall._id, title, category, isHalal: true, originalPrice, discountedPrice, quantityAvailable: 0,
        soldCount: 0, pickupStart, pickupEnd: new Date(pickupStart.getTime() + 2 * HOUR_MS), status: 'expired', location,
        createdAt: joinedAt, listedAt: joinedAt,
      };
      listings.push(listing);
      const span = Math.max(1, Math.floor(demo.joined) - 1);
      for (let count = 0; count < demo.orders; count += 1) {
        const daysBack = 1 + Math.floor(random() * span);
        const start = new Date(daysAgo(now, daysBack).getTime() + (11 + Math.floor(random() * 9)) * HOUR_MS);
        const createdAt = new Date(start.getTime() - (1 + random() * 3) * HOUR_MS);
        const order = {
          ...orderFields({
            customer: customers[Math.floor(random() * customers.length)]._id, listing, vendor: stall,
            quantity: random() < 0.25 ? 2 : 1, requestId: `${DEMO_PREFIX}${orders.length + 1}`,
          }),
          pickupStart: start, pickupEnd: new Date(start.getTime() + HOUR_MS), createdAt, updatedAt: createdAt,
        };
        if (random() < 0.85) {
          order.status = 'completed';
        } else {
          order.status = 'cancelled';
          order.cancelledAt = new Date(createdAt.getTime() + HOUR_MS / 2);
          order.cancelledBy = 'customer';
          order.cancelReason = 'cannot_make_pickup';
        }
        orders.push(order);
      }
    }
    vendorUsers.push(user);
    stalls.push(stall);
  });

  return { customers, vendorUsers, stalls, actions, listings, orders };
}

// The main seed's two sample stalls (vendor1 and vendor2) become verified once, if no admin has
// decided on them yet.
async function verifySampleStalls(admin, now) {
  const users = await User.find({ email: { $in: SAMPLE_VERIFIED_EMAILS } }).select('_id');
  const stalls = await Vendor.find({ user: { $in: users.map((user) => user._id) }, verificationStatus: { $in: ['waiting', null] }, verificationChangedAt: null });
  for (const stall of stalls) {
    const at = daysAgo(now, 45);
    await Vendor.updateOne({ _id: stall._id }, { $set: { verificationStatus: 'verified', verificationChangedAt: at, verificationChangedBy: admin._id } });
    await AdminAction.create({ action: 'verify', admin: admin._id, adminName: admin.name, vendor: stall._id, stallName: stall.stallName, from: 'waiting', to: 'verified', createdAt: at });
  }
  return stalls.length;
}

// Earlier runs of this script also made two demo admins. Removes them and their history, and puts
// any other stall they decided on back to undecided, so a real admin decides it.
async function removeLegacyDemoAdmins() {
  const admins = await User.find({ email: LEGACY_DEMO_ADMIN_PATTERN, role: 'admin' }).select('_id');
  if (admins.length === 0) return { admins: 0, actions: 0 };
  const ids = admins.map((admin) => admin._id);
  const actions = await AdminAction.deleteMany({ admin: { $in: ids } });
  await Vendor.updateMany(
    { verificationChangedBy: { $in: ids } },
    { $set: { verificationStatus: 'waiting' }, $unset: { verificationChangedAt: 1, verificationChangedBy: 1, verificationReasonCode: 1, verificationReason: 1 } }
  );
  const removed = await User.deleteMany({ _id: { $in: ids } });
  return { admins: removed.deletedCount, actions: actions.deletedCount };
}

async function removeDemo() {
  const users = await User.find({ email: DEMO_EMAIL_PATTERN }).select('_id');
  const userIds = users.map((user) => user._id);
  const stallIds = (await Vendor.find({ user: { $in: userIds } }).select('_id')).map((stall) => stall._id);

  const orders = await Order.deleteMany({ requestId: { $regex: `^${DEMO_PREFIX}` } });
  await Listing.deleteMany({ vendor: { $in: stallIds } });
  const actions = await AdminAction.deleteMany({ vendor: { $in: stallIds } });
  await Notification.deleteMany({ user: { $in: userIds } });
  await Vendor.deleteMany({ _id: { $in: stallIds } });
  const removed = await User.deleteMany({ _id: { $in: userIds } });
  const legacy = await removeLegacyDemoAdmins();
  console.log(
    `Removed ${stallIds.length} demo stalls, ${removed.deletedCount} demo accounts, ${orders.deletedCount} demo orders `
    + `and ${actions.deletedCount + legacy.actions} history entries`
    + `${legacy.admins ? `, plus ${legacy.admins} old demo admins` : ''}. The sample stalls keep their status.`
  );
}

async function addDemo(now = new Date()) {
  if (await User.exists({ email: DEMO_EMAIL_PATTERN })) {
    console.log('The demo stalls are already there, so nothing changed. Run with --reset to put them back to the start.');
    return;
  }
  const admin = await User.findOne({ role: 'admin' }).sort({ createdAt: 1 }).select('_id name');
  if (!admin) {
    console.log('There is no admin account to make the decisions, so nothing changed. Run npm run create-admin first.');
    return;
  }
  const data = buildDemoData(now, admin);
  await User.insertMany([...data.customers, ...data.vendorUsers]);
  await Vendor.insertMany(data.stalls);
  await Listing.insertMany(data.listings);
  await Order.insertMany(data.orders);
  await AdminAction.insertMany(data.actions);
  const samples = await verifySampleStalls(admin, now);

  const waiting = data.stalls.filter((stall) => stall.verificationStatus === 'waiting').length;
  console.log(
    `Added ${data.stalls.length} demo stalls (${waiting} waiting), ${data.actions.length} history entries and ${data.orders.length} past orders`
    + `${samples ? `, and verified ${samples} sample stall${samples === 1 ? '' : 's'}` : ''}. `
    + 'Reset them with: npm run seed-vendors -- --reset. Remove them with: npm run seed-vendors -- --remove'
  );
}

async function run(args = process.argv.slice(2)) {
  await mongoose.connect(process.env.MONGODB_URI);
  if (args.includes('--remove')) return removeDemo();
  if (args.includes('--reset')) await removeDemo();
  return addDemo();
}

if (require.main === module) {
  run()
    .catch((err) => {
      console.error(err.message);
      process.exitCode = 1;
    })
    .finally(() => mongoose.disconnect());
}

module.exports = { buildDemoData, DEMO_STALLS, DEMO_PREFIX, DEMO_EMAIL_PATTERN };
