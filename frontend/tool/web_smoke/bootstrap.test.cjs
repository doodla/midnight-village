#!/usr/bin/env node
// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
// web/flutter_bootstrap.js run as the page runs it, Flutter's loader a stand-in that
// records what it is asked: a WebAssembly build that fails to start, before its first
// picture, starts the JavaScript build at once (no timer), once, and sets
// window.mvWasmStartFailed for the app's field summary. Run by `just web-smoke`
// before the build; the smoke opens a real broken main.dart.wasm (smoke.cjs).
'use strict';
const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const SOURCE = fs.readFileSync(path.join(__dirname, '../../web/flutter_bootstrap.js'), 'utf8')
  .replace('{{flutter_js}}', '')
  .replace('{{flutter_build_config}}', '')
  .replace('{{flutter_service_worker_version}}', '"1234"');

async function open({ worker = false, launch = true, fails = 1 } = {}) {
  const asked = [];
  let failing = fails;
  const page = {
    launch,
    _flutter: {
      loader: {
        load(settings) {
          asked.push(settings);
          if (failing-- > 0) return Promise.reject(new Error('CompileError: wasm'));
          return Promise.resolve();
        },
      },
    },
    document: { getElementById: (id) => (id === 'launch' && page.launch ? {} : null) },
    navigator: { serviceWorker: { controller: worker ? {} : null, register: () => Promise.resolve() } },
    console: { warn() {} },
  };
  page.window = page;
  page.addEventListener = () => {};
  vm.createContext(page);
  vm.runInContext(SOURCE, page);
  await new Promise((done) => setImmediate(done));
  return { asked: JSON.parse(JSON.stringify(asked)), flagged: page.mvWasmStartFailed === true };
}

const JS = { config: { renderer: 'canvaskit' } };

test('a WebAssembly build that fails to start starts the JavaScript one, once', async () => {
  const { asked } = await open();
  assert.deepStrictEqual(asked, [{}, JS]);
});

test('so does a returning phone, its worker checked first', async () => {
  const { asked } = await open({ worker: true });
  assert.deepStrictEqual(asked, [{ serviceWorkerSettings: { serviceWorkerVersion: '1234' } }, JS]);
});

test('the JavaScript build started in its place is flagged for the field summary', async () => {
  assert.strictEqual((await open()).flagged, true);
  assert.strictEqual((await open({ worker: true })).flagged, true);
});

test('a start that works loads once, unflagged', async () => {
  assert.deepStrictEqual(await open({ fails: 0 }), { asked: [{}], flagged: false });
});

test('a failure after the first picture does not start a second app, unflagged', async () => {
  assert.deepStrictEqual(await open({ launch: false }), { asked: [{}], flagged: false });
});

test('nothing waits: no timer is set', () => {
  assert.doesNotMatch(SOURCE, /setTimeout|setInterval/);
});
