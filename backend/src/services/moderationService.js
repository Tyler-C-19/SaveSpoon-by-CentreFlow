const mongoose = require('mongoose');
const User = require('../models/User');
const Vendor = require('../models/Vendor');
const Listing = require('../models/Listing');
const Order = require('../models/Order');
const AdminAction = require('../models/AdminAction');
const {
  accountReasonsFor, LISTING_REASONS, reasonTextOf, moderationReasonError,
} = require('../models/moderationOptions');
const { activeOrderFilter } = require('./accountService');
const { onSaleFilter, isOnSale } = require('./onSale');
const vendorOrderService = require('./vendorOrderService');
const paymentService = require('./paymentService');
const notificationService = require('./notificationService');
const {
  SUSPENDED_STATUSES, plural, noteError, countActiveOrdersOf, lastActivePickup, applyDueSuspension, suspendUser, unsuspendUser,
} = require('./suspensionService');

const PAGE_SIZE = 30;
const HISTORY_LIMIT = 50;
const MAX_SEARCH = 50;
const PAGE_PATTERN = /^[1-9]\d{0,4}$/;
const STALL_MATCH_LIMIT = 200;
const EXPORT_LIMIT = 5000;

const USER_ROLES = ['all', 'customer', 'vendor'];
const USER_STATUS_FILTERS = ['all', 'active', 'suspended'];
const LISTING_FILTERS = ['all', 'on_sale', 'off_sale', 'removed', 'suspended'];
// Removing a listing for these reasons always cancels its active orders, so no one collects the food.
const ALWAYS_CANCEL_REASONS = ['food_safety'];

const escapeRegex = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const idText = (id) => (id ? String(id) : null);

// Reads the shared list query: page, search text and the named filters. Returns { error } when one is wrong.
function readListQuery(query, filters) {
  const page = query.page ?? '1';
  if (typeof page !== 'string' || !PAGE_PATTERN.test(page)) return { error: 'Page must be a whole number.' };
  const q = query.q ?? '';
  if (typeof q !== 'string' || q.trim().length > MAX_SEARCH) return { error: `Search with up to ${MAX_SEARCH} characters.` };
  const read = { page: Number(page), q: q.trim().replace(/\s+/g, ' ') };
  for (const [name, allowed] of Object.entries(filters)) {
    const value = query[name] === undefined || query[name] === '' ? 'all' : query[name];
    if (!allowed.includes(value)) return { error: `Choose a ${name} of ${allowed.join(', ')}.` };
    read[name] = value;
  }
  return read;
}

async function stallIdsNamed(pattern) {
  const stalls = await Vendor.find({ stallName: pattern }).select('_id user').limit(STALL_MATCH_LIMIT).lean();
  return stalls;
}

function historyOf(entry) {
  return {
    id: String(entry._id),
    action: entry.action,
    reason: entry.reason ?? null,
    adminName: entry.adminName ?? null,
    userName: entry.userName ?? null,
    listingTitle: entry.listingTitle ?? null,
    stallName: entry.stallName ?? null,
    at: entry.createdAt,
  };
}

function history(filter) {
  return AdminAction.find(filter).sort({ createdAt: -1 }).limit(HISTORY_LIMIT).lean();
}

async function adminNames(ids) {
  const unique = [...new Set(ids.filter(Boolean).map(String))];
  if (!unique.length) return new Map();
  const admins = await User.find({ _id: { $in: unique } }).select('name').lean();
  return new Map(admins.map((admin) => [String(admin._id), admin.name]));
}

// Users

function userRow(user, stall) {
  return {
    id: String(user._id),
    name: user.name,
    email: user.email,
    phone: user.phone ?? null,
    photoUrl: user.photoUrl ?? null,
    role: user.role,
    stallName: stall?.stallName ?? null,
    stallVerification: stall?.verificationStatus ?? null,
    joinedAt: user.createdAt,
    status: SUSPENDED_STATUSES.includes(user.status) ? user.status : 'active',
    suspensionScheduledAt: user.suspensionScheduledAt ?? null,
    suspendedReason: user.suspendedReason ?? null,
  };
}

function userMatch({ role, status }) {
  const match = {};
  if (role !== 'all') match.role = role;
  if (status === 'suspended') match.status = { $in: SUSPENDED_STATUSES };
  if (status === 'active') match.status = { $nin: SUSPENDED_STATUSES };
  return match;
}

async function userRows(users) {
  const vendorIds = users.filter((user) => user.role === 'vendor').map((user) => user._id);
  const stalls = vendorIds.length ? await Vendor.find({ user: { $in: vendorIds } }).select('user stallName verificationStatus').lean() : [];
  const stallOf = new Map(stalls.map((stall) => [String(stall.user), stall]));
  return users.map((user) => userRow(user, stallOf.get(String(user._id))));
}

async function listUsers({ page, q, role, status }) {
  const match = userMatch({ role, status });
  if (q) {
    const pattern = new RegExp(escapeRegex(q), 'i');
    const stalls = await stallIdsNamed(pattern);
    match.$or = [{ name: pattern }, { email: pattern }, { phone: pattern }];
    if (stalls.length) match.$or.push({ _id: { $in: stalls.map((stall) => stall.user) } });
  }

  const [found, total] = await Promise.all([
    User.find(match).sort({ createdAt: -1, _id: -1 }).skip((page - 1) * PAGE_SIZE).limit(PAGE_SIZE + 1).lean(),
    User.countDocuments(match),
  ]);
  return { users: await userRows(found.slice(0, PAGE_SIZE)), total, hasMore: found.length > PAGE_SIZE };
}

// Every customer or vendor account the filters match, newest first, for a file the admin downloads.
// Admin accounts are staff, so they are left out.
async function exportUsers({ role, status }) {
  const match = userMatch({ role, status });
  if (role === 'all') match.role = { $in: ['customer', 'vendor'] };
  const found = await User.find(match).sort({ createdAt: -1, _id: -1 }).limit(EXPORT_LIMIT + 1).lean();
  const users = found.slice(0, EXPORT_LIMIT);
  return { users: await userRows(users), total: users.length, truncated: found.length > EXPORT_LIMIT };
}

async function userDetails(id, now = new Date()) {
  if (!mongoose.isValidObjectId(id)) return null;
  const current = await User.findById(id);
  if (!current) return null;
  await applyDueSuspension(current, now);
  const user = await User.findById(id).select('+passwordHash').lean();
  if (!user) return null;
  const stall = user.role === 'vendor' ? await Vendor.findOne({ user: user._id }).select('stallName verificationStatus').lean() : null;
  // A vendor's orders are the ones their stall received; a customer's are the ones they placed.
  const owner = stall ? { vendor: stall._id } : { customer: user._id };

  // Like the customer's Cancelled tab: a failed card payment isn't an order they placed or cancelled.
  const placed = { ...owner, paymentStatus: { $ne: 'payment_failed' } };

  const [orders, ordersCompleted, ordersCancelled, activeOrders, listings, listingsOnSale, entries] = await Promise.all([
    Order.countDocuments(placed),
    Order.countDocuments({ ...owner, status: 'completed' }),
    Order.countDocuments({ ...placed, status: 'cancelled' }),
    countActiveOrdersOf(user, stall, now),
    stall ? Listing.countDocuments({ vendor: stall._id }) : 0,
    stall ? Listing.countDocuments({ vendor: stall._id, ...onSaleFilter(now) }) : 0,
    history({ user: user._id }),
  ]);
  const lastPickupEnd = activeOrders ? await lastActivePickup(user, stall, now) : null;
  const names = await adminNames([user.suspendedBy]);
  const signIn = [];
  if (user.passwordHash) signIn.push('password');
  if (user.googleId) signIn.push('google');

  return {
    user: {
      ...userRow(user, stall),
      emailVerified: user.emailVerified === true,
      signIn,
      suspendedAt: user.suspendedAt ?? null,
      suspendedBy: names.get(String(user.suspendedBy)) ?? null,
    },
    stall: stall ? { id: String(stall._id), stallName: stall.stallName, verificationStatus: stall.verificationStatus || 'waiting' } : null,
    counts: { orders, ordersCompleted, ordersCancelled, activeOrders, lastPickupEnd, listings, listingsOnSale },
    reasons: user.role === 'admin' ? [] : Object.entries(accountReasonsFor(user.role)),
    history: entries.map(historyOf),
  };
}

// Listings

// The one word the dashboard shows for where a listing stands.
function listingState(listing, now = new Date()) {
  if (listing.status === 'removed') return 'removed';
  if (listing.vendorSuspended === true) return 'stall_suspended';
  if (isOnSale(listing, now)) return 'on_sale';
  if (new Date(listing.pickupEnd) <= now) return 'pickup_ended';
  if (listing.status === 'paused') return 'turned_off';
  if (listing.status === 'cancelled') return 'cancelled';
  return 'sold_out';
}

function listingFilterMatch(filter, now) {
  const onSale = onSaleFilter(now);
  switch (filter) {
    case 'on_sale': return onSale;
    case 'removed': return { status: 'removed' };
    case 'suspended': return { vendorSuspended: true };
    case 'off_sale': {
      const { vendorSuspended: _ignored, ...rest } = onSale;
      return { status: { $ne: 'removed' }, vendorSuspended: { $ne: true }, $nor: [rest] };
    }
    default: return {};
  }
}

function listingRow(listing, stall, now) {
  return {
    id: String(listing._id),
    title: listing.title,
    stallName: stall?.stallName ?? null,
    vendorId: idText(listing.vendor),
    ownerId: idText(stall?.user),
    category: listing.category,
    originalPrice: listing.originalPrice,
    discountedPrice: listing.discountedPrice,
    quantityAvailable: listing.quantityAvailable,
    soldCount: listing.soldCount ?? 0,
    pickupStart: listing.pickupStart,
    pickupEnd: listing.pickupEnd,
    listedAt: listing.listedAt ?? listing.createdAt,
    imageThumbUrl: listing.imageThumbUrl ?? listing.imageUrl ?? null,
    state: listingState(listing, now),
    removedReason: listing.removedReason ?? null,
  };
}

async function listListings({ page, q, status, stall }, now = new Date()) {
  const match = listingFilterMatch(status, now);
  if (stall) match.vendor = new mongoose.Types.ObjectId(stall);
  if (q) {
    const pattern = new RegExp(escapeRegex(q), 'i');
    const stalls = await stallIdsNamed(pattern);
    const either = [{ title: pattern }];
    if (stalls.length) either.push({ vendor: { $in: stalls.map((found) => found._id) } });
    match.$and = [{ $or: either }];
  }

  const [found, total] = await Promise.all([
    Listing.aggregate([
      { $match: match },
      { $addFields: { _listedAt: { $ifNull: ['$listedAt', '$createdAt'] } } },
      { $sort: { _listedAt: -1, _id: -1 } },
      { $skip: (page - 1) * PAGE_SIZE },
      { $limit: PAGE_SIZE + 1 },
    ]),
    Listing.countDocuments(match),
  ]);
  const listings = found.slice(0, PAGE_SIZE);
  const vendorIds = [...new Set(listings.map((listing) => String(listing.vendor)))];
  const stalls = vendorIds.length ? await Vendor.find({ _id: { $in: vendorIds } }).select('stallName user').lean() : [];
  const stallOf = new Map(stalls.map((found) => [String(found._id), found]));
  return {
    listings: listings.map((listing) => listingRow(listing, stallOf.get(String(listing.vendor)), now)),
    total,
    hasMore: found.length > PAGE_SIZE,
  };
}

async function listingDetails(id, now = new Date()) {
  if (!mongoose.isValidObjectId(id)) return null;
  const listing = await Listing.findById(id).lean();
  if (!listing) return null;
  const stall = await Vendor.findById(listing.vendor).select('stallName user address').populate('user', 'name email status').lean();
  const [activeOrders, entries, names] = await Promise.all([
    Order.countDocuments(activeOrderFilter({ listing: listing._id }, now)),
    history({ listing: listing._id }),
    adminNames([listing.removedBy]),
  ]);
  return {
    listing: {
      ...listingRow(listing, stall ? { ...stall, user: stall.user?._id } : null, now),
      description: listing.description ?? null,
      isHalal: listing.isHalal,
      allergens: listing.allergens ?? [],
      otherAllergens: listing.otherAllergens ?? [],
      imageUrl: listing.imageUrl ?? null,
      removedAt: listing.removedAt ?? null,
      removedBy: names.get(String(listing.removedBy)) ?? null,
    },
    stall: stall
      ? {
        id: String(stall._id),
        stallName: stall.stallName,
        address: stall.address ?? null,
        ownerId: idText(stall.user?._id),
        ownerName: stall.user?.name ?? null,
        ownerSuspended: stall.user?.status === 'suspended',
      }
      : null,
    activeOrders,
    history: entries.map(historyOf),
  };
}

// The vendor's inbox entry and push for a removal or a restore.
function listingNotice(listing, stall, removed, reason, cancelledCount = 0) {
  const cancelled = cancelledCount
    ? ` ${plural(cancelledCount, 'active order')} for it ${cancelledCount === 1 ? 'was' : 'were'} cancelled, and the customers were told.`
    : '';
  return {
    user: stall.user,
    type: removed ? 'listing_removed' : 'listing_restored',
    title: removed ? 'Listing removed by SaveSpoon' : 'Listing back on SaveSpoon',
    body: removed
      ? `Your listing ${listing.title} was removed: ${reason.replace(/[.!]+$/, '')}.${cancelled}`
      : `${listing.title} is back on SaveSpoon.`,
    listingId: String(listing._id),
  };
}

// cancelOrders: also cancel the listing's active orders. Always done for a food safety removal.
async function removeListing({ id, admin, reasonCode, note, cancelOrders = false, reportId, now = new Date() }) {
  const invalid = moderationReasonError(LISTING_REASONS, reasonCode, note);
  if (invalid) return { status: 400, error: invalid };
  if (!mongoose.isValidObjectId(id)) return { status: 404 };
  const listing = await Listing.findById(id);
  if (!listing) return { status: 404 };
  if (listing.status === 'removed') return { status: 409, error: 'This listing is already removed.' };

  const reason = reasonTextOf(LISTING_REASONS, reasonCode, note);
  // Only if no one changed its status meanwhile, so the status to restore is the right one.
  const updated = await Listing.findOneAndUpdate(
    { _id: listing._id, status: listing.status },
    {
      $set: {
        status: 'removed', removedFrom: listing.status, removedReasonCode: reasonCode, removedReason: reason, removedAt: now, removedBy: admin._id,
      },
    },
    { returnDocument: 'after' }
  );
  if (!updated) return { status: 409, error: 'This listing just changed. Open it again and retry.' };

  const stall = await Vendor.findById(listing.vendor).select('stallName user').lean();
  await AdminAction.create({
    targetType: 'listing', action: 'remove_listing', admin: admin._id, adminName: admin.name,
    listing: listing._id, listingTitle: listing.title, stallName: stall?.stallName, reasonCode, reason, report: reportId,
  });
  await paymentService.stopUnpaidFor(listing._id, now);
  const cancelled = cancelOrders || ALWAYS_CANCEL_REASONS.includes(reasonCode)
    ? await vendorOrderService.cancelForRemovedListing({ listingId: listing._id, note: reason, now })
    : [];
  notificationService.listingsChangedQuietly();
  return { status: 200, cancelledOrders: cancelled.length, notice: stall ? listingNotice(listing, stall, true, reason, cancelled.length) : null };
}

async function restoreListing({ id, admin, note }) {
  const invalid = noteError(note);
  if (invalid) return { status: 400, error: invalid };
  if (!mongoose.isValidObjectId(id)) return { status: 404 };
  const listing = await Listing.findById(id);
  if (!listing) return { status: 404 };
  if (listing.status !== 'removed') return { status: 409, error: "This listing isn't removed." };

  const updated = await Listing.findOneAndUpdate(
    { _id: listing._id, status: 'removed' },
    {
      $set: { status: listing.removedFrom || 'paused' },
      $unset: { removedFrom: 1, removedReasonCode: 1, removedReason: 1, removedAt: 1, removedBy: 1 },
    },
    { returnDocument: 'after' }
  );
  if (!updated) return { status: 409, error: "This listing isn't removed." };

  const stall = await Vendor.findById(listing.vendor).select('stallName user').lean();
  await AdminAction.create({
    targetType: 'listing', action: 'restore_listing', admin: admin._id, adminName: admin.name,
    listing: listing._id, listingTitle: listing.title, stallName: stall?.stallName, reason: note?.trim() || undefined,
  });
  notificationService.listingsChangedQuietly();
  return { status: 200, notice: stall ? listingNotice(listing, stall, false) : null };
}

module.exports = {
  PAGE_SIZE,
  EXPORT_LIMIT,
  USER_ROLES,
  USER_STATUS_FILTERS,
  LISTING_FILTERS,
  ALWAYS_CANCEL_REASONS,
  readListQuery,
  listUsers,
  exportUsers,
  userDetails,
  suspendUser,
  unsuspendUser,
  applyDueSuspension,
  listingState,
  listListings,
  listingDetails,
  removeListing,
  restoreListing,
};
