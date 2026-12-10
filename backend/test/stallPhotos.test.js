// These tests replace Cloudinary and database calls with mocks and never connect to the shared database.
const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');
const mongoose = require('mongoose');

const { query, call } = require('./testServer');
const User = require('../src/models/User');
const Vendor = require('../src/models/Vendor');
const photoService = require('../src/services/photoService');
const stallPhotos = require('../src/services/stallPhotoService');
const fs = require('fs');
const path = require('path');
const { applySeedStallPhotos, SAMPLE_STALL_PHOTOS, SAMPLE_IMAGES, IMAGE_DIR, seedPhotoId } = require('../seed/sampleImages');
const { signToken } = require('../src/services/tokenService');

const PNG = Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), Buffer.alloc(32)]);

const makeUser = (role) => new User({ name: 'Test', email: `${role}-${Math.random()}@example.com`, role, emailVerified: true });

const savedPhoto = (n, imageId = `savespoon/stall-photos/old-${n}`) => ({
  _id: new mongoose.Types.ObjectId(),
  url: `https://cdn/full-${n}.jpg`,
  thumbUrl: `https://cdn/thumb-${n}.jpg`,
  imageId,
  originalUrl: `https://cdn/original-${n}.jpg`,
  width: 1200,
  height: 900,
  crop: { x: 0, y: 0, width: 1, height: 1 },
});

const makeVendor = (photos = []) => new Vendor({
  user: new mongoose.Types.ObjectId(),
  stallName: 'Warung Test',
  address: 'UTM',
  phone: '012-3456789',
  location: { type: 'Point', coordinates: [103.6385, 1.559] },
  photos,
});

let uploads;
let removed;
let updates;

function signedInAs(user) {
  mock.method(User, 'findById', () => query(user));
  return signToken(user.id);
}

// Signs in as a vendor with [vendor]; findOneAndUpdate applies the update to it.
function vendorWith(vendor, { updateResult } = {}) {
  const token = signedInAs(makeUser('vendor'));
  mock.method(Vendor, 'findOne', async () => vendor);
  mock.method(Vendor, 'findOneAndUpdate', async (filter, update) => {
    updates.push({ filter, update });
    if (updateResult !== undefined) return updateResult;
    const next = makeVendor(vendor.photos.map((photo) => photo.toObject()));
    next._id = vendor._id;
    if (update.$push) next.photos.push(update.$push.photos);
    if (update.$pull) next.photos = next.photos.filter((photo) => String(photo._id) !== String(update.$pull.photos._id));
    if (update.$set?.photos) next.photos = update.$set.photos;
    return next;
  });
  return token;
}

function photoForm(crop = null) {
  const form = new FormData();
  form.append('photo', new Blob([PNG], { type: 'image/png' }), 'stall.png');
  if (crop) {
    form.append('cropX', String(crop.x));
    form.append('cropY', String(crop.y));
    form.append('cropWidth', String(crop.width));
    form.append('cropHeight', String(crop.height));
  }
  return form;
}

beforeEach(() => {
  mock.restoreAll();
  uploads = [];
  removed = [];
  updates = [];
  mock.method(photoService, 'isConfigured', () => true);
  mock.method(photoService, 'upload', async (buffer, options) => {
    uploads.push(options);
    return { id: `savespoon/stall-photos/new-${uploads.length}`, originalUrl: 'https://cdn/original.jpg', width: 1200, height: 900 };
  });
  mock.method(photoService, 'framedUrl', (original, crop, size) => `https://cdn/${original.id}/${size.width}x${size.height}`);
  mock.method(photoService, 'remove', async (id) => removed.push(id));
});

test('stall photo routes return 401 when not logged in', async () => {
  for (const [method, url] of [
    ['GET', '/api/vendors/me/photos'],
    ['POST', '/api/vendors/me/photos'],
    ['PUT', '/api/vendors/me/photos/order'],
    ['PATCH', '/api/vendors/me/photos/abc'],
    ['DELETE', '/api/vendors/me/photos/abc'],
  ]) {
    const res = await call(url, { method, body: method === 'GET' || method === 'POST' ? undefined : {} });
    assert.equal(res.status, 401, `${method} ${url}`);
  }
});

test('customers cannot change stall photos (403)', async () => {
  const token = signedInAs(makeUser('customer'));
  const res = await call('/api/vendors/me/photos', { method: 'POST', token, form: photoForm() });
  assert.equal(res.status, 403);
  assert.equal(uploads.length, 0);
});

test('a vendor adds a stall photo, framed 4:3 in the middle by default', async () => {
  const vendor = makeVendor();
  const token = vendorWith(vendor);

  const res = await call('/api/vendors/me/photos', { method: 'POST', token, form: photoForm() });

  assert.equal(res.status, 201);
  assert.equal(uploads[0].folder, stallPhotos.FOLDER);
  assert.equal(res.body.photos.length, 1);
  const [photo] = res.body.photos;
  assert.equal(photo.url, 'https://cdn/savespoon/stall-photos/new-1/1024x768');
  assert.equal(photo.thumbUrl, 'https://cdn/savespoon/stall-photos/new-1/480x360');
  assert.equal(typeof photo.id, 'string');
  // 1200 x 900 is already 4:3, so the whole picture is used.
  assert.deepEqual(photo.crop, { x: 0, y: 0, width: 1, height: 1 });
  // Only added while fewer than 3 are saved.
  assert.deepEqual(updates[0].filter['photos.2'], { $exists: false });
});

test('the framing sent with an upload is used', async () => {
  const token = vendorWith(makeVendor());
  const crop = { x: 0.1, y: 0.2, width: 0.5, height: 0.5 };
  const res = await call('/api/vendors/me/photos', { method: 'POST', token, form: photoForm(crop) });
  assert.equal(res.status, 201);
  assert.deepEqual(res.body.photos[0].crop, crop);
});

test('a 4th stall photo is refused with 400 and nothing is uploaded', async () => {
  const token = vendorWith(makeVendor([savedPhoto(1), savedPhoto(2), savedPhoto(3)]));
  const res = await call('/api/vendors/me/photos', { method: 'POST', token, form: photoForm() });
  assert.equal(res.status, 400);
  assert.equal(res.body.code, 'STALL_PHOTOS_FULL');
  assert.equal(uploads.length, 0);
});

test('when another upload fills the 3rd slot first, the new upload is deleted again', async () => {
  const token = vendorWith(makeVendor([savedPhoto(1), savedPhoto(2)]), { updateResult: null });
  const res = await call('/api/vendors/me/photos', { method: 'POST', token, form: photoForm() });
  assert.equal(res.status, 400);
  assert.equal(res.body.code, 'STALL_PHOTOS_FULL');
  assert.deepEqual(removed, ['savespoon/stall-photos/new-1']);
});

test('a file that is not an image is refused', async () => {
  const token = vendorWith(makeVendor());
  const form = new FormData();
  form.append('photo', new Blob([Buffer.from('not an image at all')], { type: 'image/png' }), 'x.png');
  const res = await call('/api/vendors/me/photos', { method: 'POST', token, form });
  assert.equal(res.status, 400);
  assert.equal(uploads.length, 0);
});

test('without Cloudinary keys an upload returns 503', async () => {
  mock.method(photoService, 'isConfigured', () => false);
  const token = vendorWith(makeVendor());
  const res = await call('/api/vendors/me/photos', { method: 'POST', token, form: photoForm() });
  assert.equal(res.status, 503);
  assert.equal(res.body.code, 'PHOTOS_UNAVAILABLE');
});

test('a vendor without a business profile gets 404', async () => {
  const token = signedInAs(makeUser('vendor'));
  mock.method(Vendor, 'findOne', async () => null);
  const res = await call('/api/vendors/me/photos', { token });
  assert.equal(res.status, 404);
  assert.equal(res.body.code, 'NO_VENDOR_PROFILE');
});

test('GET returns the vendor\'s own photos in order, with what reframing needs', async () => {
  const vendor = makeVendor([savedPhoto(1), savedPhoto(2)]);
  const token = vendorWith(vendor);
  const res = await call('/api/vendors/me/photos', { token });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body.photos.map((photo) => photo.url), ['https://cdn/full-1.jpg', 'https://cdn/full-2.jpg']);
  assert.equal(res.body.photos[0].originalUrl, 'https://cdn/original-1.jpg');
  assert.equal(res.body.photos[0].id, String(vendor.photos[0]._id));
});

test('reframing a photo saves new framed pictures without an upload', async () => {
  const vendor = makeVendor([savedPhoto(1)]);
  const token = vendorWith(vendor, { updateResult: vendor });
  const crop = { x: 0.25, y: 0, width: 0.75, height: 1 };
  const res = await call(`/api/vendors/me/photos/${vendor.photos[0]._id}`, { method: 'PATCH', token, body: { crop } });
  assert.equal(res.status, 200);
  assert.equal(uploads.length, 0);
  assert.deepEqual(updates[0].update.$set['photos.$.crop'], crop);
  assert.equal(updates[0].update.$set['photos.$.url'], 'https://cdn/savespoon/stall-photos/old-1/1024x768');
});

test('reframing checks the framing and the photo', async () => {
  const vendor = makeVendor([savedPhoto(1)]);
  const token = vendorWith(vendor);
  const bad = await call(`/api/vendors/me/photos/${vendor.photos[0]._id}`, {
    method: 'PATCH', token, body: { crop: { x: 0.8, y: 0, width: 0.5, height: 1 } },
  });
  assert.equal(bad.status, 400);
  const gone = await call(`/api/vendors/me/photos/${new mongoose.Types.ObjectId()}`, {
    method: 'PATCH', token, body: { crop: { x: 0, y: 0, width: 1, height: 1 } },
  });
  assert.equal(gone.status, 404);
  assert.equal(gone.body.code, 'STALL_PHOTO_GONE');
});

test('removing a photo deletes it from Cloudinary; removing it again is fine', async () => {
  const vendor = makeVendor([savedPhoto(1), savedPhoto(2)]);
  const token = vendorWith(vendor);
  const id = String(vendor.photos[0]._id);

  const res = await call(`/api/vendors/me/photos/${id}`, { method: 'DELETE', token });
  assert.equal(res.status, 200);
  assert.deepEqual(res.body.photos.map((photo) => photo.url), ['https://cdn/full-2.jpg']);
  assert.deepEqual(removed, ['savespoon/stall-photos/old-1']);

  const again = await call(`/api/vendors/me/photos/${new mongoose.Types.ObjectId()}`, { method: 'DELETE', token });
  assert.equal(again.status, 200);
  assert.equal(removed.length, 1);
});

test('removing a sample stall photo never deletes the shared sample file', async () => {
  const vendor = makeVendor([savedPhoto(1, seedPhotoId('roti-jala.jpg'))]);
  const token = vendorWith(vendor);
  const res = await call(`/api/vendors/me/photos/${vendor.photos[0]._id}`, { method: 'DELETE', token });
  assert.equal(res.status, 200);
  assert.deepEqual(removed, []);
});

test('reordering puts the photos in the given order', async () => {
  const vendor = makeVendor([savedPhoto(1), savedPhoto(2), savedPhoto(3)]);
  const token = vendorWith(vendor);
  const [a, b, c] = vendor.photos.map((photo) => String(photo._id));

  const res = await call('/api/vendors/me/photos/order', { method: 'PUT', token, body: { ids: [c, a, b] } });

  assert.equal(res.status, 200);
  assert.deepEqual(res.body.photos.map((photo) => photo.id), [c, a, b]);
  assert.deepEqual(updates[0].filter.photos, { $size: 3 });
});

test('reordering refuses a list that does not name each photo once', async () => {
  const vendor = makeVendor([savedPhoto(1), savedPhoto(2)]);
  const token = vendorWith(vendor);
  const [a, b] = vendor.photos.map((photo) => String(photo._id));
  for (const ids of [[a], [a, a], [a, String(new mongoose.Types.ObjectId())], [a, b, b]]) {
    const res = await call('/api/vendors/me/photos/order', { method: 'PUT', token, body: { ids } });
    assert.equal(res.status, 409, JSON.stringify(ids));
    assert.equal(res.body.code, 'STALL_PHOTOS_CHANGED');
  }
  const bad = await call('/api/vendors/me/photos/order', { method: 'PUT', token, body: { ids: 'nope' } });
  assert.equal(bad.status, 400);
  assert.equal(updates.length, 0);
});

test('public stall photos are the framed pictures only', () => {
  const vendor = makeVendor([savedPhoto(1)]);
  assert.deepEqual(stallPhotos.publicPhotos(vendor), [{ url: 'https://cdn/full-1.jpg', thumbUrl: 'https://cdn/thumb-1.jpg' }]);
});

test('sample stall photos go on the 3 sample stalls and leave a vendor\'s own photos alone', async () => {
  const found = [];
  const fakeService = {
    findUploaded: async (id) => (id.endsWith('roti-jala') ? { id, originalUrl: 'u', width: 1200, height: 900 } : null),
    upload: async (buffer, { publicId }) => ({ id: publicId, originalUrl: 'u', width: 1600, height: 900 }),
    framedUrl: (original, crop, size) => `${original.id}/${size.width}`,
  };
  mock.method(photoService, 'framedUrl', fakeService.framedUrl);
  const own = makeVendor([savedPhoto(1)]);
  const stalls = [makeVendor(), makeVendor([savedPhoto(9, seedPhotoId('kuih-box.jpg'))]), own];

  const samples = [['counter.jpg', 'roti-jala.jpg'], ['signboard.jpg'], ['seating.jpg']];
  const counts = await applySeedStallPhotos(stalls, {
    photoService: fakeService,
    updateVendor: async (id, photos) => found.push({ id, photos }),
    readFile: async () => PNG,
    samples,
  });

  assert.equal(counts.updated, 2);
  assert.deepEqual(found.map((item) => String(item.id)), [String(stalls[0]._id), String(stalls[1]._id)]);
  assert.equal(found[0].photos.length, 2);
  assert.equal(found[1].photos.length, 1);
  assert.ok(found.every(({ photos }) => photos.length <= stallPhotos.MAX_PHOTOS));
  // 1600 x 900 is wider than 4:3, so the middle is used.
  assert.ok(found[0].photos[0].crop.x > 0);
});

test('replacing a photo keeps its place and deletes the old file only after saving', async () => {
  const vendor = makeVendor([savedPhoto(1), savedPhoto(2), savedPhoto(3)]);
  const token = vendorWith(vendor, { updateResult: vendor });
  const id = String(vendor.photos[1]._id);

  const res = await call(`/api/vendors/me/photos/${id}`, { method: 'PUT', token, form: photoForm() });

  assert.equal(res.status, 200);
  assert.equal(uploads.length, 1);
  assert.equal(String(updates[0].filter['photos._id']), id);
  assert.equal(updates[0].update.$set['photos.$.imageId'], 'savespoon/stall-photos/new-1');
  assert.deepEqual(removed, ['savespoon/stall-photos/old-2']);
});

test('replacing a photo that was removed meanwhile deletes the new upload', async () => {
  const vendor = makeVendor([savedPhoto(1)]);
  const token = vendorWith(vendor, { updateResult: null });
  const res = await call(`/api/vendors/me/photos/${vendor.photos[0]._id}`, { method: 'PUT', token, form: photoForm() });
  assert.equal(res.status, 404);
  assert.deepEqual(removed, ['savespoon/stall-photos/new-1']);
});

test('sample stall photos are small JPEGs of the stalls, never food photos', () => {
  const foodFiles = new Set(Object.values(SAMPLE_IMAGES));
  assert.equal(SAMPLE_STALL_PHOTOS.length, 3);
  // Kafe Cendana shows a stall without photos.
  assert.deepEqual(SAMPLE_STALL_PHOTOS.map((files) => files.length), [1, 0, 2]);
  for (const files of SAMPLE_STALL_PHOTOS) {
    assert.ok(files.length <= stallPhotos.MAX_PHOTOS);
    for (const file of files) {
      assert.equal(foodFiles.has(file), false, file);
      const bytes = fs.readFileSync(path.join(IMAGE_DIR, file));
      assert.equal(bytes[0], 0xff, `${file} is a JPEG`);
      assert.ok(bytes.length < 200 * 1024, `${file} is under 200 KB`);
    }
  }
});

test('a stall with no sample files keeps what it has', async () => {
  const found = [];
  const counts = await applySeedStallPhotos([makeVendor([savedPhoto(1)])], {
    photoService: {},
    updateVendor: async (id, photos) => found.push(photos),
    samples: [[]],
  });
  assert.equal(counts.updated, 0);
  assert.deepEqual(found, []);
});
