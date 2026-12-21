const { placeAtStart } = require('./campusPlaces');

// Reads a search sentence with fixed word rules, for when the AI can't be used.
// Returns the same shape as a checked AI answer.

const ALLERGEN_WORDS = {
  egg: 'egg', eggs: 'egg', telur: 'egg',
  milk: 'milk', dairy: 'milk', susu: 'milk',
  gluten: 'gluten', wheat: 'gluten', gandum: 'gluten',
  soy: 'soy', soya: 'soy',
  peanut: 'peanut', peanuts: 'peanut', kacang: 'peanut', groundnut: 'peanut', groundnuts: 'peanut',
  fish: 'fish', ikan: 'fish',
  shellfish: 'shellfish', prawn: 'shellfish', prawns: 'shellfish', shrimp: 'shellfish', udang: 'shellfish', crab: 'shellfish', ketam: 'shellfish',
  sesame: 'sesame', bijan: 'sesame',
  coconut: 'coconut', kelapa: 'coconut', santan: 'coconut',
  belacan: 'belacan',
};

const CATEGORY_WORDS = {
  rice: 'Rice',
  noodle: 'Noodles', noodles: 'Noodles',
  dessert: 'Desserts', desserts: 'Desserts',
  snack: 'Snacks', snacks: 'Snacks',
  drink: 'Drinks', drinks: 'Drinks', minuman: 'Drinks',
};

const SORT_RULES = [
  [/\b(?:cheapest|cheap|termurah|murah|budget)\b/g, 'price_asc'],
  [/\b(?:ending soon|closing soon|ends soon|nak habis|hampir habis|hampir tamat)\b/g, 'ending'],
  [/\b(?:biggest (?:saving|savings|discount)|best deals?|most discount|diskaun besar)\b/g, 'saving'],
  [/\b(?:best ?sellers?|most sold|terlaris)\b/g, 'sold'],
  [/\b(?:newest|latest|terbaru)\b/g, 'newest'],
];

const FILLERS = new Set([
  'i', 'im', 'want', 'wanna', 'need', 'some', 'something', 'any', 'anything', 'food', 'foods', 'makanan', 'makan',
  'for', 'with', 'a', 'an', 'the', 'me', 'my', 'please', 'pls', 'find', 'show', 'get', 'looking', 'look', 'search',
  'nak', 'mahu', 'cari', 'yang', 'and', 'or', 'that', 'is', 'are', 'in', 'at', 'to', 'of', 'which', 'can', 'do',
  'have', 'has', 'there', 'stall', 'stalls', 'gerai', 'ada', 'tak', 'dan', 'atau', 'untuk', 'ke', 'kat', 'di',
  'price', 'priced', 'only', 'just', 'one', 'item', 'items', 'today', 'tonight', 'lunch', 'dinner', 'breakfast',
  'supper', 'now', 'pay', 'payment', 'by', 'using', 'guna', 'bayar', 'rm', 'ringgit', 'near', 'dekat', 'around', 'beside',
]);

const OTHER_AVOID_PATTERN = /^\p{L}[\p{L}'-]{1,39}$/u;

const NEAR = '(?:near|nearby|dekat|kat|close to|around|beside|sebelah)';

function cut(text, start, length) {
  return `${text.slice(0, start)} ${text.slice(start + length)}`;
}

function readSentence(raw) {
  let text = ` ${raw.toLowerCase().replace(/[’`]/g, "'").replace(/[^\p{L}\p{N}'.\s-]/gu, ' ').replace(/\s+/g, ' ')} `;
  const found = {
    keyword: '', categories: [], halal: false, maxPrice: null, avoid: [], otherAvoid: [],
    openNow: false, takesCard: false, favourites: false, sort: null, place: null,
  };
  const take = (pattern, onMatch) => {
    text = text.replace(pattern, (...match) => {
      onMatch(match);
      return ' ';
    });
  };

  take(new RegExp(`\\b(?:${NEAR} (?:me|here|saya|sini)|nearby|terdekat)\\b`, 'g'), () => { found.place = 'me'; });
  const nearWord = new RegExp(`\\b${NEAR} `, 'g');
  let near;
  while ((near = nearWord.exec(text)) !== null) {
    const named = placeAtStart(text.slice(near.index + near[0].length));
    if (named) {
      found.place = named.place.id;
      text = cut(text, near.index, near[0].length + named.length);
      nearWord.lastIndex = 0;
    }
  }

  take(
    /\b(?:under|below|less than|cheaper than|max|maximum|within|bawah|kurang dari|kurang daripada|not more than|tak lebih)\s*(?:rm\s*)?(\d{1,3}(?:\.\d{1,2})?)\s*(?:ringgit|rm)?(?=\s)/g,
    (match) => { found.maxPrice = Number(match[1]); }
  );
  take(/\b(?:rm\s*)?(\d{1,3}(?:\.\d{1,2})?)\s*(?:ringgit|rm)?\s+(?:and below|or less|or below|ke bawah)\b/g, (match) => {
    found.maxPrice = Number(match[1]);
  });

  const avoid = (word) => {
    const allergen = ALLERGEN_WORDS[word];
    if (allergen) {
      if (!found.avoid.includes(allergen)) found.avoid.push(allergen);
    } else if (OTHER_AVOID_PATTERN.test(word) && !FILLERS.has(word) && found.otherAvoid.length < 5) {
      if (!found.otherAvoid.includes(word)) found.otherAvoid.push(word);
    }
  };
  take(/\b(?:no|without|tanpa|tak nak|taknak|x nak|avoid|free of|allergic to|alergik)\s+(\p{L}[\p{L}'-]*)/gu, (match) => avoid(match[1]));
  take(/\b(\p{L}+)[- ]free\b/gu, (match) => avoid(match[1]));

  take(/\b(?:open now|available now|right now|buka sekarang|sekarang)\b/g, () => { found.openNow = true; });
  take(
    /\b(?:(?:takes?|accepts?|pay(?:ing)? (?:by|with|using)|bayar (?:guna|dengan)|guna|by|with)\s+)?(?:credit |debit )?(?:card|kad)(?: payments?)?\b/g,
    () => { found.takesCard = true; }
  );
  take(/\bhalal\b/g, () => { found.halal = true; });
  take(/\b(?:my )?(?:favourites|favorites|favourite|favorite|kegemaran)\b/g, () => { found.favourites = true; });
  for (const [pattern, sort] of SORT_RULES) take(pattern, () => { found.sort ??= sort; });

  const keywordWords = [];
  for (const word of text.split(' ').map((item) => item.replace(/^[.'-]+|[.'-]+$/g, '')).filter(Boolean)) {
    const category = CATEGORY_WORDS[word];
    if (category) {
      if (!found.categories.includes(category)) found.categories.push(category);
    } else if (!FILLERS.has(word)) {
      keywordWords.push(word);
    }
  }
  found.keyword = keywordWords.join(' ');
  return found;
}

module.exports = { readSentence, ALLERGEN_WORDS };
