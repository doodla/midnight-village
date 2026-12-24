// Writes our service worker (web_worker/flutter_service_worker.js) into a finished web
// build, over the one Flutter writes, filled as Flutter 3.38 filled it: every file of the
// build with its md5, and the files a first visit needs. Before it, the compressed copies of the
// files the page asks for compressed. Run after each `flutter build web`
// that is served (tool/vercel_build.sh, tool/web_smoke/run.sh).
// usage: node web_worker/fill.cjs <build/web>
'use strict';
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { promisify } = require('util');
const zlib = require('zlib');

const WORKER = 'flutter_service_worker.js';
const TEMPLATE = path.join(__dirname, WORKER);

function files(dir, base = dir) {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) return files(full, base);
    // As Flutter: a dot-named file is left out, a dot-named folder's files are not.
    if (entry.name.startsWith('.')) return [];
    return [path.relative(base, full).split(path.sep).join('/')];
  });
}

// The page asks for these files compressed (web/flutter_bootstrap.js, `MV_PACKED`).
function packed(build) {
  const page = fs.readFileSync(path.join(build, 'index.html'), 'utf8');
  const names = /var MV_PACKED = (\[.*?\]);/s.exec(page);
  return names ? JSON.parse(names[1]) : [];
}

async function pack(build) {
  const { BROTLI_PARAM_QUALITY, BROTLI_PARAM_LGWIN, BROTLI_MAX_QUALITY, BROTLI_MAX_WINDOW_BITS } = zlib.constants;
  const params = { [BROTLI_PARAM_QUALITY]: BROTLI_MAX_QUALITY, [BROTLI_PARAM_LGWIN]: BROTLI_MAX_WINDOW_BITS };
  await Promise.all(packed(build).map((name) => path.join(build, name)).filter(fs.existsSync).map(async (file) => {
    const small = await promisify(zlib.brotliCompress)(fs.readFileSync(file), { params });
    fs.writeFileSync(`${file}.br`, small);
  }));
}

function worker(build, template = fs.readFileSync(TEMPLATE, 'utf8')) {
  for (const holder of ['$$RESOURCES_MAP', '$$CORE_LIST']) {
    if (!template.includes(holder)) throw new Error(`${TEMPLATE} has no ${holder}`);
  }
  for (const needed of ['index.html', 'main.dart.js', 'flutter_bootstrap.js']) {
    if (!fs.existsSync(path.join(build, needed))) throw new Error(`${build} has no ${needed}: not a web build`);
  }
  const resources = {};
  for (const url of files(build).sort()) {
    if (url === WORKER || url.endsWith('main.dart.js.map') || url.endsWith('.part.js.map')) continue;
    const hash = crypto.createHash('md5').update(fs.readFileSync(path.join(build, url))).digest('hex');
    resources[url] = hash;
    if (url === 'index.html') resources['/'] = hash;
  }
  const core = [
    'main.dart.js',
    ...('main.dart.wasm' in resources
      ? ['main.dart.wasm.br' in resources ? 'main.dart.wasm.br' : 'main.dart.wasm', 'main.dart.mjs'] : []),
    'index.html',
    'flutter_bootstrap.js',
    ...['assets/AssetManifest.bin.json', 'assets/FontManifest.json'].filter((f) => f in resources),
  ];
  const map = Object.entries(resources).map(([url, hash]) => `"${url}": "${hash}"`).join(',\n');
  return template
    .replaceAll('$$RESOURCES_MAP', () => `{${map}}`)
    .replaceAll('$$CORE_LIST', () => `[${core.map((f) => `"${f}"`).join(',\n')}]`);
}

if (require.main === module) {
  const build = process.argv[2];
  if (!build) {
    console.error('usage: node web_worker/fill.cjs <build/web>');
    process.exit(2);
  }
  pack(build).then(() => fs.writeFileSync(path.join(build, WORKER), worker(build)));
}

module.exports = { pack, worker };
