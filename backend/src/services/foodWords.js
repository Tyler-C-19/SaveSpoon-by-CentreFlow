// Malay and English words for the same food. A search word in one group also finds the others,
// but only at the start of a word, so short words don't match inside longer ones.
const FOOD_WORD_GROUPS = [
  ['ayam', 'chicken'],
  ['nasi', 'rice'],
  ['mee', 'mi', 'noodle', 'noodles'],
  ['ikan', 'fish'],
  ['telur', 'egg', 'eggs'],
  ['susu', 'milk'],
  ['daging', 'beef'],
  ['kambing', 'mutton', 'lamb'],
  ['udang', 'prawn', 'prawns', 'shrimp'],
  ['sotong', 'squid'],
  ['ketam', 'crab'],
  ['sayur', 'sayuran', 'vegetable', 'vegetables', 'veg'],
  ['roti', 'bread'],
  ['teh', 'tea'],
  ['kopi', 'coffee'],
  ['air', 'drink', 'drinks'],
  ['ais', 'iced'],
  ['sup', 'soup'],
  ['goreng', 'fried'],
  ['bakar', 'grilled'],
  ['rebus', 'boiled'],
  ['pedas', 'spicy'],
  ['manis', 'sweet'],
  ['kelapa', 'coconut'],
  ['pisang', 'banana'],
  ['jagung', 'corn'],
  ['tauhu', 'tofu'],
  ['kek', 'cake'],
  ['buah', 'fruit'],
  ['bubur', 'porridge'],
];

const GROUP_OF = new Map(FOOD_WORD_GROUPS.flatMap((group) => group.map((word) => [word, group])));

// The other words for [word] (lower case), or none.
function otherWordsFor(word) {
  return (GROUP_OF.get(word) ?? []).filter((other) => other !== word);
}

module.exports = { FOOD_WORD_GROUPS, otherWordsFor };
