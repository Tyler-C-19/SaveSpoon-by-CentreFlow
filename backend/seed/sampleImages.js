// Sample listing photos from Pixabay (Content License, no attribution required),
// stored on Cloudinary under fixed names so running the seed again uploads nothing.
const fs = require('fs/promises');
const path = require('path');
const listingPhotos = require('../src/services/listingPhotoService');
const stallPhotos = require('../src/services/stallPhotoService');

const IMAGE_DIR = path.join(__dirname, 'images');

// Listing title -> file in seed/images. Titles without one keep the category icon
// (Mee Tarik has no photo yet).
const SAMPLE_IMAGES = {
  'Nasi Lemak Ayam': 'nasi-lemak-ayam.jpg',
  'Nasi Lemak Bungkus': 'nasi-lemak-bungkus.jpg',
  'Ayam Goreng Rice': 'ayam-goreng-rice.jpg',
  'Ayam Penyet': 'ayam-penyet.jpg',
  'Nasi Goreng Kampung': 'nasi-goreng-kampung.jpg',
  'Roti Jala (3 pcs) with Curry': 'roti-jala.jpg',
  'Chicken Sandwich': 'chicken-sandwich.jpg',
  'Assorted Kuih Box': 'kuih-box.jpg',
  'Kuey Teow Goreng': 'kuey-teow-goreng.jpg',
  'Nasi Lemak Harian': 'nasi-lemak-ayam.jpg',
  'Kuih Petang Box': 'kuih-box.jpg',
  'Ayam Goreng Lunch Box': 'ayam-goreng-rice.jpg',
  'Kuey Teow Lunch Box': 'kuey-teow-goreng.jpg',
  'Breakfast Sandwich Pack': 'chicken-sandwich.jpg',
};

// Stall photos for the 3 sample stalls, in seed order: the stall itself
// (counter, shopfront, seating), not its food, and no real business names.
// Pixabay (Content License), shrunk to 800 px: 10430815 / none / 1868925, 5538378.
// Kafe Cendana has none, to show a stall without photos.
const SAMPLE_STALL_PHOTOS = [
  ['stall-warung-pak-din.jpg'],
  [],
  ['stall-roti-bakar-kak-ina-1.jpg', 'stall-roti-bakar-kak-ina-2.jpg'],
];

const seedPhotoId = (file) => `${listingPhotos.SEED_FOLDER}/${path.parse(file).name}`;

// Finds or uploads each sample file once.
function createOriginals({ photoService, readFile, counts }) {
  const originals = new Map();
  return async function originalFor(file) {
    if (originals.has(file)) return originals.get(file);
    const id = seedPhotoId(file);
    let original = await photoService.findUploaded(id);
    if (original) {
      counts.alreadyStored += 1;
    } else {
      original = await photoService.upload(await readFile(path.join(IMAGE_DIR, file)), { publicId: id });
      counts.uploaded += 1;
    }
    originals.set(file, original);
    return original;
  };
}

// Sets sample photos on the given listings. A vendor's own photo is left alone.
// Returns counts of uploads, photos already stored, and listings updated.
async function applySeedImages(listings, { photoService, updateListing, readFile = fs.readFile }) {
  const counts = { uploaded: 0, alreadyStored: 0, updated: 0 };
  const originalFor = createOriginals({ photoService, readFile, counts });

  for (const listing of listings) {
    const file = SAMPLE_IMAGES[listing.title];
    if (!file) continue;
    if (listing.imageId && !listingPhotos.isSeedPhoto(listing.imageId)) continue;
    const original = await originalFor(file);
    const fields = listingPhotos.photoFields(original, listingPhotos.centredCrop(original.width, original.height));
    await updateListing(listing._id, fields);
    counts.updated += 1;
  }
  return counts;
}

// Sets sample stall photos on the 3 sample stalls (in seed order; a missing stall is skipped).
// A stall with any photo of the vendor's own is left alone.
async function applySeedStallPhotos(
  stalls,
  { photoService, updateVendor, readFile = fs.readFile, samples = SAMPLE_STALL_PHOTOS }
) {
  const counts = { uploaded: 0, alreadyStored: 0, updated: 0 };
  const originalFor = createOriginals({ photoService, readFile, counts });

  for (const [index, stall] of stalls.entries()) {
    const files = samples[index];
    // A stall with no sample files keeps whatever it has.
    if (!stall?._id || !files?.length) continue;
    if ((stall.photos ?? []).some((photo) => !listingPhotos.isSeedPhoto(photo.imageId))) continue;
    const photos = [];
    for (const file of files) {
      const original = await originalFor(file);
      photos.push(stallPhotos.photoFields(original, listingPhotos.centredCrop(original.width, original.height)));
    }
    await updateVendor(stall._id, photos);
    counts.updated += 1;
  }
  return counts;
}

module.exports = { SAMPLE_IMAGES, SAMPLE_STALL_PHOTOS, IMAGE_DIR, seedPhotoId, applySeedImages, applySeedStallPhotos };
