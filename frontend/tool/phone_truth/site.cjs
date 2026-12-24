// Lays the page out as one folder of files: node site.cjs <today's build> <the new one's> <folder> [whole]
// The two may differ in the app's compiled code only: art, fonts and engine are there once.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { pack } = require('./game.cjs');

const LIMITS = { files: 256, file: 30e6, all: 64e6 };
const DROPPED = /(\.symbols|\.map|^NOTICES|^flutter_service_worker\.js|^flutter_bootstrap\.js|^manifest\.json|^index\.html|^\.last_build_id|^version\.json|^built_from)$/;
const UNUSED = [/^zxing\//, /^icons\//, /^_vercel\//, /^canvaskit\/(webparagraph|wimp)/, /^\.well-known\//];
const CODE = /^main\.dart\.(js|mjs|wasm)$/;

const [today, next, site, from = 'talk'] = process.argv.slice(2);
const builds = { today, new: next };
const used = (built) => fs.readdirSync(built, { recursive: true, withFileTypes: true })
  .filter((entry) => entry.isFile() && !DROPPED.test(entry.name))
  .map((entry) => path.relative(built, path.join(entry.parentPath, entry.name)))
  .filter((file) => !UNUSED.some((unused) => unused.test(file)));
const inBoth = new Set([...used(today), ...used(next)].filter((file) => !CODE.test(file)));
const same = (file) => [today, next].every((built) => fs.existsSync(path.join(built, file)))
  && fs.readFileSync(path.join(today, file)).equals(fs.readFileSync(path.join(next, file)));
const apart = [...inBoth].filter((file) => !same(file));
if (apart.length) throw new Error(`the two builds differ in more than their code: ${apart.join(', ')}`);

fs.rmSync(site, { recursive: true, force: true });
const put = (built, file, to) => fs.cpSync(path.join(built, file), path.join(site, to, file));
for (const file of inBoth) put(today, file, '');
for (const [version, built] of Object.entries(builds)) {
  for (const file of used(built).filter((name) => CODE.test(name))) put(built, file, version);
}

const configs = Object.fromEntries(Object.entries(builds).map(([version, built]) => {
  const found = fs.readFileSync(path.join(built, 'flutter_bootstrap.js'), 'utf8').match(/^_flutter\.buildConfig = (\{.*\});$/m);
  if (!found) throw new Error('flutter_bootstrap.js no longer holds _flutter.buildConfig on one line');
  return [version, JSON.parse(found[1])];
}));
const [one, other] = Object.values(configs).map((config) => JSON.stringify(config, (key, value) => (CODE.test(key) ? undefined : value)));
if (one !== other) throw new Error('the two builds do not start the same way: were they made by one Flutter?');
fs.copyFileSync(path.join(__dirname, 'page.html'), path.join(site, 'index.html'));
for (const name of ['meter.js', 'moving.js', 'saver.js', 'page.js']) fs.copyFileSync(path.join(__dirname, name), path.join(site, name));
fs.writeFileSync(path.join(site, 'start.js'),
  fs.readFileSync(path.join(__dirname, 'start.js'), 'utf8').replace('__BUILD_CONFIGS__', () => JSON.stringify(configs)));
const game = pack(from);
const about = {
  built: Object.fromEntries(Object.entries(builds)
    .map(([version, built]) => [version, fs.readFileSync(path.join(built, 'built_from'), 'utf8').trim()])),
  players: game.lobbies.at(-1).players.length,
  from,
};
fs.writeFileSync(path.join(site, 'game.js'),
  `self.truthAbout = ${JSON.stringify(about)};\nself.truthGame = ${JSON.stringify(JSON.stringify(game))};\n`);

const files = fs.readdirSync(site, { recursive: true, withFileTypes: true }).filter((entry) => entry.isFile())
  .map((entry) => path.join(entry.parentPath, entry.name))
  .map((file) => ({ file: path.relative(site, file), size: fs.statSync(file).size }));
const all = files.reduce((sum, { size }) => sum + size, 0);
const kinds = {};
for (const { file, size } of files) {
  const kind = path.extname(file) || path.basename(file);
  kinds[kind] = { files: (kinds[kind]?.files ?? 0) + 1, kB: (kinds[kind]?.kB ?? 0) + size / 1000 };
}
console.log(`${files.length} files, ${(all / 1e6).toFixed(1)} MB in ${site}`);
for (const [kind, { files: n, kB }] of Object.entries(kinds).sort((a, b) => b[1].kB - a[1].kB)) {
  console.log(`  ${kind}  ${n}  ${kB.toFixed(0)} kB`);
}
const big = files.filter(({ size }) => size > LIMITS.file);
if (files.length > LIMITS.files || all > LIMITS.all || big.length) {
  throw new Error(`more than the page's host takes: ${JSON.stringify({ files: files.length, all, big })}`);
}
