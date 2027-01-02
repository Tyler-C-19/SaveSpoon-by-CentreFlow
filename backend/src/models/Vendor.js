const mongoose = require('mongoose');
const { VERIFICATION_STATUSES, REASON_CODES } = require('./verificationOptions');

// A stall photo, framed 4:3 like listing photos. The original is kept so it can be framed again.
const stallPhotoSchema = new mongoose.Schema({
  url: { type: String, required: true },
  thumbUrl: { type: String, required: true },
  imageId: { type: String, required: true },
  originalUrl: { type: String },
  width: { type: Number },
  height: { type: Number },
  crop: { x: Number, y: Number, width: Number, height: Number },
});

const vendorSchema = new mongoose.Schema(
  {
    user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true, unique: true },
    stallName: { type: String, required: true, trim: true },
    description: { type: String, trim: true },
    address: { type: String, trim: true },
    phone: { type: String, trim: true },
    // GeoJSON point. Order is [longitude, latitude] (NOT lat, lng)
    location: {
      type: { type: String, enum: ['Point'], default: 'Point' },
      coordinates: { type: [Number], required: true },
    },
    // Set when the pin came from a Google place. Empty when the vendor placed it.
    placeId: { type: String, trim: true },
    // Seller verification. A vendor saved before it existed has no status, which counts as waiting.
    verificationStatus: { type: String, enum: VERIFICATION_STATUSES, default: 'waiting' },
    // The latest reject or badge-removal reason, shown to the vendor.
    verificationReasonCode: { type: String, enum: REASON_CODES },
    verificationReason: { type: String, trim: true },
    // When the status last changed and which admin changed it. Empty means it hasn't changed since sign-up.
    verificationChangedAt: { type: Date },
    verificationChangedBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
    // When the vendor last asked to be re-verified (once per rejection).
    verificationRequestedAt: { type: Date },
    // Up to 3, in the order customers see them. Separate from the owner's profile picture.
    photos: { type: [stallPhotoSchema], default: [] },
    // Every stall takes Pay at Pickup; card payments are the vendor's choice.
    acceptsCard: { type: Boolean, default: false },
    // Kept up to date from customers' ratings of collected orders.
    ratingAverage: { type: Number, min: 1, max: 5 },
    ratingCount: { type: Number, min: 0 },
  },
  {
    timestamps: true,
    // Which admin changed the status stays off the vendor's phone.
    toJSON: {
      transform(doc, ret) {
        delete ret.verificationChangedBy;
        return ret;
      },
    },
  }
);

vendorSchema.index({ location: '2dsphere' });

module.exports = mongoose.model('Vendor', vendorSchema);
