// Places on the UTM Skudai campus that a search can be "near". A faculty means all of its buildings;
// its point is the main building. Aliases are lower case.
const CAMPUS_PLACES = [
  { id: 'fc', name: 'FC', point: [103.63796, 1.56368], aliases: ['fc', 'faculty of computing', 'fakulti komputeran', 'computing', 'n28', 'n28a'] },
  { id: 'psz', name: 'PSZ', point: [103.63686, 1.55951], aliases: ['psz', 'library', 'perpustakaan', 'perpustakaan sultanah zanariah'] },
  { id: 'dsi', name: 'DSI', point: [103.63847, 1.55935], aliases: ['dsi', 'dewan sultan iskandar'] },
  { id: 'masjid', name: 'Masjid', point: [103.63753, 1.55926], aliases: ['masjid', 'mosque', 'masjid sultan ismail', 'msi'] },
  { id: 'arked-meranti', name: 'Arked Meranti', point: [103.63376, 1.5597], aliases: ['arked meranti', 'meranti'] },
  { id: 'arked-cengal', name: 'Arked Cengal', point: [103.63213, 1.56177], aliases: ['arked cengal', 'cengal'] },
  { id: 'arked-angkasa', name: 'Arked Angkasa', point: [103.63443, 1.56685], aliases: ['arked angkasa', 'angkasa'] },
  { id: 'arked-lestari', name: 'Arked Lestari', point: [103.64866, 1.55939], aliases: ['arked lestari', 'lestari'] },
  { id: 'lingkaran-ilmu', name: 'Lingkaran Ilmu', point: [103.64056, 1.55879], aliases: ['lingkaran ilmu'] },
  { id: 'ktdi', name: 'KTDI', point: [103.6351, 1.56417], aliases: ['ktdi', 'kolej tun dr ismail', 'tun dr ismail'] },
  { id: 'ktr', name: 'KTR', point: [103.62786, 1.56461], aliases: ['ktr', 'kolej tun razak', 'tun razak'] },
  { id: 'ktf', name: 'KTF', point: [103.63214, 1.56077], aliases: ['ktf', 'kolej tun fatimah', 'tun fatimah'] },
  { id: 'ktc', name: 'KTC', point: [103.64485, 1.5547], aliases: ['ktc', 'kolej tuanku canselor', 'tuanku canselor'] },
  { id: 'krp', name: 'KRP', point: [103.63315, 1.55821], aliases: ['krp', 'kolej rahman putra', 'rahman putra'] },
  { id: 'k9', name: 'K9', point: [103.64879, 1.55886], aliases: ['k9', 'kolej 9', 'kolej sembilan'] },
  { id: 'k10', name: 'K10', point: [103.64938, 1.56098], aliases: ['k10', 'kolej 10', 'kolej sepuluh'] },
  { id: 'perdana', name: 'Kolej Perdana', point: [103.647, 1.55819], aliases: ['kolej perdana', 'perdana'] },
  { id: 'ktho', name: 'KTHO', point: [103.63252, 1.56368], aliases: ['ktho', 'kolej tun hussein onn', 'tun hussein onn'] },
  { id: 'kdoj', name: 'KDOJ', point: [103.62099, 1.5761], aliases: ['kdoj', 'kolej dato onn jaafar', "kolej dato' onn jaafar", 'dato onn jaafar'] },
  { id: 'kdse', name: 'KDSE', point: [103.62622, 1.56632], aliases: ['kdse', 'kolej datin seri endon', 'datin seri endon'] },
  { id: 'fke', name: 'FKE', point: [103.64084, 1.55846], aliases: ['fke', 'faculty of electrical engineering', 'electrical engineering', 'fakulti kejuruteraan elektrik'] },
  { id: 'fkm', name: 'FKM', point: [103.63954, 1.56066], aliases: ['fkm', 'faculty of mechanical engineering', 'mechanical engineering', 'fakulti kejuruteraan mekanikal'] },
  { id: 'fka', name: 'FKA', point: [103.63452, 1.56244], aliases: ['fka', 'faculty of civil engineering', 'civil engineering', 'fakulti kejuruteraan awam'] },
  { id: 'fs', name: 'FS', point: [103.63826, 1.56076], aliases: ['fs', 'faculty of science', 'fakulti sains'] },
  { id: 'fab', name: 'FAB', point: [103.63559, 1.55847], aliases: ['fab', 'faculty of built environment', 'built environment', 'fakulti alam bina', 'alam bina'] },
  { id: 'fm', name: 'FM', point: [103.65606, 1.55998], aliases: ['fm', 'faculty of management', 'fakulti pengurusan'] },
  { id: 'pku', name: 'PKU', point: [103.62737, 1.55943], aliases: ['pku', 'health centre', 'health center', 'pusat kesihatan', 'klinik', 'clinic'] },
  { id: 'sub', name: 'SUB', point: [103.63948, 1.55878], aliases: ['sub', 'student union', 'student union building'] },
];

const PLACE_IDS = CAMPUS_PLACES.map((place) => place.id);

// Longest aliases first, so "kolej 10" wins over a shorter alias inside it.
const ALIASES = CAMPUS_PLACES.flatMap((place) => place.aliases.map((alias) => ({ alias, place })))
  .sort((a, b) => b.alias.length - a.alias.length);

const placeById = (id) => CAMPUS_PLACES.find((place) => place.id === id) ?? null;

// The place an alias at the start of [text] names, with the alias's length.
function placeAtStart(text) {
  const lower = text.toLowerCase();
  for (const { alias, place } of ALIASES) {
    if (lower.startsWith(alias) && !/[\p{L}\p{N}]/u.test(lower.charAt(alias.length))) {
      return { place, length: alias.length };
    }
  }
  return null;
}

module.exports = { CAMPUS_PLACES, PLACE_IDS, placeById, placeAtStart };
