// Packs a finished web build once, as the live host answers for it (app_server.py then only
// reads what is here, so nothing is compressed while a phone is timed).
// usage: node tool/phone_frames/pack.cjs <build/web> <vercel.json> <out>
//
// Read from the live address on 24 Dec 2026, with plain GETs: brotli for every file of 1 KB
// or more but the pictures (at quality 3 with a 512 KB window: main.dart.wasm and
// skwasm.wasm came out byte for byte as long as the live ones); an ETag of the file's MD5; a
// name with no file answered as vercel.json's rewrites say, else 404; and Cache-Control as
// vercel.json says, else `public, max-age=0, must-revalidate` (Vercel's own).
'use strict';
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

const SMALL = 1024; // 979 bytes came as they are, 1.1 KB and up compressed
const PICTURE = /\.(webp|png|jpg|jpeg|gif)$/;
const TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.txt': 'text/plain; charset=utf-8',
  '.wasm': 'application/wasm',
  '.webp': 'image/webp',
  '.png': 'image/png',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
};

function files(dir, base = dir) {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) return files(full, base);
    return ['/' + path.relative(base, full).split(path.sep).join('/')];
  });
}

function pack(web, config, out) {
  fs.rmSync(out, { recursive: true, force: true });
  fs.mkdirSync(out, { recursive: true });
  const index = {
    rewrites: config.rewrites || [],
    caches: [
      { source: '/.*', value: 'public, max-age=0, must-revalidate' },
      ...(config.headers || []).flatMap(({ source, headers }) => headers
        .filter(({ key }) => key.toLowerCase() === 'cache-control')
        .map(({ value }) => ({ source, value }))),
    ],
    files: {},
  };
  for (const url of files(web)) {
    const bytes = fs.readFileSync(path.join(web, url));
    const md5 = crypto.createHash('md5').update(bytes).digest('hex');
    const file = {
      type: TYPES[path.extname(url)] || 'application/octet-stream',
      etag: md5,
      plain: path.resolve(web, '.' + url),
    };
    const said = (name) => (config.headers || []).filter(({ source }) => new RegExp(`^${source}$`).test(url))
      .flatMap(({ headers }) => headers).filter(({ key }) => key.toLowerCase() === name).map(({ value }) => value).pop();
    file.type = said('content-type') || file.type;
    if (said('content-encoding') === 'br') {
      file.br = file.plain; // compressed in the build already (frontend/web_worker/fill.cjs)
    } else if (bytes.length >= SMALL && !PICTURE.test(url)) {
      file.br = path.resolve(out, `${md5}.br`);
      fs.writeFileSync(file.br, zlib.brotliCompressSync(bytes, {
        params: { [zlib.constants.BROTLI_PARAM_QUALITY]: 3, [zlib.constants.BROTLI_PARAM_LGWIN]: 19 },
      }));
    }
    index.files[url] = file;
  }
  fs.writeFileSync(path.join(out, 'index.json'), JSON.stringify(index));
}

const [web, config, out] = process.argv.slice(2);
pack(web, JSON.parse(fs.readFileSync(config, 'utf8')), out);
