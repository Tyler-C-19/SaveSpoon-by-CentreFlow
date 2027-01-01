const Listing = require('../models/Listing');
const Vendor = require('../models/Vendor');
const User = require('../models/User');
const { findLiveListing, unavailableProblem, GONE, LISTING_GONE } = require('../services/orderService');
const geminiService = require('../services/geminiService');
const { descriptionError } = require('../validators/vendorValidators');
const mongoose = require('mongoose');
const {
  listingError,
  listingEditError,
  titleError,
  stockChangeError,
  availabilityError,
  relistError,
  repeatError,
  repeatFrom,
} = require('../validators/listingValidators');
const SalesRecord = require('../models/SalesRecord');
const Favourite = require('../models/Favourite');
const { parseFilters, filterMatch, withDistance } = require('../validators/searchFilters');
const { otherWordsFor } = require('../services/foodWords');
const { createSmartSearch } = require('../services/smartSearchService');
const { createUsageLimiter } = require('../services/usageLimiter');
const { normaliseAllergens, LOW_STOCK_LIMIT } = require('../models/listingOptions');
const { NO_PROFILE } = require('./vendorController');
const { countActiveOrders, countUnpaidOrders } = require('../services/accountService');
const notifications = require('../services/notificationService');
const listingPhotos = require('../services/listingPhotoService');
const stallPhotos = require('../services/stallPhotoService');
const { groupByStall } = require('../services/stallMapService');
const sales = require('../services/salesInsightsService');
const repeats = require('../services/listingRepeatService');
const { stallRating } = require('../services/ratingService');
const { onSaleFilter } = require('../services/onSale');
const { removedBody, isSuspensionScheduled, scheduledBody } = require('../models/moderationOptions');
const { scoreStages, fitsPrefsMatch } = require('../services/foodScore');
const recommendations = require('../services/recommendationService');

const suggestionLimiter = createUsageLimiter({ limit: 10, windowMs: 60 * 60 * 1000 });
const smartSearch = createSmartSearch();

const PAGE_SIZE = 20;
const RUNNING_OUT_SIZE = 6;
const OTHER_STALLS_SIZE = 6;
const OTHER_LISTINGS_SIZE = 4;
// Everything a stall has on sale; far more than one stall lists at once.
const STALL_LISTING_LIMIT = 100;
const BEST_SELLERS_SIZE = 3;
const FAVOURITES_STRIP_SIZE = 6;
const TOP_RESULTS = 3;
const SEARCH_MAX_LENGTH = 50;
const SENTENCE_MAX_LENGTH = 100;
const STALLS_ROW_SIZE = 3;
const FOR_YOU_SIZE = 6;
const SAVED_TODAY_SIZE = 6;
// Fewer than this and the saved-today strip is left out.
const SAVED_TODAY_MIN = 3;
const PAGE_PATTERN = /^[1-9]\d{0,4}$/;
// More than any campus has on sale at once.
const MAP_LISTING_LIMIT = 500;

// Points per search word, by where it is found.
const SEARCH_POINTS = { titleWordStart: 10, titleInside: 6, stall: 4, address: 4, category: 3, description: 1, titleStartsWithSearch: 20 };
// Shorter words, such as a single letter, don't count as naming a stall.
const STALL_WORD_MIN = 3;

const availableMatch = (now, stock = { $gt: 0 }) => ({
  $match: onSaleFilter(now, stock),
});

const withStall = [
  { $lookup: { from: Vendor.collection.name, localField: 'vendor', foreignField: '_id', as: 'vendorProfile' } },
  { $unwind: '$vendorProfile' },
];

const publicFields = {
  $project: {
    title: 1,
    description: 1,
    category: 1,
    isHalal: 1,
    originalPrice: 1,
    discountedPrice: 1,
    quantityAvailable: 1,
    soldCount: 1,
    pickupStart: 1,
    pickupEnd: 1,
    allergens: 1,
    otherAllergens: 1,
    imageUrl: 1,
    imageThumbUrl: 1,
    status: 1,
    createdAt: 1,
    stallName: '$vendorProfile.stallName',
    // For the card icon on food cards.
    acceptsCard: { $eq: ['$vendorProfile.acceptsCard', true] },
    location: '$location.coordinates',
  },
};

// Relisted items count as newest from when they went back on sale.
const withListedAt = { $addFields: { _listedAt: { $ifNull: ['$listedAt', '$createdAt'] } } };
const NEWEST_FIRST = { _listedAt: -1, _id: -1 };

// Share of the original price saved; 0 when there is no original price.
const withSaving = {
  $addFields: {
    _saving: {
      $cond: [
        { $gt: ['$originalPrice', 0] },
        { $divide: [{ $subtract: ['$originalPrice', '$discountedPrice'] }, '$originalPrice'] },
        0,
      ],
    },
  },
};

const SORT_ORDERS = {
  best: { _score: -1, _foodScore: -1, ...NEWEST_FIRST },
  recommended: { _foodScore: -1, ...NEWEST_FIRST },
  newest: NEWEST_FIRST,
  price_asc: { discountedPrice: 1, ...NEWEST_FIRST },
  price_desc: { discountedPrice: -1, ...NEWEST_FIRST },
  ending: { pickupEnd: 1, ...NEWEST_FIRST },
  sold: { soldCount: -1, ...NEWEST_FIRST },
  saving: { _saving: -1, ...NEWEST_FIRST },
  nearest: { _distance: 1, ...NEWEST_FIRST },
};

function availablePipeline({ now, stock, sort, skip = 0, limit }) {
  return [
    availableMatch(now, stock),
    withListedAt,
    { $sort: sort },
    ...withStall,
    { $skip: skip },
    { $limit: limit },
    publicFields,
  ];
}

const escapeRegex = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

// A vendor can't have two listings with the same name; case and spacing don't count.
const SAME_NAME = 'SAME_NAME';
const sameNamePattern = (title) =>
  new RegExp(`^\\s*${title.trim().split(/\s+/).map(escapeRegex).join('\\s+')}\\s*$`, 'i');

function searchWords(raw) {
  const text = raw.trim().replace(/\s+/g, ' ');
  const words = [...new Set(text.toLowerCase().split(' '))];
  return { text, words };
}

const NOT_WORD = '[^a-z0-9]';
const matches = (field, regex) => ({ $regexMatch: { input: { $ifNull: [field, ''] }, regex, options: 'i' } });
const pointsIf = (condition, points) => ({ $cond: [condition, points, 0] });

function wordScore(word) {
  const safe = escapeRegex(word);
  const others = otherWordsFor(word).map(escapeRegex);
  // The same food in the other language, as a whole word; it scores like a match inside a word.
  const other = others.length ? `|(^|${NOT_WORD})(${others.join('|')})($|${NOT_WORD})` : '';
  return {
    $add: [
      {
        $cond: [
          matches('$title', `(^|${NOT_WORD})${safe}`),
          SEARCH_POINTS.titleWordStart,
          pointsIf(matches('$title', `${safe}${other}`), SEARCH_POINTS.titleInside),
        ],
      },
      pointsIf(matches('$vendorProfile.stallName', safe), SEARCH_POINTS.stall),
      pointsIf(matches('$vendorProfile.address', safe), SEARCH_POINTS.address),
      pointsIf(matches('$category', `${safe}${other}`), SEARCH_POINTS.category),
      pointsIf(matches('$description', `(^|${NOT_WORD})${safe}($|${NOT_WORD})${other}`), SEARCH_POINTS.description),
    ],
  };
}

function searchStages(now, { text, words }, extraMatch = {}) {
  const wordFields = Object.fromEntries(words.map((word, index) => [`_word${index}`, wordScore(word)]));
  const wordKeys = words.map((_, index) => `$_word${index}`);
  return [
    { $match: { ...availableMatch(now).$match, ...extraMatch } },
    ...withStall,
    { $addFields: wordFields },
    { $match: { $expr: { $and: wordKeys.map((key) => ({ $gt: [key, 0] })) } } },
    {
      $addFields: {
        _score: {
          $add: [
            ...wordKeys,
            pointsIf(matches('$title', `^${escapeRegex(text)}`), SEARCH_POINTS.titleStartsWithSearch),
          ],
        },
      },
    },
  ];
}

const searchFields = { $project: { ...publicFields.$project, pickupAddress: '$vendorProfile.address' } };

function namesStall(listings, words) {
  const stallWords = words.filter((word) => word.length >= STALL_WORD_MIN);
  return listings.some((item) => stallWords.some((word) => item.stallName?.toLowerCase().includes(word)));
}

async function otherStalls(now, search, firstPage) {
  if (!namesStall(firstPage.slice(0, TOP_RESULTS), search.words)) return [];
  const categories = [...new Set(firstPage.slice(0, TOP_RESULTS).map((item) => item.category).filter(Boolean))];
  if (categories.length === 0) return [];

  const [found] = await Listing.aggregate([
    ...searchStages(now, search),
    { $group: { _id: null, vendors: { $addToSet: '$vendor' } } },
  ]);
  return Listing.aggregate([
    { $match: { ...availableMatch(now).$match, category: { $in: categories }, vendor: { $nin: found?.vendors ?? [] } } },
    { $sort: { quantityAvailable: 1, pickupEnd: 1, _id: 1 } },
    ...withStall,
    { $limit: OTHER_STALLS_SIZE },
    searchFields,
  ]);
}

// Works out each listing's distance when it is sorted or limited by it, and drops food too far away.
function distanceStages(filters, sorted = false) {
  if (!sorted && filters.within === null) return [];
  return [
    withDistance(filters.near),
    ...(filters.within === null ? [] : [{ $match: { _distance: { $lte: filters.within } } }]),
  ];
}

// The filters' listing conditions, plus those that need the customer's favourites or the stalls' settings.
async function searchMatch(filters, user, now) {
  const match = filterMatch(filters, now);
  if (filters.favourites) {
    match._id = { $in: await Favourite.distinct('listing', { customer: user._id }) };
  }
  if (filters.takesCard) {
    match.vendor = { $in: await Vendor.distinct('_id', { acceptsCard: true }) };
  }
  return match;
}

// Up to 3 stalls with food on sale whose name has a search word, most words matched first.
async function namedStalls(now, words, match) {
  const stallWords = words.filter((word) => word.length >= STALL_WORD_MIN);
  if (!stallWords.length) return [];
  const found = await Listing.aggregate([
    { $match: { ...availableMatch(now).$match, ...match } },
    ...withStall,
    {
      $addFields: {
        _nameWords: { $add: stallWords.map((word) => pointsIf(matches('$vendorProfile.stallName', escapeRegex(word)), 1)) },
      },
    },
    { $match: { _nameWords: { $gt: 0 } } },
    withListedAt,
    { $sort: NEWEST_FIRST },
    {
      $project: {
        ...searchFields.$project,
        _nameWords: 1,
        _stall: '$vendor',
        _verified: { $eq: ['$vendorProfile.verificationStatus', 'verified'] },
        _stallPhoto: { $arrayElemAt: ['$vendorProfile.photos.thumbUrl', 0] },
      },
    },
    {
      $group: {
        _id: '$_stall',
        nameWords: { $max: '$_nameWords' },
        itemsOnSale: { $sum: 1 },
        listing: { $first: '$$ROOT' },
      },
    },
    { $sort: { nameWords: -1, 'listing.stallName': 1, _id: 1 } },
    { $limit: STALLS_ROW_SIZE },
  ]);
  return found.map(({ itemsOnSale, listing }) => {
    const { _nameWords, _stall, _verified, _stallPhoto, ...item } = listing;
    return {
      stallName: item.stallName,
      verified: _verified === true,
      photoUrl: _stallPhoto ?? item.imageThumbUrl ?? null,
      itemsOnSale,
      listing: item,
    };
  });
}

const cleanLength = (q) => (typeof q === 'string' ? q.trim().replace(/\s+/g, ' ').length : 0);

async function runSearch(user, query) {
  const { q, page = '1' } = query;
  if (typeof page !== 'string' || !PAGE_PATTERN.test(page)) {
    return { status: 400, body: { error: 'Page must be a whole number.' } };
  }
  const filters = parseFilters(query);
  if (filters.error) return { status: 400, body: { error: filters.error } };

  // The keyword is optional once a filter or sort is chosen.
  const hasKeyword = q !== undefined;
  if (hasKeyword || (!filters.filtered && !filters.sort)) {
    const length = cleanLength(q);
    if (length < 1 || length > SEARCH_MAX_LENGTH) {
      return { status: 400, body: { error: `Enter 1 to ${SEARCH_MAX_LENGTH} characters to search.` } };
    }
  }
  if (filters.sort === 'best' && !hasKeyword) {
    return { status: 400, body: { error: 'Best Match needs a keyword.' } };
  }

  await repeats.relistAllDue();
  const now = new Date();
  const match = await searchMatch(filters, user, now);
  const sort = filters.sort ?? (hasKeyword ? 'best' : 'recommended');
  const words = hasKeyword ? searchWords(q) : null;
  // Best Match breaks ties by the score's food-saving points; Recommended also uses the customer's own.
  const scored = sort === 'best' || sort === 'recommended';
  const context = sort === 'recommended' ? await recommendations.scoreContext(user, { now }) : null;
  const found = await Listing.aggregate([
    ...(words ? searchStages(now, words, match) : [{ $match: { ...availableMatch(now).$match, ...match } }, ...withStall]),
    withListedAt,
    ...(sort === 'saving' ? [withSaving] : []),
    ...distanceStages(filters, sort === 'nearest' || (scored && filters.near !== null)),
    ...(scored ? scoreStages({ now, near: filters.near, context }) : []),
    { $sort: SORT_ORDERS[sort] },
    { $skip: (Number(page) - 1) * PAGE_SIZE },
    { $limit: PAGE_SIZE + 1 },
    searchFields,
  ]);
  const listings = found.slice(0, PAGE_SIZE);
  const body = { listings, hasMore: found.length > PAGE_SIZE };
  if (page === '1') {
    const plain = words && !filters.filtered && sort === 'best';
    body.otherStalls = plain ? await otherStalls(now, words, listings) : [];
    body.stalls = words && listings.length ? await namedStalls(now, words.words, match) : [];
  }
  return { status: 200, body };
}

async function search(req, res) {
  const { status, body } = await runSearch(req.user, req.query);
  return res.status(status).json(body);
}

// Turns a sentence into Search filters, then runs the first page of that search unless results=0.
async function searchSentence(req, res) {
  const { q, lat, lng } = req.query;
  const length = cleanLength(q);
  if (length < 1 || length > SENTENCE_MAX_LENGTH) {
    return res.status(400).json({ error: `Enter 1 to ${SENTENCE_MAX_LENGTH} characters to search.` });
  }
  const location = parseFilters({ lat, lng });
  if (location.error) return res.status(400).json({ error: location.error });

  const text = q.trim().replace(/\s+/g, ' ');
  const { query, understood } = await smartSearch.understand(text, { userId: req.user.id, here: location.near });
  if (req.query.results === '0') return res.json({ understood });
  const { status, body } = await runSearch(req.user, query);
  if (status !== 200) return res.status(status).json(body);
  return res.json({ understood, ...body });
}

// Stalls with food on sale now, one per map marker. Takes the same keyword and filters as search.
async function getMap(req, res) {
  const { q } = req.query;
  const filters = parseFilters(req.query);
  if (filters.error) return res.status(400).json({ error: filters.error });
  const hasKeyword = q !== undefined;
  if (hasKeyword) {
    const length = typeof q === 'string' ? q.trim().replace(/\s+/g, ' ').length : 0;
    if (length < 1 || length > SEARCH_MAX_LENGTH) {
      return res.status(400).json({ error: `Enter 1 to ${SEARCH_MAX_LENGTH} characters to search.` });
    }
  }

  await repeats.relistAllDue();
  const now = new Date();
  const match = await searchMatch(filters, req.user, now);
  const words = hasKeyword ? searchWords(q) : null;
  const found = await Listing.aggregate([
    ...(words ? searchStages(now, words, match) : [{ $match: { ...availableMatch(now).$match, ...match } }, ...withStall]),
    ...distanceStages(filters),
    withListedAt,
    { $sort: NEWEST_FIRST },
    { $limit: MAP_LISTING_LIMIT },
    { $project: { ...searchFields.$project, _stall: '$vendor' } },
  ]);
  return res.json({ stalls: groupByStall(found) });
}

// The customer's Favourites that are on sale now, most recently added first.
async function getFavourites(req, res) {
  const saved = await Favourite.find({ customer: req.user._id }).sort({ createdAt: -1, _id: -1 }).select('listing');
  const ids = saved.map((item) => item.listing);
  if (!ids.length) return res.json({ listings: [], hasMore: false });
  await repeats.relistAllDue();

  const found = await Listing.aggregate([
    { $match: { ...availableMatch(new Date()).$match, _id: { $in: ids } } },
    ...withStall,
    publicFields,
  ]);
  const position = new Map(ids.map((id, index) => [String(id), index]));
  found.sort((a, b) => position.get(String(a._id)) - position.get(String(b._id)));
  return res.json({
    listings: found.slice(0, FAVOURITES_STRIP_SIZE),
    hasMore: found.length > FAVOURITES_STRIP_SIZE,
  });
}

async function getAvailable(req, res) {
  const { page = '1' } = req.query;
  if (typeof page !== 'string' || !PAGE_PATTERN.test(page)) {
    return res.status(400).json({ error: 'Page must be a whole number.' });
  }

  await repeats.relistAllDue();
  const found = await Listing.aggregate(
    availablePipeline({
      now: new Date(),
      sort: NEWEST_FIRST,
      skip: (Number(page) - 1) * PAGE_SIZE,
      limit: PAGE_SIZE + 1,
    })
  );
  return res.json({ listings: found.slice(0, PAGE_SIZE), hasMore: found.length > PAGE_SIZE });
}

const runningOutPipeline = (now) => availablePipeline({
  now,
  stock: { $gt: 0, $lte: LOW_STOCK_LIMIT },
  sort: { quantityAvailable: 1, pickupEnd: 1, _id: 1 },
  limit: RUNNING_OUT_SIZE,
});

async function getRunningOut(req, res) {
  await repeats.relistAllDue();
  const listings = await Listing.aggregate(runningOutPipeline(new Date()));
  return res.json({ listings });
}

const recommendedFields = { $project: { ...searchFields.$project, _savedToday: 1 } };

// For You: the food that scores highest for this customer, leaving out food that goes against their
// preferences and food already in Running Out Soon. Saved today: food still on sale that saved the most
// meals today.
async function getRecommendations(req, res) {
  await repeats.relistAllDue();
  const location = parseFilters({ lat: req.query.lat, lng: req.query.lng });
  if (location.error) return res.status(400).json({ error: location.error });
  const near = location.near;
  const now = new Date();

  const [context, runningOut, saved] = await Promise.all([
    recommendations.scoreContext(req.user, { now, refreshTaste: true }),
    Listing.aggregate(runningOutPipeline(now)),
    recommendations.savedToday(now),
  ]);
  const scored = (extraMatch) => [
    { $match: { ...availableMatch(now).$match, ...extraMatch } },
    ...withStall,
    withListedAt,
    ...(near ? [withDistance(near)] : []),
    ...scoreStages({ now, near, context }),
  ];

  const [forYou, mostSaved] = await Promise.all([
    Listing.aggregate([
      ...scored({ ...fitsPrefsMatch(context.prefs), _id: { $nin: runningOut.map((item) => item._id) } }),
      { $sort: { _foodScore: -1, ...NEWEST_FIRST } },
      { $limit: FOR_YOU_SIZE },
      recommendedFields,
    ]),
    saved.ids.length >= SAVED_TODAY_MIN
      ? Listing.aggregate([
        ...scored({ _id: { $in: saved.ids } }),
        { $addFields: { _savedToday: { $arrayElemAt: [saved.counts, { $indexOfArray: [saved.ids, '$_id'] }] } } },
        { $sort: { _savedToday: -1, _foodScore: -1, ...NEWEST_FIRST } },
        { $limit: SAVED_TODAY_SIZE },
        recommendedFields,
      ])
      : [],
  ]);

  return res.json({
    forYou: forYou.map(({ _savedToday, ...listing }) => listing),
    savedMostToday: mostSaved.length >= SAVED_TODAY_MIN
      ? mostSaved.map(({ _savedToday, ...listing }) => ({ ...listing, savedToday: _savedToday }))
      : [],
  });
}

async function getDetails(req, res) {
  await repeats.relistAllDue();
  const { listing, vendor } = await findLiveListing(req.params.id);
  if (!listing || unavailableProblem(listing)?.code === LISTING_GONE) {
    const { status, ...problem } = GONE;
    return res.status(status).json(problem);
  }

  const {
    vendor: vendorId, location, imageId, imageOriginalUrl, imageWidth, imageHeight, imageCrop, repeat, ...details
  } = listing.toObject();
  return res.json({
    listing: {
      ...details,
      stallName: vendor.stallName,
      pickupAddress: vendor.address,
      pickupLocation: vendor.location?.coordinates,
      pickupPlaceId: vendor.placeId,
      vendorPhone: vendor.phone,
      acceptsCard: vendor.acceptsCard === true,
    },
  });
}

async function getVendorInfo(req, res) {
  await repeats.relistAllDue();
  const { listing, vendor } = await findLiveListing(req.params.id);
  if (!listing || unavailableProblem(listing)?.code === LISTING_GONE) {
    const { status, ...problem } = GONE;
    return res.status(status).json(problem);
  }

  // From the map there is no current item, so the stall's items include this one.
  const { all } = req.query;
  if (all !== undefined && all !== '1') return res.status(400).json({ error: 'All must be 1.' });
  const others = all === '1' ? {} : { _id: { $ne: listing._id } };

  const [owner, otherListings] = await Promise.all([
    User.findById(vendor.user, 'photoUrl'),
    Listing.aggregate([
      availableMatch(new Date()),
      { $match: { vendor: vendor._id, ...others } },
      withListedAt,
      { $sort: { soldCount: -1, ...NEWEST_FIRST } },
      { $limit: OTHER_LISTINGS_SIZE },
      ...withStall,
      publicFields,
    ]),
  ]);
  return res.json({ vendor: publicStall(vendor, owner), otherListings });
}

// What customers see about a stall: never a user ID, vendor ID, email or name. Of verification
// only whether the stall is verified, for the badge: no status, reason, admin or dates.
const publicStall = (vendor, owner) => ({
  stallName: vendor.stallName,
  verified: vendor.verificationStatus === 'verified',
  description: vendor.description,
  address: vendor.address,
  phone: vendor.phone,
  photoUrl: owner?.photoUrl,
  location: vendor.location?.coordinates,
  placeId: vendor.placeId,
  photos: stallPhotos.publicPhotos(vendor),
  ...stallRating(vendor),
});

// The items on sale that sold most in the last 30 days (sales records plus each listing's
// current round, by item name). Ties keep the newest-first order; unsold items are left out.
const bestSellersOf = (listings, soldByItem) => listings
  .map((item) => ({ item, sold: soldByItem.get(sales.itemKey(item.title)) ?? 0 }))
  .filter(({ sold }) => sold > 0)
  .sort((a, b) => b.sold - a.sold)
  .slice(0, BEST_SELLERS_SIZE)
  .map(({ item }) => item);

// The stall page: the stall of the given listing, its photos and everything it has on sale.
async function getStall(req, res) {
  await repeats.relistAllDue();
  const { listing, vendor } = await findLiveListing(req.params.id);
  if (!listing || unavailableProblem(listing)?.code === LISTING_GONE) {
    const { status, ...problem } = GONE;
    return res.status(status).json(problem);
  }

  const [owner, listings, soldByItem] = await Promise.all([
    User.findById(vendor.user, 'photoUrl'),
    Listing.aggregate([
      availableMatch(new Date()),
      { $match: { vendor: vendor._id } },
      withListedAt,
      { $sort: NEWEST_FIRST },
      { $limit: STALL_LISTING_LIMIT },
      ...withStall,
      publicFields,
    ]),
    sales.soldLast30Days(vendor._id),
  ]);
  return res.json({ vendor: publicStall(vendor, owner), bestSellers: bestSellersOf(listings, soldByItem), listings });
}

async function createListing(req, res) {
  if (isSuspensionScheduled(req.user)) return res.status(403).json(scheduledBody('add listings'));
  const invalid = listingError(req.body);
  if (invalid) return res.status(400).json({ error: invalid });

  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) return res.status(404).json(NO_PROFILE);

  const { title, description, category, isHalal, originalPrice, discountedPrice } = req.body;
  const sameName = await Listing.exists({ vendor: vendor._id, title: sameNamePattern(title) });
  if (sameName) {
    return res.status(409).json({
      code: SAME_NAME,
      listingId: String(sameName._id),
      error: `You already have a listing called ${title.trim()}.`,
    });
  }
  const listing = await Listing.create({
    vendor: vendor._id,
    title: title.trim(),
    description: description?.trim(),
    category,
    isHalal,
    originalPrice,
    discountedPrice,
    quantityAvailable: req.body.quantityAvailable,
    pickupStart: new Date(req.body.pickupStart),
    pickupEnd: new Date(req.body.pickupEnd),
    ...normaliseAllergens(req.body.allergens, req.body.otherAllergens),
    repeat: repeatFrom(req.body.repeat),
    location: { type: 'Point', coordinates: vendor.location.coordinates },
  });
  return res.status(201).json({ listing });
}

async function getMine(req, res) {
  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) return res.status(404).json(NO_PROFILE);

  await repeats.relistDue({ vendor: vendor._id });
  const listings = await Listing.find({ vendor: vendor._id }).sort({ createdAt: -1 });
  const listedTime = (item) => new Date(item.listedAt ?? item.createdAt ?? 0).getTime();
  listings.sort((a, b) => listedTime(b) - listedTime(a));
  return res.json({ listings });
}

const LISTING_NOT_FOUND = { code: 'LISTING_NOT_FOUND', error: 'Listing not found.' };
const PICKUP_OVER = { code: 'PICKUP_ENDED', error: 'Pickup has ended.' };
const EDITABLE_STATUSES = ['active', 'paused'];
// Why a listing can't be changed: an admin removed it, or its pickup is over.
const closedBody = (listing) => (listing?.status === 'removed' ? removedBody(listing) : PICKUP_OVER);

// The vendor and their own listing, or null (after replying) when either is missing.
async function findOwnListing(req, res) {
  const vendor = await Vendor.findOne({ user: req.user._id });
  if (!vendor) {
    res.status(404).json(NO_PROFILE);
    return null;
  }
  const listing = mongoose.isValidObjectId(req.params.id)
    ? await Listing.findOne({ _id: req.params.id, vendor: vendor._id })
    : null;
  if (!listing) {
    res.status(404).json(LISTING_NOT_FOUND);
    return null;
  }
  return { listing, vendor };
}

// Items sold in earlier rounds of this listing.
async function pastSoldFor(listingId) {
  const [total] = await SalesRecord.aggregate([
    { $match: { listing: listingId } },
    { $group: { _id: null, sold: { $sum: '$sold' } } },
  ]);
  return total?.sold ?? 0;
}

async function getMineOne(req, res) {
  let found = await findOwnListing(req, res);
  if (!found) return undefined;
  if (await repeats.relistDue({ _id: found.listing._id })) {
    found = { ...found, listing: (await Listing.findById(found.listing._id)) ?? found.listing };
  }
  const [pastSold, activeOrderCount, unpaidOrderCount] = await Promise.all([
    pastSoldFor(found.listing._id),
    countActiveOrders({ listing: found.listing._id }),
    countUnpaidOrders({ listing: found.listing._id }),
  ]);
  return res.json({ listing: found.listing, pastSold, activeOrderCount, unpaidOrderCount });
}

function stockChanged(expected, current) {
  const ordered = expected - current;
  const error = ordered > 0
    ? `${ordered} ${ordered === 1 ? 'item was' : 'items were'} ordered while you were editing. `
      + `Current available stock is now ${current}.`
    : `Current available stock changed to ${current} while you were editing.`;
  return { code: 'STOCK_CHANGED', current, error };
}

async function updateStock(req, res) {
  const invalid = stockChangeError(req.body);
  if (invalid) return res.status(400).json({ error: invalid });

  const { listing, vendor } = (await findOwnListing(req, res)) ?? {};
  if (!listing) return undefined;

  const { quantity, expectedQuantity } = req.body;
  const now = new Date();
  // Set only if no order changed the stock since the vendor loaded it.
  const updated = await Listing.findOneAndUpdate(
    {
      _id: listing._id,
      status: { $in: EDITABLE_STATUSES },
      pickupEnd: { $gt: now },
      quantityAvailable: expectedQuantity,
    },
    { $set: { quantityAvailable: quantity } },
    { returnDocument: 'after' }
  );
  if (updated) {
    if (listing.quantityAvailable <= 0) {
      notifications.inBackground(() => notifications.favouriteBack(updated, vendor, 'back_in_stock'));
    }
    return res.json({ listing: updated });
  }

  const current = await Listing.findById(listing._id);
  if (!current) return res.status(404).json(LISTING_NOT_FOUND);
  if (current.pickupEnd <= now || !EDITABLE_STATUSES.includes(current.status)) {
    return res.status(409).json(closedBody(current));
  }
  return res.status(409).json(stockChanged(expectedQuantity, current.quantityAvailable));
}

async function updateAvailability(req, res) {
  const invalid = availabilityError(req.body);
  if (invalid) return res.status(400).json({ error: invalid });

  const { listing, vendor } = (await findOwnListing(req, res)) ?? {};
  if (!listing) return undefined;

  const updated = await Listing.findOneAndUpdate(
    { _id: listing._id, status: { $in: EDITABLE_STATUSES }, pickupEnd: { $gt: new Date() } },
    { $set: { status: req.body.paused ? 'paused' : 'active' } },
    { returnDocument: 'after' }
  );
  if (!updated) return res.status(409).json(closedBody(listing));
  if (listing.status === 'paused' && updated.status === 'active') {
    notifications.inBackground(() => notifications.favouriteBack(updated, vendor, 'relisted'));
  }
  return res.json({ listing: updated });
}

const PICKUP_STILL_OPEN = { code: 'PICKUP_NOT_ENDED', error: 'You can relist this once pickup has ended.' };
const ALREADY_RELISTED = { code: 'ALREADY_RELISTED', error: 'This item has already been relisted.' };

// Saves the finished round as a sales record, then puts the same listing back on sale.
async function relist(req, res) {
  const now = new Date();
  const invalid = relistError(req.body, now);
  if (invalid) return res.status(400).json({ error: invalid });

  const found = await findOwnListing(req, res);
  if (!found) return undefined;
  const { listing, vendor } = found;
  if (listing.status === 'removed') return res.status(409).json(removedBody(listing));
  if (listing.pickupEnd > now) return res.status(409).json(PICKUP_STILL_OPEN);

  const relisted = await repeats.relistRound(listing, vendor, req.body, now);
  if (!relisted) return res.status(409).json(ALREADY_RELISTED);
  return res.json({ listing: relisted, pastSold: await pastSoldFor(listing._id) });
}

// Turns repeating on or changes it, or turns it off with no days. A round already due goes on sale now.
async function setRepeat(req, res) {
  const invalid = repeatError(req.body);
  if (invalid) return res.status(400).json({ error: invalid });

  const found = await findOwnListing(req, res);
  if (!found) return undefined;
  const repeat = repeatFrom(req.body);
  const updated = await Listing.findOneAndUpdate(
    { _id: found.listing._id },
    repeat ? { $set: { repeat } } : { $unset: { repeat: '' } },
    { returnDocument: 'after' }
  );
  if (!updated) return res.status(404).json(LISTING_NOT_FOUND);
  if (repeat && (await repeats.relistDue({ _id: updated._id }))) {
    return res.json({ listing: (await Listing.findById(updated._id)) ?? updated });
  }
  return res.json({ listing: updated });
}

const PICKUP_LOCKED = { code: 'PICKUP_LOCKED', error: "Pickup time can't change while you have active orders." };
const sameTime = (a, b) => new Date(a).getTime() === new Date(b).getTime();

async function updateListing(req, res) {
  const found = await findOwnListing(req, res);
  if (!found) return undefined;
  const { listing, vendor } = found;
  const now = new Date();
  if (listing.pickupEnd <= now || !EDITABLE_STATUSES.includes(listing.status)) {
    return res.status(409).json(closedBody(listing));
  }

  const invalid = listingEditError(req.body, now);
  if (invalid) return res.status(400).json({ error: invalid });

  const { title, description, category, isHalal, originalPrice, discountedPrice } = req.body;
  const sameName = await Listing.exists({
    _id: { $ne: listing._id },
    vendor: vendor._id,
    title: sameNamePattern(title),
  });
  if (sameName) {
    return res.status(409).json({
      code: SAME_NAME,
      listingId: String(sameName._id),
      error: `You already have a listing called ${title.trim()}.`,
    });
  }

  const pickupStart = new Date(req.body.pickupStart);
  const pickupEnd = new Date(req.body.pickupEnd);
  const windowChanged = !sameTime(pickupStart, listing.pickupStart) || !sameTime(pickupEnd, listing.pickupEnd);
  if (windowChanged && (await countActiveOrders({ listing: listing._id }))) {
    return res.status(409).json(PICKUP_LOCKED);
  }

  const changes = {
    title: title.trim(),
    category,
    isHalal,
    originalPrice,
    discountedPrice,
    pickupStart,
    pickupEnd,
    ...normaliseAllergens(req.body.allergens, req.body.otherAllergens),
  };
  const text = description?.trim();
  if (text) changes.description = text;
  const update = text ? { $set: changes } : { $set: changes, $unset: { description: '' } };

  // Stock is only touched when the vendor changed it, and only if no order changed it meanwhile.
  const { quantityAvailable, expectedQuantity } = req.body;
  const filter = { _id: listing._id, status: { $in: EDITABLE_STATUSES }, pickupEnd: { $gt: now } };
  if (quantityAvailable !== expectedQuantity) {
    filter.quantityAvailable = expectedQuantity;
    changes.quantityAvailable = quantityAvailable;
  }

  const updated = await Listing.findOneAndUpdate(filter, update, { returnDocument: 'after' });
  if (updated) {
    notifications.inBackground(() => notifications.itemChanged(listing, updated, vendor));
    if (listing.quantityAvailable <= 0 && updated.quantityAvailable > 0) {
      notifications.inBackground(() => notifications.favouriteBack(updated, vendor, 'back_in_stock'));
    }
    return res.json({ listing: updated });
  }

  const current = await Listing.findById(listing._id);
  if (!current) return res.status(404).json(LISTING_NOT_FOUND);
  if (current.pickupEnd <= now || !EDITABLE_STATUSES.includes(current.status)) {
    return res.status(409).json(closedBody(current));
  }
  return res.status(409).json(stockChanged(expectedQuantity, current.quantityAvailable));
}

// The current round up to now, kept when the listing is deleted.
function deletionRecordFrom(listing, vendor, now) {
  const record = repeats.salesRecordFrom(listing, vendor);
  const pickupEnd = listing.pickupEnd < now ? listing.pickupEnd : now;
  return {
    ...record,
    pickupStart: listing.pickupStart < pickupEnd ? listing.pickupStart : pickupEnd,
    pickupEnd,
    reason: 'deleted',
  };
}

async function deleteListing(req, res) {
  const found = await findOwnListing(req, res);
  if (!found) return undefined;
  const { listing, vendor } = found;

  const activeOrderCount = await countActiveOrders({ listing: listing._id });
  if (activeOrderCount) {
    const orders = activeOrderCount === 1 ? '1 active order' : `${activeOrderCount} active orders`;
    return res.status(409).json({
      code: 'ACTIVE_ORDERS',
      activeOrderCount,
      pickupEnd: listing.pickupEnd,
      error: `You have ${orders} for this item. You can delete it once pickup ends.`,
    });
  }

  const record = deletionRecordFrom(listing, vendor, new Date());
  const saved = record.stockOffered > 0 ? await SalesRecord.create(record) : null;
  const undoRecord = () => (saved ? SalesRecord.deleteOne({ _id: saved._id }) : null);

  let result;
  try {
    result = await Listing.deleteOne({ _id: listing._id, vendor: vendor._id });
  } catch (err) {
    await undoRecord();
    throw err;
  }
  if (!result.deletedCount) {
    await undoRecord();
    return res.status(404).json(LISTING_NOT_FOUND);
  }
  await Favourite.deleteMany({ listing: listing._id });
  await listingPhotos.removeQuietly(listing.imageId);
  return res.json({ deleted: true, listingId: String(listing._id) });
}

async function suggestAllergens(req, res) {
  const { title, description } = req.body ?? {};
  const invalid = titleError(title) || descriptionError(description);
  if (invalid) return res.status(400).json({ error: invalid });

  const { allowed, retryAfterMs } = suggestionLimiter.take(req.user.id);
  if (!allowed) {
    const minutes = Math.ceil(retryAfterMs / 60000);
    return res.status(429).json({
      error: `You've reached the AI suggestion limit. Try again in ${minutes} min, or choose the allergens yourself.`,
    });
  }

  try {
    return res.json(await geminiService.suggestAllergens(title.trim(), description?.trim()));
  } catch (err) {
    console.error('Allergen suggestion failed:', err.message);
    return res.status(503).json({ error: 'SaveSpoon AI is temporarily unavailable. Try again later or enter allergens manually.' });
  }
}

module.exports = {
  createListing,
  getAvailable,
  getRunningOut,
  getRecommendations,
  getFavourites,
  search,
  searchSentence,
  getMap,
  getDetails,
  getVendorInfo,
  getStall,
  getMine,
  getMineOne,
  updateStock,
  updateAvailability,
  relist,
  setRepeat,
  updateListing,
  deleteListing,
  suggestAllergens,
  findOwnListing,
  EDITABLE_STATUSES,
  PICKUP_OVER,
  closedBody,
};
