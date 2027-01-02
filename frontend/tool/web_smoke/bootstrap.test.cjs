#!/usr/bin/env node
// web/flutter_bootstrap.js run as the page runs it, Flutter's loader a stand-in that
// records what it is asked: a WebAssembly build that fails to start (its load, or its
// engine's start, before its first picture) starts the JavaScript build at once (no
// timer), once, sets window.mvWasmStartFailed for the app's field summary, and is
// remembered until the next deploy. Run by `just web-smoke` before the build; the
// smoke opens real broken starts (fallback.cjs).
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const BOOTSTRAP = fs.readFileSync(path.join(__dirname, '../../web/flutter_bootstrap.js'), 'utf8')
  .replace('{{flutter_js}}', '')
  .replace('{{flutter_build_config}}', '');
const RAN = 'mv-ran-build';
const surfaced = [];
const built = (version) => BOOTSTRAP.replace('{{flutter_service_worker_version}}', JSON.stringify(version));

function storage(blocked) {
  const kept = new Map();
  if (blocked) return { get localStorage() { throw new Error('SecurityError'); } };
  return {
    kept,
    localStorage: {
      getItem: (k) => (kept.has(k) ? kept.get(k) : null),
      setItem: (k, v) => kept.set(k, String(v)),
      removeItem: (k) => kept.delete(k),
    },
  };
}

async function open({
  worker = false, launch = true, fails = 0, engine = 'starts', wasm = true, store = storage(), version = '1234',
  hints = [], phone = {}, opened = 'https://x.test/', loaded = [], tells = false, observes = true, namePage, at = '/', then, beforeStart = () => {},
} = {}) {
  const told = [];
  let takesOver;
  let observer;
  const site = 'https://x.test/';
  const list = [`${site}main.dart.${wasm ? 'mjs' : 'js'}`, ...loaded].map((name) => ({ name, workerStart: 0 }));
  const asked = [];
  const started = [];
  let failing = fails;
  let breaking = engine === 'starts' ? 0 : 1;
  const page = {
    launch,
    _flutter: {
      loader: {
        load(settings) {
          asked.push(settings);
          if (failing-- > 0) return Promise.reject(new Error('CompileError: wasm'));
          const broken = breaking-- > 0 ? engine : null;
          const runner = {
            runApp: () => (broken === 'runApp throws'
              ? Promise.reject(new Error('runApp')) : (started.push(settings.config ?? {}), Promise.resolve())),
          };
          if (settings.onEntrypointLoaded && broken !== 'never comes') {
            settings.onEntrypointLoaded({
              initializeEngine: () => (broken === 'engine throws'
                ? Promise.reject(new Error('initializeEngine')) : Promise.resolve(runner)),
            });
          }
          return Promise.resolve();
        },
      },
    },
    location: { origin: 'https://x.test', pathname: at.split('?')[0], search: at.slice(at.split('?')[0].length) },
    performance: {
      getEntriesByType: (type) => (type === 'navigation' ? [{ name: opened }] : [...list]),
    },
    PerformanceObserver: observes ? class {
      constructor(run) { this.run = run; }
      observe({ type, buffered }) {
        assert.deepStrictEqual([type, buffered], ['resource', true]);
        observer = (entries) => this.run({ getEntries: () => entries });
        const before = [...list];
        setImmediate(() => observer(before));
      }
    } : undefined,
    URL,
    document: {
      getElementById: (id) => (id === 'launch' && page.launch ? {} : null),
      createElement: (tag) => ({ tag }),
      head: { appendChild: (link) => hints.push(link) },
    },
    navigator: {
      serviceWorker: {
        controller: worker ? {} : null,
        register: async (url) => { phone.registered = { url, ran: phone.ran }; },
        addEventListener: (name, run, { once }) => {
          assert.deepStrictEqual([name, once], ['controllerchange', true]);
          takesOver = run;
        },
      },
    },
    Response: class { constructor(text) { this.text = text; } },
    caches: {
      open: async (name) => {
        if (phone.cachesBlocked) throw new Error('SecurityError');
        assert.strictEqual(name, RAN);
        return {
          put: async (key, response) => { assert.strictEqual(key, `/${RAN}`); phone.ran = response.text; },
          delete: async (key) => { assert.strictEqual(key, `/${RAN}`); delete phone.ran; },
        };
      },
    },
    console: { warn() {}, error: (e) => surfaced.push(e.message) },
  };
  Object.defineProperty(page, 'localStorage', { get: () => store.localStorage });
  page.window = page;
  const heard = {};
  page.addEventListener = (kind, run) => { (heard[kind] ??= new Set()).add(run); };
  page.removeEventListener = (kind, run) => { heard[kind]?.delete(run); };
  if (namePage) page.mvNamePage = namePage;
  vm.createContext(page);
  surfaced.length = 0;
  vm.runInContext(built(version), page);
  const settle = async () => { for (let i = 0; i < 9; i++) await new Promise((done) => setImmediate(done)); };
  const plain = (x) => JSON.parse(JSON.stringify(x));
  // What the page tells its worker. A file's [workerStart] is over 0 when the worker served it.
  const visit = {
    said: () => plain(told.splice(0)),
    arrives: (...files) => {
      const entries = files.map((file) => ({ workerStart: 0, ...(typeof file === 'string' ? { name: site + file } : file) }));
      list.push(...entries);
      observer?.(entries);
      return entries;
    },
    empties: () => { list.length = 0; },
    taken: () => {
      assert.deepStrictEqual(told, [], 'nothing is said to a worker before it holds the page');
      page.navigator.serviceWorker.controller = { postMessage: (said) => told.push(said) };
      takesOver?.();
    },
    letGo: () => { page.navigator.serviceWorker.controller = null; },
  };
  await settle();
  beforeStart(visit);
  page.mvStarted?.();
  await settle();
  const fire = async (kind, event) => { for (const run of [...(heard[kind] ?? [])]) run(event); await settle(); };
  await then?.({ page, fire, settle });
  return { asked: plain(asked), started: plain(started), flagged: page.mvWasmStartFailed === true, ...(tells ? { visit } : {}) };
}

const JS = { config: { renderer: 'canvaskit' } };

test('the first load hints the fonts once, even on fallback, outside the worker cache', async () => {
  const fonts = require('../release_assets.json').files.filter((name) => name.endsWith('.ttf'));
  const files = ['FontManifest.json', 'fonts/MaterialIcons-Regular.otf', ...fonts];
  for (const options of [{}, { fails: 1 }, { wasm: false }]) {
    const hints = [];
    await open({ ...options, hints });
    assert.deepStrictEqual(hints.map((h) => h.href).sort(), files.map((f) => 'assets/' + f).sort());
    for (const { href, ...link } of hints) {
      assert.deepStrictEqual(link, {
        tag: 'link', rel: 'preload', as: 'fetch', crossOrigin: 'anonymous', fetchPriority: 'low',
      }, href);
    }
  }
  for (const options of [{ worker: true }, { version: null }]) {
    const hints = [];
    await open({ ...options, hints });
    assert.deepStrictEqual(hints, []);
  }
});

test('a WebAssembly build that fails to load starts the JavaScript one, once', async () => {
  const { asked, started } = await open({ fails: 1 });
  assert.deepStrictEqual(asked, [{}, JS]);
  assert.deepStrictEqual(started, [{ renderer: 'canvaskit' }]);
});

test('so does a returning phone, its worker checked first', async () => {
  const { asked } = await open({ worker: true, fails: 1 });
  assert.deepStrictEqual(asked, [{ serviceWorkerSettings: { serviceWorkerVersion: '1234' } }, JS]);
});

test('an engine that fails to start, or an app that fails to run, starts the JavaScript one, once', async () => {
  for (const engine of ['engine throws', 'runApp throws']) {
    const { asked, started, flagged } = await open({ engine });
    assert.deepStrictEqual(asked, [{}, JS], engine);
    assert.deepStrictEqual(started, [{ renderer: 'canvaskit' }], engine);
    assert.strictEqual(flagged, true, engine);
  }
});

test('the JavaScript build started in its place is flagged for the field summary', async () => {
  assert.strictEqual((await open({ fails: 1 })).flagged, true);
  assert.strictEqual((await open({ worker: true, fails: 1 })).flagged, true);
});

test('a start that works loads once, runs once, unflagged', async () => {
  assert.deepStrictEqual(await open(), { asked: [{}], started: [{}], flagged: false });
});

test('a failure after the first picture does not start a second app, unflagged', async () => {
  assert.deepStrictEqual(await open({ launch: false, fails: 1 }), { asked: [{}], started: [], flagged: false });
  const late = await open({ launch: false, engine: 'engine throws' });
  assert.deepStrictEqual(late.asked, [{}]);
  assert.strictEqual(late.flagged, false);
  assert.deepStrictEqual(surfaced, ['initializeEngine'], 'the failure is logged, never hidden');
});

test('a JavaScript build that fails is not a failed WebAssembly start', async () => {
  const store = storage();
  const { asked, flagged } = await open({ wasm: false, engine: 'engine throws', store });
  assert.deepStrictEqual(asked, [{}]);
  assert.strictEqual(flagged, false);
  assert.strictEqual(store.kept.size, 0);
});

test('a failed WebAssembly start is remembered: the next open goes straight to JavaScript, flagged', async () => {
  const store = storage();
  await open({ engine: 'engine throws', store });
  assert.deepStrictEqual(await open({ store }), { asked: [JS], started: [{ renderer: 'canvaskit' }], flagged: true });
  const back = await open({ worker: true, store });
  assert.deepStrictEqual(back.asked, [{ serviceWorkerSettings: { serviceWorkerVersion: '1234' }, ...JS }]);
});

test('a new build after a remembered failure tries WebAssembly again', async () => {
  const store = storage();
  await open({ fails: 1, store, version: '1234' });
  assert.deepStrictEqual(await open({ store, version: '5678' }), { asked: [{}], started: [{}], flagged: false });
});

test('only a real failure is remembered', async () => {
  const store = storage();
  await open({ store });
  await open({ launch: false, fails: 1, store });
  assert.strictEqual(store.kept.size, 0);
});

test('storage that cannot be read or written never stops the start', async () => {
  const store = storage(true);
  assert.deepStrictEqual(await open({ store }), { asked: [{}], started: [{}], flagged: false });
  const failed = await open({ engine: 'engine throws', store });
  assert.deepStrictEqual(failed.asked, [{}, JS]);
  assert.strictEqual(failed.flagged, true);
});

test('neither build came: the name page is told, and asked again the app starts as a first time', async () => {
  const store = storage();
  const told = [];
  const namePage = { lost: () => told.push('lost'), again: () => false };
  const { asked, started, flagged } = await open({
    fails: 2, store, namePage,
    then: async ({ page, settle }) => {
      assert.deepStrictEqual(told, ['lost']);
      assert.strictEqual(store.kept.size, 0, 'the line failed, not WebAssembly');
      page.mvAgain();
      await settle();
      assert.strictEqual(page.mvAgain, undefined);
    },
  });
  assert.deepStrictEqual(asked, [{}, JS, {}]);
  assert.deepStrictEqual(started, [{}]);
  assert.strictEqual(flagged, false);
});

test("the JavaScript build's file that does not come is heard, though Flutter's loader says nothing", async () => {
  const script = { target: { tagName: 'SCRIPT', src: 'https://x.test/main.dart.js' } };
  const { asked } = await open({
    wasm: false, engine: 'never comes',
    then: async ({ page, fire }) => {
      await fire('error', { target: { tagName: 'IMG', src: 'https://x.test/a.webp' } });
      assert.strictEqual(page.mvAgain, undefined);
      await fire('error', script);
      assert.strictEqual(typeof page.mvAgain, 'function');
      await fire('online');
      assert.strictEqual(page.mvAgain, undefined);
      await fire('online');
    },
  });
  assert.deepStrictEqual(asked, [{}, {}], 'back on a line it is asked for once, by itself');
});

test('back on a line, a name page that says so sends its own name again', async () => {
  let sent = 0;
  const namePage = { lost() {}, again: () => { sent += 1; return true; } };
  const { asked } = await open({ wasm: false, engine: 'engine throws', namePage, then: ({ fire }) => fire('online') });
  assert.strictEqual(sent, 1);
  assert.deepStrictEqual(asked, [{}]);
});

test('once the app has drawn, nothing is lost and nothing asked again', async () => {
  const { asked } = await open({
    wasm: false, launch: false, engine: 'engine throws',
    then: ({ page }) => assert.strictEqual(page.mvAgain, undefined),
  });
  assert.deepStrictEqual(asked, [{}]);
});

const URL_1234 = 'flutter_service_worker.js?v=1234';

test('the build that ran is noted, then a first visit registers the worker', async () => {
  for (const [wasm, ran] of [[true, 'wasm'], [false, 'js']]) {
    const phone = {};
    await open({ wasm, phone });
    assert.deepStrictEqual(phone.registered, { url: URL_1234, ran });
  }
});

test('a return notes it too, for the next deploy', async () => {
  const phone = { ran: 'js' };
  await open({ worker: true, phone });
  assert.deepStrictEqual(phone, { ran: 'wasm' });
});

test('a failed WebAssembly start leaves it unknown, so that phone keeps both builds', async () => {
  const phone = { ran: 'wasm' };
  const store = storage();
  await open({ worker: true, fails: 1, phone, store });
  assert.deepStrictEqual(phone, {});
  await open({ worker: true, wasm: false, phone, store });
  assert.deepStrictEqual(phone, {}, 'nor do its next opens of that build, straight to JavaScript');
});

test('a phone that keeps no caches still registers the worker', async () => {
  const phone = { cachesBlocked: true };
  await open({ phone });
  assert.deepStrictEqual(phone.registered, { url: URL_1234, ran: undefined });
});

const ART = 'https://x.test/assets/a.webp';

test('a first visit names what it loaded once the worker holds the page, up to that moment', async () => {
  const { visit } = await open({ tells: true, loaded: [ART, 'https://api.test/api/me/', 'https://x.test.evil/b.js'] });
  visit.arrives('assets/late.webp');
  assert.deepStrictEqual(visit.said(), [], 'no worker to tell yet');
  visit.taken();
  assert.deepStrictEqual(visit.said(), [{ keep: ['/', 'main.dart.mjs', 'assets/a.webp', 'assets/late.webp'] }]);
});

test('a file still on its way as the worker takes the page is named when it arrives', async () => {
  const { visit } = await open({ tells: true });
  visit.taken();
  visit.said();
  visit.arrives('assets/a.webp');
  assert.deepStrictEqual(visit.said(), [{ keep: ['assets/a.webp'] }]);
  visit.arrives('assets/b.webp', 'c');
  assert.deepStrictEqual(visit.said(), [{ keep: ['assets/b.webp', 'c'] }], 'several at once, whatever their names end in');
});

test('an evening with no worker keeps names, each once, not the records of every request', async () => {
  const { visit } = await open({ tells: true });
  const records = [];
  for (let i = 0; i < 500; i++) records.push(...visit.arrives('commit.txt', { name: 'https://api.test/api/me/' }));
  for (const record of records) record.name = 'https://x.test/read-from-the-record';
  visit.taken();
  assert.deepStrictEqual(visit.said(), [{ keep: ['/', 'main.dart.mjs', 'commit.txt'] }]);
});

test("the browser's list emptied before the worker takes the page loses no name", async () => {
  const { visit } = await open({ tells: true, loaded: [ART] });
  visit.empties();
  visit.arrives('assets/b.webp');
  visit.empties();
  visit.taken();
  assert.deepStrictEqual(visit.said(), [{ keep: ['/', 'main.dart.mjs', 'assets/a.webp', 'assets/b.webp'] }]);
});

test("a worker that takes the page before the app's start is in is told at once", async () => {
  let said;
  const { visit } = await open({ tells: true, loaded: [ART], beforeStart: (early) => { early.taken(); said = early.said(); } });
  assert.deepStrictEqual(said, [{ keep: ['/', 'main.dart.mjs', 'assets/a.webp'] }]);
  assert.deepStrictEqual(visit.said(), [], 'and not again as the start comes in');
  visit.arrives('assets/late.webp');
  assert.deepStrictEqual(visit.said(), [{ keep: ['assets/late.webp'] }]);
});

test('one the worker served, or of another site, is not named, nor anything to no worker', async () => {
  const { visit } = await open({ tells: true });
  visit.taken();
  visit.said();
  visit.arrives({ name: ART, workerStart: 12.5 }, { name: 'https://api.test/api/me/' });
  visit.letGo();
  visit.arrives('assets/b.webp');
  assert.deepStrictEqual(visit.said(), []);
});

test('a browser that cannot say what arrives names what its list holds then, with no error', async () => {
  const { visit } = await open({ tells: true, observes: false, loaded: [ART] });
  visit.arrives('assets/b.webp');
  visit.taken();
  assert.deepStrictEqual(visit.said(), [{ keep: ['/', 'main.dart.mjs', 'assets/a.webp', 'assets/b.webp'] }]);
  assert.deepStrictEqual(surfaced, []);
});

test("a table's link is named as it was opened, which no worker keeps", async () => {
  const { visit } = await open({ tells: true, opened: 'https://x.test/join/ABCD' });
  visit.taken();
  assert.deepStrictEqual(visit.said(), [{ keep: ['join/ABCD', 'main.dart.mjs'] }]);
});

test('a return names nothing: its files came through the worker', async () => {
  const { visit } = await open({ tells: true, worker: true, loaded: [ART] });
  visit.arrives('assets/b.webp');
  visit.taken();
  assert.deepStrictEqual(visit.said(), []);
});

test('nothing waits: no timer is set', () => {
  assert.doesNotMatch(BOOTSTRAP, /setTimeout|setInterval/);
});

test('/speed?renderer=js starts the JavaScript build for that visit alone', async () => {
  const js = [{ renderer: 'canvaskit' }];
  const store = storage();
  for (const [at, config] of [
    ['/speed?renderer=js', js], ['/speed/?auto=1&renderer=js', js], ['/speed?auto=1', [{}]], ['/?renderer=js', [{}]],
  ]) {
    assert.deepStrictEqual((await open({ at, store })).started, config, at);
  }
  assert.strictEqual(store.kept.size, 0);
});
