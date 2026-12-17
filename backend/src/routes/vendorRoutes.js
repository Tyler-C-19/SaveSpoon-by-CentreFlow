const express = require('express');
const vendors = require('../controllers/vendorController');
const stallPhotos = require('../controllers/stallPhotoController');
const { requireRole } = require('../middleware/auth');
const { listingPhotoUpload } = require('../middleware/photoUpload');

const router = express.Router();

router.use(requireRole('vendor'));
router.get('/me', vendors.getMine);
router.post('/me', vendors.createMine);
router.patch('/me', vendors.updateMine);
router.put('/me', vendors.replaceMine);
router.get('/me/photos', stallPhotos.getPhotos);
router.post('/me/photos', listingPhotoUpload, stallPhotos.addPhoto);
router.put('/me/photos/order', stallPhotos.reorderPhotos);
router.put('/me/photos/:photoId', listingPhotoUpload, stallPhotos.replacePhoto);
router.patch('/me/photos/:photoId', stallPhotos.reframePhoto);
router.delete('/me/photos/:photoId', stallPhotos.removePhoto);
router.post('/me/reverify', vendors.requestReverify);

module.exports = router;
