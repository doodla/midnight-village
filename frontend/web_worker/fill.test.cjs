// node --test web_worker/fill.test.cjs (run by tool/web_smoke/run.sh, before the smoke)
'use strict';
const assert = require('node:assert/strict');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const test = require('node:test');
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
