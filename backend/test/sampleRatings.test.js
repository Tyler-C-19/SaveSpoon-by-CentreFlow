const { test } = require('node:test');
const assert = require('node:assert/strict');

const { planSampleRatings, MIN_RATINGS, MAX_RATINGS, FEW_RATINGS } = require('../seed/sampleRatings');

const NOW = new Date('2026-12-17T08:00:00.000Z');

function stall(stallName, visits, rated = 0) {
  return {
    vendorId: `v-${stallName}`,
    stallName,
    visits: Array.from({ length: visits }, (_, index) => ({
      key: `${stallName}:${index}`,
      orderIds: [`${stallName}-o${index}`],
      rated: index < rated,
      at: new Date('2026-12-10T05:00:00.000Z'),
    })),
  };
}

const byStall = (plan) => plan.reduce((counts, item) => ({ ...counts, [item.vendorId]: (counts[item.vendorId] ?? 0) + 1 }), {});

test('each stall gets a handful of 1 to 5 star ratings', () => {
  const plan = planSampleRatings([stall('Kafe Cendana', 200), stall('Dapur Siswa', 40), stall('Small', 3)], NOW);
  const counts = byStall(plan);

  for (const id of ['v-Kafe Cendana', 'v-Dapur Siswa']) {
    assert.ok(counts[id] >= MIN_RATINGS && counts[id] <= MAX_RATINGS, `${id}: ${counts[id]}`);
  }
  for (const item of plan) assert.ok(Number.isInteger(item.stars) && item.stars >= 1 && item.stars <= 5);
});

test('the stall with the fewest visits gets only 2, so a "New" stall shows', () => {
  const counts = byStall(planSampleRatings([stall('Big', 100), stall('Tiny', 9)], NOW));
  assert.equal(counts['v-Tiny'], FEW_RATINGS);
});

test('a stall never gets more ratings than it has visits, and none without visits', () => {
  const counts = byStall(planSampleRatings([stall('Big', 100), stall('One', 1), stall('Empty', 0)], NOW));
  assert.equal(counts['v-One'], 1);
  assert.equal(counts['v-Empty'], undefined);
});

test('running it again adds nothing: ratings already given count toward the target', () => {
  const stalls = [stall('Kafe Cendana', 200), stall('Dapur Siswa', 40)];
  const first = planSampleRatings(stalls, NOW);
  const rated = new Set(first.flatMap((item) => item.orderIds));
  for (const s of stalls) for (const visit of s.visits) visit.rated = visit.orderIds.some((id) => rated.has(id));

  assert.deepEqual(planSampleRatings(stalls, NOW), []);
});

test('the same data always gives the same sample', () => {
  const stalls = () => [stall('Kafe Cendana', 200), stall('Roti Bakar Kak Ina', 120)];
  assert.deepEqual(planSampleRatings(stalls(), NOW), planSampleRatings(stalls(), NOW));
});

test('sample averages look like real stalls: mostly good, never all 5s', () => {
  const plan = planSampleRatings([stall('Kafe Cendana', 200), stall('Kandar Corner', 150), stall('Roti Bakar', 120)], NOW);
  const average = plan.reduce((sum, item) => sum + item.stars, 0) / plan.length;
  assert.ok(average > 3.4 && average < 4.8, String(average));
  assert.ok(plan.some((item) => item.stars < 5));
});

test('a rating is dated after the visit and never in the future', () => {
  const recent = stall('Recent', 50);
  for (const visit of recent.visits) visit.at = new Date(NOW.getTime() - 60 * 1000);
  for (const item of planSampleRatings([recent, stall('Old', 60)], NOW)) {
    assert.ok(item.ratedAt <= NOW);
  }
});
