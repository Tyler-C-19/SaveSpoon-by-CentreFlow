const mongoose = require('mongoose');
const Vendor = require('../models/Vendor');
const orderService = require('../services/orderService');
const ratingService = require('../services/ratingService');
const vendorOrderService = require('../services/vendorOrderService');
const notifications = require('../services/notificationService');
const { isSuspensionScheduled, scheduledBody } = require('../models/moderationOptions');
const {
  isQuantity,
  isRequestId,
  isCancelReason,
  isOptionalFlag,
  isVendorCancelReason,
  isArrivalTime,
  isPaymentMethod,
  PAYMENT_METHOD_ERROR,
  QUANTITY_ERROR,
  REQUEST_ID_ERROR,
  CANCEL_REASON_ERROR,
  WHOLE_CHECKOUT_ERROR,
  VENDOR_CANCEL_REASON_ERROR,
  ARRIVAL_TIME_ERROR,
} = require('../validators/orderValidators');

const PLACE_FAILED = "We couldn't place your order. Please try again.";

async function createOrder(req, res) {
  if (isSuspensionScheduled(req.user)) return res.status(403).json(scheduledBody('place new orders'));
  const { listingId, quantity, requestId, paymentMethod } = req.body ?? {};
  if (!isQuantity(quantity)) return res.status(400).json({ error: QUANTITY_ERROR });
  if (!isRequestId(requestId)) return res.status(400).json({ error: REQUEST_ID_ERROR });
  if (!isPaymentMethod(paymentMethod)) return res.status(400).json({ error: PAYMENT_METHOD_ERROR });

  let result;
  try {
    result = await orderService.placeOrder({
      customer: req.user._id,
      listingId,
      quantity,
      requestId,
      paymentMethod: paymentMethod ?? 'pay_at_pickup',
    });
  } catch (err) {
    console.error('Placing an order failed:', err.message);
    return res.status(500).json({ error: PLACE_FAILED });
  }

  if (result.problem) {
    const { status, ...problem } = result.problem;
    return res.status(status).json(problem);
  }
  // A card order is only placed once it is paid, so its alerts wait for the payment.
  if (!result.repeated && !result.payment) {
    notifications.inBackground(() => notifications.orderPlaced([result.order]));
  }
  return res
    .status(result.repeated ? 200 : 201)
    .json({ order: (await orderService.placedOrders([result.order]))[0], payment: result.payment ?? null });
}

const PAGE_SIZE = 20;
const PAGE_PATTERN = /^[1-9]\d{0,4}$/;
const ORDER_NOT_FOUND = "We couldn't find this order.";

async function listOrders(req, res) {
  const { tab = 'all', page = '1' } = req.query;
  if (typeof tab !== 'string' || !orderService.ORDER_TABS.includes(tab)) {
    return res.status(400).json({ error: 'Choose All, Upcoming, History or Cancelled.' });
  }
  if (typeof page !== 'string' || !PAGE_PATTERN.test(page)) {
    return res.status(400).json({ error: 'Page must be a whole number.' });
  }

  const result = await orderService.listOrders({
    customer: req.user._id,
    tab,
    page: Number(page),
    pageSize: PAGE_SIZE,
  });
  return res.json(result);
}

async function getOrder(req, res) {
  const order = await orderService.findOwnOrder(req.user._id, req.params.id);
  if (!order) return res.status(404).json({ error: ORDER_NOT_FOUND });
  return res.json({ order: await orderService.withCancelInfo(order, req.user._id) });
}

async function getBundle(req, res) {
  const bundle = await orderService.findOwnBundle(req.user._id, req.params.id);
  if (!bundle) return res.status(404).json({ error: ORDER_NOT_FOUND });
  return res.json({ bundle });
}

const CANCEL_FAILED = "We couldn't cancel your order. Please try again.";

async function cancelOrder(req, res) {
  const { reason, wholeCheckout, wholeBundle } = req.body ?? {};
  if (!isCancelReason(reason)) return res.status(400).json({ error: CANCEL_REASON_ERROR });
  if (!isOptionalFlag(wholeCheckout)) return res.status(400).json({ error: WHOLE_CHECKOUT_ERROR });
  if (!isOptionalFlag(wholeBundle)) return res.status(400).json({ error: 'wholeBundle must be true or false.' });

  let result;
  try {
    result = await orderService.cancelOrder({
      customer: req.user._id,
      orderId: req.params.id,
      reason,
      wholeCheckout: wholeCheckout === true,
      wholeBundle: wholeBundle === true,
    });
  } catch (err) {
    console.error('Cancelling an order failed:', err.message);
    return res.status(500).json({ error: CANCEL_FAILED });
  }

  if (result.problem) {
    const { status, ...problem } = result.problem;
    return res.status(status).json(problem);
  }
  return res.json({ cancelled: result.cancelled, skipped: result.skipped });
}

async function getOrderAgain(req, res) {
  const listings = await orderService.orderAgainListings(req.user._id);
  return res.json({ listings });
}

function sendProblem(res, problem) {
  const { status, ...rest } = problem;
  return res.status(status).json(rest);
}

const ARRIVAL_FAILED = "We couldn't save your arrival time. Please try again.";

async function setArrival(req, res) {
  const { arriveAround } = req.body ?? {};
  if (!isArrivalTime(arriveAround)) return res.status(400).json({ error: ARRIVAL_TIME_ERROR });

  let result;
  try {
    result = await orderService.setArrival({ customer: req.user._id, orderId: req.params.id, arriveAround });
  } catch (err) {
    console.error('Saving an arrival time failed:', err.message);
    return res.status(500).json({ error: ARRIVAL_FAILED });
  }
  if (result.problem) return sendProblem(res, result.problem);
  return res.json({ order: result.order, arrivalSavesLeft: result.arrivalSavesLeft, alsoSet: result.alsoSet ?? [] });
}

const RATING_FAILED = "We couldn't save your rating. Please try again.";

async function rateOrder(req, res) {
  const { stars } = req.body ?? {};
  if (!ratingService.isStars(stars)) return res.status(400).json({ error: ratingService.STARS_ERROR });

  let result;
  try {
    result = await ratingService.rateOrder({ customer: req.user._id, orderId: req.params.id, stars });
  } catch (err) {
    console.error('Saving a rating failed:', err.message);
    return res.status(500).json({ error: RATING_FAILED });
  }
  if (result.problem) return sendProblem(res, result.problem);
  return res.json(result);
}

const NO_STALL = 'Set up your stall to see its orders.';
const LISTING_FILTER_ERROR = 'This listing filter is not valid.';
const VENDOR_ACTION_FAILED = "We couldn't update this order. Please try again.";

async function ownStall(req, res) {
  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) res.status(404).json({ code: 'NO_STALL', error: NO_STALL });
  return vendor;
}

function listingParam(req, res) {
  const { listing } = req.query;
  if (listing === undefined) return { ok: true, value: null };
  if (typeof listing !== 'string' || !mongoose.isValidObjectId(listing)) {
    res.status(400).json({ error: LISTING_FILTER_ERROR });
    return { ok: false };
  }
  return { ok: true, value: listing };
}

async function listVendorOrders(req, res) {
  const { tab = 'all', page = '1' } = req.query;
  if (typeof tab !== 'string' || !vendorOrderService.VENDOR_TABS.includes(tab)) {
    return res.status(400).json({ error: 'Choose All, Upcoming or History.' });
  }
  if (typeof page !== 'string' || !PAGE_PATTERN.test(page)) {
    return res.status(400).json({ error: 'Page must be a whole number.' });
  }
  const listing = listingParam(req, res);
  if (!listing.ok) return undefined;
  const vendor = await ownStall(req, res);
  if (!vendor) return undefined;

  const result = await vendorOrderService.listVendorOrders({
    vendorId: vendor._id,
    tab,
    listingId: listing.value,
    page: Number(page),
    pageSize: PAGE_SIZE,
  });
  return res.json(result);
}

async function getVendorSummary(req, res) {
  const listing = listingParam(req, res);
  if (!listing.ok) return undefined;
  const vendor = await ownStall(req, res);
  if (!vendor) return undefined;
  return res.json(await vendorOrderService.todaySummary({ vendorId: vendor._id, listingId: listing.value }));
}

async function getVendorOrder(req, res) {
  const vendor = await ownStall(req, res);
  if (!vendor) return undefined;
  const result = await vendorOrderService.vendorOrderDetails({ vendorId: vendor._id, orderId: req.params.id });
  if (result.problem) return sendProblem(res, result.problem);
  return res.json(result);
}

async function runVendorAction(res, label, action) {
  let result;
  try {
    result = await action();
  } catch (err) {
    console.error(`${label} failed:`, err.message);
    return res.status(500).json({ error: VENDOR_ACTION_FAILED });
  }
  if (result.problem) return sendProblem(res, result.problem);
  return res.json(result);
}

async function confirmVendorOrder(req, res) {
  const { wholeGroup } = req.body ?? {};
  if (!isOptionalFlag(wholeGroup)) return res.status(400).json({ error: 'wholeGroup must be true or false.' });
  const vendor = await ownStall(req, res);
  if (!vendor) return undefined;
  return runVendorAction(res, 'Confirming an order', () => vendorOrderService.confirmOrder({
    vendorId: vendor._id, orderId: req.params.id, wholeGroup: wholeGroup === true,
  }));
}

async function confirmAllPending(req, res) {
  const { listing } = req.body ?? {};
  if (listing != null && (typeof listing !== 'string' || !mongoose.isValidObjectId(listing))) {
    return res.status(400).json({ error: LISTING_FILTER_ERROR });
  }
  const vendor = await ownStall(req, res);
  if (!vendor) return undefined;
  return runVendorAction(res, 'Confirming pending orders', () => vendorOrderService.confirmAllPending({
    vendorId: vendor._id, listingId: listing ?? null,
  }));
}

async function cancelAllToday(req, res) {
  const { reason, listing } = req.body ?? {};
  if (!isVendorCancelReason(reason)) return res.status(400).json({ error: VENDOR_CANCEL_REASON_ERROR });
  if (listing != null && (typeof listing !== 'string' || !mongoose.isValidObjectId(listing))) {
    return res.status(400).json({ error: LISTING_FILTER_ERROR });
  }
  const vendor = await ownStall(req, res);
  if (!vendor) return undefined;
  return runVendorAction(res, "Cancelling today's orders", () => vendorOrderService.cancelAllToday({
    vendorId: vendor._id, listingId: listing ?? null, reason,
  }));
}

const PICKUP_CODE_PATTERN = /^[A-Za-z0-9]{6}$/;

// Scan QR or Type Code: the order a pickup code opens at the caller's own stall.
async function findVendorOrderByCode(req, res) {
  const { code } = req.params;
  if (!PICKUP_CODE_PATTERN.test(code)) {
    return res.status(400).json({ code: 'NOT_PICKUP_CODE', error: "This isn't a SaveSpoon pickup code." });
  }
  const vendor = await ownStall(req, res);
  if (!vendor) return undefined;
  return runVendorAction(res, 'Finding an order by pickup code', () => vendorOrderService.findByCode({
    vendorId: vendor._id, code: code.toUpperCase(),
  }));
}

async function collectVendorOrder(req, res) {
  const { wholeGroup } = req.body ?? {};
  if (!isOptionalFlag(wholeGroup)) return res.status(400).json({ error: 'wholeGroup must be true or false.' });
  const vendor = await ownStall(req, res);
  if (!vendor) return undefined;
  return runVendorAction(res, 'Marking an order collected', () => vendorOrderService.collectOrder({
    vendorId: vendor._id, orderId: req.params.id, wholeGroup: wholeGroup === true,
  }));
}

async function cancelVendorOrder(req, res) {
  const { reason, wholeGroup, alsoSameItem } = req.body ?? {};
  if (!isVendorCancelReason(reason)) return res.status(400).json({ error: VENDOR_CANCEL_REASON_ERROR });
  if (!isOptionalFlag(wholeGroup) || !isOptionalFlag(alsoSameItem)) {
    return res.status(400).json({ error: 'wholeGroup and alsoSameItem must be true or false.' });
  }
  const vendor = await ownStall(req, res);
  if (!vendor) return undefined;
  return runVendorAction(res, 'Cancelling an order for a stall', () => vendorOrderService.cancelForVendor({
    vendorId: vendor._id,
    orderId: req.params.id,
    reason,
    wholeGroup: wholeGroup === true,
    alsoSameItem: alsoSameItem === true,
  }));
}

module.exports = {
  createOrder,
  listOrders,
  getOrder,
  getBundle,
  getOrderAgain,
  cancelOrder,
  setArrival,
  rateOrder,
  listVendorOrders,
  getVendorSummary,
  getVendorOrder,
  confirmVendorOrder,
  confirmAllPending,
  cancelAllToday,
  cancelVendorOrder,
  findVendorOrderByCode,
  collectVendorOrder,
  PLACE_FAILED,
  CANCEL_FAILED,
  ARRIVAL_FAILED,
  VENDOR_ACTION_FAILED,
  NO_STALL,
  ORDER_NOT_FOUND,
  PAGE_SIZE,
};
