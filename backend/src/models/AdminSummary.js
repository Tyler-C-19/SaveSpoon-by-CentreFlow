const mongoose = require('mongoose');

// Only the latest AI summary is kept; each new one replaces it.
const LATEST = 'latest';

const adminSummarySchema = new mongoose.Schema(
  {
    key: { type: String, required: true, unique: true, default: LATEST },
    text: { type: String, required: true },
    range: { type: String, required: true },
    figuresAt: { type: Date, required: true },
    createdBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
    createdByName: { type: String },
  },
  { timestamps: true }
);

module.exports = mongoose.model('AdminSummary', adminSummarySchema);
module.exports.LATEST = LATEST;
