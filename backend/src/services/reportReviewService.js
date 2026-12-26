const mongoose = require('mongoose');
const Report = require('../models/Report');
const Listing = require('../models/Listing');
const Vendor = require('../models/Vendor');
const User = require('../models/User');
const Order = require('../models/Order');
const AdminAction = require('../models/AdminAction');
const {
  REPORT_TYPES, REASON_LABELS, TYPE_LABELS, REPORT_OUTCOMES, OUTCOME_CHOICES, OUTCOMES_FOR, REVIEW_NOTE_MAX,
} = require('../models/reportOptions');
const { SUPPORT_EMAIL, accountReasonsFor } = require('../models/moderationOptions');
const moderation = require('./moderationService');
const suspension = require('./suspensionService');
const verification = require('./verificationService');
const { activeOrderFilter } = require('./accountService');

const { listingState } = moderation;
const { SUSPENDED_STATUSES, plural } = suspension;

const PAGE_SIZE = 30;
const OTHERS_LIMIT = 20;
const MATCH_LIMIT = 200;
const STATUS_FILTERS = ['all', 'open', 'resolved', 'dismissed'];
const ACTION_OUTCOMES = ['listing_removed', 'badge_removed', 'account_suspended'];
const TYPE_FILTERS = ['all', ...REPORT_TYPES];

const escapeRegex = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const idText = (id) => (id ? String(id) : null);
const withoutFinalStop = (text) => String(text ?? '').trim().replace(/[.!]+$/, '');

// Reports are grouped by the stall or customer they are about, by ID, never by name.
function targetOf(report) {
  return report.type === 'user'
    ? { kind: 'customer', id: idText(report.customer) }
    : { kind: 'stall', id: idText(report.vendor) };
}

function groupFilter({ kind, id }) {
  return kind === 'customer'
    ? { type: 'user', customer: new mongoose.Types.ObjectId(id) }
    : { type: { $ne: 'user' }, vendor: new mongoose.Types.ObjectId(id) };
}

function outcomesFor(report) {
  const customer = report.type === 'user';
  return (OUTCOMES_FOR[report.type] ?? OUTCOMES_FOR.user).map((code) => [
    code, code === 'account_suspended' && customer ? 'Suspend Customer Account' : OUTCOME_CHOICES[code],
  ]);
}

// What resolving with each action outcome would do: needed (the action is done with it, using a
// reason the stall or customer sees), done (already done, so it's only recorded) or unavailable.
async function actionFacts(report, now = new Date()) {
  const [listing, stall, customer] = await Promise.all([
    report.listing ? Listing.findById(report.listing).select('status title').lean() : null,
    report.vendor && report.type !== 'user'
      ? Vendor.findById(report.vendor).select('stallName verificationStatus user').populate('user', 'name role status').lean()
      : null,
    report.type === 'user' ? User.findById(report.customer).select('name role status').lean() : null,
  ]);
  const account = report.type === 'user' ? customer : stall?.user ?? null;
  const owned = account?.role === 'vendor' && stall ? { _id: stall._id } : null;
  const canSuspend = account && !SUSPENDED_STATUSES.includes(account.status);
  const [listingActive, accountActive, lastPickupEnd] = await Promise.all([
    listing && listing.status !== 'removed' ? Order.countDocuments(activeOrderFilter({ listing: listing._id }, now)) : 0,
    canSuspend ? suspension.countActiveOrdersOf(account, owned, now) : 0,
    canSuspend ? suspension.lastActivePickup(account, owned, now) : null,
  ]);
  return { listing, stall, account, listingActive, accountActive, lastPickupEnd };
}

function resolveWith(report, facts) {
  const { listing, stall, account } = facts;
  const options = {};
  if (report.type !== 'user') {
    if (!report.listing) options.listing_removed = { unavailable: "This report isn't about a listing." };
    else if (!listing) options.listing_removed = { unavailable: 'This listing was deleted.' };
    else if (listing.status === 'removed') options.listing_removed = { done: 'This listing is already removed.' };
    else options.listing_removed = { needed: true, activeOrders: facts.listingActive };

    if (!stall?.user) options.badge_removed = { unavailable: 'This stall was deleted.' };
    else if (stall.verificationStatus === 'verified') options.badge_removed = { needed: true };
    else options.badge_removed = { done: "This stall doesn't have the verified badge." };
  }
  if (!account) options.account_suspended = { unavailable: 'This account was deleted.' };
  else if (account.status === 'suspended') options.account_suspended = { done: 'This account is already suspended.' };
  else if (account.status === 'suspension_scheduled') {
    options.account_suspended = { done: 'This account is already set to be suspended once its current orders are completed.' };
  } else {
    options.account_suspended = {
      needed: true, role: account.role, reasons: Object.entries(accountReasonsFor(account.role)),
      activeOrders: facts.accountActive, lastPickupEnd: facts.lastPickupEnd,
    };
  }
  const fits = outcomesFor(report).map(([code]) => code);
  return Object.fromEntries(Object.entries(options).filter(([code]) => fits.includes(code)));
}

// Does the outcome's action, linked to the report. Each service checks the reason before changing anything.
async function doAction(outcome, report, facts, action, admin, now) {
  const reasonCode = action?.reason;
  const note = action?.note;
  if (outcome === 'listing_removed') {
    const result = await moderation.removeListing({
      id: String(facts.listing._id), admin, reasonCode, note, cancelOrders: action?.cancelOrders === true, reportId: report._id, now,
    });
    if (result.status !== 200) return result;
    const count = result.cancelledOrders ?? 0;
    const cancelled = count ? ` ${plural(count, 'active order')} ${count === 1 ? 'was' : 'were'} cancelled, and the customers were told.` : '';
    return { status: 200, notices: result.notice ? [result.notice] : [], done: `Listing removed.${cancelled}` };
  }
  if (outcome === 'badge_removed') {
    const result = await verification.decide({ id: String(facts.stall._id), action: 'unverify', admin, reasonCode, note, now });
    if (result.status !== 200) return result;
    return { status: 200, notices: result.notice ? [result.notice] : [], done: 'Verified badge removed. The vendor was told why.' };
  }
  const result = await suspension.suspendUser({
    id: String(facts.account._id), admin, reasonCode, note, whenOrdersEnd: true, reportId: report._id, now,
  });
  if (result.status !== 200) return result;
  return {
    status: 200,
    notices: [],
    done: facts.accountActive
      ? 'Suspension scheduled: it starts once their current orders are completed.'
      : 'Account suspended. They were signed out and emailed.',
  };
}

async function lookups(reports) {
  const ids = (field) => [...new Set(reports.map((report) => idText(report[field])).filter(Boolean))];
  const [listings, stalls, customers] = await Promise.all([
    ids('listing').length ? Listing.find({ _id: { $in: ids('listing') } }).select('title status vendorSuspended pickupStart pickupEnd quantityAvailable soldCount').lean() : [],
    ids('vendor').length ? Vendor.find({ _id: { $in: ids('vendor') } }).select('stallName address createdAt user').lean() : [],
    ids('customer').length ? User.find({ _id: { $in: ids('customer') } }).select('name email createdAt status').lean() : [],
  ]);
  const byId = (docs) => new Map(docs.map((doc) => [String(doc._id), doc]));
  return { listings: byId(listings), stalls: byId(stalls), customers: byId(customers) };
}

function listingStateOf(report, listings, now) {
  if (!report.listing) return null;
  const listing = listings.get(String(report.listing));
  return listing ? listingState(listing, now) : 'deleted';
}

function subjectOf(report) {
  if (report.type === 'vendor') return report.snapshot?.stallName ?? null;
  if (report.type === 'user') return report.snapshot?.customerName ?? null;
  return report.snapshot?.listingTitle ?? null;
}

function reportRow(report, found, now) {
  const target = targetOf(report);
  const stall = found.stalls.get(String(report.vendor));
  const customer = found.customers.get(String(report.customer));
  const live = target.kind === 'stall' ? stall : customer;
  return {
    id: String(report._id),
    type: report.type,
    typeLabel: TYPE_LABELS[report.type],
    reason: report.reason,
    reasonLabel: REASON_LABELS[report.reason] ?? report.reason,
    status: report.status,
    outcome: report.outcome ?? null,
    outcomeLabel: REPORT_OUTCOMES[report.outcome] ?? null,
    createdAt: report.createdAt,
    subject: subjectOf(report),
    reporterName: report.reporterName,
    reporterRole: report.reporterRole,
    reporterDeleted: Boolean(report.reporterDeletedAt),
    listingState: listingStateOf(report, found.listings, now),
    target: {
      kind: target.kind,
      id: target.id,
      name: target.kind === 'stall'
        ? stall?.stallName ?? report.snapshot?.stallName ?? null
        : customer?.name ?? report.snapshot?.customerName ?? null,
      // Tells apart stalls or customers with the same name.
      address: target.kind === 'stall' ? stall?.address ?? null : null,
      email: target.kind === 'customer' ? customer?.email ?? null : null,
      joinedAt: live?.createdAt ?? null,
      deleted: Boolean(report.targetDeletedAt) || !live,
    },
  };
}

function reportMatch({ status, type }) {
  const match = {};
  if (status !== 'all') match.status = status;
  if (type !== 'all') match.type = type;
  return match;
}

async function listReports({ page, q, status, type }, now = new Date()) {
  const match = reportMatch({ status, type });
  if (q) {
    const pattern = new RegExp(escapeRegex(q), 'i');
    const [stalls, customers] = await Promise.all([
      Vendor.find({ stallName: pattern }).select('_id').limit(MATCH_LIMIT).lean(),
      User.find({ name: pattern, role: 'customer' }).select('_id').limit(MATCH_LIMIT).lean(),
    ]);
    match.$or = [
      { 'snapshot.listingTitle': pattern }, { 'snapshot.stallName': pattern }, { 'snapshot.customerName': pattern }, { reporterName: pattern },
    ];
    if (stalls.length) match.$or.push({ vendor: { $in: stalls.map((stall) => stall._id) } });
    if (customers.length) match.$or.push({ customer: { $in: customers.map((customer) => customer._id) } });
  }

  const [found, total] = await Promise.all([
    Report.find(match).sort({ createdAt: -1, _id: -1 }).skip((page - 1) * PAGE_SIZE).limit(PAGE_SIZE + 1).lean(),
    Report.countDocuments(match),
  ]);
  const reports = found.slice(0, PAGE_SIZE);
  const looked = await lookups(reports);
  return { reports: reports.map((report) => reportRow(report, looked, now)), total, hasMore: found.length > PAGE_SIZE };
}

// Every report the filters match, newest first, with what the reporter wrote and how it was decided.
async function exportReports({ status, type }, now = new Date()) {
  const found = await Report.find(reportMatch({ status, type })).sort({ createdAt: -1, _id: -1 }).limit(moderation.EXPORT_LIMIT + 1).lean();
  const reports = found.slice(0, moderation.EXPORT_LIMIT);
  const looked = await lookups(reports);
  return {
    reports: reports.map((report) => ({
      ...reportRow(report, looked, now),
      details: report.details ?? null,
      note: report.note ?? null,
      resolvedByName: report.resolvedByName ?? null,
      resolvedAt: report.resolvedAt ?? null,
    })),
    total: reports.length,
    truncated: found.length > moderation.EXPORT_LIMIT,
  };
}

function actionOf(entry) {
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

function orderOf(order) {
  if (!order) return null;
  return {
    id: String(order._id),
    itemName: order.itemName,
    quantity: order.quantity,
    totalPrice: order.totalPrice,
    status: order.status,
    pickupStart: order.pickupStart,
    pickupEnd: order.pickupEnd,
    createdAt: order.createdAt,
  };
}

async function reportDetails(id, now = new Date()) {
  if (!mongoose.isValidObjectId(id)) return null;
  const report = await Report.findById(id).lean();
  if (!report) return null;
  const target = targetOf(report);

  const [listing, stall, customer, reporter, order, others, openOthers, actions, facts] = await Promise.all([
    report.listing ? Listing.findById(report.listing).lean() : null,
    report.vendor ? Vendor.findById(report.vendor).select('stallName address createdAt verificationStatus user').populate('user', 'name email status').lean() : null,
    report.customer ? User.findById(report.customer).select('name email status createdAt').lean() : null,
    User.findById(report.reporter).select('name email').lean(),
    report.order ? Order.findById(report.order).lean() : null,
    target.id
      ? Report.find({ ...groupFilter(target), _id: { $ne: report._id } }).sort({ createdAt: -1, _id: -1 }).limit(OTHERS_LIMIT).lean()
      : [],
    target.id ? Report.countDocuments({ ...groupFilter(target), _id: { $ne: report._id }, status: 'open' }) : 0,
    AdminAction.find({ report: report._id }).sort({ createdAt: -1 }).lean(),
    report.status === 'open' ? actionFacts(report, now) : null,
  ]);
  const looked = await lookups([report, ...others]);

  return {
    report: {
      ...reportRow(report, looked, now),
      details: report.details ?? null,
      hasOrdered: report.hasOrdered === true,
      snapshot: report.snapshot ?? {},
      evidenceUrl: report.evidence?.url ?? null,
      resolvedByName: report.resolvedByName ?? null,
      resolvedAt: report.resolvedAt ?? null,
      note: report.note ?? null,
    },
    reporter: {
      id: idText(report.reporter),
      name: report.reporterName,
      email: reporter?.email ?? null,
      role: report.reporterRole,
      deleted: Boolean(report.reporterDeletedAt) || !reporter,
    },
    listing: report.listing
      ? {
        id: idText(report.listing),
        title: listing?.title ?? report.snapshot?.listingTitle ?? null,
        state: listing ? listingState(listing, now) : 'deleted',
        removedReason: listing?.removedReason ?? null,
        imageUrl: listing?.imageUrl ?? null,
      }
      : null,
    stall: report.vendor
      ? {
        id: idText(report.vendor),
        name: stall?.stallName ?? report.snapshot?.stallName ?? null,
        address: stall?.address ?? null,
        joinedAt: stall?.createdAt ?? null,
        verificationStatus: stall?.verificationStatus ?? null,
        ownerId: idText(stall?.user?._id),
        ownerName: stall?.user?.name ?? null,
        ownerEmail: stall?.user?.email ?? null,
        ownerStatus: stall?.user?.status ?? null,
        deleted: !stall?.user,
      }
      : null,
    customer: report.type === 'user'
      ? {
        id: idText(report.customer),
        name: customer?.name ?? report.snapshot?.customerName ?? null,
        email: customer?.email ?? null,
        joinedAt: customer?.createdAt ?? null,
        status: customer?.status ?? null,
        deleted: !customer,
      }
      : null,
    order: orderOf(order),
    others: others.map((other) => reportRow(other, looked, now)),
    openOthers,
    actions: actions.map(actionOf),
    outcomes: outcomesFor(report),
    resolveWith: facts ? resolveWith(report, facts) : {},
  };
}

function noteProblem(note, required) {
  if (note !== undefined && note !== null && typeof note !== 'string') return 'Write the note as text.';
  const text = note?.trim() ?? '';
  if (required && !text) return required;
  if (text.length > REVIEW_NOTE_MAX) return `Keep the note to ${REVIEW_NOTE_MAX} characters.`;
  return null;
}

function aboutText(report) {
  if (report.type === 'user') return 'a customer';
  if (report.type === 'vendor') return report.snapshot?.stallName ?? 'a stall';
  if (report.type === 'listing_photo') return `the photo of ${report.snapshot?.listingTitle ?? 'a listing'}`;
  return report.snapshot?.listingTitle ?? 'a listing';
}

// The reporter hears that the report was reviewed, never what was done about the other person.
function reporterNotice(report, status) {
  const about = aboutText(report);
  return {
    user: report.reporter,
    type: 'report_update',
    title: 'Report reviewed',
    body: status === 'resolved'
      ? `We've reviewed your report about ${about} and taken action.\n\nThanks for helping keep SaveSpoon safe.`
      : `We've reviewed your report about ${about} and didn't find a problem this time.\n\nThanks for letting us know.`,
  };
}

function warningNotice(userId, reason) {
  return {
    user: userId,
    type: 'account_notice',
    title: 'Account warning',
    body: `Reason: ${withoutFinalStop(reason)}.\n\nPlease follow SaveSpoon's rules. If this happens again, your account may be suspended.`
      + `\n\nIf you think this is a mistake, email ${SUPPORT_EMAIL} to appeal.`,
  };
}

// The account a warning goes to: the stall's owner or the reported customer.
async function warnedAccount(report) {
  if (report.targetDeletedAt) return null;
  if (report.type === 'user') return User.findById(report.customer).select('name role').lean();
  const stall = await Vendor.findById(report.vendor).select('stallName user').populate('user', 'name role').lean();
  return stall?.user ? { ...stall.user, stallName: stall.stallName } : null;
}

// Closes an open report as resolved or dismissed, and the target's other open reports when asked.
async function closeReport({
  id, admin, status, outcome, note, closeOthers = false, action, now = new Date(),
}) {
  if (!mongoose.isValidObjectId(id)) return { status: 404 };
  const report = await Report.findById(id).lean();
  if (!report) return { status: 404 };

  if (status === 'resolved') {
    if (!outcomesFor(report).some(([code]) => code === outcome)) return { status: 400, error: 'Choose an outcome.' };
    const needed = { warned: 'Write the warning to send.', other: 'Write what was done.' }[outcome];
    const invalid = noteProblem(note, needed);
    if (invalid) return { status: 400, error: invalid };
  } else {
    const invalid = noteProblem(note, 'Write why the report is dismissed.');
    if (invalid) return { status: 400, error: invalid };
  }
  if (report.status !== 'open') return { status: 409, error: 'This report was already handled. Open it again to see what happened.' };

  const warned = outcome === 'warned' ? await warnedAccount(report) : null;
  if (outcome === 'warned' && !warned) return { status: 409, error: "This account was deleted, so it can't be warned." };

  let acted = { notices: [], done: outcome === 'warned' ? 'Warning sent.' : '' };
  if (ACTION_OUTCOMES.includes(outcome)) {
    const facts = await actionFacts(report, now);
    const option = resolveWith(report, facts)[outcome];
    if (option?.unavailable) return { status: 409, error: option.unavailable };
    if (option?.needed) {
      acted = await doAction(outcome, report, facts, action, admin, now);
      if (acted.status !== 200) return { status: acted.status === 404 ? 409 : acted.status, error: acted.error ?? 'This changed meanwhile. Open the report again.' };
    }
  }

  const text = note?.trim() || undefined;
  const closing = {
    status, outcome: status === 'resolved' ? outcome : undefined, note: text,
    resolvedBy: admin._id, resolvedByName: admin.name, resolvedAt: now,
  };
  const updated = await Report.findOneAndUpdate({ _id: report._id, status: 'open' }, { $set: closing }, { returnDocument: 'after' }).lean();
  if (!updated) return { status: 409, error: 'This report was already handled. Open it again to see what happened.' };

  const target = targetOf(report);
  let others = [];
  if (closeOthers === true && target.id) {
    others = await Report.find({ ...groupFilter(target), _id: { $ne: report._id }, status: 'open' }).lean();
    if (others.length) {
      await Report.updateMany({ _id: { $in: others.map((other) => other._id) }, status: 'open' }, { $set: closing });
    }
  }

  const notices = [...acted.notices, ...[report, ...others].filter((closed) => !closed.reporterDeletedAt).map((closed) => reporterNotice(closed, status))];
  if (warned) {
    await AdminAction.create({
      targetType: 'user', action: 'warn', admin: admin._id, adminName: admin.name,
      user: warned._id, userName: warned.name, stallName: warned.stallName ?? report.snapshot?.stallName, reason: text, report: report._id,
    });
    notices.push(warningNotice(warned._id, text));
  }
  return { status: 200, closed: 1 + others.length, notices, done: acted.done };
}

function openCount() {
  return Report.countDocuments({ status: 'open' });
}

module.exports = {
  PAGE_SIZE,
  STATUS_FILTERS,
  TYPE_FILTERS,
  targetOf,
  groupFilter,
  listReports,
  exportReports,
  reportDetails,
  closeReport,
  openCount,
  reporterNotice,
  warningNotice,
};
