const express = require('express');
const summaries = require('../controllers/adminReportSummaryController');
const { requireRole } = require('../middleware/auth');

const router = express.Router();

router.get('/', requireRole('admin'), summaries.latest);
router.post('/', requireRole('admin'), summaries.summarise);

module.exports = router;
