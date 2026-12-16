const payments = require('../services/paymentService');
const orderService = require('../services/orderService');

const PAYMENT_FAILED = "We couldn't check your payment. Please try again.";

function sendResult(res, result) {
  if (result.problem) {
    const { status, ...problem } = result.problem;
    return res.status(status).json(problem);
  }
  return res.json({
    status: result.status,
    orders: result.orders.map((order) => orderService.withCancelUntil(order)),
  });
}

// The app asks after the payment sheet closes: `paid`, `awaiting_payment` or `payment_failed`.
async function getPayment(req, res) {
  try {
    return sendResult(res, await payments.paymentStatus({ customer: req.user._id, intentId: req.params.intentId }));
  } catch (err) {
    console.error('Checking a payment failed:', err.message);
    return res.status(500).json({ error: PAYMENT_FAILED });
  }
}

// The customer closed the payment sheet without paying: the orders are cancelled and stock comes back.
async function cancelPayment(req, res) {
  try {
    return sendResult(res, await payments.cancelPayment({
      customer: req.user._id,
      intentId: req.params.intentId,
      declined: req.body?.declined === true,
    }));
  } catch (err) {
    console.error('Cancelling a payment failed:', err.message);
    return res.status(500).json({ error: PAYMENT_FAILED });
  }
}

// Stripe calls this with the raw body; a bad signature is refused before anything changes.
async function webhook(req, res) {
  if (!payments.isEnabled() || !process.env.STRIPE_WEBHOOK_SECRET) {
    return res.status(503).json({ error: 'Card payments are not set up.' });
  }
  let event;
  try {
    event = payments.verifyEvent(req.body, req.get('stripe-signature'));
  } catch (err) {
    return res.status(400).json({ error: 'The Stripe signature is not valid.' });
  }
  try {
    await payments.handleEvent(event);
  } catch (err) {
    // Stripe sends the event again later.
    console.error(`Handling Stripe event ${event.type} failed:`, err.message);
    return res.status(500).json({ error: 'Try again.' });
  }
  return res.json({ received: true });
}

const CARDS_FAILED = "We couldn't reach your saved cards. Please try again.";

function sendProblem(res, problem) {
  const { status, ...body } = problem;
  return res.status(status).json(body);
}

// Saved cards in My Profile, only the signed-in customer's own.
async function listCards(req, res) {
  try {
    const result = await payments.listCards(req.user._id);
    return result.problem ? sendProblem(res, result.problem) : res.json({ cards: result.cards });
  } catch (err) {
    console.error('Listing saved cards failed:', err.message);
    return res.status(502).json({ error: CARDS_FAILED });
  }
}

async function startCardSetup(req, res) {
  try {
    const result = await payments.startCardSetup(req.user._id);
    return result.problem ? sendProblem(res, result.problem) : res.status(201).json({ setup: result.setup });
  } catch (err) {
    console.error('Starting a card setup failed:', err.message);
    return res.status(502).json({ error: CARDS_FAILED });
  }
}

async function removeCard(req, res) {
  try {
    const result = await payments.removeCard(req.user._id, req.params.cardId);
    return result.problem ? sendProblem(res, result.problem) : res.json({ removed: result.removed });
  } catch (err) {
    console.error('Removing a saved card failed:', err.message);
    return res.status(502).json({ error: CARDS_FAILED });
  }
}

module.exports = { getPayment, cancelPayment, webhook, listCards, startCardSetup, removeCard, PAYMENT_FAILED };
