// The compressed WebAssembly files: web/flutter_bootstrap.js asks for <name>.br in place of each
// file of its MV_PACKED, and for the plain one when the phone holds it, or when the small one is
// not there or does not arrive as WebAssembly; web_worker/fill.cjs makes them; vercel.json says
// what they are.
// Run by `just web-smoke` before the build; the smoke then loads the real ones.
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');
const zlib = require('node:zlib');
const { pack, worker } = require('../../web_worker/fill.cjs');
const { compile, resolve } = require('./routes.cjs');

const PAGE = fs.readFileSync(path.join(__dirname, '../../web/flutter_bootstrap.js'), 'utf8');
const NAMES = JSON.parse(/var MV_PACKED = (\[.*?\]);/s.exec(PAGE)[1]);
const PART = PAGE.slice(PAGE.indexOf('var MV_PACKED'), PAGE.indexOf('// The launch mark in index.html stays'));
const SITE = 'https://x.test/';

// The page's part alone, over a host that has [files] (name to body) and says they are [type];
// a body 'wasm' compiles. [held]: what the phone's worker keeps, null for a phone with no worker.
function page(files, { streams = true, type = 'application/wasm', held = null, noCaches = false } = {}) {
  const asked = [];
  const pastWorker = [];
  const cancelled = [];
  const window = {
    fetch: async (file, init = {}) => {
      const name = String(file).replace(SITE, '');
      asked.push(name);
      if (init.cache === 'no-cache') pastWorker.push(name);
      return {
        ok: name in files,
        url: SITE + name,
        headers: new Headers({ 'Content-Type': name.endsWith('.br') ? type : 'application/wasm' }),
        body: { bytes: files[name], cancel: () => cancelled.push(name) },
      };
    },
  };
  const WebAssembly = streams ? {
    compileStreaming: async (source, options) => {
      const { body } = await source;
      if (body.bytes !== 'wasm') throw new Error(`CompileError: ${body.bytes}`);
      return { compiled: options };
    },
  } : {};
  const caches = {
    match: async (file, { cacheName }) => {
      if (noCaches) throw new Error('SecurityError');
      return cacheName === 'flutter-app-cache' && held?.includes(file.replace(SITE, '')) ? {} : undefined;
    },
  };
  const navigator = { serviceWorker: { controller: held && {} } };
  vm.runInNewContext(PART, { window, WebAssembly, caches, navigator, console: { warn() {} } });
  const load = (name, options) => WebAssembly.compileStreaming(window.fetch(name), options);
  return { window, load, asked, cancelled, pastWorker };
}

test('each file is asked for compressed, by its short name or its whole address, and once', async () => {
  for (const name of NAMES) {
    for (const file of [name, SITE + name]) {
      const { load, asked } = page({ [`${name}.br`]: 'wasm', [name]: 'wasm' });
      assert.deepEqual(await load(file, 'builtins'), { compiled: 'builtins' });
      assert.deepEqual(asked, [`${name}.br`]);
    }
  }
});

test('one that is not there, or does not arrive as WebAssembly, gives way to the plain one', async () => {
  for (const small of [{}, { 'main.dart.wasm.br': 'still brotli' }]) {
    const { load, asked, pastWorker } = page({ ...small, 'main.dart.wasm': 'wasm' });
    assert.deepEqual(await load('main.dart.wasm', 'builtins'), { compiled: 'builtins' });
    assert.deepEqual(asked, ['main.dart.wasm.br', 'main.dart.wasm']);
    assert.deepEqual(pastWorker, ['main.dart.wasm'], 'else our worker would answer with the small one it holds');
  }
});

test('a phone that holds the plain file uses it: the old worker beside a new page, an engine left as it was', async () => {
  const files = { 'main.dart.wasm.br': 'wasm', 'main.dart.wasm': 'wasm' };
  for (const file of ['main.dart.wasm', `${SITE}main.dart.wasm`]) {
    const { load, asked, pastWorker } = page(files, { held: ['main.dart.wasm'] });
    await load(file);
    assert.deepEqual([asked, pastWorker], [['main.dart.wasm'], []]);
  }
  for (const phone of [{ held: ['main.dart.wasm.br'] }, { held: [] }, { held: ['main.dart.wasm'], noCaches: true }]) {
    const { load, asked } = page(files, phone);
    await load('main.dart.wasm');
    assert.deepEqual(asked, ['main.dart.wasm.br']);
  }
});

test('a host that does not say it is WebAssembly: it is not downloaded, the plain one is', async () => {
  const { load, asked, cancelled } = page(
    { 'main.dart.wasm.br': 'still brotli', 'main.dart.wasm': 'wasm' }, { type: 'application/octet-stream' });
  assert.deepEqual(await load('main.dart.wasm', 'builtins'), { compiled: 'builtins' });
  assert.deepEqual([asked, cancelled], [['main.dart.wasm.br', 'main.dart.wasm'], ['main.dart.wasm.br']]);
});

test('both broken: the failure is told, for the JavaScript build to start', async () => {
  const { load } = page({ 'main.dart.wasm.br': 'broken', 'main.dart.wasm': 'broken' });
  await assert.rejects(load('main.dart.wasm'), /CompileError/);
});

test('any other file is asked for as it is, and its failure is its own', async () => {
  const { window, load, asked } = page({ 'zxing/zxing_reader.wasm': 'broken' });
  await window.fetch('assets/a.webp');
  await assert.rejects(load('zxing/zxing_reader.wasm'), /CompileError/);
  assert.deepEqual(asked, ['assets/a.webp', 'zxing/zxing_reader.wasm']);
});

test('a browser that compiles no stream is left as it is', async () => {
  const { window, asked } = page({}, { streams: false });
  await window.fetch('main.dart.wasm');
  assert.deepEqual(asked, ['main.dart.wasm']);
});

test('the build holds each file the page names compressed, the same bytes, and the worker installs the small one', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pack-'));
  const files = { 'index.html': `<script>${PAGE}</script>`, 'main.dart.js': 'js', 'main.dart.mjs': 'm', 'flutter_bootstrap.js': 'b' };
  for (const name of NAMES) files[name] = `\0asm ${name} `.repeat(200);
  for (const [name, text] of Object.entries(files)) {
    fs.mkdirSync(path.dirname(path.join(dir, name)), { recursive: true });
    fs.writeFileSync(path.join(dir, name), text);
  }
  await pack(dir);
  for (const name of NAMES) {
    assert.equal(zlib.brotliDecompressSync(fs.readFileSync(path.join(dir, `${name}.br`))).toString(), files[name], name);
  }
  const core = JSON.parse(/const CORE = (\[[\s\S]*?\]);/.exec(worker(dir))[1]);
  assert.ok(core.includes('main.dart.wasm.br') && !core.includes('main.dart.wasm'), core.join());
});

test('the host says of each what it is: WebAssembly, compressed; and of the plain ones nothing', () => {
  const routes = compile();
  const said = (url) => {
    const { headers } = resolve(routes, url, () => true);
    return [headers['Content-Type'], headers['Content-Encoding']];
  };
  for (const name of NAMES) {
    assert.deepEqual(said(`/${name}.br`), ['application/wasm', 'br'], name);
    assert.deepEqual(said(`/${name}`), [undefined, undefined], name);
  }
});
