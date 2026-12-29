const { CAMPUS_PLACES } = require('../src/services/campusPlaces');
const { point } = require('./sampleAccounts');

// Sample stalls beside well-known campus places, so "near FC"-style searches find food close by.
// Nobody can log in as these accounts. Each pin is a short walk from its place: [east, north] in metres.
const CAMPUS_STALLS = [
  {
    place: 'fc', offset: [60, -40], owner: 'Encik Faizal', email: 'campus.vendor01@savespoon.test', phone: '012-5550201',
    stallName: 'Kafe Komputeran', address: 'Faculty of Computing (N28A), UTM Skudai', acceptsCard: true,
    description: 'Coffee, roti and rice plates for long lab days.',
    items: [
      { title: 'Kopi O Ais', description: 'Iced black coffee, lightly sweetened', category: 'Drinks', originalPrice: 3, discountedPrice: 1.5, quantityAvailable: 10, allergens: [] },
      { title: 'Roti Telur', description: 'Flaky flatbread with egg and dhal', category: 'Snacks', originalPrice: 4, discountedPrice: 2, quantityAvailable: 6, allergens: ['egg', 'gluten'] },
      { title: 'Nasi Goreng Ayam', description: 'Fried rice with chicken and a fried egg', category: 'Rice', originalPrice: 7, discountedPrice: 4, quantityAvailable: 5, allergens: ['egg', 'soy'] },
    ],
  },
  {
    place: 'ktdi', offset: [-50, 50], owner: 'Puan Aminah', email: 'campus.vendor02@savespoon.test', phone: '012-5550202',
    stallName: 'Dapur Tun Ismail', address: 'Kolej Tun Dr Ismail, UTM Skudai', acceptsCard: false,
    description: 'Home-style Kelantan and Johor dishes.',
    items: [
      { title: 'Nasi Kerabu', description: 'Blue rice with fish crackers, herbs and coconut sambal', category: 'Rice', originalPrice: 8, discountedPrice: 4.5, quantityAvailable: 4, allergens: ['fish', 'coconut', 'belacan'] },
      { title: 'Mee Hailam', description: 'Noodles in thick soy gravy with vegetables', category: 'Noodles', originalPrice: 7, discountedPrice: 3.5, quantityAvailable: 5, allergens: ['gluten', 'soy', 'egg'] },
      { title: 'Kuih Bingka Ubi', description: 'Baked tapioca cake', category: 'Desserts', originalPrice: 3, discountedPrice: 1.5, quantityAvailable: 8, allergens: ['coconut', 'egg'] },
    ],
  },
  {
    place: 'arked-meranti', offset: [30, 30], owner: 'Mr Ravi', email: 'campus.vendor03@savespoon.test', phone: '012-5550203',
    stallName: 'Roti Canai Meranti', address: 'Arked Meranti, UTM Skudai', acceptsCard: true,
    description: 'Roti canai and teh tarik all day.',
    items: [
      { title: 'Roti Canai Kosong', description: 'Plain flatbread with dhal and curry', category: 'Snacks', originalPrice: 2.5, discountedPrice: 1.2, quantityAvailable: 12, allergens: ['gluten', 'milk'] },
      { title: 'Milo Ais', description: 'Iced chocolate malt drink', category: 'Drinks', originalPrice: 3.5, discountedPrice: 2, quantityAvailable: 9, allergens: ['milk'] },
      { title: 'Maggi Goreng', description: 'Fried instant noodles with egg and vegetables', category: 'Noodles', originalPrice: 6, discountedPrice: 3, quantityAvailable: 5, allergens: ['gluten', 'egg', 'soy'] },
    ],
  },
  {
    place: 'sub', offset: [-40, -30], owner: 'Encik Hakim', email: 'campus.vendor04@savespoon.test', phone: '012-5550204',
    stallName: 'Kandar Corner', address: 'Student Union Building (SUB), UTM Skudai', acceptsCard: true,
    description: 'Nasi kandar with a choice of curries.',
    items: [
      { title: 'Nasi Kandar Ayam', description: 'Rice with fried chicken and mixed curries', category: 'Rice', originalPrice: 9, discountedPrice: 5, quantityAvailable: 6, allergens: ['milk'] },
      { title: 'Air Limau Ais', description: 'Iced lime juice', category: 'Drinks', originalPrice: 2.5, discountedPrice: 1.2, quantityAvailable: 10, allergens: [] },
    ],
  },
];

const METRES_PER_DEGREE = 111320;

function pinOf({ place, offset: [east, north] }) {
  const [lng, lat] = CAMPUS_PLACES.find((item) => item.id === place).point;
  const lngScale = Math.cos((lat * Math.PI) / 180);
  return point(
    Math.round((lng + east / (METRES_PER_DEGREE * lngScale)) * 1e6) / 1e6,
    Math.round((lat + north / METRES_PER_DEGREE) * 1e6) / 1e6
  );
}

// The account, stall and items for each campus stall, as plain records.
function campusStallRecords() {
  return CAMPUS_STALLS.map((stall) => ({
    user: { name: stall.owner, email: stall.email, role: 'vendor', phone: stall.phone, emailVerified: true },
    stall: {
      stallName: stall.stallName, address: stall.address, phone: stall.phone, description: stall.description,
      location: pinOf(stall), acceptsCard: stall.acceptsCard, verificationStatus: 'verified',
    },
    items: stall.items.map((item) => ({ ...item, isHalal: true })),
  }));
}

// The items of one campus stall, ready for the sample refresh.
const campusListings = (vendor, items) => items.map((item) => ({ ...item, vendor: vendor._id, location: vendor.location }));

module.exports = { CAMPUS_STALLS, campusStallRecords, campusListings, pinOf };
