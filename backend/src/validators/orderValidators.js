const { CANCEL_REASONS, VENDOR_CANCEL_REASONS } = require('../models/Order');

const REQUEST_ID_PATTERN = /^[A-Za-z0-9-]{8,64}$/;
const MAX_QUANTITY = 999;

const QUANTITY_ERROR = 'Choose a valid quantity.';
const REQUEST_ID_ERROR = 'This request is missing its ID.';

const isQuantity = (value) => Number.isInteger(value) && value >= 1 && value <= MAX_QUANTITY;

const isRequestId = (value) => typeof value === 'string' && REQUEST_ID_PATTERN.test(value);

const CANCEL_REASON_ERROR = 'Choose one of the listed reasons, or none.';
const WHOLE_CHECKOUT_ERROR = 'wholeCheckout must be true or false.';

const isCancelReason = (value) => value == null || CANCEL_REASONS.includes(value);

const isOptionalFlag = (value) => value == null || typeof value === 'boolean';

const VENDOR_CANCEL_REASON_ERROR = 'Choose why you are cancelling this order.';
const ARRIVAL_TIME_ERROR = 'Choose a valid arrival time.';
const ISO_TIME_PATTERN = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,6})?)?(Z|[+-]\d{2}:\d{2})$/;

const isVendorCancelReason = (value) => VENDOR_CANCEL_REASONS.includes(value);

// An ISO time with its zone, or null to clear it.
const isArrivalTime = (value) => value === null
  || (typeof value === 'string' && ISO_TIME_PATTERN.test(value) && !Number.isNaN(Date.parse(value)));

const PAYMENT_METHOD_ERROR = 'Choose Pay at Pickup or Card.';

// Missing means Pay at Pickup, so older app versions keep working.
const isPaymentMethod = (value) => value == null || ['pay_at_pickup', 'card'].includes(value);

module.exports = {
  isPaymentMethod,
  PAYMENT_METHOD_ERROR,
  isQuantity,
  isRequestId,
  isCancelReason,
  isOptionalFlag,
  QUANTITY_ERROR,
  REQUEST_ID_ERROR,
  CANCEL_REASON_ERROR,
  WHOLE_CHECKOUT_ERROR,
  isVendorCancelReason,
  isArrivalTime,
  VENDOR_CANCEL_REASON_ERROR,
  ARRIVAL_TIME_ERROR,
};
