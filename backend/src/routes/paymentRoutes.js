const express = require('express');
const payments = require('../controllers/paymentController');
const { requireRole } = require('../middleware/auth');

const router = express.Router();

// Stripe signs the webhook instead of signing in, so it has no role check.
router.post('/webhook', payments.webhook);
// Saved cards come before `/:intentId`, which would otherwise catch `/cards`.
router.get('/cards', requireRole('customer'), payments.listCards);
router.post('/cards/setup', requireRole('customer'), payments.startCardSetup);
router.delete('/cards/:cardId', requireRole('customer'), payments.removeCard);
router.get('/:intentId', requireRole('customer'), payments.getPayment);
router.post('/:intentId/cancel', requireRole('customer'), payments.cancelPayment);

module.exports = router;
