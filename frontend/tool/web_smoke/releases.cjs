// Rows of the web smoke (smoke.cjs) for a release on its way. A phone with a deploy whose
// WebAssembly is not compressed (P, as main's before the compressed copies) meets one whose is
// (B), and the way back, a release undone. The new worker's script never comes, so the new page
// (Flutter's loader waits 4 s for it) runs beside the old worker: all the code comes from the
// phone, of one build, never a mix of two; it opens with no network too; and the next good open
// is the deploy that landed. Then a host that spoils the compressed copies, and one that has lost
// them: the plain files run and are the ones kept.
'use strict';
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

// The phone asks for a WebAssembly file by its compressed copy (packed.test.cjs); the rows name the file.
const unpacked = (name) => name.replace(/\.wasm\.br$/, '.wasm');
const pack = (bytes) => zlib.brotliCompressSync(bytes, { params: { [zlib.constants.BROTLI_PARAM_QUALITY]: 1 } });
const contentOf = (file) => (file.endsWith('.br') ? zlib.brotliDecompressSync(fs.readFileSync(file)) : fs.readFileSync(file));

// A deploy changed [file]: its compressed copy too, if it has one, and that copy's hash in the
// worker's [text].
function packAgain(file, name, text) {
  if (!fs.existsSync(`${file}.br`)) return text;
  const small = pack(fs.readFileSync(file));
  fs.writeFileSync(`${file}.br`, small);
  return text.replace(new RegExp(`"${name.replace(/\./g, '\\.')}\\.br": "[0-9a-f]+"`), `"${name}.br": "${crypto.createHash('md5').update(small).digest('hex')}"`);
}

// What the host does to the compressed copies: SPOILS compresses them once more, so they do not
// arrive as WebAssembly; LOSES answers 404.
const SPOILS = 'a host that spoils the compressed files';
const LOSES = 'a host that has lost the compressed files';
let host = null;
const asSent = (file, body) => (host === SPOILS && file.endsWith('.br') ? pack(body) : body);
const lost = (url) => host === LOSES && url.endsWith('.wasm.br');

const files = (dir) => fs.readdirSync(dir, { recursive: true }).map(String);

// A deploy made into one with no compressed copies: its page asks for none, its worker lists none.
function asPlain(dir) {
  for (const name of files(dir).filter((f) => f.endsWith('.wasm.br'))) fs.rmSync(path.join(dir, name));
  const edit = (name, from, to) => {
    const file = path.join(dir, name);
    const text = fs.readFileSync(file, 'utf8');
    if (!from.test(text)) throw new Error(`web-smoke: ${file} has no ${from}`);
    fs.writeFileSync(file, text.replace(from, to));
  };
  edit('index.html', /var MV_PACKED = \[.*?\];/s, 'var MV_PACKED = [];');
  edit('flutter_service_worker.js', /"[^"]+\.wasm\.br": "[0-9a-f]+",?\n?/g, '');
  edit('flutter_service_worker.js', /"main\.dart\.wasm\.br"(?=,\n)/, '"main.dart.wasm"');
}

// The WebAssembly files the phone keeps: one of each, compressed or plain.
async function wasmKept(kept, seen, build, main) {
  const files = [...await kept(seen.page, () => [main], build)].filter(([name]) => /\.wasm/.test(name));
  return { names: files.map(([name]) => name).sort().join(), whole: files.every(([, same]) => same) };
}

async function rows({ browser, url, open, check, kept, codeSent, deployed, asked, gone, slowed }) {
  const mains = { P: '/main.dart.wasm', B: '/main.dart.wasm.br' };
  const engines = { P: '/canvaskit/skwasm.wasm', B: '/canvaskit/skwasm.wasm.br' };
  for (const [old, next, what] of [['P', 'B', 'the release that compresses'], ['B', 'P', 'that release undone']]) {
    const runs = (seen, build, when) => check(
      seen.painted === true && seen.build === build && !seen.startFailed && seen.drawing === 'skwasm on its own thread' && seen.errors.length === 0,
      `${what}, ${when}: opens build ${build} (${seen.why ?? `${seen.build}, ${seen.drawing}, failed start ${seen.startFailed}, ${seen.errors.join(' | ')}`})`);
    const visit = (label) => open(phone, url, `${what}, ${label}`).catch((e) => ({ why: e.message.split('\n')[0], errors: [] }));
    const phone = await browser.newContext();
    deployed(old);
    const first = await visit('the phone before it');
    runs(first, old, 'before it');
    check((await kept(first.page, () => [engines[old]], old)).has(engines[old]), `...and the phone holds build ${old}`);
    const before = await wasmKept(kept, first, old, mains[old]);
    check(before.whole && before.names === `${engines[old]},${mains[old]}`, `...one copy of each WebAssembly file (${before.names})`);
    await first.page.close();

    deployed(next);
    let comes;
    const itComes = new Promise((done) => { comes = done; });
    slowed((file) => (file === '/flutter_service_worker.js' ? itComes : undefined));
    codeSent();
    const beside = await visit('its worker does not come');
    const sent = codeSent();
    runs(beside, old, 'beside the old worker');
    check(sent.length === 0, `...all of it from the phone, never half of each build (${sent.join(', ')})`);
    await beside.page?.close();
    gone(true);
    runs(await visit('and no network'), old, 'beside the old worker with no network');
    await Promise.all(phone.pages().map((page) => page.close()));
    gone(false);
    slowed(null);
    comes();

    asked();
    const well = await visit('all well again');
    runs(well, next, 'once its worker comes');
    const engine = asked().filter((file) => file.startsWith(engines.P));
    if (next === 'B') check(engine.length === 0, `...and the drawing engine, unchanged, is not downloaded again (${engine.join(', ')})`);
    const after = await wasmKept(kept, well, next, mains[next]);
    check(after.whole && after.names === `${engines.P},${mains[next]}`, `...and still one copy of each WebAssembly file (${after.names})`);
    await phone.close();
  }

  const visits = [['A', 'a first visit'], ['A', 'a return'], ['P', 'after a deploy that compresses nothing'],
    ['A', 'after a deploy that left the app as it was'], ['B', 'after a deploy that changed it']];
  for (const what of [SPOILS, LOSES]) {
    const phone = await browser.newContext();
    host = what;
    for (const [build, when] of visits) {
      deployed(build);
      asked();
      const seen = await open(phone, url, `${what}, ${when}`);
      check(seen.painted && seen.build === build && !seen.startFailed && seen.drawing === 'skwasm on its own thread',
        `${what}, ${when}: runs the plain WebAssembly of build ${build} (${seen.build}, ${seen.drawing}, failed start ${seen.startFailed})`);
      const { names, whole } = await wasmKept(kept, seen, build, '/main.dart.wasm');
      check(whole && names === '/canvaskit/skwasm.wasm,/main.dart.wasm', `...and the phone keeps the plain files, no refused one (${names})`);
      const again = asked().filter((file) => /\.(wasm|mjs)/.test(file) && (when === 'a return' || file.includes('.wasm')));
      if (when === 'a return' || when.endsWith('as it was')) check(again.length === 0, `...and asks for none of them again (${again.join(', ')})`);
      await seen.page.close();
    }
    host = null;
    await phone.close();
  }
}

module.exports = { asPlain, asSent, contentOf, lost, packAgain, rows, unpacked };
