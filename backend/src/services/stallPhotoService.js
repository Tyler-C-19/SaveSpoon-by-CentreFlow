const photoService = require('./photoService');
const listingPhotos = require('./listingPhotoService');

const FOLDER = 'savespoon/stall-photos';
const MAX_PHOTOS = 3;
const FULL = { width: 1024, height: 768, crop: 'limit', quality: 'auto' };
const THUMB = { width: 480, height: 360, crop: 'limit', quality: 'auto' };

// Stall photo fields for a stored original and its framing (4:3, like listing photos).
function photoFields(original, crop) {
  return {
    url: photoService.framedUrl(original, crop, FULL),
    thumbUrl: photoService.framedUrl(original, crop, THUMB),
    imageId: original.id,
    originalUrl: original.originalUrl,
    width: original.width,
    height: original.height,
    crop: { x: crop.x, y: crop.y, width: crop.width, height: crop.height },
  };
}

// What the vendor sees of their own photos, including what reframing needs.
const ownPhotos = (vendor) => (vendor?.photos ?? []).map((photo) => ({
  id: String(photo._id),
  url: photo.url,
  thumbUrl: photo.thumbUrl,
  originalUrl: photo.originalUrl,
  width: photo.width,
  height: photo.height,
  crop: photo.crop,
}));

// What customers see: the framed pictures only.
const publicPhotos = (vendor) => (vendor?.photos ?? []).map((photo) => ({
  url: photo.url,
  thumbUrl: photo.thumbUrl,
}));

// Sample stall photos reuse the shared sample listing photos, so they are never deleted.
async function removeQuietly(id) {
  if (!id || listingPhotos.isSeedPhoto(id)) return;
  try {
    await photoService.remove(id);
  } catch (err) {
    console.error('Could not delete stall photo:', err.message);
  }
}

module.exports = { FOLDER, MAX_PHOTOS, photoFields, ownPhotos, publicPhotos, removeQuietly };
