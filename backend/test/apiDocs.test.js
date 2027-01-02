const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const app = require('../src/app');
const openapi = require('../../docs/openapi.json');

const SRC = path.join(__dirname, '../src');
const guide = fs.readFileSync(path.join(__dirname, '../../docs/api.md'), 'utf8');
const appSource = fs.readFileSync(path.join(SRC, 'app.js'), 'utf8');

const METHODS = ['get', 'post', 'put', 'patch', 'delete'];

// Express doesn't keep the path a router is mounted at, so it is read from app.js.
const mounts = [...appSource.matchAll(/app\.use\('([^']+)', require\('([^']+)'\)\)/g)]
  .map(([, base, file]) => ({ base, router: require(path.join(SRC, file)) }));

function routesIn(stack, base = '') {
  return stack.filter((layer) => layer.route).flatMap(({ route }) => {
    const url = `${base}${route.path === '/' && base ? '' : route.path}`.replace(/:(\w+)/g, '{$1}');
    return Object.keys(route.methods).map((method) => `${method.toUpperCase()} ${url}`);
  });
}

const serverRoutes = [
  ...routesIn(app.router.stack),
  ...mounts.flatMap(({ base, router }) => routesIn(router.stack, base)),
].sort();

const openapiRoutes = Object.entries(openapi.paths)
  .flatMap(([url, item]) => Object.keys(item).filter((key) => METHODS.includes(key)).map((method) => `${method.toUpperCase()} ${url}`))
  .sort();

const guideRoutes = [...guide.matchAll(/^\| `([A-Z]+ \/api\/[^`]*)` \|/gm)].map(([, route]) => route).sort();

test('every router in the app is checked', () => {
  const routers = app.router.stack.filter((layer) => layer.name === 'router').map((layer) => layer.handle);
  assert.deepEqual(mounts.map(({ router }) => router), routers);
});

test('openapi.json has every route, and no others', () => {
  assert.deepEqual(openapiRoutes, serverRoutes);
});

test('api.md has every route once, and no others', () => {
  assert.deepEqual(guideRoutes, serverRoutes);
  assert.match(guide, new RegExp(`It has ${serverRoutes.length} routes`));
});

test('openapi.json names every path parameter and only links to parts it has', () => {
  for (const [url, item] of Object.entries(openapi.paths)) {
    const inPath = [...url.matchAll(/\{(\w+)\}/g)].map(([, name]) => name);
    for (const [method, operation] of Object.entries(item)) {
      const named = (operation.parameters ?? []).filter((param) => param.in === 'path').map((param) => param.name);
      assert.deepEqual(named, inPath, `${method} ${url}`);
    }
  }
  for (const [, ref] of JSON.stringify(openapi).matchAll(/"\$ref":"#\/([^"]+)"/g)) {
    assert.ok(ref.split('/').reduce((part, key) => part?.[key], openapi), ref);
  }
});
