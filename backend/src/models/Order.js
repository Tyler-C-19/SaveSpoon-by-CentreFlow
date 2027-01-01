const mongoose = require('mongoose');
const { CATEGORIES } = require('./listingOptions');

// `awaiting_payment`: a card order waiting for Stripe. It isn't an open order yet, so
// vendors never see it and it can't be confirmed, cancelled or given an arrival time.
const ORDER_STATUSES = ['awaiting_payment', 'pending', 'confirmed', 'completed', 'cancelled'];
// `system`: a card payment that was never finished. `admin`: SaveSpoon removed the listing and its orders,
// or refunded an order that could no longer go ahead when its payment came in.
const CANCELLED_BY = ['customer', 'vendor', 'system', 'admin'];
const CANCEL_REASONS = ['changed_mind', 'ordered_by_mistake', 'cannot_make_pickup', 'other'];
const VENDOR_CANCEL_REASONS = ['sold_out', 'closing_early', 'other'];
const SYSTEM_CANCEL_REASONS = ['payment_not_completed'];
const ADMIN_CANCEL_REASONS = ['listing_removed', 'no_longer_available'];

const PAYMENT_METHODS = ['pay_at_pickup', 'card'];
// Pay at Pickup orders stay `due_at_pickup` (paid in cash when collected). Card orders go
// `awaiting_payment` -> `paid`, or `payment_failed` if never paid; a cancelled paid order goes
// `refund_pending` -> `refunded`. Older orders have no fields and count as Pay at Pickup.
const PAYMENT_STATUSES = ['due_at_pickup', 'awaiting_payment', 'paid', 'payment_failed', 'refund_pending', 'refunded'];
// Orders a vendor never sees: still being paid for, or never paid.
const HIDDEN_FROM_VENDOR = ['awaiting_payment', 'payment_failed'];
// Why a card payment failed, shown to the customer: the card was declined, the
// payment sheet was closed, or it wasn't paid within the 15-minute hold.
const PAYMENT_FAILURES = ['declined', 'closed', 'timed_out'];

const orderSchema = new mongoose.Schema(
  {
    customer: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
    vendor: { type: mongoose.Schema.Types.ObjectId, ref: 'Vendor', required: true },
    listing: { type: mongoose.Schema.Types.ObjectId, ref: 'Listing', required: true },
    requestId: { type: String, required: true },
    checkoutId: { type: String },
    itemName: { type: String, required: true },
    category: { type: String, enum: CATEGORIES },
    imageThumbUrl: { type: String },
    stallName: { type: String, required: true },
    pickupAddress: { type: String },
    pickupStart: { type: Date, required: true },
    pickupEnd: { type: Date, required: true },
    quantity: { type: Number, required: true, min: 1 },
    unitPrice: { type: Number, required: true, min: 0 },
    originalUnitPrice: { type: Number, required: true, min: 0 },
    totalPrice: { type: Number, required: true, min: 0 },
    status: { type: String, enum: ORDER_STATUSES, default: 'pending' },
    cancelledAt: { type: Date },
    cancelledBy: { type: String, enum: CANCELLED_BY },
    cancelReason: {
      type: String,
      enum: [...new Set([...CANCEL_REASONS, ...VENDOR_CANCEL_REASONS, ...SYSTEM_CANCEL_REASONS, ...ADMIN_CANCEL_REASONS])],
    },
    // Why SaveSpoon removed the listing, for an order cancelled with it.
    cancelNote: { type: String, trim: true },
    confirmedAt: { type: Date },
    arriveAround: { type: Date },
    arriveChanges: { type: Number, min: 0 },
    pickupCode: { type: String },
    // When the stall marked it collected.
    completedAt: { type: Date },
    // The customer's stars for the stall, given after collection. Every collected order of
    // one checkout from one stall carries the same stars and counts once in the stall's average.
    rating: { type: Number, min: 1, max: 5 },
    ratedAt: { type: Date },
    paymentMethod: { type: String, enum: PAYMENT_METHODS },
    paymentStatus: { type: String, enum: PAYMENT_STATUSES },
    // One Stripe PaymentIntent covers every order of a card checkout.
    paymentIntentId: { type: String },
    // An unpaid card order is cancelled after this (15 minutes after ordering).
    paymentExpiresAt: { type: Date },
    paidAt: { type: Date },
    paymentFailure: { type: String, enum: PAYMENT_FAILURES },
    // The paying card's brand ("visa") and last 4 digits, from Stripe once paid, so
    // the customer sees "Paid · Visa •••• 4242". Only the customer's own order screens show them.
    cardBrand: { type: String },
    cardLast4: { type: String },
    refundId: { type: String },
    refundedAt: { type: Date },
  },
  { timestamps: true }
);

orderSchema.index({ customer: 1, requestId: 1 }, { unique: true });
orderSchema.index({ customer: 1, checkoutId: 1 });
orderSchema.index({ customer: 1, createdAt: -1 });
orderSchema.index({ vendor: 1, createdAt: -1 });
orderSchema.index({ customer: 1, cancelledAt: -1 });
orderSchema.index({ vendor: 1, pickupStart: 1 });
orderSchema.index({ vendor: 1, pickupCode: 1 }, { sparse: true });
orderSchema.index({ paymentIntentId: 1 }, { sparse: true });
orderSchema.index({ status: 1, paymentExpiresAt: 1 }, { sparse: true });

module.exports = mongoose.model('Order', orderSchema);
module.exports.CANCEL_REASONS = CANCEL_REASONS;
module.exports.VENDOR_CANCEL_REASONS = VENDOR_CANCEL_REASONS;
module.exports.PAYMENT_METHODS = PAYMENT_METHODS;
module.exports.PAYMENT_STATUSES = PAYMENT_STATUSES;
module.exports.HIDDEN_FROM_VENDOR = HIDDEN_FROM_VENDOR;
module.exports.PAYMENT_FAILURES = PAYMENT_FAILURES;
