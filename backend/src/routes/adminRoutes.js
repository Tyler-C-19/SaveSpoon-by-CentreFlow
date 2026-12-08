const express = require('express');
const admin = require('../controllers/adminController');
const { requireRole } = require('../middleware/auth');
const { createEmailRateLimit } = require('../middleware/emailRateLimit');

const router = express.Router();

const adminLoginLimit = createEmailRateLimit({ limit: 10 });

router.post('/login', adminLoginLimit, admin.login);
router.get('/overview', requireRole('admin'), admin.overview);
router.get('/health', requireRole('admin'), admin.health);
router.get('/summary', requireRole('admin'), admin.latestSummary);
router.post('/summary', requireRole('admin'), admin.summary);

module.exports = router;
