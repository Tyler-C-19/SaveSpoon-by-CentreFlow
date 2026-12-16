const Vendor = require('../models/Vendor');
const Listing = require('../models/Listing');
const accountService = require('../services/accountService');
const verificationService = require('../services/verificationService');
const { vendorProfileError, descriptionError } = require('../validators/vendorValidators');

const NO_PROFILE = { error: 'Set up your business profile first.', code: 'NO_VENDOR_PROFILE' };
const ACCEPTS_CARD_ERROR = 'Card payments must be on or off.';

// Card payments are optional; Pay at Pickup is always accepted, so it has no setting.
const acceptsCardError = (value) => (value === undefined || typeof value === 'boolean' ? null : ACCEPTS_CARD_ERROR);

async function getMine(req, res) {
  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) return res.status(404).json(NO_PROFILE);
  return res.json({ vendor });
}

async function createMine(req, res) {
  const invalid = vendorProfileError(req.body) || acceptsCardError(req.body?.acceptsCard);
  if (invalid) return res.status(400).json({ error: invalid });

  const { stallName, phone, address, description, location, placeId, acceptsCard } = req.body;
  try {
    const vendor = await Vendor.create({
      user: req.user._id,
      stallName: stallName.trim(),
      phone: phone.trim(),
      address: address.trim(),
      description: description?.trim(),
      location: { type: 'Point', coordinates: location.coordinates },
      placeId,
      acceptsCard: acceptsCard === true,
    });
    return res.status(201).json({ vendor });
  } catch (err) {
    if (err.code === 11000) {
      return res.status(409).json({ error: 'You already have a business profile.' });
    }
    throw err;
  }
}

async function updateMine(req, res) {
  const description = req.body?.description;
  const invalid = descriptionError(description);
  if (invalid) return res.status(400).json({ error: invalid });

  const vendor = await Vendor.findOneAndUpdate(
    { user: req.user._id },
    { description: description?.trim() ?? '' },
    { returnDocument: 'after' }
  );
  if (!vendor) return res.status(404).json(NO_PROFILE);
  return res.json({ vendor });
}

const samePin = (a = [], b = []) => a[0] === b[0] && a[1] === b[1];
// A pin as people read it: "lat, lng" (stored as [lng, lat]).
const pinText = (coordinates) => (coordinates?.length === 2 ? `${coordinates[1]}, ${coordinates[0]}` : '');

// The checked details this save changes, before and after, for the verification history.
function checkedChanges(vendor, set, pinMoved, addressChanged, location) {
  const changes = [];
  if (vendor.stallName !== set.stallName) changes.push({ field: 'stallName', from: vendor.stallName ?? '', to: set.stallName });
  if ((vendor.phone ?? '') !== set.phone) changes.push({ field: 'phone', from: vendor.phone ?? '', to: set.phone });
  if (addressChanged) changes.push({ field: 'address', from: vendor.address ?? '', to: set.address });
  if (pinMoved) changes.push({ field: 'pin', from: pinText(vendor.location?.coordinates), to: pinText(location.coordinates) });
  return changes;
}

async function replaceMine(req, res) {
  const invalid = vendorProfileError(req.body) || acceptsCardError(req.body?.acceptsCard);
  if (invalid) return res.status(400).json({ error: invalid });

  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) return res.status(404).json(NO_PROFILE);

  const { stallName, phone, address, description, location, placeId, acceptsCard } = req.body;
  const pinMoved = !samePin(vendor.location?.coordinates, location.coordinates);
  const addressChanged = vendor.address !== address.trim();

  if (pinMoved || addressChanged) {
    const activeOrders = await accountService.countActiveOrders({ vendor: vendor._id });
    if (activeOrders) {
      return res.status(409).json({
        error: `You have ${activeOrders} active order${activeOrders === 1 ? '' : 's'}. `
          + 'You can change your pickup location once pickup has ended for all of them.',
        code: 'ACTIVE_ORDERS',
      });
    }
  }

  const set = {
    stallName: stallName.trim(),
    phone: phone.trim(),
    address: address.trim(),
    description: description?.trim() ?? '',
  };
  // Turning card payments off leaves orders already placed as they are.
  if (acceptsCard !== undefined) set.acceptsCard = acceptsCard;
  const unset = {};
  const newLocation = { type: 'Point', coordinates: location.coordinates };
  if (pinMoved) set.location = newLocation;
  // A pin that came from anywhere but a suggestion has no place ID.
  if (placeId !== undefined) set.placeId = placeId;
  else if (pinMoved) unset.placeId = 1;

  // The badge vouches for the name, place and contact number, so a verified or rejected stall
  // that changes any of them goes back to waiting.
  const changes = checkedChanges(vendor, set, pinMoved, addressChanged, location);
  const recheck = verificationService.detailsChangedUpdate(vendor, changes);
  if (recheck) {
    Object.assign(set, recheck.set);
    Object.assign(unset, recheck.unset);
  }

  const updated = await Vendor.findOneAndUpdate(
    { _id: vendor._id },
    { $set: set, ...(Object.keys(unset).length ? { $unset: unset } : {}) },
    { returnDocument: 'after' }
  );
  if (recheck) await recheck.record(set.stallName);

  let listingsUpdated = 0;
  if (pinMoved) {
    const result = await Listing.updateMany({ vendor: vendor._id }, { location: newLocation });
    listingsUpdated = result?.modifiedCount ?? 0;
  }
  return res.json({ vendor: updated, listingsUpdated });
}

// Re-verify: a rejected stall goes back into the queue without changing its details.
async function requestReverify(req, res) {
  const result = await verificationService.requestReverify(req.user._id);
  if (result.status === 404) return res.status(404).json(NO_PROFILE);
  if (result.status !== 200) return res.status(result.status).json({ error: result.error });
  return res.json({ vendor: result.vendor });
}

module.exports = { getMine, createMine, updateMine, replaceMine, requestReverify, NO_PROFILE, ACCEPTS_CARD_ERROR };
