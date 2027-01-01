const { dayOf, dayStart } = require('../src/services/malaysiaDays');

const HOUR_MS = 60 * 60 * 1000;
const EVERY_DAY = [1, 2, 3, 4, 5, 6, 7];

const daily = (title, description, category, [originalPrice, discountedPrice], quantity, [from, to], allergens = []) => ({
  title, description, category, originalPrice, discountedPrice, quantity, from, to, allergens,
});

// Items each sample stall sells every day, by the stall's login email. Hours are Malaysian.
const DAILY_LISTINGS = {
  'vendor1@savespoon.test': [
    daily('Nasi Lemak Harian', 'Coconut rice with fried egg, cucumber and sambal', 'Rice', [6, 3.5], 8, [10, 21], ['coconut', 'egg', 'belacan']),
    daily('Lauk Campur Bungkus', "The day's leftover dishes with rice, packed to go", 'Rice', [8, 4], 6, [14, 21], ['soy']),
  ],
  'vendor2@savespoon.test': [
    daily('Tuna Melt Toast', 'Toasted bread with tuna, onion and cheese', 'Snacks', [7, 4], 6, [10, 20], ['gluten', 'fish', 'milk']),
    daily('Iced Lemon Tea', 'Black tea with fresh lemon over ice', 'Drinks', [4, 2], 10, [11, 20]),
  ],
  'vendor3@savespoon.test': [
    daily('Roti Bakar Mentega', 'Charcoal-toasted bread with butter and sugar', 'Snacks', [3, 1.5], 10, [9, 18], ['gluten', 'milk']),
    daily('Telur Separuh Masak', 'Two half-boiled eggs with pepper and soy sauce', 'Snacks', [3, 1.8], 8, [9, 14], ['egg', 'soy']),
  ],
  'campus.vendor01@savespoon.test': [
    daily('Sandwich Telur', 'Egg mayo sandwich', 'Snacks', [4, 2], 8, [10, 19], ['gluten', 'egg']),
    daily('Latte Ais', 'Iced coffee with milk', 'Drinks', [6, 3.5], 8, [10, 19], ['milk']),
  ],
  'campus.vendor02@savespoon.test': [
    daily('Nasi Dagang', 'Rice steamed in coconut milk with tuna curry', 'Rice', [8, 4.5], 6, [11, 20], ['coconut', 'fish']),
    daily('Sup Sayur', 'Clear vegetable soup with tofu', 'Other', [4, 2], 8, [11, 20], ['soy']),
  ],
  'campus.vendor03@savespoon.test': [
    daily('Roti Planta', 'Flatbread with margarine, served with dhal', 'Snacks', [3, 1.5], 10, [9, 21], ['gluten', 'milk']),
    daily('Teh O Ais Limau', 'Iced black tea with lime', 'Drinks', [2.5, 1.2], 12, [9, 21]),
  ],
  'campus.vendor04@savespoon.test': [
    daily('Nasi Kandar Telur', 'Rice with a salted egg and mixed curries', 'Rice', [7, 4], 7, [11, 21], ['egg', 'milk']),
    daily('Papadom Pack', 'A pack of 5 crispy papadom', 'Snacks', [2, 1], 10, [11, 21]),
  ],
  'demo.vendor01@savespoon.test': [
    daily('Nasi Kandar Ikan', 'Rice with fried fish and mixed curries', 'Rice', [9, 5.5], 5, [11, 20], ['fish', 'milk']),
    daily('Kuah Campur Rice', 'Rice with cabbage and mixed curries', 'Rice', [5, 3], 8, [11, 20], ['milk']),
  ],
  'demo.vendor02@savespoon.test': [
    daily('Classic Milk Tea', 'Black milk tea with pearls', 'Drinks', [6, 3.5], 8, [12, 21], ['milk']),
    daily('Mango Green Tea', 'Iced green tea with mango', 'Drinks', [6, 3.5], 8, [12, 21]),
  ],
  'demo.vendor03@savespoon.test': [
    daily('Mee Rebus Telur', 'Noodles in thick gravy with a boiled egg', 'Noodles', [6.5, 4], 6, [11, 19], ['gluten', 'egg']),
    daily('Tauhu Sumbat', 'Stuffed fried tofu with peanut sauce', 'Snacks', [4, 2], 8, [11, 19], ['soy', 'peanut']),
  ],
  'demo.vendor04@savespoon.test': [
    daily('Bihun Goreng', 'Fried rice noodles with vegetables', 'Noodles', [5, 3], 7, [10, 19], ['soy']),
    daily('Nasi Putih Ayam Kicap', 'Rice with chicken in sweet soy sauce', 'Rice', [7, 4], 6, [11, 19], ['soy']),
  ],
  'demo.vendor05@savespoon.test': [
    daily('Tempeh Penyet', 'Smashed fried tempeh with rice and sambal', 'Rice', [7, 4], 6, [12, 21], ['soy', 'belacan']),
    daily('Ulam and Sambal Set', 'Fresh herbs and vegetables with sambal', 'Other', [4, 2], 7, [12, 21], ['belacan']),
  ],
  'demo.vendor06@savespoon.test': [
    daily('Butter Kaya Bun', 'Soft bun with kaya and butter', 'Snacks', [3.5, 2], 9, [9, 18], ['gluten', 'milk', 'egg', 'coconut']),
    daily('Kopi Susu', 'Hot coffee with condensed milk', 'Drinks', [3, 1.8], 10, [9, 18], ['milk']),
  ],
  'demo.vendor07@savespoon.test': [
    daily('Spaghetti Bolognese', 'Pasta in minced beef and tomato sauce', 'Noodles', [10, 6], 5, [12, 21], ['gluten']),
    daily('Mushroom Soup', 'Creamy mushroom soup with toast', 'Other', [6, 3.5], 6, [12, 21], ['milk', 'gluten']),
  ],
  'demo.vendor08@savespoon.test': [
    daily('Yong Tau Foo Soup Bowl', 'Stuffed tofu and vegetables in clear soup', 'Other', [8, 5], 6, [11, 20], ['soy', 'fish']),
    daily('Dry Mee Hoon', 'Rice noodles with sweet sauce and sesame', 'Noodles', [5, 3], 7, [11, 20], ['soy', 'sesame']),
  ],
  'demo.vendor09@savespoon.test': [
    daily('Mee Tarik Kering', 'Dry hand-pulled noodles with minced beef', 'Noodles', [10, 6], 5, [11, 20], ['gluten', 'soy']),
    daily('Beef Dumplings (5 pcs)', 'Boiled dumplings with chilli oil', 'Snacks', [7, 4], 6, [11, 20], ['gluten', 'soy']),
  ],
  'demo.vendor10@savespoon.test': [
    daily('Onde-Onde (6 pcs)', 'Pandan balls with palm sugar and coconut', 'Desserts', [4, 2.2], 8, [10, 18], ['coconut']),
    daily('Karipap (4 pcs)', 'Potato curry puffs', 'Snacks', [4, 2.4], 8, [10, 18], ['gluten']),
  ],
  'demo.vendor11@savespoon.test': [
    daily('Ayam Burger Bakar', 'Grilled chicken burger with black pepper sauce', 'Snacks', [7, 4.5], 6, [14, 21], ['gluten', 'egg']),
    daily('Cheesy Wedges', 'Potato wedges with cheese sauce', 'Snacks', [6, 3.5], 7, [14, 21], ['milk']),
  ],
  'demo.vendor12@savespoon.test': [
    daily('Sate Daging (10 sticks)', 'Beef satay with peanut sauce', 'Other', [13, 8], 5, [14, 21], ['peanut']),
    daily('Nasi Impit', 'Pressed rice cubes with peanut sauce', 'Rice', [3, 1.8], 9, [14, 21], ['peanut']),
  ],
  'demo.vendor13@savespoon.test': [
    daily('Chapati Dhal', 'Two chapati with dhal', 'Other', [5, 3], 8, [10, 20], ['gluten']),
    daily('Mango Lassi', 'Yoghurt drink with mango', 'Drinks', [5, 3], 7, [10, 20], ['milk']),
  ],
  'demo.vendor14@savespoon.test': [
    daily('Nasi Ayam Panggang', 'Roast chicken with fragrant rice', 'Rice', [8.5, 5], 6, [11, 19], ['soy']),
    daily('Barley Ais', 'Iced barley drink', 'Drinks', [2.5, 1.2], 10, [11, 19], ['gluten']),
  ],
  'demo.vendor15@savespoon.test': [
    daily('Lontong Johor', 'Rice cubes in coconut vegetable gravy', 'Rice', [7, 4], 6, [10, 18], ['coconut', 'egg']),
    daily('Otak-Otak (5 pcs)', 'Grilled spiced fish paste', 'Snacks', [5, 3], 8, [10, 18], ['fish', 'coconut']),
  ],
  'demo.vendor16@savespoon.test': [
    daily('Roti John Ayam', 'Toasted bread with minced chicken and egg', 'Snacks', [7.5, 4.5], 6, [12, 21], ['gluten', 'egg']),
    daily('Sirap Selasih', 'Rose syrup with basil seeds', 'Drinks', [2.5, 1.2], 10, [12, 21]),
  ],
};

// The daily items the stalls in `stalls` ({ email, vendor }) don't have yet, matched by title.
function missingDailyListings(stalls, existing, now = new Date()) {
  const has = new Set(existing.map((listing) => `${listing.vendor}:${listing.title}`));
  const today = dayStart(dayOf(now)).getTime();
  return stalls.flatMap(({ email, vendor }) => (DAILY_LISTINGS[email] ?? [])
    .filter(({ title }) => !has.has(`${vendor._id}:${title}`))
    .map(({ quantity, from, to, ...fields }) => ({
      ...fields,
      vendor: vendor._id,
      location: vendor.location,
      isHalal: true,
      quantityAvailable: quantity,
      pickupStart: new Date(today + from * HOUR_MS),
      pickupEnd: new Date(today + to * HOUR_MS),
      repeat: { days: EVERY_DAY, quantity },
    })));
}

module.exports = { DAILY_LISTINGS, missingDailyListings };
