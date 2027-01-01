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
async function install(text, { ran, broken = false, unreadable = false, left = [] } = {}) {
  const handlers = {};
  const asked = [];
  const kept = { 'flutter-temp-cache': left };
  const caches = {
    delete: async (name) => delete kept[name],
    open: async (name) => ({
      addAll: async (requests) => {
        asked.push(...requests);
        (kept[name] ??= []).push(...requests.map((r) => r.url));
      },
    }),
    match: async (key, { cacheName } = {}) => {
      if (broken) throw new Error('SecurityError');
      if (!ran || key !== '/mv-ran-build' || cacheName !== 'mv-ran-build') return undefined;
      return { text: async () => { if (unreadable) throw new Error('evicted'); return ran; } };
    },
  };
  const self = { addEventListener: (name, run) => { handlers[name] = run; }, skipWaiting() {} };
  class Request { constructor(url, init) { this.url = url; this.cache = init.cache; } }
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
function phone({ held = {}, untagged = [], server = {}, stores = new Map(), full = [], noCaches = false, writing = null } = {}) {
  const asked = [];
  const at = (key) => new URL(typeof key === 'string' ? key : key.url, `${ORIGIN}/`).href;
  const answer = (text, tag = `W/"${md5(text)}"`) => ({ ok: true, status: 200, text, headers: { get: (h) => (h === 'ETag' ? tag : null) }, clone: () => answer(text, tag), json: async () => JSON.parse(text) });
  const cacheOf = (kept) => ({
    match: async (key) => kept.get(at(key)),
    put: async (key, response) => {
      await writing;
      if (full.includes(new URL(at(key)).pathname.slice(1))) throw new Error('QuotaExceededError');
      kept.set(at(key), response);
    },
    delete: async (key) => kept.delete(at(key)),
    keys: async () => [...kept.keys()].map((url) => ({ url })),
  });
  const caches = {
    open: async (name) => {
      if (noCaches) throw new Error('SecurityError');
      if (!stores.has(name)) stores.set(name, new Map());
      return cacheOf(stores.get(name));
    },
    delete: async (name) => stores.delete(name),
  };
  const fetch = async (key, init = {}) => {
    const name = at(key).slice(ORIGIN.length + 1) || '/';
    if (init.cache === 'only-if-cached') {
      assert.equal(init.mode, 'same-origin', 'the browser refuses it in any other mode');
      if (!(name in held)) throw new TypeError('Failed to fetch');
      return untagged.includes(name) ? answer(held[name], null) : answer(held[name]);
    }
    asked.push(name);
    if (!(name in server)) throw new TypeError('Failed to fetch');
    return answer(server[name]);
  };
  const run = (text) => {
    const handlers = {};
    const self = { addEventListener: (name, does) => { handlers[name] = does; }, skipWaiting() {}, location: { origin: ORIGIN }, clients: { claim() {} } };
    class Response { constructor(body) { return answer(body); } }
    vm.runInNewContext(text, { self, caches, fetch, Response, console: { error() {} } });
    const fire = async (name, event) => {
      let work;
      handlers[name]({ ...event, waitUntil: (w) => { work = w; }, respondWith: (w) => { work = w; } });
      return work;
    };
    return {
      activate: () => fire('activate', {}),
      say: (data) => fire('message', { data }),
      open: (name) => fire('fetch', { request: new Request(at(name)) }),
      // The same, with what the browser is asked to stay up for once the answer is out.
      openAndHold: async (name) => {
        const held = [];
        let answered;
        handlers.fetch({
          request: new Request(at(name)),
          respondWith: (w) => { answered = w; },
          waitUntil: (w) => { held.push(w); },
        });
        return { text: (await answered).text, held };
      },
    };
  };
  const kept = () => Object.fromEntries([...(stores.get('flutter-app-cache') ?? [])].map(([url, r]) => [url.slice(ORIGIN.length + 1) || '/', r.text]));
  return { run, kept, asked, stores };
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

// Real Request and Response streams. Cache Storage only commits a completed body.
function pictures({ stored, replies = [], denied = false, signals = AbortSignal } = {}) {
  const handlers = {};
  const self = { location: { origin: ORIGIN }, addEventListener(name, fn) { handlers[name] = fn; } };
  const network = [];
  let reads = 0;
  const cache = {
    match: async () => { reads++; return stored?.clone(); },
    put: async (_, value) => { stored = new Response(await value.arrayBuffer(), value); },
  };
  const caches = { async open() { if (denied) throw new Error('denied'); return cache; } };
  const fetch = async (request, options) => {
    network.push(new Request(request, options));
    if (!replies.length) throw new Error('offline');
    return replies.shift();
  };
  vm.runInNewContext(built(), { self, caches, fetch, AbortSignal: signals });
  async function open(init = {}, url = ORIGIN + '/assets/a.webp') {
    const request = new Request(url, init);
    const held = [];
    let reply;
    handlers.fetch({
      request,
      respondWith: (work) => { reply = work; },
      waitUntil: (work) => held.push(work),
    });
    const response = await reply;
    return { request, response, saved: Promise.all(held) };
  }
  return { open, network, reads: () => reads, kept: () => stored?.clone().text() };
}

const asPicture = (bytes) => new Response(bytes, { headers: { 'Content-Type': 'image/webp' } });

test('a decoder retry bypasses both caches once, even for a plausible but damaged file', async () => {
  for (const bad of ['<html>sign in</html>', 'RIFF0123WEBPVP8L']) {
    const w = pictures({ stored: asPicture(bad), replies: [asPicture('fresh')] });
    assert.equal(await (await w.open()).response.text(), bad);
    assert.deepEqual(w.network, []);
    const retry = await w.open({ cache: 'reload' });
    assert.equal(w.reads(), 1);
    assert.equal(w.network[0].url, retry.request.url);
    assert.equal(w.network[0].cache, 'reload');
    assert.equal(await retry.response.text(), 'fresh');
    await retry.saved;
    assert.equal(await (await w.open()).response.text(), 'fresh');
    assert.equal(w.network.length, 1);
  }
});

test('partial, failed and HTML responses never replace a stored picture', async () => {
  const w = pictures({ stored: asPicture('before'), replies: [
    new Response('no', { status: 404 }),
    new Response('part', { status: 206 }),
    new Response('part', { headers: { 'Content-Range': 'bytes 0-3/100' } }),
    new Response('<html>', { headers: { 'Content-Type': 'text/html; charset=UTF-8' } }),
  ] });
  for (let i = 0; i < 4; i++) await (await w.open({ cache: 'reload' })).saved;
  await assert.rejects(w.open({ cache: 'reload' }), /offline/);
  assert.equal(await w.kept(), 'before');
  assert.equal(w.reads(), 0);
});

test('a stalled picture can be aborted after headers without poisoning the stored one', async () => {
  let body;
  const stream = new ReadableStream({ start(controller) { body = controller; } });
  const w = pictures({ stored: asPicture('before'), replies: [asPicture(stream)] });
  const stop = new AbortController();
  const retry = await w.open({ cache: 'reload', signal: stop.signal });
  assert.equal(retry.response.bodyUsed, false);
  w.network[0].signal.addEventListener('abort', () => body.error(new Error('aborted')));
  stop.abort();
  await assert.rejects(retry.response.text(), /aborted/);
  await retry.saved;
  assert.equal(await w.kept(), 'before');
});

test('art draws and retries even when Cache Storage is unavailable', async () => {
  const w = pictures({ denied: true, replies: [asPicture('first'), asPicture('next')] });
  assert.equal(await (await w.open()).response.text(), 'first');
  assert.equal(await (await w.open({ cache: 'reload' })).response.text(), 'next');
  assert.deepEqual(w.network.map((r) => r.cache), ['default', 'reload']);
});

test('leave ranges and other origins to the browser, and the app shell in the cache', async () => {
  const w = pictures({ stored: asPicture('stored') });
  assert.equal((await w.open({ headers: { Range: 'bytes=0-3' } })).response, undefined);
  assert.equal((await w.open({}, 'https://y.test/assets/a.webp')).response, undefined);
  const shell = await w.open({ cache: 'reload' }, ORIGIN + '/main.dart.js');
  assert.equal(await shell.response.text(), 'stored');
  assert.equal(w.reads(), 1);
  assert.deepEqual(w.network, []);
});

test('the worker bounds a stalled copy even if the client abort never reaches it', async () => {
  let body;
  const stream = new ReadableStream({ start(controller) { body = controller; } });
  const limit = new AbortController();
  const signals = {
    timeout(ms) { assert.equal(ms, 10000); return limit.signal; },
    any: (list) => AbortSignal.any(list),
  };
  const w = pictures({ signals, replies: [asPicture(stream)] });
  const pending = await w.open();
  w.network[0].signal.addEventListener('abort', () => body.error(new Error('deadline')));
  limit.abort();
  await assert.rejects(pending.response.text(), /deadline/);
  await pending.saved;
  assert.equal(pending.request.signal.aborted, false);
});

test('older workers can reload a failed webp without AbortSignal.any', async () => {
  const w = pictures({ signals: {}, replies: [asPicture('new bytes')] });
  const result = await w.open({ cache: 'reload' });
  assert.equal(await result.response.text(), 'new bytes');
  await result.saved;
  assert.equal(await w.kept(), 'new bytes');
});
