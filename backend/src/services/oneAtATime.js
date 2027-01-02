const running = new Map();

// Runs work with the same key one after another, so a retry sent while the first request is
// still being handled sees its result.
function oneAtATime(key, work) {
  const result = (running.get(key) ?? Promise.resolve()).then(work);
  const done = result.then(() => {}, () => {});
  running.set(key, done);
  done.then(() => {
    if (running.get(key) === done) running.delete(key);
  });
  return result;
}

module.exports = { oneAtATime };
