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
    },
  };
}

async function open({
  worker = false, launch = true, fails = 0, engine = 'starts', wasm = true, store = storage(), version = '1234',
  phone = {}, opened = 'https://x.test/', loaded = [], tells = false,
} = {}) {
  const told = [];
  let takesOver;
  let arrives;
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
          if (settings.onEntrypointLoaded) {
            settings.onEntrypointLoaded({
              initializeEngine: () => (broken === 'engine throws'
                ? Promise.reject(new Error('initializeEngine')) : Promise.resolve(runner)),
            });
          }
          return Promise.resolve();
        },
      },
    },
    location: { origin: 'https://x.test' },
    performance: {
      getEntriesByType: (type) => (type === 'navigation' ? [{ name: opened }]
        : [wasm ? 'https://x.test/main.dart.mjs' : 'https://x.test/main.dart.js', ...loaded].map((name) => ({ name }))),
    },
    PerformanceObserver: class {
      constructor(run) { this.run = run; }
      observe({ entryTypes }) {
        assert.deepStrictEqual([...entryTypes], ['resource']);
        arrives = (entries) => this.run({ getEntries: () => entries });
      }
    },
    URL,
    document: { getElementById: (id) => (id === 'launch' && page.launch ? {} : null) },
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
  page.addEventListener = () => {};
  vm.createContext(page);
  surfaced.length = 0;
  vm.runInContext(built(version), page);
  const settle = async () => { for (let i = 0; i < 9; i++) await new Promise((done) => setImmediate(done)); };
  await settle();
  page.mvStarted?.();
  await settle();
  const plain = (x) => JSON.parse(JSON.stringify(x));
  // The worker's `activate` has ended and it holds the page.
  const held = (late = []) => {
    assert.deepStrictEqual(told, [], 'nothing is said to a worker before it holds the page');
    loaded.push(...late);
    page.navigator.serviceWorker.controller = { postMessage: (said) => told.push(said) };
    takesOver?.();
    return plain(told);
  };
  // Files that arrive after that, all at once; [workerStart] is over 0 for one the worker served.
  held.arrive = (...entries) => {
    told.length = 0;
    arrives?.(entries);
    return plain(told);
  };
  held.letGo = () => { page.navigator.serviceWorker.controller = null; };
  return { asked: plain(asked), started: plain(started), flagged: page.mvWasmStartFailed === true, ...(tells ? { held } : {}) };
}

const JS = { config: { renderer: 'canvaskit' } };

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
  const { held } = await open({ tells: true, loaded: [ART, 'https://api.test/api/me/', 'https://x.test.evil/b.js'] });
  assert.deepStrictEqual(held(['https://x.test/assets/late.webp']),
    [{ keep: ['/', 'main.dart.mjs', 'assets/a.webp', 'assets/late.webp'] }]);
});

test('a file still on its way as the worker takes the page is named when it arrives', async () => {
  const { held } = await open({ tells: true });
  held();
  assert.deepStrictEqual(held.arrive({ name: ART, workerStart: 0 }), [{ keep: ['assets/a.webp'] }]);
  assert.deepStrictEqual(
    held.arrive({ name: 'https://x.test/assets/b.webp', workerStart: 0 }, { name: 'https://x.test/c', workerStart: 0 }),
    [{ keep: ['assets/b.webp', 'c'] }], 'several at once, whatever their names end in');
});

test('one the worker served, or of another site, is not named, nor anything to no worker', async () => {
  const { held } = await open({ tells: true });
  held();
  assert.deepStrictEqual(held.arrive({ name: ART, workerStart: 12.5 }, { name: 'https://api.test/api/me/', workerStart: 0 }), []);
  held.letGo();
  assert.deepStrictEqual(held.arrive({ name: ART, workerStart: 0 }), []);
});

test("a table's link is named as it was opened, which no worker keeps", async () => {
  const { held } = await open({ tells: true, opened: 'https://x.test/join/ABCD' });
  assert.deepStrictEqual(held(), [{ keep: ['join/ABCD', 'main.dart.mjs'] }]);
});

test('a return names nothing: its files came through the worker', async () => {
  const { held } = await open({ tells: true, worker: true, loaded: [ART] });
  assert.deepStrictEqual(held(), []);
  assert.deepStrictEqual(held.arrive({ name: ART, workerStart: 0 }), []);
});

test('nothing waits: no timer is set', () => {
  assert.doesNotMatch(BOOTSTRAP, /setTimeout|setInterval/);
});
