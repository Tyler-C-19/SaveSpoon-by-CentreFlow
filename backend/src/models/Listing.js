const mongoose = require('mongoose');
const { CATEGORIES, ALLERGENS } = require('./listingOptions');
const { LISTING_REASON_CODES } = require('./moderationOptions');

const VENDOR_STATUSES = ['active', 'paused', 'sold_out', 'expired', 'cancelled'];

const listingSchema = new mongoose.Schema(
  {
    vendor: { type: mongoose.Schema.Types.ObjectId, ref: 'Vendor', required: true },
    title: { type: String, required: true, trim: true },
    description: { type: String, trim: true },
    category: { type: String, enum: CATEGORIES, required: true },
    isHalal: { type: Boolean, required: true },
    originalPrice: { type: Number, required: true, min: 0 },
    discountedPrice: { type: Number, required: true, min: 0 },
    quantityAvailable: { type: Number, required: true, min: 0 },
    soldCount: { type: Number, default: 0, min: 0 },
    pickupStart: { type: Date, required: true },
    pickupEnd: { type: Date, required: true },
    allergens: { type: [{ type: String, enum: ALLERGENS }], default: [] },
    otherAllergens: { type: [{ type: String, trim: true }], default: [] },
    imageUrl: { type: String, default: null },
    // The photo: a smaller copy for cards, and the stored original with its framing for re-framing.
    imageThumbUrl: { type: String },
    imageId: { type: String },
    imageOriginalUrl: { type: String },
    imageWidth: { type: Number },
    imageHeight: { type: Number },
    imageCrop: { x: Number, y: Number, width: Number, height: Number },
    // Weekdays (Monday 1 to Sunday 7) on which a new round goes on sale by itself, with this stock.
    repeat: {
      type: new mongoose.Schema({ days: { type: [Number], default: undefined }, quantity: Number }, { _id: false }),
      default: undefined,
    },
    // "removed" is set only by an admin; "cancelled" is the vendor's own.
    status: { type: String, enum: [...VENDOR_STATUSES, 'removed'], default: 'active' },
    removedReasonCode: { type: String, enum: LISTING_REASON_CODES },
    removedReason: { type: String, trim: true },
    removedAt: { type: Date },
    removedBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
    // The status it goes back to if an admin restores it.
    removedFrom: { type: String, enum: VENDOR_STATUSES },
    // Set while the stall's owner is suspended; the listing's own status is kept for when it ends.
    vendorSuspended: { type: Boolean },
    // When this round went on sale; relisting moves it forward. Older listings fall back to createdAt.
    listedAt: { type: Date, default: Date.now },
    // Copied from the vendor when the listing is created, so "nearby" queries are simple
    location: {
      type: { type: String, enum: ['Point'], default: 'Point' },
      coordinates: { type: [Number], required: true },
    },
  },
  {
    timestamps: true,
    toJSON: {
      transform(doc, ret) {
        delete ret.removedBy;
        return ret;
      },
    },
  }
);

listingSchema.index({ location: '2dsphere' });
listingSchema.index({ pickupEnd: 1 }, { partialFilterExpression: { repeat: { $exists: true } } });

module.exports = mongoose.model('Listing', listingSchema);
module.exports.VENDOR_STATUSES = VENDOR_STATUSES;
