const { test } = require('node:test');
const assert = require('node:assert/strict');

const { oneAtATime } = require('../src/services/oneAtATime');

const pause = () => new Promise((resolve) => setImmediate(resolve));

test('work with the same key runs in turn, and other keys do not wait', async () => {
  const steps = [];
  const work = (name) => async () => {
    steps.push(`${name} starts`);
    await pause();
    steps.push(`${name} ends`);
    return name;
  };

  const results = await Promise.all([
    oneAtATime('a', work('first')),
    oneAtATime('a', work('second')),
    oneAtATime('b', work('other')),
  ]);

  assert.deepEqual(results, ['first', 'second', 'other']);
  assert.ok(steps.indexOf('second starts') > steps.indexOf('first ends'));
  assert.ok(steps.indexOf('other starts') < steps.indexOf('first ends'));
});

test('work that fails does not stop the next one', async () => {
  const failed = oneAtATime('a', async () => { throw new Error('no'); });
  const next = oneAtATime('a', async () => 'done');

  await assert.rejects(failed, /no/);
  assert.equal(await next, 'done');
});
