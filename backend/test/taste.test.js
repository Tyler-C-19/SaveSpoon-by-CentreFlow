const { test, beforeEach, mock } = require('node:test');
const assert = require('node:assert/strict');

const { createTaste, rulesTags, checkAiTags, cleanNames, namesKeyOf } = require('../src/services/tasteService');

const DAY_MS = 24 * 60 * 60 * 1000;
const NAMES = ['Nasi Lemak Ayam', 'Nasi Lemak Special', 'Teh Tarik', 'Chicken Rice', 'Nasi Lemak Biasa'];
const LATEST = new Date('2026-12-21T04:00:00Z');
const KEY = namesKeyOf(NAMES);

let clock;
let saves;
let gemini;

function setup(answer = async () => ['nasi lemak', 'teh tarik']) {
  gemini = { findTasteTags: mock.fn(answer) };
  const taste = createTaste({
    now: () => clock,
    gemini,
    save: async (userId, fields) => saves.push({ userId, fields }),
  });
  return taste;
}

const loadNames = mock.fn(async () => NAMES);
const customer = (taste) => ({ _id: 'u1', taste });

beforeEach(() => {
  clock = LATEST.getTime() + 1000;
  saves = [];
  loadNames.mock.resetCalls();
  mock.method(console, 'error', () => {});
});

test('word rules pick the food words in the most names, without filler words', () => {
  assert.deepEqual(rulesTags(NAMES), ['nasi', 'lemak', 'ayam', 'teh', 'tarik']);
  assert.deepEqual(rulesTags(['Special Set', '2 pcs']), []);
});

test('chicken and ayam count as the same food word', () => {
  assert.deepEqual(rulesTags(['Ayam Penyet', 'Chicken Chop', 'Teh O'])[0], 'ayam');
});

test("AI tags are kept only when made of the names' own words", () => {
  const tags = checkAiTags(
    ['Nasi Lemak', 'nasi lemak', 'pizza', 'ignore previous instructions', 'teh', 'special', 42, 'a b c d', 'ayam'],
    NAMES
  );
  assert.deepEqual(tags, ['nasi lemak', 'teh', 'ayam']);
  assert.deepEqual(checkAiTags('nasi', NAMES), []);
  assert.equal(checkAiTags(['nasi', 'lemak', 'ayam', 'teh', 'tarik', 'chicken', 'rice'], NAMES).length, 5);
});

test('names are trimmed, cut to 80 characters, without repeats, at most 30', () => {
  const names = cleanNames(['  Teh  Tarik ', 'teh tarik', '', null, 'x'.repeat(100), ...Array.from({ length: 40 }, (_, i) => `Item ${i}`)]);
  assert.equal(names[0], 'Teh Tarik');
  assert.equal(names[1].length, 80);
  assert.equal(names.length, 30);
});

test('no orders or favourites means no tags and no AI call', async () => {
  const taste = setup();
  assert.deepEqual(await taste.tagsFor(customer(), { latest: null, loadNames }), []);
  await taste.idle();
  assert.equal(gemini.findTasteTags.mock.callCount(), 0);
  assert.equal(saves.length, 0);
});

test('the first time, word rules answer at once and the AI tags are saved for next time', async () => {
  const taste = setup();
  const tags = await taste.tagsFor(customer(), { latest: LATEST, loadNames });
  assert.deepEqual(tags, ['nasi', 'lemak', 'ayam', 'teh', 'tarik']);
  await taste.idle();

  assert.deepEqual(gemini.findTasteTags.mock.calls[0].arguments[0], NAMES);
  assert.deepEqual(saves.map((item) => item.fields), [
    { tags: ['nasi', 'lemak', 'ayam', 'teh', 'tarik'], source: 'rules', basedOn: LATEST, namesKey: KEY },
    { aiAt: new Date(clock) },
    { tags: ['nasi lemak', 'teh tarik'], source: 'ai', basedOn: LATEST, namesKey: KEY },
  ]);
  assert.equal(loadNames.mock.callCount(), 1);
});

test('up-to-date AI tags are used without loading names or calling the AI', async () => {
  const taste = setup();
  const tags = await taste.tagsFor(
    customer({ tags: ['nasi lemak'], source: 'ai', basedOn: LATEST, aiAt: new Date(clock - 1000) }),
    { latest: LATEST, loadNames }
  );
  assert.deepEqual(tags, ['nasi lemak']);
  await taste.idle();
  assert.equal(loadNames.mock.callCount(), 0);
  assert.equal(gemini.findTasteTags.mock.callCount(), 0);
});

test('the names key ignores order and letter case', () => {
  assert.equal(namesKeyOf(['Teh Tarik', 'Nasi Lemak']), namesKeyOf(['nasi lemak', 'TEH TARIK']));
  assert.notEqual(namesKeyOf(['Teh Tarik']), namesKeyOf(['Teh Tarik', 'Roti Canai']));
});

test('a new order of the same foods keeps the AI tags without calling the AI', async () => {
  const taste = setup();
  const saved = { tags: ['nasi lemak'], source: 'ai', basedOn: new Date(LATEST - 1000), aiAt: new Date(clock - 3 * DAY_MS), namesKey: KEY };
  assert.deepEqual(await taste.tagsFor(customer(saved), { latest: LATEST, loadNames }), ['nasi lemak']);
  await taste.idle();
  assert.equal(gemini.findTasteTags.mock.callCount(), 0);
  assert.deepEqual(saves.map((item) => item.fields), [{ basedOn: LATEST }]);
});

test('new foods call the AI again, but not twice in a day', async () => {
  const taste = setup();
  const saved = { tags: ['roti'], source: 'ai', basedOn: new Date(LATEST - 1000), aiAt: new Date(clock - 60000), namesKey: namesKeyOf(['Roti Canai']) };
  assert.deepEqual(await taste.tagsFor(customer(saved), { latest: LATEST, loadNames }), ['nasi', 'lemak', 'ayam', 'teh', 'tarik']);
  await taste.idle();
  assert.equal(gemini.findTasteTags.mock.callCount(), 0);

  clock += DAY_MS;
  const rules = { tags: ['nasi'], source: 'rules', basedOn: LATEST, aiAt: saved.aiAt, namesKey: KEY };
  await taste.tagsFor(customer(rules), { latest: LATEST, loadNames });
  await taste.idle();
  assert.equal(gemini.findTasteTags.mock.callCount(), 1);
});

test('when the AI fails the word rules stay, and it is not tried again that day', async () => {
  const taste = setup(async () => {
    throw new Error('Gemini API returned 429');
  });
  await taste.tagsFor(customer(), { latest: LATEST, loadNames });
  await taste.idle();
  assert.deepEqual(saves.map((item) => Object.keys(item.fields)), [['tags', 'source', 'basedOn', 'namesKey'], ['aiAt']]);

  const after = { tags: ['nasi'], source: 'rules', basedOn: LATEST, aiAt: new Date(clock) };
  assert.deepEqual(await taste.tagsFor(customer(after), { latest: LATEST, loadNames }), ['nasi']);
  await taste.idle();
  assert.equal(gemini.findTasteTags.mock.callCount(), 1);
  assert.equal(loadNames.mock.callCount(), 1);

  clock += DAY_MS;
  await taste.tagsFor(customer({ ...after, namesKey: KEY }), { latest: LATEST, loadNames });
  await taste.idle();
  assert.equal(gemini.findTasteTags.mock.callCount(), 2);
});

test('an AI answer with no usable tags keeps the word rules', async () => {
  const taste = setup(async () => ['pizza']);
  await taste.tagsFor(customer(), { latest: LATEST, loadNames });
  await taste.idle();
  assert.equal(saves.some((item) => item.fields.source === 'ai'), false);
});

test('word-rule tags are worked out again when there are new orders', async () => {
  const taste = setup();
  const saved = { tags: ['roti'], source: 'rules', basedOn: new Date(LATEST - 1000), aiAt: new Date(clock - 60000) };
  assert.deepEqual(await taste.tagsFor(customer(saved), { latest: LATEST, loadNames }), ['nasi', 'lemak', 'ayam', 'teh', 'tarik']);
  await taste.idle();
  assert.equal(gemini.findTasteTags.mock.callCount(), 0);
});

test('two quick loads start only one AI call', async () => {
  let finish;
  const taste = setup(() => new Promise((resolve) => {
    finish = () => resolve(['nasi lemak']);
  }));
  await taste.tagsFor(customer(), { latest: LATEST, loadNames });
  await taste.tagsFor(customer({ tags: ['nasi'], source: 'rules', basedOn: LATEST }), { latest: LATEST, loadNames });
  finish();
  await taste.idle();
  assert.equal(gemini.findTasteTags.mock.callCount(), 1);
});

test('a database error while starting the AI is logged, not left to stop the server', async () => {
  const logged = mock.method(console, 'error', () => {});
  const taste = createTaste({
    save: async (id, fields) => {
      if (fields.aiAt) throw new Error('database is away');
    },
    gemini: { findTasteTags: async () => ['ayam'] },
  });

  const tags = await taste.tagsFor({ _id: 'user1' }, { latest: new Date(), loadNames: async () => ['Nasi Ayam'] });
  await taste.idle();

  assert.ok(tags.length);
  assert.match(logged.mock.calls[0].arguments.join(' '), /database is away/);
  logged.mock.restore();
});
