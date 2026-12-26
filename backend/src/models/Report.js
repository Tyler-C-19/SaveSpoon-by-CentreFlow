const mongoose = require('mongoose');
const {
  REPORT_TYPES, REPORT_STATUSES, DETAILS_MAX, REPORT_OUTCOMES, REVIEW_NOTE_MAX,
} = require('./reportOptions');

const { ObjectId } = mongoose.Schema.Types;

// A report about a listing, its photo, a stall or a customer. Kept permanently for the admins
// to review; nothing is hidden or removed because of a report.
const reportSchema = new mongoose.Schema(
  {
    reporter: { type: ObjectId, ref: 'User', required: true },
    reporterRole: { type: String, enum: ['customer', 'vendor'], required: true },
    // Kept when the reporter deletes the account, marked by reporterDeletedAt.
    reporterName: { type: String, required: true },
    reporterDeletedAt: { type: Date },
    type: { type: String, enum: REPORT_TYPES, required: true },
    // The thing reported, e.g. "listing:<id>" or "listing_photo:<id>:<photo id>". One open report
    // per reporter and target.
    targetKey: { type: String, required: true },
    listing: { type: ObjectId, ref: 'Listing' },
    vendor: { type: ObjectId, ref: 'Vendor' },
    customer: { type: ObjectId, ref: 'User' },
    order: { type: ObjectId, ref: 'Order' },
    // What the reporter saw, in case it changes or goes away later.
    snapshot: {
      listingTitle: { type: String },
      stallName: { type: String },
      customerName: { type: String },
      photoUrl: { type: String },
      photoId: { type: String },
    },
    // A copy of a reported photo, kept even if the vendor replaces or removes it.
    evidence: {
      url: { type: String },
      id: { type: String },
    },
    // Whether the reporter has ordered from this stall (customers) or this is their own order (vendors).
    hasOrdered: { type: Boolean, default: false },
    reason: { type: String, required: true },
    details: { type: String, trim: true, maxlength: DETAILS_MAX },
    status: { type: String, enum: REPORT_STATUSES, default: 'open' },
    // Set when an admin resolves or dismisses the report. A dismissed report has no outcome.
    resolvedBy: { type: ObjectId, ref: 'User' },
    resolvedByName: { type: String, trim: true },
    resolvedAt: { type: Date },
    outcome: { type: String, enum: Object.keys(REPORT_OUTCOMES) },
    note: { type: String, trim: true, maxlength: REVIEW_NOTE_MAX },
    // Set when the reported stall's or customer's account is deleted; the report stays open. A listing
    // deleted on its own isn't marked: the admin page sees it's gone when it loads the listing.
    targetDeletedAt: { type: Date },
  },
  { timestamps: true }
);

reportSchema.index(
  { reporter: 1, targetKey: 1 },
  { unique: true, partialFilterExpression: { status: 'open' } }
);
reportSchema.index({ reporter: 1, createdAt: -1 });
reportSchema.index({ status: 1, createdAt: -1 });
reportSchema.index({ vendor: 1, createdAt: -1 });
reportSchema.index({ customer: 1, createdAt: -1 });

module.exports = mongoose.model('Report', reportSchema);
