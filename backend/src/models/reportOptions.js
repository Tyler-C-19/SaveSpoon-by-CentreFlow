// What can be reported, and the reasons for each. The app keeps the same codes and labels.
const REPORT_TYPES = ['listing', 'listing_photo', 'vendor', 'user'];

const REASONS = {
  listing: ['not_as_described', 'unsafe_food', 'allergen_halal_wrong', 'price_quantity_wrong', 'other'],
  listing_photo: ['wrong_food', 'offensive', 'other'],
  vendor: ['closed_at_pickup', 'rude_unsafe', 'fake_stall', 'wrong_location', 'other'],
  user: ['did_not_collect', 'rude_abusive', 'fake_orders', 'other'],
};

const REASON_LABELS = {
  not_as_described: 'Not as described',
  unsafe_food: 'Unsafe or spoiled food',
  allergen_halal_wrong: 'Allergen or halal information wrong',
  price_quantity_wrong: 'Price or quantity wrong',
  wrong_food: "Doesn't show this food",
  offensive: 'Offensive or inappropriate',
  closed_at_pickup: 'Stall was closed during pickup time',
  rude_unsafe: 'Rude or unsafe',
  fake_stall: 'Fake stall',
  wrong_location: 'Wrong pickup location',
  did_not_collect: "Didn't collect",
  rude_abusive: 'Rude or abusive',
  fake_orders: 'Fake orders',
  other: 'Other',
};

// Who can report what: customers report food, photos and stalls; vendors report customers.
const REPORTER_ROLE = { listing: 'customer', listing_photo: 'customer', vendor: 'customer', user: 'vendor' };

// How the app names each type in "Listing report sent."
const TYPE_LABELS = { listing: 'Listing', listing_photo: 'Photo', vendor: 'Stall', user: 'Customer' };

const REPORT_STATUSES = ['open', 'resolved', 'dismissed'];
const DETAILS_MAX = 500;
const DAILY_LIMIT = 3;
const DAY_MS = 24 * 60 * 60 * 1000;

module.exports = {
  REPORT_TYPES, REASONS, REASON_LABELS, TYPE_LABELS, REPORTER_ROLE, REPORT_STATUSES, DETAILS_MAX, DAILY_LIMIT, DAY_MS,
};
