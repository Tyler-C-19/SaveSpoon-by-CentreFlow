const path = require('path');
require('dotenv').config({ path: path.join(__dirname, '..', '.env') });
const mongoose = require('mongoose');
const app = require('./app');
const payments = require('./services/paymentService');

const PORT = process.env.PORT || 5000;

// Hosts such as Render sit behind one proxy, so the client's IP comes from its header.
app.set('trust proxy', 1);

const emailKeys = process.env.RESEND_API_KEY ? ['EMAIL_FROM'] : ['EMAIL_USER', 'EMAIL_APP_PASSWORD'];
const missing = ['MONGODB_URI', 'JWT_SECRET', ...emailKeys, 'GOOGLE_CLIENT_ID'].filter((key) => !process.env[key]);
if (missing.length) {
  console.error(`Missing settings: ${missing.join(', ')}. Add them to backend/.env, or to the Environment tab on Render.`);
  process.exit(1);
}

mongoose
  .connect(process.env.MONGODB_URI)
  .then(() => {
    console.log('MongoDB connected');
    const server = app.listen(PORT, () => console.log(`API running on port ${PORT}`));
    // Keeps quiet connections open for longer, so one does not close just as a request arrives on it.
    server.keepAliveTimeout = 120000;
    server.headersTimeout = 125000;
    // Cancels card checkouts left unpaid for 15 minutes and retries refunds.
    if (payments.isEnabled()) payments.startSweep();
    else console.log('Card payments are off: add STRIPE_SECRET_KEY to backend/.env to turn them on.');
  })
  .catch((err) => {
    console.error('Could not connect to MongoDB:', err.message);
    process.exitCode = 1;
  });
