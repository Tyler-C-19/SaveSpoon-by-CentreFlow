const emailService = require('./emailService');

// Emails an admin about their own account: each sign-in, and a lock after too many failed tries.
// Nothing here is stored; the email is the only copy.
const TIME_ZONE = 'Asia/Kuala_Lumpur';
const MAX_BROWSER_LENGTH = 120;

const emailReady = () => Boolean(process.env.RESEND_API_KEY || process.env.EMAIL_USER);

// Render passes the visitor's address first in X-Forwarded-For.
function clientIp(req) {
  const forwarded = req.get?.('x-forwarded-for');
  const first = forwarded?.split(',')[0]?.trim();
  return first || req.ip || 'unknown';
}

const BROWSERS = [[/Edg\//, 'Edge'], [/OPR\/|Opera/, 'Opera'], [/SamsungBrowser/, 'Samsung Internet'], [/Firefox\//, 'Firefox'], [/CriOS|Chrome\//, 'Chrome'], [/Safari\//, 'Safari']];
const SYSTEMS = [[/Android/, 'Android'], [/iPhone|iPad|iPod/, 'iOS'], [/Windows/, 'Windows'], [/Mac OS X|Macintosh/, 'macOS'], [/CrOS/, 'ChromeOS'], [/Linux/, 'Linux']];

// "Chrome on Windows", from the browser's User-Agent.
function browserLabel(userAgent = '') {
  const browser = BROWSERS.find(([pattern]) => pattern.test(userAgent))?.[1];
  const system = SYSTEMS.find(([pattern]) => pattern.test(userAgent))?.[1];
  if (browser && system) return `${browser} on ${system}`;
  if (browser || system) return browser ?? system;
  return userAgent ? userAgent.slice(0, MAX_BROWSER_LENGTH) : 'Unknown browser';
}

function timeLabel(date) {
  const text = new Date(date).toLocaleString('en-GB', { timeZone: TIME_ZONE, dateStyle: 'medium', timeStyle: 'short' });
  return `${text} (Malaysia time)`;
}

function details(req, at) {
  return [`When: ${timeLabel(at)}`, `IP address: ${clientIp(req)}`, `Browser: ${browserLabel(req.get?.('user-agent'))}`].join('\n');
}

function buildSignInAlert(admin, req, at = new Date()) {
  return {
    subject: 'New sign-in to the SaveSpoon admin dashboard',
    text: [
      `Hi ${admin.name},`,
      '',
      'Your admin account just signed in to the SaveSpoon admin dashboard.',
      '',
      details(req, at),
      '',
      "If this was you, there's nothing to do. If it wasn't, tell the team at once so they can change your admin password.",
    ].join('\n'),
  };
}

function buildLockAlert(admin, req, lockedUntil, at = new Date()) {
  return {
    subject: 'Your SaveSpoon admin account is locked for 15 minutes',
    text: [
      `Hi ${admin.name},`,
      '',
      `After 5 failed sign-in tries, your admin account is locked until ${timeLabel(lockedUntil)}.`,
      '',
      'Last try:',
      details(req, at),
      '',
      "If these tries weren't yours, someone may be guessing your password. Tell the team, and change your admin password.",
    ].join('\n'),
  };
}

// Sent after the reply, so a slow or failed email never holds up or fails a sign-in.
function sendLater(to, content) {
  if (!emailReady()) return;
  setImmediate(() => {
    emailService.sendAlertEmail(to, content.subject, content.text)
      .catch((err) => console.error('Admin alert email failed:', err.message));
  });
}

function signedIn(admin, req) {
  sendLater(admin.email, buildSignInAlert(admin, req));
}

function locked(admin, req, lockedUntil) {
  sendLater(admin.email, buildLockAlert(admin, req, lockedUntil));
}

module.exports = { signedIn, locked, buildSignInAlert, buildLockAlert, browserLabel, clientIp, emailReady };
