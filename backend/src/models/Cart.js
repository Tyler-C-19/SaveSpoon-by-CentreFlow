const mongoose = require('mongoose');

// The most a cart holds, counting each item's quantity.
const MAX_CART_ITEMS = 10;
// Carts filled before that limit hold up to 20 different items and can still
// be changed and checked out; only adding stops.
const MAX_STORED_CART_ITEMS = 20;

const cartQuantity = (items) => items.reduce((sum, item) => sum + item.quantity, 0);

const cartItemSchema = new mongoose.Schema(
  {
    listing: { type: mongoose.Schema.Types.ObjectId, ref: 'Listing', required: true },
    quantity: { type: Number, required: true, min: 1 },
    itemName: { type: String, required: true },
    stallName: { type: String, required: true },
    unitPriceWhenAdded: { type: Number, required: true, min: 0 },
  },
  { _id: false }
);

const cartSchema = new mongoose.Schema(
  {
    customer: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true, unique: true },
    items: {
      type: [cartItemSchema],
      default: [],
      validate: [(items) => items.length <= MAX_STORED_CART_ITEMS, 'Too many items in the cart'],
    },
  },
  { timestamps: true }
);

module.exports = mongoose.model('Cart', cartSchema);
module.exports.MAX_CART_ITEMS = MAX_CART_ITEMS;
module.exports.MAX_STORED_CART_ITEMS = MAX_STORED_CART_ITEMS;
module.exports.cartQuantity = cartQuantity;
