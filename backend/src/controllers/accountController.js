const passwordGuard = require('../services/passwordGuard');
const User = require('../models/User');
const Vendor = require('../models/Vendor');
const Listing = require('../models/Listing');
const Cart = require('../models/Cart');
const Favourite = require('../models/Favourite');
const Notification = require('../models/Notification');
const AdminAction = require('../models/AdminAction');
const accountService = require('../services/accountService');
const { removeQuietly } = require('./photoController');
const listingPhotos = require('../services/listingPhotoService');
const stallPhotos = require('../services/stallPhotoService');
const reports = require('../services/reportService');
const payments = require('../services/paymentService');
const { isText } = require('../validators/authValidators');

const plural = (count, word) => `${count} ${word}${count === 1 ? '' : 's'}`;

async function summaryFor(user) {
  if (user.role !== 'vendor') {
    return {
      listingCount: 0,
      activeListingCount: 0,
      activeOrderCount: await accountService.countActiveOrders({ customer: user._id }),
    };
  }
  const vendor = await Vendor.findOne({ user: user._id });
  if (!vendor) return { vendor: null, listingCount: 0, activeListingCount: 0, activeOrderCount: 0 };
  const [listingCount, activeListingCount, activeOrderCount] = await Promise.all([
    accountService.countListings(vendor._id),
    accountService.countActiveListings(vendor._id),
    accountService.countActiveOrders({ vendor: vendor._id }),
  ]);
  return { vendor, listingCount, activeListingCount, activeOrderCount };
}

function blockedMessage({ activeListingCount, activeOrderCount }) {
  const parts = [];
  if (activeListingCount) parts.push(plural(activeListingCount, 'active listing'));
  if (activeOrderCount) parts.push(plural(activeOrderCount, 'active order'));
  if (!parts.length) return null;
  return `You have ${parts.join(' and ')}. You can delete your account once pickup has ended for all of them.`;
}

async function getSummary(req, res) {
  const { listingCount, activeListingCount, activeOrderCount } = await summaryFor(req.user);
  res.json({ listingCount, activeListingCount, activeOrderCount });
}

async function deleteMe(req, res) {
  const { password, confirm } = req.body ?? {};
  const user = await User.findById(req.user._id).select(`${passwordGuard.GUARD_FIELDS} +stripeCustomerId`);

  if (user.passwordHash) {
    if (!isText(password) || !password) return res.status(400).json({ error: 'Enter your password.' });
    const wrong = await passwordGuard.checkPassword(user, password);
    if (wrong) return res.status(wrong.status).json(wrong.body);
  } else if (confirm !== 'DELETE') {
    return res.status(400).json({ error: 'Type DELETE to confirm.' });
  }

  const summary = await summaryFor(user);
  const blocked = blockedMessage(summary);
  if (blocked) {
    return res.status(409).json({
      error: blocked,
      code: 'ACCOUNT_DELETE_BLOCKED',
      activeListingCount: summary.activeListingCount,
      activeOrderCount: summary.activeOrderCount,
    });
  }

  // The user goes last, so a failure part-way leaves an account that can try again.
  let listingPhotoIds = [];
  const stallPhotoIds = (summary.vendor?.photos ?? []).map((photo) => photo.imageId);
  if (summary.vendor) {
    listingPhotoIds = await Listing.distinct('imageId', { vendor: summary.vendor._id });
    const listingIds = await Listing.distinct('_id', { vendor: summary.vendor._id });
    await Favourite.deleteMany({ listing: { $in: listingIds } });
    await Listing.deleteMany({ vendor: summary.vendor._id });
    // The verification history stays for the audit log with the stall's name, marked as a deleted
    // account, but without the details it changed.
    await AdminAction.updateMany(
      { vendor: summary.vendor._id },
      { $set: { vendorDeletedAt: new Date() }, $unset: { changes: 1 } }
    );
    await Vendor.deleteOne({ _id: summary.vendor._id });
  }
  await Cart.deleteOne({ customer: user._id });
  await Favourite.deleteMany({ customer: user._id });
  await Notification.deleteMany({ user: user._id });
  await AdminAction.updateMany({ user: user._id }, { $set: { userDeletedAt: new Date() } });
  await User.deleteOne({ _id: user._id });
  await reports.markAccountDeleted({ userId: user._id, vendorId: summary.vendor?._id });
  if (user.photoId) await removeQuietly(user.photoId);
  for (const id of listingPhotoIds) await listingPhotos.removeQuietly(id);
  for (const id of stallPhotoIds) await stallPhotos.removeQuietly(id);
  // Also removes the saved cards kept at Stripe.
  await payments.removeCustomerQuietly(user.stripeCustomerId);

  return res.json({ message: 'Your account has been deleted.' });
}

module.exports = { getSummary, deleteMe, blockedMessage };
