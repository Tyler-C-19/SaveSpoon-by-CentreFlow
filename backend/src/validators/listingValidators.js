const { isText } = require('./authValidators');
const {
  CATEGORIES,
  ALLERGENS,
  OTHER_ALLERGEN_PATTERN,
  MAX_OTHER_ALLERGENS,
} = require('../models/listingOptions');
const { dayOf } = require('../services/malaysiaDays');

const isMoney = (value) =>
  Number.isFinite(value) && value > 0 && Math.abs(value * 100 - Math.round(value * 100)) < 1e-6;

const TITLE_MAX = 50;
const DESCRIPTION_MAX = 200;

const titleError = (title) =>
  !isText(title) || title.trim().length < 2 || title.trim().length > TITLE_MAX
    ? `Item name must be 2 to ${TITLE_MAX} characters.`
    : null;

function descriptionError(description) {
  if (description === undefined || description === null) return null;
  return !isText(description) || description.trim().length > DESCRIPTION_MAX
    ? `Description must be ${DESCRIPTION_MAX} characters or fewer.`
    : null;
}

function pickupError(pickupStart, pickupEnd, now) {
  const start = isText(pickupStart) ? new Date(pickupStart) : null;
  const end = isText(pickupEnd) ? new Date(pickupEnd) : null;
  if (!start || !end || Number.isNaN(start.getTime()) || Number.isNaN(end.getTime())) {
    return 'Choose a pickup start and end time.';
  }
  if (end <= start) return 'Pickup must end after it starts.';
  if (end <= now) return 'Pickup must end in the future.';
  const day = dayOf(start);
  if (dayOf(end) !== day) return 'Pickup must start and end on the same day.';
  const today = dayOf(now);
  if (day !== today && day !== today + 1) return 'Pickup must be today or tomorrow.';
  return null;
}

function allergensError(allergens) {
  if (allergens === undefined) return null;
  if (!Array.isArray(allergens) || !allergens.every((item) => ALLERGENS.includes(item))) {
    return 'Choose allergens from the list.';
  }
  return null;
}

function otherAllergensError(otherAllergens) {
  if (otherAllergens === undefined) return null;
  if (
    !Array.isArray(otherAllergens)
    || otherAllergens.length > MAX_OTHER_ALLERGENS
    || !otherAllergens.every((item) => isText(item) && OTHER_ALLERGEN_PATTERN.test(item.trim()))
  ) {
    return 'Other allergens must be up to 5 names of 2 to 40 letters each.';
  }
  return null;
}

// Keep in sync with mobile listing_validators.dart.
function listingError(body = {}, now = new Date()) {
  const { title, description, category, isHalal, originalPrice, discountedPrice, quantityAvailable } = body;
  const invalidTitle = titleError(title);
  if (invalidTitle) return invalidTitle;
  const invalidDescription = descriptionError(description);
  if (invalidDescription) return invalidDescription;
  if (!CATEGORIES.includes(category)) return 'Choose a category.';
  if (typeof isHalal !== 'boolean') return 'Say whether this food is halal.';
  if (!isMoney(originalPrice)) return 'Enter an original price above 0, with up to 2 decimal places.';
  if (!isMoney(discountedPrice)) return 'Enter a discounted price above 0, with up to 2 decimal places.';
  if (discountedPrice >= originalPrice) return 'Discounted price must be less than the original price.';
  if (!Number.isInteger(quantityAvailable) || quantityAvailable < 1 || quantityAvailable > 999) {
    return 'Stock must be a whole number from 1 to 999.';
  }
  return pickupError(body.pickupStart, body.pickupEnd, now)
    || allergensError(body.allergens)
    || otherAllergensError(body.otherAllergens)
    || (body.repeat === undefined || body.repeat === null ? null : repeatError(body.repeat));
}

const MAX_STOCK = 999;
const isStock = (value) => Number.isInteger(value) && value >= 0 && value <= MAX_STOCK;

// Weekdays are Monday 1 to Sunday 7. No days means the listing doesn't repeat.
function repeatError(repeat) {
  if (!repeat || typeof repeat !== 'object' || !Array.isArray(repeat.days)) return 'Choose the days to repeat on.';
  const { days, quantity } = repeat;
  if (!days.every((day) => Number.isInteger(day) && day >= 1 && day <= 7) || new Set(days).size !== days.length) {
    return 'Repeat days must be Monday to Sunday, each once.';
  }
  if (days.length && (!Number.isInteger(quantity) || quantity < 1 || quantity > MAX_STOCK)) {
    return `Stock each day must be a whole number from 1 to ${MAX_STOCK}.`;
  }
  return null;
}

const repeatFrom = (repeat) =>
  repeat?.days?.length ? { days: [...repeat.days].sort((a, b) => a - b), quantity: repeat.quantity } : undefined;

function stockChangeError(body = {}) {
  if (!isStock(body.quantity)) return `Stock must be a whole number from 0 to ${MAX_STOCK}.`;
  if (!Number.isInteger(body.expectedQuantity) || body.expectedQuantity < 0) {
    return 'Reload the listing and try again.';
  }
  return null;
}

// Editing follows the create rules, except stock may be 0.
function listingEditError(body = {}, now = new Date()) {
  const invalid = listingError({ ...body, quantityAvailable: 1 }, now);
  if (invalid) return invalid;
  return stockChangeError({ quantity: body.quantityAvailable, expectedQuantity: body.expectedQuantity });
}

const availabilityError = (body = {}) =>
  typeof body.paused !== 'boolean' ? 'Say whether the listing is turned on or off.' : null;

// Relisting takes new stock and pickup times only, under the same rules as creating.
function relistError(body = {}, now = new Date()) {
  const { quantityAvailable } = body;
  if (!Number.isInteger(quantityAvailable) || quantityAvailable < 1 || quantityAvailable > MAX_STOCK) {
    return `Stock must be a whole number from 1 to ${MAX_STOCK}.`;
  }
  if (body.paused !== undefined && typeof body.paused !== 'boolean') {
    return 'Say whether the listing is turned on or off.';
  }
  return pickupError(body.pickupStart, body.pickupEnd, now);
}

module.exports = {
  listingError,
  listingEditError,
  titleError,
  stockChangeError,
  availabilityError,
  relistError,
  repeatError,
  repeatFrom,
  TITLE_MAX,
};
