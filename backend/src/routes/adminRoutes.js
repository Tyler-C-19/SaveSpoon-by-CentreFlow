const express = require('express');
const admin = require('../controllers/adminController');
const vendors = require('../controllers/adminVendorController');
const { requireRole } = require('../middleware/auth');
const { createEmailRateLimit } = require('../middleware/emailRateLimit');

const router = express.Router();

const adminLoginLimit = createEmailRateLimit({ limit: 10 });

router.post('/login', adminLoginLimit, admin.login);
router.get('/overview', requireRole('admin'), admin.overview);
router.get('/health', requireRole('admin'), admin.health);
router.get('/summary', requireRole('admin'), admin.latestSummary);
router.post('/summary', requireRole('admin'), admin.summary);
router.get('/tasks', requireRole('admin'), vendors.tasks);
router.get('/vendors', requireRole('admin'), vendors.list);
router.get('/vendors/version', requireRole('admin'), vendors.version);
router.get('/vendors/:id', requireRole('admin'), vendors.details);
router.post('/vendors/:id/verify', requireRole('admin'), vendors.verify);
router.post('/vendors/:id/reject', requireRole('admin'), vendors.reject);
router.post('/vendors/:id/unverify', requireRole('admin'), vendors.unverify);

module.exports = router;
