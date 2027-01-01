const express = require('express');
const auth = require('../controllers/authController');
const { requireAuth } = require('../middleware/auth');
const {
  emailRateLimit, createEmailRateLimit, byNetworkAndEmail, LOGIN_NETWORK_LIMIT, LOGIN_EMAIL_LIMIT, CODE_EMAIL_LIMIT,
} = require('../middleware/emailRateLimit');

const router = express.Router();

// Many people can share one network, so guessing is limited per email.
const loginRateLimit = [
  createEmailRateLimit({ limit: LOGIN_NETWORK_LIMIT }),
  createEmailRateLimit({ limit: LOGIN_EMAIL_LIMIT, keyOf: byNetworkAndEmail, what: 'log-in tries for this email' }),
];

const codeRateLimit = [
  createEmailRateLimit({ limit: LOGIN_NETWORK_LIMIT }),
  createEmailRateLimit({ limit: CODE_EMAIL_LIMIT, keyOf: byNetworkAndEmail, what: 'code tries for this email' }),
];

router.post('/register', emailRateLimit, auth.register);
router.post('/verify-email', codeRateLimit, auth.verifyEmail);
router.post('/resend-verification', emailRateLimit, auth.resendVerification);
router.post('/login', loginRateLimit, auth.login);
router.post('/forgot-password', emailRateLimit, auth.forgotPassword);
router.post('/reset-password', codeRateLimit, auth.resetPassword);
router.post('/google', auth.googleSignIn);
router.post('/google/complete', auth.completeGoogleSignUp);
router.get('/me', requireAuth, auth.me);

module.exports = router;
