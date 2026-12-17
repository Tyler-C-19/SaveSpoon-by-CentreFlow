const mongoose = require('mongoose');
const Vendor = require('../models/Vendor');
const photoService = require('../services/photoService');
const listingPhotos = require('../services/listingPhotoService');
const stallPhotos = require('../services/stallPhotoService');
const { cropError } = require('../validators/userValidators');
const { createUsageLimiter } = require('../services/usageLimiter');
const { NO_PROFILE } = require('./vendorController');

const UNAVAILABLE = { error: "Our server couldn't upload the photo right now. Please try again later.", code: 'PHOTOS_UNAVAILABLE' };
const BAD_FRAMING = 'Adjust the photo framing again.';
const FULL = {
  error: `You can add up to ${stallPhotos.MAX_PHOTOS} stall photos. Remove one first.`,
  code: 'STALL_PHOTOS_FULL',
};
const NOT_FOUND = { error: 'This photo was already removed.', code: 'STALL_PHOTO_GONE' };
const BAD_ORDER = { error: 'Your stall photos changed. Refresh and try again.', code: 'STALL_PHOTOS_CHANGED' };
const DAILY_CHANGES = 20;

// Uploads and reframes share one count per vendor, apart from listing photos.
const changeLimiter = createUsageLimiter({ limit: DAILY_CHANGES, windowMs: 24 * 60 * 60 * 1000 });

function limitReached(user, res) {
  const { allowed, retryAfterMs } = changeLimiter.take(user.id);
  if (allowed) return false;
  res.status(429).json({
    error: `You've changed stall photos ${DAILY_CHANGES} times today. Try again in ${Math.ceil(retryAfterMs / 3600000)} h.`,
  });
  return true;
}

// Multipart fields arrive as text; no framing means the centred 4:3 area.
function cropFromForm(body = {}) {
  const read = (key) => (body[key] === undefined ? undefined : Number(body[key]));
  const crop = { x: read('cropX'), y: read('cropY'), width: read('cropWidth'), height: read('cropHeight') };
  return Object.values(crop).every((value) => value === undefined) ? null : crop;
}

const reply = (res, vendor, status = 200) => res.status(status).json({ photos: stallPhotos.ownPhotos(vendor) });

const findPhoto = (vendor, photoId) =>
  mongoose.isValidObjectId(photoId)
    ? (vendor.photos ?? []).find((photo) => String(photo._id) === String(photoId))
    : undefined;

async function getPhotos(req, res) {
  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) return res.status(404).json(NO_PROFILE);
  return reply(res, vendor);
}

async function addPhoto(req, res) {
  const crop = cropFromForm(req.body);
  if (crop && cropError(crop)) return res.status(400).json({ error: BAD_FRAMING });
  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) return res.status(404).json(NO_PROFILE);
  if ((vendor.photos ?? []).length >= stallPhotos.MAX_PHOTOS) return res.status(400).json(FULL);
  if (!photoService.isConfigured()) return res.status(503).json(UNAVAILABLE);
  if (limitReached(req.user, res)) return undefined;

  let uploaded;
  try {
    uploaded = await photoService.upload(req.file.buffer, { folder: stallPhotos.FOLDER });
  } catch (err) {
    console.error('Stall photo upload failed:', err.message);
    return res.status(503).json(UNAVAILABLE);
  }

  let updated;
  try {
    const framing = crop ?? listingPhotos.centredCrop(uploaded.width, uploaded.height);
    // Only added while fewer than 3 are saved, so two uploads at once can't make 4.
    updated = await Vendor.findOneAndUpdate(
      { _id: vendor._id, [`photos.${stallPhotos.MAX_PHOTOS - 1}`]: { $exists: false } },
      { $push: { photos: stallPhotos.photoFields(uploaded, framing) } },
      { returnDocument: 'after' }
    );
  } catch (err) {
    await stallPhotos.removeQuietly(uploaded.id);
    throw err;
  }
  if (!updated) {
    await stallPhotos.removeQuietly(uploaded.id);
    return res.status(400).json(FULL);
  }
  return reply(res, updated, 201);
}

// A new upload in place of a saved photo, keeping its position. The old one is
// only deleted once the new one is saved.
async function replacePhoto(req, res) {
  const crop = cropFromForm(req.body);
  if (crop && cropError(crop)) return res.status(400).json({ error: BAD_FRAMING });
  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) return res.status(404).json(NO_PROFILE);
  const photo = findPhoto(vendor, req.params.photoId);
  if (!photo) return res.status(404).json(NOT_FOUND);
  if (!photoService.isConfigured()) return res.status(503).json(UNAVAILABLE);
  if (limitReached(req.user, res)) return undefined;

  let uploaded;
  try {
    uploaded = await photoService.upload(req.file.buffer, { folder: stallPhotos.FOLDER });
  } catch (err) {
    console.error('Stall photo upload failed:', err.message);
    return res.status(503).json(UNAVAILABLE);
  }

  let updated;
  try {
    const fields = stallPhotos.photoFields(uploaded, crop ?? listingPhotos.centredCrop(uploaded.width, uploaded.height));
    const set = Object.fromEntries(Object.entries(fields).map(([key, value]) => [`photos.$.${key}`, value]));
    updated = await Vendor.findOneAndUpdate(
      { _id: vendor._id, 'photos._id': photo._id },
      { $set: set },
      { returnDocument: 'after' }
    );
  } catch (err) {
    await stallPhotos.removeQuietly(uploaded.id);
    throw err;
  }
  if (!updated) {
    await stallPhotos.removeQuietly(uploaded.id);
    return res.status(404).json(NOT_FOUND);
  }
  await stallPhotos.removeQuietly(photo.imageId);
  return reply(res, updated);
}

// Frames a saved photo again without a new upload.
async function reframePhoto(req, res) {
  const crop = req.body?.crop;
  if (cropError(crop)) return res.status(400).json({ error: BAD_FRAMING });
  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) return res.status(404).json(NO_PROFILE);
  const photo = findPhoto(vendor, req.params.photoId);
  if (!photo) return res.status(404).json(NOT_FOUND);
  if (!photo.width || !photo.height) return res.status(400).json({ error: BAD_FRAMING });
  if (!photoService.isConfigured()) return res.status(503).json(UNAVAILABLE);
  if (limitReached(req.user, res)) return undefined;

  const original = { id: photo.imageId, originalUrl: photo.originalUrl, width: photo.width, height: photo.height };
  const fields = stallPhotos.photoFields(original, crop);
  const set = Object.fromEntries(Object.entries(fields).map(([key, value]) => [`photos.$.${key}`, value]));
  const updated = await Vendor.findOneAndUpdate(
    { _id: vendor._id, 'photos._id': photo._id },
    { $set: set },
    { returnDocument: 'after' }
  );
  if (!updated) return res.status(404).json(NOT_FOUND);
  return reply(res, updated);
}

async function removePhoto(req, res) {
  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) return res.status(404).json(NO_PROFILE);
  const photo = findPhoto(vendor, req.params.photoId);
  // Removing twice is fine: the second time there is nothing left to do.
  if (!photo) return reply(res, vendor);

  const updated = await Vendor.findOneAndUpdate(
    { _id: vendor._id },
    { $pull: { photos: { _id: photo._id } } },
    { returnDocument: 'after' }
  );
  await stallPhotos.removeQuietly(photo.imageId);
  return reply(res, updated ?? vendor);
}

const plain = (photo) => (typeof photo.toObject === 'function' ? photo.toObject() : photo);

// Puts the photos in the given order. The list must name each saved photo once.
async function reorderPhotos(req, res) {
  const ids = req.body?.ids;
  if (!Array.isArray(ids) || !ids.every((id) => typeof id === 'string')) {
    return res.status(400).json({ error: 'Ids must be a list of photo ids.' });
  }
  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) return res.status(404).json(NO_PROFILE);

  const photos = vendor.photos ?? [];
  const ordered = ids.map((id) => findPhoto(vendor, id));
  if (ordered.length !== photos.length || ordered.includes(undefined) || new Set(ids).size !== ids.length) {
    return res.status(409).json(BAD_ORDER);
  }
  // Saved only if no photo was added or removed in the meantime.
  const updated = await Vendor.findOneAndUpdate(
    { _id: vendor._id, photos: { $size: photos.length }, 'photos._id': { $all: photos.map((photo) => photo._id) } },
    { $set: { photos: ordered.map(plain) } },
    { returnDocument: 'after' }
  );
  if (!updated) return res.status(409).json(BAD_ORDER);
  return reply(res, updated);
}

module.exports = { getPhotos, addPhoto, replacePhoto, reframePhoto, removePhoto, reorderPhotos, DAILY_CHANGES };
