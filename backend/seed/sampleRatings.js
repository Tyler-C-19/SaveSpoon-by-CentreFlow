const crypto = require('node:crypto');

// Star patterns for sample stalls: mostly good, some average visits, a rare poor one.
const STAR_PATTERNS = [
  [5, 5, 4, 5, 4, 5, 5, 4, 3, 5],
  [4, 5, 4, 4, 5, 3, 4, 5, 4, 4],
  [4, 3, 4, 5, 3, 4, 4, 2, 4, 3],
];
const MIN_RATINGS = 6;
const MAX_RATINGS = 30;
// The stall with the fewest visits gets this many, so "New · 2 ratings" shows somewhere.
const FEW_RATINGS = 2;
const HOUR_MS = 60 * 60 * 1000;

const hashOf = (text) => parseInt(crypto.createHash('md5').update(String(text)).digest('hex').slice(0, 8), 16);

function ratingTarget(stall, fewest) {
  if (fewest) return Math.min(FEW_RATINGS, stall.visits.length);
  return Math.min(stall.visits.length, MIN_RATINGS + (hashOf(stall.stallName) % (MAX_RATINGS - MIN_RATINGS + 1)));
}

// Which visits to rate and with how many stars. Each stall is given ratings up to its target,
// counting the ones it already has, so running it again adds nothing.
// stalls: [{ vendorId, stallName, visits: [{ key, orderIds, rated, at }] }]
function planSampleRatings(stalls, now = new Date()) {
  const withVisits = stalls.filter((stall) => stall.visits.length);
  const fewest = withVisits.reduce(
    (low, stall) => (!low || stall.visits.length < low.visits.length ? stall : low),
    null
  );
  const plan = [];
  for (const stall of withVisits) {
    const target = ratingTarget(stall, stall === fewest);
    const rated = stall.visits.filter((visit) => visit.rated).length;
    if (rated >= target) continue;
    const pattern = STAR_PATTERNS[hashOf(stall.stallName) % STAR_PATTERNS.length];
    const unrated = stall.visits
      .filter((visit) => !visit.rated)
      .sort((a, b) => hashOf(a.key) - hashOf(b.key))
      .slice(0, target - rated);
    unrated.forEach((visit, index) => {
      const stars = pattern[(rated + index + hashOf(stall.stallName)) % pattern.length];
      const after = new Date(visit.at).getTime() + (1 + (hashOf(visit.key) % 20)) * HOUR_MS;
      const ratedAt = new Date(Math.min(after, now.getTime()));
      plan.push({ vendorId: stall.vendorId, orderIds: visit.orderIds, stars, ratedAt });
    });
  }
  return plan;
}

module.exports = { planSampleRatings, ratingTarget, STAR_PATTERNS, MIN_RATINGS, MAX_RATINGS, FEW_RATINGS };
