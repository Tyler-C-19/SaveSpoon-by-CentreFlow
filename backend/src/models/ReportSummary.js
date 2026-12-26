const mongoose = require('mongoose');

const TARGET_KINDS = ['stall', 'customer'];
const SUGGESTIONS = {
  no_action: 'No action',
  dismiss: 'Dismiss the reports',
  warn: 'Warn',
  remove_listing: 'Remove the listing',
  remove_badge: 'Remove the verified badge',
  suspend: 'Suspend the account',
};
const STALL_SUGGESTIONS = ['remove_listing', 'remove_badge'];

// The latest AI summary of one stall's or one customer's reports; each new one replaces it. Deleted
// with the account.
const reportSummarySchema = new mongoose.Schema(
  {
    kind: { type: String, enum: TARGET_KINDS, required: true },
    target: { type: mongoose.Schema.Types.ObjectId, required: true },
    lines: { type: [String], required: true },
    suggestion: { type: String, enum: Object.keys(SUGGESTIONS), required: true },
    suggestionReason: { type: String, required: true },
    // What the summary was made from, to tell the admin when something has changed since.
    basis: {
      reports: { type: Number, required: true },
      openReports: { type: Number, required: true },
      noShows: { type: Number, required: true },
    },
    createdBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
    createdByName: { type: String },
  },
  { timestamps: true }
);

reportSummarySchema.index({ kind: 1, target: 1 }, { unique: true });

module.exports = mongoose.model('ReportSummary', reportSummarySchema);
module.exports.TARGET_KINDS = TARGET_KINDS;
module.exports.SUGGESTIONS = SUGGESTIONS;
module.exports.STALL_SUGGESTIONS = STALL_SUGGESTIONS;
