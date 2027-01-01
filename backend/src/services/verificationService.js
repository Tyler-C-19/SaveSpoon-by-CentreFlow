const crypto = require('node:crypto');
const mongoose = require('mongoose');
const Vendor = require('../models/Vendor');
const Listing = require('../models/Listing');
const Order = require('../models/Order');
const AdminAction = require('../models/AdminAction');
const { VERIFICATION_REASONS, MAX_REASON_NOTE, EDITABLE_REASONS } = require('../models/verificationOptions');
const { activeListingFilter } = require('./accountService');

const HISTORY_LIMIT = 50;
const DETAILS_CHANGED = "The vendor changed this stall's details. Cancel, check the new details, then try again.";
const FILTERS = ['all', 'waiting', 'verified', 'rejected'];

// What each admin action may change. Verifying again, or rejecting twice, changes nothing.
const ACTIONS = {
  verify: { from: ['waiting', 'rejected'], to: 'verified' },
  reject: { from: ['waiting'], to: 'rejected', needsReason: true, blocked: { verified: 'This stall is verified. Remove its badge instead.' } },
  unverify: { from: ['verified'], to: 'rejected', needsReason: true, blocked: { waiting: "This stall isn't verified." } },
};

// A vendor saved before seller verification has no status, which counts as waiting.
const statusOf = (vendor) => vendor?.verificationStatus || 'waiting';
const statusQuery = (statuses) => ({ $in: statuses.flatMap((status) => (status === 'waiting' ? ['waiting', null] : [status])) });

// The details an admin checks before deciding (see CHECKED_FIELDS), as a database filter.
const checkedDetails = (vendor) => ({
  stallName: vendor.stallName,
  phone: vendor.phone ?? null,
  address: vendor.address ?? null,
  'location.coordinates': [...(vendor.location?.coordinates ?? [])],
});

// Changes only when one of those details does, so a decision can say which details it was made on.
const detailsVersionOf = (vendor) => crypto.createHash('sha256').update(JSON.stringify(checkedDetails(vendor))).digest('hex').slice(0, 16);

const isFilter = (value) => FILTERS.includes(value);

function reasonError(code, note) {
  if (!Object.hasOwn(VERIFICATION_REASONS, code ?? '')) return 'Choose a reason.';
  if (note !== undefined && typeof note !== 'string') return 'Write the reason as text.';
  const text = note?.trim() ?? '';
  if (code === 'other' && !text) return 'Write the reason.';
  if (text.length > MAX_REASON_NOTE) return `Keep the reason to ${MAX_REASON_NOTE} characters.`;
  return null;
}

// The words the vendor and the dashboard see. "Other" shows what the admin wrote.
function reasonText(code, note) {
  return code === 'other' ? note.trim() : VERIFICATION_REASONS[code];
}

// The inbox entry and push the vendor gets for a decision. The reason stays in the app,
// off the lock screen; the notice says where to find it.
// Reasons editing can't fix point to Re-verify instead.
function decisionNotice(action, vendor, reasonCode) {
  if (action === 'verify') {
    return {
      title: "You're now a Verified Vendor",
      body: `Customers now see a green Verified badge next to ${vendor.stallName}.`,
    };
  }
  return {
    title: action === 'reject' ? 'Verification not approved' : 'Your Verified badge was removed',
    body: EDITABLE_REASONS.includes(reasonCode)
      ? 'View the reason in My Profile and update your details.'
      : 'View the reason in My Profile.',
  };
}

const counts = (rows, keyName = '_id') => new Map(rows.map((row) => [String(row[keyName]), row.count]));

function rowOf(vendor, { onSale, orders }) {
  const [lng, lat] = vendor.location?.coordinates ?? [];
  return {
    id: String(vendor._id),
    detailsVersion: detailsVersionOf(vendor),
    stallName: vendor.stallName,
    ownerName: vendor.user?.name ?? null,
    email: vendor.user?.email ?? null,
    phone: vendor.phone ?? null,
    address: vendor.address ?? null,
    description: vendor.description ?? null,
    location: lat === undefined ? null : { lat, lng },
    joinedAt: vendor.createdAt,
    status: statusOf(vendor),
    reason: vendor.verificationReason ?? null,
    reasonCode: vendor.verificationReasonCode ?? null,
    // The time it entered its status: sign-up until the first change.
    statusSince: vendor.verificationChangedAt ?? vendor.createdAt,
    listingsOnSale: onSale.get(String(vendor._id)) ?? 0,
    orders: orders.get(String(vendor._id)) ?? 0,
  };
}

async function figuresFor(vendorIds, now = new Date()) {
  const { vendor: _ignored, ...onSaleRule } = activeListingFilter(null, now);
  const [onSale, orders] = await Promise.all([
    Listing.aggregate([{ $match: { vendor: { $in: vendorIds }, ...onSaleRule } }, { $group: { _id: '$vendor', count: { $sum: 1 } } }]),
    Order.aggregate([{ $match: { vendor: { $in: vendorIds } } }, { $group: { _id: '$vendor', count: { $sum: 1 } } }]),
  ]);
  return { onSale: counts(onSale), orders: counts(orders) };
}

// Waiting stalls first, oldest first, so the queue reads top to bottom; then the latest decisions.
function sortRows(rows) {
  const time = (row) => new Date(row.statusSince).getTime();
  return rows.sort((a, b) => {
    const aWaiting = a.status === 'waiting';
    const bWaiting = b.status === 'waiting';
    if (aWaiting !== bWaiting) return aWaiting ? -1 : 1;
    return aWaiting ? time(a) - time(b) : time(b) - time(a);
  });
}

async function statusCounts() {
  const rows = await Vendor.aggregate([{ $group: { _id: { $ifNull: ['$verificationStatus', 'waiting'] }, count: { $sum: 1 } } }]);
  const byStatus = counts(rows);
  const result = { all: 0, waiting: 0, verified: 0, rejected: 0 };
  for (const status of ['waiting', 'verified', 'rejected']) {
    result[status] = byStatus.get(status) ?? 0;
    result.all += result[status];
  }
  return result;
}

async function listVendors(filter = 'all', now = new Date()) {
  const match = filter === 'all' ? {} : { verificationStatus: statusQuery([filter]) };
  const vendors = await Vendor.find(match).populate('user', 'name email').lean();
  const figures = await figuresFor(vendors.map((vendor) => vendor._id), now);
  return { counts: await statusCounts(), vendors: sortRows(vendors.map((vendor) => rowOf(vendor, figures))) };
}

function historyOf(entry) {
  return {
    id: String(entry._id),
    action: entry.action,
    from: entry.from,
    to: entry.to,
    reason: entry.reason ?? null,
    changes: entry.changes ?? [],
    adminName: entry.adminName ?? null,
    stallName: entry.stallName ?? null,
    vendorDeleted: Boolean(entry.vendorDeletedAt),
    at: entry.createdAt,
  };
}

async function vendorDetails(id, now = new Date()) {
  if (!mongoose.isValidObjectId(id)) return null;
  const vendor = await Vendor.findById(id).populate('user', 'name email').lean();
  if (!vendor) return null;
  const [figures, history] = await Promise.all([
    figuresFor([vendor._id], now),
    AdminAction.find({ vendor: vendor._id }).sort({ createdAt: -1 }).limit(HISTORY_LIMIT).lean(),
  ]);
  return { vendor: rowOf(vendor, figures), history: history.map(historyOf) };
}

function waitingCount() {
  return Vendor.countDocuments({ verificationStatus: statusQuery(['waiting']) });
}

// A short fingerprint of the vendors: how many there are and when the latest one changed. It
// changes whenever a stall signs up, is edited, asks to be re-verified, is decided on or is
// deleted, so the dashboard can ask for it every 2 s and fetch the full list only when it moves.
async function vendorsVersion() {
  const [count, latest] = await Promise.all([
    Vendor.countDocuments({}),
    Vendor.findOne({}).sort({ updatedAt: -1 }).select('updatedAt').lean(),
  ]);
  const at = latest?.updatedAt ? new Date(latest.updatedAt).getTime() : 0;
  return `${count}:${at}`;
}

// Applies one admin decision. Only a vendor in an allowed status changes, so two taps
// (or two admins) at once record one change. With `detailsVersion`, the stall must also still have
// the details the admin checked; older dashboard tabs don't send it.
async function decide({ id, action, admin, reasonCode, note, detailsVersion, now = new Date() }) {
  const rule = ACTIONS[action];
  if (!mongoose.isValidObjectId(id)) return { status: 404 };
  if (rule.needsReason) {
    const invalid = reasonError(reasonCode, note);
    if (invalid) return { status: 400, error: invalid };
  }

  const reason = rule.needsReason ? reasonText(reasonCode, note) : undefined;
  const update = rule.needsReason
    ? { $set: { verificationStatus: rule.to, verificationReasonCode: reasonCode, verificationReason: reason, verificationChangedAt: now, verificationChangedBy: admin._id } }
    : { $set: { verificationStatus: rule.to, verificationChangedAt: now, verificationChangedBy: admin._id }, $unset: { verificationReasonCode: 1, verificationReason: 1 } };

  const checked = detailsVersion == null ? null : await Vendor.findById(id);
  const outdated = Boolean(checked) && detailsVersionOf(checked) !== detailsVersion;
  const before = outdated ? null : await Vendor.findOneAndUpdate(
    { _id: id, verificationStatus: statusQuery(rule.from), ...(checked ? checkedDetails(checked) : {}) },
    update,
    { returnDocument: 'before' }
  );

  if (!before) {
    const current = await Vendor.findById(id);
    if (!current) return { status: 404 };
    const status = statusOf(current);
    if (status === rule.to) return { status: 200, changed: false, vendor: current };
    return { status: 409, error: rule.blocked?.[status] ?? DETAILS_CHANGED };
  }

  const entry = await AdminAction.create({
    action,
    admin: admin._id,
    adminName: admin.name,
    vendor: before._id,
    stallName: before.stallName,
    from: statusOf(before),
    to: rule.to,
    reasonCode: rule.needsReason ? reasonCode : undefined,
    reason,
  });
  return { status: 200, changed: true, vendor: before, entry, notice: { user: before.user, type: 'verification', ...decisionNotice(action, before, reasonCode) } };
}

// A verified or rejected vendor that changes its stall name, contact number, address or pin goes
// back to waiting. A waiting one stays in its place in the queue, but the change is still
// recorded, so the admin sees what is new. `changes` lists what changed (see CHECKED_FIELDS).
// Returns the extra update fields, and records the change once the update is saved.
function detailsChangedUpdate(vendor, changes, now = new Date()) {
  if (!changes?.length) return null;
  const from = statusOf(vendor);
  const record = (stallName) => AdminAction.create({
    action: 'details_changed', vendor: vendor._id, stallName, from, to: 'waiting', changes,
  });
  if (from === 'waiting') return { set: {}, unset: {}, record };
  return {
    set: { verificationStatus: 'waiting', verificationChangedAt: now },
    unset: { verificationReasonCode: 1, verificationReason: 1, verificationChangedBy: 1 },
    record,
  };
}

// A rejected vendor asks to be checked again without changing anything (the issue has been resolved).
// Once per rejection: asking puts the stall back to waiting, so it can't ask again until an admin
// decides, and only a new rejection allows another ask. The admin isn't asked twice.
async function requestReverify(userId, now = new Date()) {
  const before = await Vendor.findOneAndUpdate(
    { user: userId, verificationStatus: 'rejected' },
    {
      $set: { verificationStatus: 'waiting', verificationChangedAt: now, verificationRequestedAt: now },
      $unset: { verificationReasonCode: 1, verificationReason: 1, verificationChangedBy: 1 },
    },
    { returnDocument: 'before' }
  );

  if (!before) {
    const current = await Vendor.findOne({ user: userId });
    if (!current) return { status: 404 };
    const status = statusOf(current);
    if (status === 'waiting') return { status: 409, error: 'Your stall is already waiting to be checked.' };
    return { status: 409, error: 'Your stall is already verified.' };
  }

  await AdminAction.create({
    action: 'reverify_requested', vendor: before._id, stallName: before.stallName, from: 'rejected', to: 'waiting',
  });
  const vendor = await Vendor.findById(before._id);
  return { status: 200, vendor };
}

module.exports = {
  ACTIONS,
  FILTERS,
  HISTORY_LIMIT,
  statusOf,
  isFilter,
  reasonError,
  reasonText,
  decisionNotice,
  listVendors,
  vendorDetails,
  waitingCount,
  vendorsVersion,
  decide,
  detailsChangedUpdate,
  requestReverify,
};
