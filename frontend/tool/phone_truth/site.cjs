// Lays the page out as one folder of files: node site.cjs <build/web> <folder>
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { pack } = require('./game.cjs');

const LIMITS = { files: 256, file: 30e6, all: 64e6 };
const DROPPED = /(\.symbols|\.map|^NOTICES|^flutter_service_worker\.js|^flutter_bootstrap\.js|^manifest\.json|^index\.html|^\.last_build_id|^version\.json|^built_from)$/;
const UNUSED = [/^zxing\//, /^icons\//, /^_vercel\//, /^canvaskit\/(webparagraph|wimp)/, /^\.well-known\//];

const [built, site] = process.argv.slice(2);
fs.rmSync(site, { recursive: true, force: true });
fs.cpSync(built, site, {
  recursive: true,
  filter: (from) => !DROPPED.test(path.basename(from))
    && !UNUSED.some((unused) => unused.test(path.relative(built, from))),
});

const bootstrap = fs.readFileSync(path.join(built, 'flutter_bootstrap.js'), 'utf8');
const config = bootstrap.match(/^_flutter\.buildConfig = \{.*\};$/m);
if (!config) throw new Error('flutter_bootstrap.js no longer holds _flutter.buildConfig on one line');
fs.copyFileSync(path.join(__dirname, 'page.html'), path.join(site, 'index.html'));
for (const name of ['meter.js', 'moving.js', 'page.js']) fs.copyFileSync(path.join(__dirname, name), path.join(site, name));
fs.writeFileSync(path.join(site, 'start.js'),
  fs.readFileSync(path.join(__dirname, 'start.js'), 'utf8').replace('__BUILD_CONFIG__', () => config[0]));
const game = pack();
const about = {
  version: fs.readFileSync(path.join(built, 'built_from'), 'utf8').trim(),
  players: game.lobbies.at(-1).players.length,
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
