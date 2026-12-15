const mongoose = require('mongoose');
const { VERIFICATION_STATUSES, REASON_CODES, ADMIN_ACTIONS, CHECKED_FIELDS } = require('./verificationOptions');

// The audit log: one record per verification change. The app only adds records; it never edits
// or deletes them, except to mark a deleted vendor's records and clear their changes.
const adminActionSchema = new mongoose.Schema(
  {
    action: { type: String, enum: ADMIN_ACTIONS, required: true },
    // Empty for details_changed, which the vendor caused.
    admin: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
    adminName: { type: String, trim: true },
    vendor: { type: mongoose.Schema.Types.ObjectId, ref: 'Vendor', required: true },
    stallName: { type: String, trim: true },
    from: { type: String, enum: VERIFICATION_STATUSES, required: true },
    to: { type: String, enum: VERIFICATION_STATUSES, required: true },
    reasonCode: { type: String, enum: REASON_CODES },
    reason: { type: String, trim: true },
    // details_changed only: each checked detail that changed, before and after. A moved pin is
    // "lat, lng". Removed when the vendor deletes their account.
    changes: {
      type: [{ _id: false, field: { type: String, enum: CHECKED_FIELDS, required: true }, from: String, to: String }],
      default: undefined,
    },
    // Set when the vendor deletes their account. The stall name stays, shown as a deleted account.
    vendorDeletedAt: { type: Date },
  },
  { timestamps: { createdAt: true, updatedAt: false } }
);

adminActionSchema.index({ vendor: 1, createdAt: -1 });

module.exports = mongoose.model('AdminAction', adminActionSchema);
