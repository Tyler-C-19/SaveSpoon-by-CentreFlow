const express = require('express');
const reports = require('../controllers/reportController');
const { requireRole } = require('../middleware/auth');

const router = express.Router();

router.post('/', requireRole('customer', 'vendor'), reports.createReport);
router.get('/customer/:orderId', requireRole('vendor'), reports.getCustomerName);

module.exports = router;
