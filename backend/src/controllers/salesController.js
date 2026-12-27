const mongoose = require('mongoose');
const Listing = require('../models/Listing');
const Vendor = require('../models/Vendor');
const { NO_PROFILE } = require('./vendorController');
const sales = require('../services/salesInsightsService');
const repeats = require('../services/listingRepeatService');
const { stallRating } = require('../services/ratingService');

const LISTING_NOT_FOUND = { code: 'LISTING_NOT_FOUND', error: 'Listing not found.' };
const BAD_PERIOD = { error: 'Period must be today, 7d or 30d.' };

// GET /api/listings/mine/sales?period=today|7d|30d (default 30d): the vendor's own sales figures,
// with their stall name and rating for Vendor Home.
async function getSales(req, res) {
  const period = req.query.period ?? '30d';
  if (!Object.hasOwn(sales.PERIOD_DAYS, period)) return res.status(400).json(BAD_PERIOD);

  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) return res.status(404).json(NO_PROFILE);
  await repeats.relistDue({ vendor: vendor._id });
  return res.json({
    stallName: vendor.stallName,
    ...stallRating(vendor),
    ...(await sales.salesSummary({ vendorId: vendor._id, period })),
  });
}

// GET /api/listings/mine/:id/sales: "Previously Sold" for one of the vendor's own listings.
async function getItemSales(req, res) {
  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) return res.status(404).json(NO_PROFILE);

  const listing = mongoose.isValidObjectId(req.params.id)
    ? await Listing.findOne({ _id: req.params.id, vendor: vendor._id })
    : null;
  if (!listing) return res.status(404).json(LISTING_NOT_FOUND);
  return res.json({ previouslySold: await sales.previouslySold({ vendorId: vendor._id, listing }) });
}

module.exports = { getSales, getItemSales };
