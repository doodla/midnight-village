// Judges frontend/vercel.json as Vercel will act on it (routes.cjs compiles it
// with Vercel's own `@vercel/routing-utils`). `node --test tool/web_smoke/`;
// run by `just web-smoke` before the build, in the "Web page smoke" job.
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { read, compile, compileConfig, resolve, tryItLinks } = require('./routes.cjs');

const routes = compile();
// The files a build has: the shell, the code, a picture, the commit.
const files = new Set([
  '/index.html', '/main.dart.js', '/main.dart.wasm', '/main.dart.mjs', '/commit.txt', '/flutter_bootstrap.js', '/favicon.png',
  '/manifest.json', '/assets/AssetManifest.bin.json',
  '/assets/assets/skins/shadow_paper/roles/werewolf_lunge.webp',
  '/canvaskit/canvaskit.wasm', '/.well-known/assetlinks.json',
]);
const get = (url) => resolve(routes, url, (p) => files.has(p === '/' ? '/index.html' : p));

test('every app route the app opens at is served the app', () => {
  for (const url of ['/join/ABCD', '/join/K7QX4M', '/join/ABCD/', '/lobby/K7QX4M', '/game/12', '/debug', '/app/x']) {
    assert.deepStrictEqual(get(url).file, '/index.html', url);
  }
  assert.strictEqual(get('/').file, '/', 'the front page is the file index.html itself');
});

test('a file that is not there is a 404, never the app (a removed picture)', () => {
  for (const url of [
    '/assets/assets/skins/shadow_paper/roles/werewolf.webp',
    '/assets/anything',
    '/assets/nope.webp',
    '/somewhere/else.png',
    '/main.dart.js.map',
    '/canvaskit/gone.wasm',
  ]) {
    assert.strictEqual(get(url).notFound, true, url);
  }
});

test('files that are there are served as they are', () => {
  for (const url of ['/main.dart.js', '/commit.txt', '/assets/assets/skins/shadow_paper/roles/werewolf_lunge.webp']) {
    assert.strictEqual(get(url).file, url, url);
  }
});

test('/app redirects to the Android download, before anything else', () => {
  const { redirect } = get('/app');
  assert.strictEqual(redirect.status, 307);
  assert.match(redirect.location, /^https:\/\/github\.com\/.*\/android-latest\/midnight-village\.apk$/);
});

test('the shell and the code are revalidated on every load; pictures are not', () => {
  for (const url of ['/', '/index.html', '/join/ABCD', '/main.dart.js', '/commit.txt', '/flutter_bootstrap.js']) {
    assert.strictEqual(get(url).headers['Cache-Control'], 'no-cache', url);
  }
  for (const url of ['/assets/AssetManifest.bin.json', '/canvaskit/canvaskit.wasm']) {
    assert.strictEqual(get(url).headers['Cache-Control'], undefined, url);
  }
});

test('the Android link file is served as JSON', () => {
  const answer = get('/.well-known/assetlinks.json');
  assert.strictEqual(answer.file, '/.well-known/assetlinks.json');
  assert.strictEqual(answer.headers['Content-Type'], 'application/json');
});

// The try-it links (<app origin>/<name>/, the one list in tool/try_it_build.sh):
// vercel.json without their rules is the file as it was before them, and every other
// address is answered exactly as then. A link gets the headers its line declares, no other.
const LINKS = tryItLinks();
const ISOLATION = ['Cross-Origin-Opener-Policy', 'Cross-Origin-Embedder-Policy'];
const linkOf = (rule) => LINKS.find(({ name }) => new RegExp(`^/${name}(/|\\{|$)`).test(rule.source));
const config = read();
const before = compileConfig({
  redirects: (config.redirects || []).filter((r) => !linkOf(r)),
  rewrites: (config.rewrites || []).filter((r) => !linkOf(r)),
  headers: (config.headers || []).filter((r) => !linkOf(r)),
});
const linkFiles = (name) => [
  'index.html', 'main.dart.js', 'main.dart.wasm', 'main.dart.mjs', 'canvaskit/skwasm.wasm',
  'canvaskit/skwasm.js', 'canvaskit/canvaskit.wasm', 'assets/x.png', 'commit.txt',
].map((f) => `/${name}/${f}`);
const built = new Set([
  ...files, '/assets/x.png', '/flutter_service_worker.js', '/version.json',
  ...LINKS.flatMap(({ name }) => linkFiles(name)),
]);
const exists = (p) => built.has(p === '/' ? '/index.html' : p);
const DEFAULT_PATHS = [
  '/', '/index.html', '/join/ABCD', '/join/ABCD/', '/lobby/K7QX4M', '/game/12', '/debug', '/app',
  '/assets/x.png', '/assets/nope.webp', '/assets/anything', '/canvaskit/canvaskit.wasm',
  '/canvaskit/gone.wasm', '/main.dart.js', '/main.dart.js.map', '/commit.txt',
  '/flutter_service_worker.js', '/flutter_bootstrap.js', '/version.json', '/manifest.json',
  '/.well-known/assetlinks.json', '/somewhere/else.png', '/nextdoor', '/next.png', '/x/next/',
  '/next-msaax', '/x/next-msaa/',
];
const pagesOf = (name) => [`/${name}`, `/${name}/`, `/${name}/join/ABCD`, `/${name}/join/ABCD/`];
const pathsOf = (name) => [
  ...pagesOf(name), `/${name}/index.html`, `/${name}/main.dart.js`, `/${name}/main.dart.wasm`,
  `/${name}/canvaskit/skwasm.wasm`, `/${name}/assets/x.png`, `/${name}/commit.txt`,
  `/${name}/gone.png`,
];

test('vercel.json has each try-it link of tool/try_it_build.sh, and no other', () => {
  assert.ok(LINKS.length > 0, 'the list in tool/try_it_build.sh');
  const rewrites = config.rewrites.filter(linkOf);
  const headers = config.headers.filter(linkOf);
  for (const { name, headers: declared } of LINKS) {
    const own = (r) => linkOf(r).name === name;
    assert.deepStrictEqual(
      rewrites.filter(own),
      [{ source: `/${name}{/((?!assets/|.*\\.[A-Za-z0-9]+$).*)}?`, destination: `/${name}/index.html` }],
      `${name}: one rewrite of its pages to its own index.html`,
    );
    const wanted = Object.entries(declared).map(([key, value]) => ({ key, value }));
    assert.deepStrictEqual(
      headers.filter(own),
      wanted.length ? [{ source: `/${name}{/(.*)}?`, headers: wanted }] : [],
      `${name}: the headers its line declares`,
    );
  }
  const last = config.rewrites[config.rewrites.length - 1];
  assert.strictEqual(last.destination, '/index.html', 'the default rewrite comes after the links');
  assert.strictEqual(rewrites.length, config.rewrites.length - 1, 'every other rewrite is a link');
  assert.strictEqual(config.redirects.filter(linkOf).length, 0);
});

test('the try-it links leave every other address answered as before', () => {
  for (const url of DEFAULT_PATHS) {
    assert.deepStrictEqual(resolve(routes, url, exists), resolve(before, url, exists), url);
  }
});

// The default app draws with WebAssembly on its own thread, which needs the page
// cross-origin isolated; the Android link file and the download redirect are not the app.
const ISOLATED = {
  'Cross-Origin-Opener-Policy': 'same-origin',
  'Cross-Origin-Embedder-Policy': 'credentialless',
};
const NOT_THE_APP = ['/.well-known/assetlinks.json', '/app'];

test('the default app is cross-origin isolated, everywhere but its Android files', () => {
  for (const url of [...DEFAULT_PATHS, '/main.dart.wasm', '/main.dart.mjs', '/canvaskit/skwasm.wasm']) {
    const { headers } = resolve(routes, url, exists);
    const want = NOT_THE_APP.includes(url) ? {} : ISOLATED;
    for (const key of ISOLATION) assert.strictEqual(headers[key], want[key], `${url} ${key}`);
  }
});

test('a try-it link has the isolation headers its line declares, no other', () => {
  for (const { name, headers: declared } of LINKS) {
    for (const url of pathsOf(name)) {
      const { headers } = resolve(routes, url, exists);
      for (const key of ISOLATION) assert.strictEqual(headers[key], declared[key], `${url} ${key}`);
    }
  }
});

test('an address of the old /next/ and /next-msaa/ links opens the same place in the app', () => {
  for (const [from, to] of [
    ['/next', '/'], ['/next/', '/'], ['/next/join/ABCD', '/join/ABCD'],
    ['/next-msaa', '/'], ['/next-msaa/', '/'], ['/next-msaa/join/ABCD', '/join/ABCD'],
  ]) {
    const { redirect } = resolve(routes, from, exists);
    assert.ok(redirect, from);
    assert.strictEqual(redirect.status, 307, from);
    assert.strictEqual(redirect.location, to, from);
  }
});

test('each try-it link is its own app, its files served as they are, a missing one a 404', () => {
  for (const { name } of LINKS) {
    for (const url of pagesOf(name)) {
      assert.strictEqual(resolve(routes, url, exists).file, `/${name}/index.html`, url);
    }
    for (const url of [
      `/${name}/main.dart.js`, `/${name}/canvaskit/skwasm.wasm`, `/${name}/assets/x.png`, `/${name}/commit.txt`,
    ]) {
      assert.strictEqual(resolve(routes, url, exists).file, url, url);
    }
    const unbuilt = (p) => exists(p) && !p.startsWith(`/${name}/`);
    assert.strictEqual(resolve(routes, `/${name}/commit.txt`, unbuilt).notFound, true,
      `/${name}/commit.txt of a link that was not built is a 404, never a page`);
    for (const f of ['gone.png', 'canvaskit/gone.wasm', 'flutter_service_worker.js']) {
      assert.strictEqual(resolve(routes, `/${name}/${f}`, exists).notFound, true, `/${name}/${f}`);
    }
  }
});

test('every file under a try-it link is revalidated on each load', () => {
  for (const { name } of LINKS) {
    for (const url of pathsOf(name).filter((u) => !u.endsWith('/gone.png'))) {
      assert.strictEqual(resolve(routes, url, exists).headers['Cache-Control'], 'no-cache', url);
    }
  }
});
