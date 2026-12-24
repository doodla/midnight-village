// Rows of the web smoke (smoke.cjs) for a release on its way. A phone with a deploy whose
// WebAssembly is not compressed (P, as main's before the compressed copies) meets one whose is
// (B), and the way back, a release undone. The new worker's script never comes, so the new page
// (Flutter's loader waits 4 s for it) runs beside the old worker: all the code comes from the
// phone, of one build, never a mix of two; it opens with no network too; and the next good open
// is the deploy that landed. Then a host that spoils the compressed copies: the plain files run
// and are the ones kept.
'use strict';
const fs = require('fs');
const path = require('path');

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

async function rows({ browser, url, open, check, kept, codeSent, deployed, asked, network }) {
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
    check((await kept(first.page, engines[old], old)).has(engines[old]), `...and the phone holds build ${old}`);
    await first.page.close();

    deployed(next);
    network.holdWorker(true);
    codeSent();
    const beside = await visit('its worker does not come');
    const sent = codeSent();
    runs(beside, old, 'beside the old worker');
    check(sent.length === 0, `...all of it from the phone, never half of each build (${sent.join(', ')})`);
    await beside.page?.close();
    network.gone(true);
    runs(await visit('and no network'), old, 'beside the old worker with no network');
    await Promise.all(phone.pages().map((page) => page.close()));
    network.gone(false);
    network.holdWorker(false);

    asked();
    const well = await visit('all well again');
    runs(well, next, 'once its worker comes');
    const engine = asked().filter((file) => file.startsWith(engines.P));
    if (next === 'B') check(engine.length === 0, `...and the drawing engine, unchanged, is not downloaded again (${engine.join(', ')})`);
    await phone.close();
  }

  const what = 'a host that spoils the compressed files';
  const phone = await browser.newContext();
  network.spoil(true);
  for (const [build, when] of [['A', 'a first visit'], ['A', 'a return'], ['B', 'after a deploy']]) {
    deployed(build);
    codeSent();
    const seen = await open(phone, url, `${what}, ${when}`);
    const sent = codeSent();
    check(seen.painted && seen.build === build && !seen.startFailed && seen.drawing === 'skwasm on its own thread',
      `${what}, ${when}: runs the plain WebAssembly of build ${build} (${seen.build}, ${seen.drawing}, failed start ${seen.startFailed})`);
    const names = [...await kept(seen.page, '/main.dart.wasm', build)].filter(([name]) => /\.wasm/.test(name));
    check(names.map(([name]) => name).sort().join() === '/canvaskit/skwasm.wasm,/main.dart.wasm' && names.every(([, same]) => same),
      `...and the phone keeps the plain files, no refused one (${names.join(' ')})`);
    if (when === 'a return') check(sent.length === 0, `...which are not downloaded again (${sent.join(', ')})`);
    await seen.page.close();
  }
  network.spoil(false);
  await phone.close();
}

module.exports = { asPlain, rows };
