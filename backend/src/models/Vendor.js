const mongoose = require('mongoose');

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
    verified: { type: Boolean, default: false },
    // Up to 3, in the order customers see them. Separate from the owner's profile picture.
    photos: { type: [stallPhotoSchema], default: [] },
    // Every stall takes Pay at Pickup; card payments are the vendor's choice.
    acceptsCard: { type: Boolean, default: false },
  },
  { timestamps: true }
);

vendorSchema.index({ location: '2dsphere' });

module.exports = mongoose.model('Vendor', vendorSchema);
