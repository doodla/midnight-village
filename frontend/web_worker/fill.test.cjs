// node --test web_worker/fill.test.cjs (run by tool/web_smoke/run.sh, before the smoke)
'use strict';
const assert = require('node:assert/strict');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const test = require('node:test');
const vm = require('node:vm');
const { worker } = require('./fill.cjs');

const md5 = (text) => crypto.createHash('md5').update(text).digest('hex');

function build(extra = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'fill-'));
  const files = {
    'index.html': '<html>',
    'main.dart.js': 'main',
    'main.dart.js.map': 'map',
    'flutter_bootstrap.js': 'boot',
    'flutter_service_worker.js': 'Flutter stub: registration.unregister()',
    '.last_build_id': 'x',
    '.well-known/assetlinks.json': '[]',
    'assets/FontManifest.json': '[]',
    'canvaskit/a.part.js.map': 'map',
    ...extra,
  };
  for (const [name, text] of Object.entries(files)) {
    fs.mkdirSync(path.dirname(path.join(dir, name)), { recursive: true });
    fs.writeFileSync(path.join(dir, name), text);
  }
  return dir;
}

const between = (text, start, end) => text.slice(text.indexOf(start) + start.length, text.indexOf(end, text.indexOf(start)));
const resources = (text) => JSON.parse(between(text, 'const RESOURCES = ', ';\n'));
const core = (text) => JSON.parse(between(text, 'const CORE = ', ';\n'));

test('every file of the build is listed with its md5, and / is index.html', () => {
  const text = worker(build());
  assert.deepEqual(resources(text), {
    '.well-known/assetlinks.json': md5('[]'),
    '/': md5('<html>'),
    'assets/FontManifest.json': md5('[]'),
    'flutter_bootstrap.js': md5('boot'),
    'index.html': md5('<html>'),
    'main.dart.js': md5('main'),
  });
  assert.match(text, /"main\.dart\.js": "[0-9a-f]+"/, 'the smoke edits this line for each deploy');
});

test('a first visit caches the shell; a WebAssembly build its two files too', () => {
  assert.deepEqual(core(worker(build())), ['main.dart.js', 'index.html', 'flutter_bootstrap.js', 'assets/FontManifest.json']);
  const wasm = core(worker(build({ 'main.dart.wasm': 'w', 'main.dart.mjs': 'm' })));
  assert.deepEqual(wasm.slice(0, 3), ['main.dart.js', 'main.dart.wasm', 'main.dart.mjs']);
});

test("it is our worker, filled, never Flutter's stub that removes itself", () => {
  const text = worker(build());
  assert.ok(!text.includes('$$'), 'a placeholder is left');
  assert.ok(!text.includes('unregister'));
  assert.match(text, /self\.addEventListener\("fetch"/);
});

test('a folder that is not a web build, or a template without its places, is refused', () => {
  assert.throws(() => worker(fs.mkdtempSync(path.join(os.tmpdir(), 'fill-'))), /not a web build/);
  assert.throws(() => worker(build(), 'const RESOURCES = {};'), /has no \$\$RESOURCES_MAP/);
});

// The worker as the browser installs it, over the caches the phone holds: what it downloads.
async function install(text, { ran, broken = false, unreadable = false, left = [], holds = {}, before = holds, lost = [] } = {}) {
  const handlers = {};
  const asked = [];
  const kept = { 'flutter-temp-cache': left };
  const caches = {
    delete: async (name) => delete kept[name],
    open: async (name) => ({
      addAll: async (requests) => {
        asked.push(...requests);
        if (requests.some((r) => lost.includes(r.url))) throw new TypeError('Failed to fetch');
        (kept[name] ??= []).push(...requests.map((r) => r.url));
      },
      async add(request) { return this.addAll([request]); },
    }),
    match: async (key, { cacheName } = {}) => {
      if (broken) throw new Error('SecurityError');
      if (cacheName === 'flutter-app-manifest') return { json: async () => before };
      if (cacheName === 'flutter-app-cache') return holds[key];
      if (!ran || key !== '/mv-ran-build' || cacheName !== 'mv-ran-build') return undefined;
      return { text: async () => { if (unreadable) throw new Error('evicted'); return ran; } };
    },
  };
  const self = { addEventListener: (name, run) => { handlers[name] = run; }, skipWaiting() {} };
  class Request { constructor(url, init = {}) { this.url = url; this.cache = init.cache; } }
  vm.runInNewContext(text, { self, caches, Request, console });
  let done;
  handlers.install({ waitUntil: (work) => { done = work; } });
  await done;
  asked.kept = kept['flutter-temp-cache'];
  return asked;
}

const CODE = /^main\.dart\./;
const codeOf = async (text, phone) => (await install(text, phone)).map((r) => r.url).filter((url) => CODE.test(url));
const both = () => worker(build({ 'main.dart.wasm': 'w', 'main.dart.mjs': 'm' }));

test('an install downloads the code of the build this phone runs, never the other', async () => {
  assert.deepEqual(await codeOf(both(), { ran: 'wasm' }), ['main.dart.wasm', 'main.dart.mjs']);
  assert.deepEqual(await codeOf(both(), { ran: 'js' }), ['main.dart.js']);
});

test('a build with its WebAssembly compressed: the install downloads the small file only', async () => {
  const text = worker(build({ 'main.dart.wasm': 'w', 'main.dart.wasm.br': 'b', 'main.dart.mjs': 'm' }));
  assert.deepEqual(await codeOf(text, { ran: 'wasm' }), ['main.dart.wasm.br', 'main.dart.mjs']);
  assert.deepEqual(await codeOf(text, { ran: 'js' }), ['main.dart.js']);
});

test('a phone that holds the plain WebAssembly, unchanged, is not sent the compressed one as well', async () => {
  const text = worker(build({ 'main.dart.wasm': 'w', 'main.dart.wasm.br': 'b', 'main.dart.mjs': 'm' }));
  const plain = { 'main.dart.wasm': md5('w') };
  assert.deepEqual(await codeOf(text, { ran: 'wasm', holds: plain }), ['main.dart.mjs']);
  for (const phone of [{ holds: { 'main.dart.wasm': md5('older') } }, { holds: {}, before: plain }]) {
    assert.deepEqual(await codeOf(text, { ran: 'wasm', ...phone }), ['main.dart.wasm.br', 'main.dart.mjs']);
  }
});

test('a compressed file that cannot be fetched: the install takes the plain one, and ends with one of them or not at all', async () => {
  const text = worker(build({ 'main.dart.wasm': 'w', 'main.dart.wasm.br': 'b', 'main.dart.mjs': 'm' }));
  const asked = await install(text, { ran: 'wasm', lost: ['main.dart.wasm.br'] });
  assert.deepEqual(asked.kept.filter((url) => CODE.test(url)).sort(), ['main.dart.mjs', 'main.dart.wasm']);
  assert.ok(asked.every((r) => r.cache === 'no-cache'));
  for (const lost of [['main.dart.wasm.br', 'main.dart.wasm'], ['main.dart.mjs'], ['index.html']]) {
    await assert.rejects(install(text, { ran: 'wasm', lost }), /Failed to fetch/);
  }
});

test('a phone whose build is not known gets both', async () => {
  const all = ['main.dart.js', 'main.dart.wasm', 'main.dart.mjs'];
  assert.deepEqual(await codeOf(both()), all);
  assert.deepEqual(await codeOf(both(), { ran: 'other' }), all);
  assert.deepEqual(await codeOf(both(), { ran: 'wasm', broken: true }), all);
  assert.deepEqual(await codeOf(both(), { ran: 'wasm', unreadable: true }), all);
});

test('a deploy with no WebAssembly build still gives its code to a phone that ran one', async () => {
  assert.deepEqual(await codeOf(worker(build()), { ran: 'wasm' }), ['main.dart.js']);
});

test("an earlier deploy's install that never took over leaves nothing in this one's", async () => {
  const { kept } = await install(both(), { ran: 'wasm', left: ['main.dart.js'] });
  assert.ok(!kept.includes('main.dart.js'), "the old deploy's code would be kept as this one's");
});

test('the rest of the shell is always in, and a file the phone holds unchanged is not sent again', async () => {
  const asked = await install(both(), { ran: 'wasm' });
  assert.deepEqual(asked.map((r) => r.url).filter((url) => !CODE.test(url)), ['index.html', 'flutter_bootstrap.js', 'assets/FontManifest.json']);
  assert.ok(asked.every((r) => r.cache === 'no-cache'), 'asked of the server each time, answered 304 when unchanged');
});

// The worker on a phone: its caches, and the browser's own copies of what a first visit loaded
// (`held`: name to text). A copy's ETag is its MD5, as on our host.
const ORIGIN = 'https://x.test';
const notHeld = () => { throw new TypeError('Failed to fetch'); };
function phone({ held = {}, untagged = [], strong = [], cut = [], damaged = [], unheld = notHeld, server = {}, stores = new Map(), full = [], noCaches = false, writing = null } = {}) {
  const asked = [];
  const signals = [];
  const limits = [];
  const at = (key) => new URL(typeof key === 'string' ? key : key.url, `${ORIGIN}/`).href;
  const answer = (text, tag = `W/"${md5(text)}"`) => ({ ok: true, text, headers: { get: (h) => (h === 'ETag' ? tag : null) }, clone: () => answer(text, tag), json: async () => JSON.parse(text) });
  const cacheOf = (kept) => ({
    match: async (key) => kept.get(at(key)),
    put: async (key, response) => {
      await writing;
      if (full.includes(new URL(at(key)).pathname.slice(1))) throw new Error('QuotaExceededError');
      if (response.cut) throw new TypeError('network error');
      kept.set(at(key), response);
    },
    delete: async (key) => kept.delete(at(key)),
    keys: async () => [...kept.keys()].map((url) => ({ url })),
    async add(request) { return this.addAll([request]); },
    async addAll(requests) {
      const answers = await Promise.all(requests.map((request) => fetch(request)));
      await Promise.all(requests.map((request, i) => this.put(request, answers[i])));
    },
  });
  const caches = {
    open: async (name) => {
      if (noCaches) throw new Error('SecurityError');
      if (!stores.has(name)) stores.set(name, new Map());
      return cacheOf(stores.get(name));
    },
    delete: async (name) => stores.delete(name),
    match: async (key, { cacheName }) => stores.get(cacheName)?.get(at(key)),
  };
  const fetch = async (key, init = {}) => {
    const name = at(key).slice(ORIGIN.length + 1) || '/';
    if (init.cache === 'only-if-cached') {
      assert.equal(init.mode, 'same-origin', 'the browser refuses it in any other mode');
      signals.push(init.signal);
      if (!(name in held)) return unheld(init);
      const tag = untagged.includes(name) ? null : `${strong.includes(name) ? '' : 'W/'}"${md5(held[name])}"`;
      return { ...answer(damaged.includes(name) ? 'damaged' : held[name], tag), cut: cut.includes(name) };
    }
    asked.push(name);
    if (!(name in server)) throw new TypeError('Failed to fetch');
    return answer(server[name]);
  };
  const run = (text) => {
    const handlers = {};
    const self = { addEventListener: (name, does) => { handlers[name] = does; }, skipWaiting() {}, location: { origin: ORIGIN }, clients: { claim() {} } };
    class Response { constructor(body) { return answer(body); } }
    class Request { constructor(url, init = {}) { this.url = url; this.cache = init.cache ?? 'default'; } }
    vm.runInNewContext(text, { self, caches, fetch, Request, Response, AbortController, clearTimeout, setTimeout: (run, ms) => { limits.push(ms); return setTimeout(run, ms / 100); }, console: { error() {} } });
    const fire = async (name, event) => {
      let work;
      handlers[name]({ ...event, waitUntil: (w) => { work = w; }, respondWith: (w) => { work = w; } });
      return work;
    };
    return {
      install: () => fire('install', {}),
      activate: () => fire('activate', {}),
      say: (data) => fire('message', { data }),
      open: (name, cache = 'default') => fire('fetch', { request: { method: 'GET', url: at(name), cache } }),
      // The same, with what the browser is asked to stay up for once the answer is out.
      openAndHold: async (name) => {
        const held = [];
        let answered;
        handlers.fetch({
          request: { method: 'GET', url: at(name) },
          respondWith: (w) => { answered = w; },
          waitUntil: (w) => { held.push(w); },
        });
        return { text: (await answered).text, held };
      },
    };
  };
  const kept = () => Object.fromEntries([...(stores.get('flutter-app-cache') ?? [])].map(([url, r]) => [url.slice(ORIGIN.length + 1) || '/', r.text]));
  return { run, kept, asked, stores, signals, limits };
}

const ART = { 'assets/a.webp': 'a', 'assets/b.webp': 'b', 'assets/c.webp': 'c' };
const built = (extra) => worker(build({ ...ART, ...extra }));

test('what a first visit loaded is kept, page included, and the network is never asked', async () => {
  const p = phone({ held: { '/': '<html>', 'assets/a.webp': 'a', 'assets/b.webp': 'b' } });
  const w = p.run(built());
  await w.activate();
  await w.say({ keep: ['/', 'assets/a.webp', 'assets/b.webp'] });
  assert.deepEqual(p.kept(), { '/': '<html>', 'assets/a.webp': 'a', 'assets/b.webp': 'b' }, 'only what was named, never the whole build');
  assert.deepEqual(p.asked, []);
});

test("another build's page asks for a plain file held compressed: it gets the held one, unless that has just failed", async () => {
  const p = phone({ server: { 'main.dart.wasm.br': 'small', 'main.dart.wasm': 'plain', 'canvaskit/a.wasm': 'a' } });
  const w = p.run(built({ 'main.dart.wasm': 'plain', 'main.dart.wasm.br': 'small', 'canvaskit/a.wasm': 'a' }));
  await w.activate();
  await w.open('main.dart.wasm.br');
  assert.equal((await w.open('main.dart.wasm')).text, 'small');
  assert.equal((await w.open('canvaskit/a.wasm')).text, 'a');
  assert.deepEqual(p.asked, ['main.dart.wasm.br', 'canvaskit/a.wasm']);
  assert.equal((await w.open('main.dart.wasm', 'no-cache')).text, 'plain');
});

const PACKED = { 'main.dart.wasm': 'plain', 'main.dart.wasm.br': 'small', 'main.dart.mjs': 'm' };

test('a compressed file that arrived is kept by the name the page gives it, the plain one not asked for', async () => {
  const p = phone({ held: { 'main.dart.wasm.br': 'small' } });
  const w = p.run(built(PACKED));
  await w.activate();
  await w.say({ keep: ['main.dart.wasm.br'] });
  assert.deepEqual(p.kept(), { 'main.dart.wasm.br': 'small' });
  assert.deepEqual(p.asked, []);
});

test('one the page refused on a first visit gives its place to the plain one, though the install brought it', async () => {
  const p = phone({ held: PACKED });
  const w = p.run(built(PACKED));
  await w.activate();
  p.stores.set('flutter-app-cache', new Map([[`${ORIGIN}/main.dart.wasm.br`, { text: 'small' }]]));
  await w.say({ keep: ['main.dart.mjs', 'main.dart.wasm'] });
  assert.deepEqual(p.kept(), { 'main.dart.mjs': 'm', 'main.dart.wasm': 'plain' });
});

test('a refused one and its plain one named apart, whichever comes first: the plain one alone is kept', async () => {
  for (const order of [['main.dart.wasm.br', 'main.dart.wasm'], ['main.dart.wasm', 'main.dart.wasm.br']]) {
    const p = phone({ held: PACKED });
    const w = p.run(built(PACKED));
    await w.activate();
    for (const name of order) await w.say({ keep: [name] });
    assert.deepEqual(p.kept(), { 'main.dart.wasm': 'plain' });
  }
});

test('a refused one named while the plain one is still being written is not kept', async () => {
  let written;
  const p = phone({ held: { 'main.dart.wasm.br': 'small' }, server: PACKED, writing: new Promise((done) => { written = done; }) });
  const w = p.run(built(PACKED));
  await w.open('main.dart.wasm', 'no-cache');
  const keeping = w.say({ keep: ['main.dart.wasm.br'] });
  await new Promise((done) => setImmediate(done));
  written();
  await keeping;
  assert.deepEqual(p.kept(), { 'main.dart.wasm': 'plain' });
});

test('one the page refuses on a later visit is dropped, even while its copy is still being written', async () => {
  for (const slow of [false, true]) {
    let written = () => {};
    const writing = slow ? new Promise((done) => { written = done; }) : null;
    const p = phone({ server: PACKED, writing });
    const w = p.run(built(PACKED));
    await w.open('main.dart.wasm.br');
    await w.open('main.dart.wasm', 'no-cache');
    assert.equal(Object.keys(p.kept()).length, slow ? 0 : 1);
    written();
    await new Promise((done) => setImmediate(done));
    assert.deepEqual(p.kept(), { 'main.dart.wasm': 'plain' });
  }
});

test("a release between the page and its worker: the old build's copy is never kept as the new one's", async () => {
  const p = phone({ held: { '/': '<html>', 'assets/a.webp': 'a', 'assets/b.webp': 'b' }, server: { 'assets/a.webp': 'new' } });
  const w = p.run(built({ 'index.html': '<html new>', 'assets/a.webp': 'new' }));
  await w.activate();
  await w.say({ keep: ['/', 'assets/a.webp', 'assets/b.webp'] });
  assert.deepEqual(p.kept(), { 'assets/b.webp': 'b' });
  assert.equal((await w.open('assets/a.webp')).text, 'new');
});

test('a release after the keeping drops what it changed and leaves the rest', async () => {
  const p = phone({ held: ART });
  const old = p.run(built());
  await old.activate();
  await old.say({ keep: Object.keys(ART) });
  await p.run(built({ 'assets/a.webp': 'new' })).activate();
  assert.deepEqual(p.kept(), { 'assets/b.webp': 'b', 'assets/c.webp': 'c' });
});

test('a copy with no ETag cannot be told to be this build\'s, and is not kept', async () => {
  const p = phone({ held: ART, untagged: ['assets/a.webp'] });
  const w = p.run(built());
  await w.activate();
  await w.say({ keep: Object.keys(ART) });
  assert.deepEqual(p.kept(), { 'assets/b.webp': 'b', 'assets/c.webp': 'c' });
});

test('a file the browser no longer holds, or that does not fit, loses only itself', async () => {
  const p = phone({ held: { 'assets/b.webp': 'b', 'assets/c.webp': 'c' }, full: ['assets/b.webp'] });
  const w = p.run(built());
  await w.activate();
  await w.say({ keep: Object.keys(ART) });
  assert.deepEqual(p.kept(), { 'assets/c.webp': 'c' });
  assert.deepEqual(p.asked, [], 'what is not held is not downloaded: the next visit asks for it if it needs it');
});

test("a name that is not the build's is left alone, and so is any other message", async () => {
  const p = phone({ held: { 'commit.txt': 'x', ...ART } });
  const w = p.run(built());
  await w.activate();
  await w.say({ keep: ['commit.txt', 'https://y.test/z.js', ''] });
  for (const other of [undefined, null, 'keep', {}, { keep: 'assets/a.webp' }]) await w.say(other);
  assert.deepEqual(p.kept(), {});
});

test('a file kept already is not written again', async () => {
  const p = phone({ held: ART, server: ART, full: [] });
  const w = p.run(built());
  await w.activate();
  await w.open('assets/a.webp');
  const first = p.stores.get('flutter-app-cache').get(`${ORIGIN}/assets/a.webp`);
  await w.say({ keep: ['assets/a.webp'] });
  assert.equal(p.stores.get('flutter-app-cache').get(`${ORIGIN}/assets/a.webp`), first);
});

test('a phone that keeps no caches: the keeping ends quietly', async () => {
  const p = phone({ held: ART, noCaches: true });
  await assert.doesNotReject(async () => p.run(built()).say({ keep: Object.keys(ART) }));
});

test('stopped half-way, what is in is whole and the next visit fetches and keeps the rest', async () => {
  const p = phone({ held: { 'assets/a.webp': 'a' }, server: ART });
  const w = p.run(built());
  await w.activate();
  await w.say({ keep: ['assets/a.webp'] });
  const next = p.run(built());
  for (const name of Object.keys(ART)) assert.equal((await next.open(name)).text, ART[name]);
  assert.deepEqual(p.asked, ['assets/b.webp', 'assets/c.webp']);
  assert.deepEqual(p.kept(), ART);
});

test('the answer never waits for the keeping, and the worker stays up until it is done', async () => {
  for (const name of ['', 'assets/a.webp']) {
    let written;
    const p = phone({ server: { '/': '<html>', ...ART }, writing: new Promise((done) => { written = done; }) });
    const { text, held } = await p.run(built()).openAndHold(name);
    assert.equal(text, name ? 'a' : '<html>');
    assert.deepEqual(p.kept(), {}, 'answered while the copy is still being written');
    assert.equal(held.length, 1, 'a page closed now would cut the keeping off');
    written();
    await Promise.all(held);
    assert.deepEqual(p.kept(), { [name || '/']: text });
  }
});

test('a phone with no room left still gets the file, the page too', async () => {
  for (const [name, text] of [['', '<html>'], ['assets/a.webp', 'a']]) {
    const p = phone({ server: { '/': '<html>', ...ART }, full: [name] });
    const answer = await p.run(built()).openAndHold(name);
    assert.equal(answer.text, text);
    await assert.doesNotReject(Promise.all(answer.held));
    assert.deepEqual(p.kept(), {});
  }
});

// WebAssembly out of the browser's own copy. `stored`: what Cache Storage holds, told apart by its text.
const SHELL = { '/': '<html>', 'index.html': '<html>', 'main.dart.js': 'main', 'flutter_bootstrap.js': 'boot', 'assets/FontManifest.json': '[]' };
const STORED = { 'main.dart.wasm.br': 'stored', 'main.dart.mjs': 'stored' };
const settled = () => new Promise((done) => setImmediate(done));
async function opened(phoneHas, stored = STORED) {
  const p = phone(phoneHas);
  const w = p.run(built(PACKED));
  await w.activate();
  p.stores.set('flutter-app-cache', new Map(Object.entries(stored).map(([name, text]) => [`${ORIGIN}/${name}`, { text }])));
  return { p, w };
}

test("WebAssembly is answered with the browser's own copy, its ETag weak or strong, with no network", async () => {
  for (const strong of [[], ['main.dart.wasm.br']]) {
    const { p, w } = await opened({ held: PACKED, strong });
    assert.equal((await w.open('main.dart.wasm.br')).text, 'small');
    assert.equal((await w.open('main.dart.mjs')).text, 'stored', 'no other file');
    assert.deepEqual(p.asked, []);
  }
});

test("no copy of the browser's, or not surely this build's: Cache Storage answers, with no network", async () => {
  const unsure = {
    'an error': {},
    'a 504': { unheld: () => ({ ok: false, headers: { get: () => `"${md5('small')}"` } }) },
    'another build': { held: { 'main.dart.wasm.br': 'older' } },
    'no ETag': { held: PACKED, untagged: ['main.dart.wasm.br'] },
  };
  for (const [name, has] of Object.entries(unsure)) {
    const { p, w } = await opened(has);
    assert.equal((await w.open('main.dart.wasm.br')).text, 'stored', name);
    assert.deepEqual(p.asked, [], name);
  }
});

test("the browser's cache stuck behind another request for the file: today's way in a moment, install too", async () => {
  const unheld = ({ signal }) => new Promise((_, no) => signal?.addEventListener('abort', () => no(signal.reason)));
  const { p, w } = await opened({ unheld });
  assert.equal((await w.open('main.dart.wasm.br')).text, 'stored');
  assert.deepEqual(p.asked, []);
  assert.deepEqual((await installed({ unheld, server: SERVER })).kept(), WHOLE);
});

test("the browser's cache is waited for a moment where Cache Storage has the file, longer where only the network has", async () => {
  const limitsOf = async (name, stored) => {
    const { p, w } = await opened({ server: PACKED }, stored);
    await w.open(name);
    return p.limits;
  };
  assert.deepEqual(await limitsOf('main.dart.wasm.br', STORED), [250]);
  assert.deepEqual(await limitsOf('main.dart.wasm', STORED), [250], 'held compressed');
  assert.deepEqual(await limitsOf('main.dart.wasm.br', {}), [1000]);
  assert.deepEqual((await installed({ server: SERVER })).limits, [1000]);
});

test("the time limit ends with the browser's answer: it never cuts the file off", async () => {
  const { p, w } = await opened({ held: PACKED });
  assert.equal((await w.open('main.dart.wasm.br')).text, 'small');
  await new Promise((done) => setTimeout(done, 50));
  assert.equal(p.signals[0].aborted, false);
});

test('held nowhere: WebAssembly is asked of the server and kept, and with no network it fails as any file', async () => {
  const { p, w } = await opened({ server: PACKED }, {});
  assert.equal((await w.open('main.dart.wasm.br')).text, 'small');
  await settled();
  assert.deepEqual(p.kept(), { 'main.dart.wasm.br': 'small' });
  const offline = await opened({}, {});
  await assert.rejects(offline.w.open('main.dart.wasm.br'), /Failed to fetch/);
});

test("answered with the browser's copy, a file Cache Storage has not got is kept there too, for when that copy goes", async () => {
  const { p, w } = await opened({ held: PACKED }, {});
  assert.equal((await w.open('main.dart.wasm.br')).text, 'small');
  await settled();
  assert.deepEqual(p.kept(), { 'main.dart.wasm.br': 'small' });
  assert.deepEqual(p.asked, []);
});

test("a page that asks past us goes past the browser's copy too, and a refused file is not answered with it", async () => {
  const { p, w } = await opened({ held: PACKED, server: { ...PACKED, 'main.dart.wasm.br': 'sent again' } });
  assert.equal((await w.open('main.dart.wasm', 'no-cache')).text, 'plain');
  assert.deepEqual(p.asked, ['main.dart.wasm']);
  assert.equal((await w.open('main.dart.wasm.br')).text, 'sent again');
  await settled();
  assert.deepEqual(p.kept(), { 'main.dart.mjs': 'stored', 'main.dart.wasm': 'plain' });
});

test("the browser's copy damaged, its ETag right: the page's own script gets the plain file in the same opening", async () => {
  const { p, w } = await opened({ held: PACKED, damaged: ['main.dart.wasm.br'], server: PACKED });
  const boot = fs.readFileSync(path.join(__dirname, '../web/flutter_bootstrap.js'), 'utf8');
  const asks = boot.slice(boot.indexOf('var MV_PACKED'), boot.indexOf('})();') + '})();'.length);
  const window = {
    fetch: async (name, { cache } = {}) => ({
      ...await w.open(name, cache), url: `${ORIGIN}/${name.replace(`${ORIGIN}/`, '')}`, headers: { get: () => 'application/wasm' },
    }),
  };
  const WebAssembly = {
    compileStreaming: async (source) => {
      const { text } = await source;
      if (text === 'damaged') throw new Error('CompileError');
      return text;
    },
  };
  const caches = { match: async (name) => p.kept()[name] };
  const navigator = { serviceWorker: { controller: {} } };
  vm.runInNewContext(asks, { window, WebAssembly, caches, navigator, console: { warn() {} } });
  assert.equal(await WebAssembly.compileStreaming(window.fetch('main.dart.wasm')), 'plain');
  assert.deepEqual(p.asked, ['main.dart.wasm']);
  await settled();
  assert.deepEqual(p.kept(), { 'main.dart.mjs': 'stored', 'main.dart.wasm': 'plain' }, 'the next opening uses the plain one');
});

const installed = async (has) => {
  const p = phone(has);
  const w = p.run(built(PACKED));
  await w.install();
  await w.activate();
  return { ...p, w };
};
const WHOLE = { 'main.dart.js': 'main', 'main.dart.wasm.br': 'small', 'main.dart.mjs': 'm', 'index.html': '<html>', 'flutter_bootstrap.js': 'boot', 'assets/FontManifest.json': '[]' };
const SERVER = { ...SHELL, ...PACKED };

test("the install fills Cache Storage, and asks for WebAssembly only when the browser's copy is not this build's", async () => {
  const has = await installed({ held: PACKED, server: SERVER });
  assert.deepEqual(has.kept(), WHOLE);
  assert.deepEqual(has.asked.filter((name) => name.includes('.wasm')), []);
  assert.ok(has.asked.includes('main.dart.mjs'), 'every other file is asked for');
  for (const held of [{}, { 'main.dart.wasm.br': 'older' }]) {
    const not = await installed({ held, server: SERVER });
    assert.deepEqual(not.kept(), WHOLE);
    assert.deepEqual(not.asked.filter((name) => name.includes('.wasm')), ['main.dart.wasm.br']);
  }
});

test("a browser's copy that breaks off while the install writes it is asked of the server", async () => {
  const p = await installed({ held: PACKED, cut: ['main.dart.wasm.br'], server: SERVER });
  assert.deepEqual(p.kept(), WHOLE);
  assert.deepEqual(p.asked.filter((name) => name.includes('.wasm')), ['main.dart.wasm.br']);
});

test("every copy of the browser's refused, the install still ends whole", async () => {
  const all = Object.keys(PACKED);
  for (const has of [{ untagged: all }, { cut: all }, { unheld: () => ({ ok: false, headers: { get: () => null } }), held: {} }]) {
    const p = await installed({ held: PACKED, server: SERVER, ...has });
    assert.deepEqual(p.kept(), WHOLE);
  }
});

test("a release while the browser holds the old build's copy: the new worker never installs or answers it", async () => {
  const held = { ...PACKED };
  const server = { ...SERVER };
  const p = phone({ held, server });
  const old = p.run(built(PACKED));
  await old.install();
  await old.activate();
  Object.assign(server, { 'main.dart.wasm': 'plain 2', 'main.dart.wasm.br': 'small 2', 'main.dart.mjs': 'm 2' });
  const next = p.run(built({ 'main.dart.wasm': 'plain 2', 'main.dart.wasm.br': 'small 2', 'main.dart.mjs': 'm 2' }));
  await next.install();
  await next.activate();
  for (const name of Object.keys(server)) delete server[name];
  assert.equal((await next.open('main.dart.wasm.br')).text, 'small 2');
  assert.equal((await next.open('main.dart.mjs')).text, 'm 2');
  held['main.dart.wasm.br'] = 'small 2';
  assert.equal((await old.open('main.dart.wasm.br')).text, 'small 2', "the old worker's page: Cache Storage, as before");
});
