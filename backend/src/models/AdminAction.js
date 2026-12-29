const mongoose = require('mongoose');
const { VERIFICATION_STATUSES, REASON_CODES, ADMIN_ACTIONS, CHECKED_FIELDS } = require('./verificationOptions');
const {
  MODERATION_ACTIONS, TARGET_TYPES, ACCOUNT_REASON_CODES, LISTING_REASON_CODES,
} = require('./moderationOptions');

// A record without a target type is a vendor's verification record.
function isVendorRecord() {
  return !this.targetType || this.targetType === 'vendor';
}

// The audit log: one record per verification change, account suspension or listing removal. The
// app only adds records; it never edits or deletes them, except to mark a deleted account's records
// and clear a deleted vendor's changes.
const adminActionSchema = new mongoose.Schema(
  {
    action: { type: String, enum: [...ADMIN_ACTIONS, ...MODERATION_ACTIONS], required: true },
    targetType: { type: String, enum: TARGET_TYPES },
    // Empty for details_changed, which the vendor caused.
    admin: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
    adminName: { type: String, trim: true },
    vendor: { type: mongoose.Schema.Types.ObjectId, ref: 'Vendor', required: isVendorRecord },
    stallName: { type: String, trim: true },
    from: { type: String, enum: VERIFICATION_STATUSES, required: isVendorRecord },
    to: { type: String, enum: VERIFICATION_STATUSES, required: isVendorRecord },
    user: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
    userName: { type: String, trim: true },
    listing: { type: mongoose.Schema.Types.ObjectId, ref: 'Listing' },
    listingTitle: { type: String, trim: true },
    reasonCode: { type: String, enum: [...new Set([...REASON_CODES, ...ACCOUNT_REASON_CODES, ...LISTING_REASON_CODES])] },
    reason: { type: String, trim: true },
    // The report the admin acted on, when the action was taken from one.
    report: { type: mongoose.Schema.Types.ObjectId, ref: 'Report' },
    // details_changed only: each checked detail that changed, before and after. A moved pin is
    // "lat, lng". Removed when the vendor deletes their account.
    changes: {
      type: [{ _id: false, field: { type: String, enum: CHECKED_FIELDS, required: true }, from: String, to: String }],
      default: undefined,
    },
    // Set when the vendor deletes their account. The stall name stays, shown as a deleted account.
    vendorDeletedAt: { type: Date },
    // Set when the suspended or unsuspended user deletes their account.
    userDeletedAt: { type: Date },
  },
  { timestamps: { createdAt: true, updatedAt: false } }
);

adminActionSchema.index({ vendor: 1, createdAt: -1 });
adminActionSchema.index({ user: 1, createdAt: -1 }, { sparse: true });
adminActionSchema.index({ listing: 1, createdAt: -1 }, { sparse: true });
adminActionSchema.index({ report: 1, createdAt: -1 }, { sparse: true });

module.exports = mongoose.model('AdminAction', adminActionSchema);
