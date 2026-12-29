// Account suspension and listing removal by admins. A reason is required; "Other" needs a note.
// suspension_scheduled: an admin suspended an account that still had active orders. It can finish
// them but not place or list anything new, and becomes suspended once the last one is over.
const USER_STATUSES = ['active', 'suspension_scheduled', 'suspended'];

// Each kind of account has its own reasons; a customer can't be suspended for unsafe food.
const CUSTOMER_REASONS = {
  no_shows: 'Repeated no-shows',
  payment_abuse: 'Payment or order abuse',
  abuse: 'Abusive behaviour',
  fake_account: 'Fake or spam account',
  other: 'Other',
};
const VENDOR_REASONS = {
  unsafe_food: 'Unsafe or spoiled food',
  misleading_listings: 'Misleading listings or prices',
  orders_not_honoured: 'Orders not prepared or honoured',
  abuse: 'Abusive behaviour',
  fake_stall: 'Fake or spam stall',
  other: 'Other',
};
const ACCOUNT_REASON_CODES = [...new Set([...Object.keys(CUSTOMER_REASONS), ...Object.keys(VENDOR_REASONS)])];
const accountReasonsFor = (role) => (role === 'vendor' ? VENDOR_REASONS : CUSTOMER_REASONS);

const LISTING_REASONS = {
  food_safety: 'Food safety concern',
  misleading: 'Misleading title, photo or price',
  not_allowed: 'Not allowed on SaveSpoon',
  inappropriate: 'Inappropriate content',
  duplicate: 'Duplicate listing',
  other: 'Other',
};
const LISTING_REASON_CODES = Object.keys(LISTING_REASONS);
const LISTING_REMOVED = 'LISTING_REMOVED';

// Admin actions on accounts and listings, kept in the same audit log as verification.
const MODERATION_ACTIONS = [
  'suspend', 'unsuspend', 'remove_listing', 'restore_listing', 'schedule_suspension', 'cancel_suspension', 'warn',
];
const TARGET_TYPES = ['vendor', 'user', 'listing'];

const MAX_MODERATION_NOTE = 200;
const SUPPORT_EMAIL = 'support@savespoon.com';
const ACCOUNT_SUSPENDED = 'ACCOUNT_SUSPENDED';

function reasonTextOf(reasons, code, note) {
  return code === 'other' ? note.trim() : reasons[code];
}

function moderationReasonError(reasons, code, note) {
  if (!Object.hasOwn(reasons, code ?? '')) return 'Choose a reason.';
  if (note !== undefined && note !== null && typeof note !== 'string') return 'Write the reason as text.';
  const text = note?.trim() ?? '';
  if (code === 'other' && !text) return 'Write the reason.';
  if (text.length > MAX_MODERATION_NOTE) return `Keep the reason to ${MAX_MODERATION_NOTE} characters.`;
  return null;
}

const withoutFinalStop = (text) => String(text ?? '').trim().replace(/[.!]+$/, '');

function suspendedMessage(user) {
  const reason = withoutFinalStop(user?.suspendedReason);
  const lead = reason ? `This account has been suspended: ${reason}.` : 'This account has been suspended.';
  return `${lead}\n\nIf you think this is a mistake, email ${SUPPORT_EMAIL} to appeal.`;
}

const isSuspended = (user) => user?.status === 'suspended';
const isSuspensionScheduled = (user) => user?.status === 'suspension_scheduled';
const SUSPENSION_SCHEDULED = 'SUSPENSION_SCHEDULED';

// What a customer or vendor whose suspension is scheduled is told when they try to start something new.
function scheduledBody(what) {
  return {
    error: `SaveSpoon is suspending this account once your current orders are completed, so you can't ${what}.`
      + `\n\nIf you think this is a mistake, email ${SUPPORT_EMAIL} to appeal.`,
    code: SUSPENSION_SCHEDULED,
  };
}

function removedBody(listing) {
  const reason = withoutFinalStop(listing?.removedReason);
  const error = reason ? `SaveSpoon removed this listing: ${reason}.` : 'SaveSpoon removed this listing.';
  return { error, code: LISTING_REMOVED };
}

function suspendedBody(user) {
  return { error: suspendedMessage(user), code: ACCOUNT_SUSPENDED };
}

module.exports = {
  USER_STATUSES,
  CUSTOMER_REASONS,
  VENDOR_REASONS,
  ACCOUNT_REASON_CODES,
  accountReasonsFor,
  LISTING_REASONS,
  LISTING_REASON_CODES,
  LISTING_REMOVED,
  removedBody,
  MODERATION_ACTIONS,
  TARGET_TYPES,
  MAX_MODERATION_NOTE,
  SUPPORT_EMAIL,
  ACCOUNT_SUSPENDED,
  reasonTextOf,
  moderationReasonError,
  suspendedMessage,
  suspendedBody,
  isSuspended,
  isSuspensionScheduled,
  SUSPENSION_SCHEDULED,
  scheduledBody,
};
