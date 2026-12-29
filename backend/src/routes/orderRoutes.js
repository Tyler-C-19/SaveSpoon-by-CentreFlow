const express = require('express');
const orders = require('../controllers/orderController');
const { requireRole } = require('../middleware/auth');

const router = express.Router();

router.get('/vendor', requireRole('vendor'), orders.listVendorOrders);
router.get('/vendor/summary', requireRole('vendor'), orders.getVendorSummary);
router.post('/vendor/confirm-all', requireRole('vendor'), orders.confirmAllPending);
router.post('/vendor/cancel-all', requireRole('vendor'), orders.cancelAllToday);
router.get('/vendor/code/:code', requireRole('vendor'), orders.findVendorOrderByCode);
router.get('/vendor/:id', requireRole('vendor'), orders.getVendorOrder);
router.post('/vendor/:id/confirm', requireRole('vendor'), orders.confirmVendorOrder);
router.post('/vendor/:id/cancel', requireRole('vendor'), orders.cancelVendorOrder);
router.post('/vendor/:id/collect', requireRole('vendor'), orders.collectVendorOrder);

router.post('/', requireRole('customer'), orders.createOrder);
router.get('/', requireRole('customer'), orders.listOrders);
router.get('/again', requireRole('customer'), orders.getOrderAgain);
router.get('/:id', requireRole('customer'), orders.getOrder);
router.get('/:id/bundle', requireRole('customer'), orders.getBundle);
router.post('/:id/cancel', requireRole('customer'), orders.cancelOrder);
router.put('/:id/arrival', requireRole('customer'), orders.setArrival);
router.put('/:id/rating', requireRole('customer'), orders.rateOrder);

module.exports = router;
