const mongoose = require('mongoose');
const Report = require('../models/Report');
const Listing = require('../models/Listing');
const Vendor = require('../models/Vendor');
const Order = require('../models/Order');
const User = require('../models/User');
const photoService = require('./photoService');
const ReportSummary = require('../models/ReportSummary');
const {
  REPORT_TYPES, REASONS, TYPE_LABELS, REPORTER_ROLE, DETAILS_MAX, DAILY_LIMIT, DAY_MS,
} = require('../models/reportOptions');

const EVIDENCE_FOLDER = 'savespoon/reports';
const sentMessage = (type) => `${TYPE_LABELS[type]} report sent. Thanks, we'll look into it.`;

const problem = (status, error, code) => ({ status, body: code ? { code, error } : { error } });
const NOT_YOURS = problem(403, 'You can only report your own orders.');
const NO_ORDER = problem(404, "We couldn't find this order.");
const NO_LISTING = problem(404, 'This listing is no longer available.');
const NO_PHOTO = problem(404, 'This listing has no photo to report.');
const NO_STALL = problem(404, 'This stall is no longer available.');
const NO_CUSTOMER = problem(404, "This customer's account no longer exists.");
const ALREADY = problem(409, "You've already reported this. We'll look into it.", 'ALREADY_REPORTED');

const same = (a, b) => a != null && b != null && String(a) === String(b);
const validId = (id) => typeof id === 'string' && mongoose.isValidObjectId(id);

function inputError({ type, reason, details }) {
  if (!REPORT_TYPES.includes(type)) return 'Choose what to report.';
  if (!REASONS[type].includes(reason)) return 'Choose a reason.';
  if (details != null && typeof details !== 'string') return 'Details must be text.';
  const text = (details ?? '').trim();
  if (text.length > DETAILS_MAX) return `Keep the details to ${DETAILS_MAX} characters.`;
  if (reason === 'other' && !text) return 'Tell us what happened.';
  return null;
}

// The customer's own order, or a problem.
async function customerOrder(user, orderId) {
  if (!validId(orderId)) return { problem: NO_ORDER };
  const order = await Order.findById(orderId);
  if (!order) return { problem: NO_ORDER };
  if (!same(order.customer, user._id)) return { problem: NOT_YOURS };
  return { order };
}

// A listing, its photo or its stall, found from a listing or from one of the customer's orders.
// The stall always comes from the listing or order, so customers never send a vendor ID.
async function customerTarget(user, type, { listingId, orderId }) {
  let order = null;
  if (orderId != null) {
    const found = await customerOrder(user, orderId);
    if (found.problem) return found;
    ({ order } = found);
  } else if (!validId(listingId)) {
    return { problem: NO_LISTING };
  }

  const listing = await Listing.findById(order ? order.listing : listingId);
  if (!listing && !order) return { problem: NO_LISTING };
  const vendorId = order ? order.vendor : listing.vendor;
  const vendor = await Vendor.findById(vendorId);
  if (type === 'vendor' && !vendor) return { problem: NO_STALL };
  if (type === 'listing_photo' && !listing?.imageId) return { problem: NO_PHOTO };

  const listingRef = listing?._id ?? order.listing;
  const targetKey = {
    listing: `listing:${listingRef}`,
    listing_photo: `listing_photo:${listingRef}:${listing?.imageId}`,
    vendor: `vendor:${vendorId}`,
  }[type];
  const hasOrdered = Boolean(order) || Boolean(await Order.exists({ customer: user._id, vendor: vendorId }));

  return {
    target: {
      targetKey,
      listing: type === 'vendor' ? undefined : listingRef,
      vendor: vendorId,
      order: order?._id,
      hasOrdered,
      snapshot: {
        listingTitle: listing?.title ?? order?.itemName,
        stallName: vendor?.stallName ?? order?.stallName,
        photoUrl: type === 'listing_photo' ? listing.imageUrl : undefined,
        photoId: type === 'listing_photo' ? listing.imageId : undefined,
      },
    },
  };
}

// A customer, found from one of the vendor's own orders. The app never sends a customer ID.
async function vendorTarget(user, { orderId }) {
  if (!validId(orderId)) return { problem: NO_ORDER };
  const [order, stall] = await Promise.all([Order.findById(orderId), Vendor.findOne({ user: user._id })]);
  if (!order) return { problem: NO_ORDER };
  if (!stall || !same(order.vendor, stall._id)) return { problem: NOT_YOURS };
  const customer = await User.findById(order.customer);
  if (!customer) return { problem: NO_CUSTOMER };
  return {
    target: {
      targetKey: `user:${customer._id}`,
      customer: customer._id,
      order: order._id,
      hasOrdered: true,
      snapshot: { customerName: customer.name, listingTitle: order.itemName, stallName: stall.stallName },
    },
  };
}

// The full name of the customer on one of the vendor's own orders, for the Report Customer sheet
// (the vendor's order pages show first names only). Resolves to { status, body }.
async function customerNameFor(user, orderId) {
  const found = await vendorTarget(user, { orderId });
  if (found.problem) return found.problem;
  return { status: 200, body: { name: found.target.snapshot.customerName } };
}

// 429 once the reporter has sent DAILY_LIMIT reports in the last 24 hours, counting every type.
async function limitProblem(user, now) {
  const recent = await Report.find(
    { reporter: user._id, createdAt: { $gte: new Date(now - DAY_MS) } },
    'createdAt',
    { sort: { createdAt: 1 }, limit: DAILY_LIMIT }
  );
  if (recent.length < DAILY_LIMIT) return null;
  const retryAfterHours = Math.max(1, Math.ceil((recent[0].createdAt.getTime() + DAY_MS - now) / 3600000));
  return problem(
    429,
    `You can only send ${DAILY_LIMIT} reports a day. You can send another in ${retryAfterHours} `
      + `${retryAfterHours === 1 ? 'hour' : 'hours'}.`,
    'REPORT_LIMIT'
  );
}

// A copy of the reported photo, so the admins still see it after the vendor changes it.
// A failed copy doesn't stop the report.
async function copyEvidence(url) {
  if (!url || !photoService.isConfigured()) return undefined;
  try {
    const copy = await photoService.copy(url, { folder: EVIDENCE_FOLDER });
    return { url: copy.originalUrl, id: copy.id };
  } catch (err) {
    console.error('Could not keep a copy of the reported photo:', err.message);
    return undefined;
  }
}

// Sends a report. Resolves to { status, body }.
async function createReport(user, input = {}, now = Date.now()) {
  const invalid = inputError(input);
  if (invalid) return problem(400, invalid);
  const { type, reason } = input;
  if (REPORTER_ROLE[type] !== user.role) return problem(403, "You don't have access to this.");

  const found = type === 'user' ? await vendorTarget(user, input) : await customerTarget(user, type, input);
  if (found.problem) return found.problem;
  const { target } = found;

  if (await Report.exists({ reporter: user._id, targetKey: target.targetKey, status: 'open' })) return ALREADY;
  const limited = await limitProblem(user, now);
  if (limited) return limited;

  const evidence = type === 'listing_photo' ? await copyEvidence(target.snapshot.photoUrl) : undefined;
  const details = (input.details ?? '').trim() || undefined;
  let report;
  try {
    report = await Report.create({
      reporter: user._id,
      reporterRole: user.role,
      reporterName: user.name,
      type,
      reason,
      details,
      evidence,
      ...target,
    });
  } catch (err) {
    if (err?.code === 11000) return ALREADY;
    throw err;
  }
  return {
    status: 201,
    body: {
      message: sentMessage(type),
      report: { id: String(report._id), type: report.type, status: report.status, createdAt: report.createdAt },
    },
  };
}

// Account deletion keeps the reports: the reporter's name stays, marked as a deleted account,
// and reports about the deleted stall or customer stay open, marked the same way. Their AI summary goes.
async function markAccountDeleted({ userId, vendorId }, at = new Date()) {
  await Report.updateMany(
    { reporter: userId, reporterDeletedAt: { $exists: false } },
    { $set: { reporterDeletedAt: at } }
  );
  const about = [{ type: 'user', customer: userId }];
  if (vendorId) about.push({ vendor: vendorId });
  await Report.updateMany({ $or: about, targetDeletedAt: { $exists: false } }, { $set: { targetDeletedAt: at } });
  const summaries = [{ kind: 'customer', target: userId }];
  if (vendorId) summaries.push({ kind: 'stall', target: vendorId });
  await ReportSummary.deleteMany({ $or: summaries });
}

module.exports = { createReport, customerNameFor, markAccountDeleted, sentMessage, EVIDENCE_FOLDER };
