// Seller verification. The status is only a badge: vendors sell the same in every status.
const VERIFICATION_STATUSES = ['waiting', 'verified', 'rejected'];

// Why an admin rejected a stall or took its badge away. "Other" needs a written reason.
const VERIFICATION_REASONS = {
  incomplete_details: 'Stall details incomplete',
  cannot_confirm_stall: "Can't confirm the stall at this address",
  wrong_pin: 'Pickup pin is wrong',
  phone_not_working: "Contact number doesn't work",
  not_campus_vendor: 'Not a campus food vendor',
  other: 'Other',
};
const REASON_CODES = Object.keys(VERIFICATION_REASONS);
const MAX_REASON_NOTE = 200;

// Reasons the vendor can fix by editing their stall details. For the rest ("Not a campus food
// vendor", or a written reason) the app points them to Re-verify if they think it's a mistake.
// Keep in step with the app's verification.dart.
const EDITABLE_REASONS = ['incomplete_details', 'cannot_confirm_stall', 'wrong_pin', 'phone_not_working'];

// Every change to a vendor's status, for the history on the dashboard.
// details_changed (the vendor edited their stall) and reverify_requested (the vendor asked to be
// checked again) are the vendor's own; an admin makes the rest.
const ADMIN_ACTIONS = ['verify', 'reject', 'unverify', 'details_changed', 'reverify_requested'];

// The details the badge vouches for. A details_changed entry lists which of these changed, old
// and new, so the admin can see what to check.
const CHECKED_FIELDS = ['stallName', 'phone', 'address', 'pin'];

module.exports = {
  VERIFICATION_STATUSES, VERIFICATION_REASONS, REASON_CODES, MAX_REASON_NOTE, EDITABLE_REASONS, ADMIN_ACTIONS, CHECKED_FIELDS,
};
