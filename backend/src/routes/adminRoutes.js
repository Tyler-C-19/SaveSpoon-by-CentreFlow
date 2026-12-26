const express = require('express');
const admin = require('../controllers/adminController');
const vendors = require('../controllers/adminVendorController');
const moderation = require('../controllers/adminModerationController');
const reports = require('../controllers/adminReportController');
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
router.get('/users', requireRole('admin'), moderation.listUsers);
router.get('/users/export', requireRole('admin'), moderation.exportUsers);
router.get('/users/:id', requireRole('admin'), moderation.userDetails);
router.post('/users/:id/suspend', requireRole('admin'), moderation.suspendUser);
router.post('/users/:id/unsuspend', requireRole('admin'), moderation.unsuspendUser);
router.get('/listings', requireRole('admin'), moderation.listListings);
router.get('/listings/:id', requireRole('admin'), moderation.listingDetails);
router.post('/listings/:id/remove', requireRole('admin'), moderation.removeListing);
router.post('/listings/:id/restore', requireRole('admin'), moderation.restoreListing);
router.get('/reports', requireRole('admin'), reports.list);
router.get('/reports/export', requireRole('admin'), reports.exportList);
router.get('/reports/:id', requireRole('admin'), reports.details);
router.post('/reports/:id/resolve', requireRole('admin'), reports.resolve);
router.post('/reports/:id/dismiss', requireRole('admin'), reports.dismiss);

module.exports = router;
