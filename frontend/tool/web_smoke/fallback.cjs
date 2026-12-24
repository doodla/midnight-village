// Rows of the web smoke (smoke.cjs) for the phones the WebAssembly build is not for:
// a browser with no WasmGC and a Safari engine get the JavaScript build from Flutter's
// own loader, the WebAssembly build never fetched; a WebAssembly build that fails to
// start, in its load or its engine's start, gives way to the JavaScript one at once
// (web/flutter_bootstrap.js), never the launch mark left on screen, says so to the field
// summary (window.mvWasmStartFailed) and is remembered until the next deploy;
// and a phone that holds the deploy before this one (main's: JavaScript only, not
// cross-origin isolated, its own service worker and cached page) opens this build,
// painted, isolated, drawing on its own thread.
'use strict';
const fs = require('fs');
const path = require('path');

// A browser with no WasmGC: Flutter's loader asks WebAssembly.validate of its GC probe
// (flutter.js, `supportsWasmGC`); this one says no, as Safari before 18.2 does.
function noWasmGC() {
  const probe = [0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 95, 1, 120, 0];
  const validate = WebAssembly.validate;
  WebAssembly.validate = function (bytes) {
    const b = new Uint8Array(bytes.buffer || bytes);
    if (b.length === probe.length && probe.every((x, i) => b[i] === x)) return false;
    return validate.call(this, bytes);
  };
}

// A browser whose engine is not Blink: the loader runs skwasm on Blink only
// (flutter.js, `defaultWasmSupport`), so Safari and Firefox get the JavaScript build.
function safariEngine() {
  Object.defineProperty(Navigator.prototype, 'vendor', { get: () => 'Apple Computer, Inc.' });
}

// An engine whose start throws: the first engine Flutter hands the page (the
// WebAssembly build's) rejects initializeEngine, as a renderer that cannot set up would.
function engineThrows() {
  let first = true;
  Object.defineProperty(Object.prototype, 'didCreateEngineInitializer', {
    configurable: true,
    set(hand) {
      Object.defineProperty(this, 'didCreateEngineInitializer', {
        configurable: true,
        writable: true,
        value: (initializer) => {
          if (!first) return hand(initializer);
          first = false;
          return hand({ initializeEngine: () => Promise.reject(new Error('the engine did not start')) });
        },
      });
    },
  });
}

const ISOLATION = ['Cross-Origin-Opener-Policy', 'Cross-Origin-Embedder-Policy'];
const WASM_ONLY = ['main.dart.wasm', 'main.dart.mjs'];

// A deploy made into main's: its page names only the JavaScript build, the WebAssembly
// files are gone from the folder and from its service worker's lists (what it caches
// and what it fetches on install). smoke.cjs serves it without ISOLATION.
function asMain(dir) {
  const index = path.join(dir, 'index.html');
  let builds = [];
  const html = fs.readFileSync(index, 'utf8').replace(/_flutter\.buildConfig = (\{.*?\});/, (_, json) => {
    const config = JSON.parse(json);
    config.builds = config.builds.filter((b) => b.compileTarget === 'dart2js');
    builds = config.builds;
    return `_flutter.buildConfig = ${JSON.stringify(config)};`;
  });
  if (builds.length !== 1) throw new Error(`web-smoke: ${index} has no buildConfig with one JavaScript build to make main's`);
  fs.writeFileSync(index, html);
  const worker = path.join(dir, 'flutter_service_worker.js');
  const text = fs.readFileSync(worker, 'utf8')
    .replace(/const RESOURCES = (\{[\s\S]*?\});/, (_, json) => {
      const resources = JSON.parse(json);
      for (const name of WASM_ONLY) delete resources[name];
      return `const RESOURCES = ${JSON.stringify(resources)};`;
    })
    .replace(/const CORE = (\[[\s\S]*?\]);/, (_, json) =>
      `const CORE = ${JSON.stringify(JSON.parse(json).filter((n) => !WASM_ONLY.includes(n)))};`);
  if (WASM_ONLY.some((n) => text.includes(`"${n}"`))) throw new Error('web-smoke: the worker still lists the WebAssembly build');
  fs.writeFileSync(worker, text);
  for (const name of WASM_ONLY) fs.rmSync(path.join(dir, name));
}

async function workerActive(page) {
  for (let i = 0; i < 120; i++) {
    if (await page.evaluate(async () => (await navigator.serviceWorker.getRegistration())?.active?.state === 'activated')) return true;
    await page.waitForTimeout(500);
  }
  return false;
}

async function rows({ browser, url, open, check, onItsThread, codeSent, deployed }) {
  const onJavaScript = (seen, what) => {
    check(seen.painted && seen.errors.length === 0, `${what} paints, no page errors ${seen.errors.join(' | ')}`);
    check(seen.drawing === 'canvaskit', `${what} draws with CanvasKit (${seen.drawing})`);
    check(!seen.startFailed, `${what} reports no failed WebAssembly start: the loader chose JavaScript`);
    check(seen.code.includes('main.dart.js') && !seen.code.includes('main.dart.wasm'),
      `${what} runs the JavaScript build, the WebAssembly one never fetched (${seen.code.join(', ')})`);
  };

  // 8. A browser that cannot run the WebAssembly build: the JavaScript one, by Flutter's
  // loader, and the only one its worker downloads after a deploy.
  for (const [what, script] of [['no WasmGC', noWasmGC], ['a Safari engine', safariEngine]]) {
    const context = await browser.newContext();
    await context.addInitScript(script);
    for (const p of ['', 'join/ABCD']) {
      const seen = await open(context, `${url}${p}`, `/${p} in a browser with ${what}`);
      onJavaScript(seen, `/${p} in a browser with ${what}`);
      if (p) check(await workerActive(seen.page), `a browser with ${what} registers the service worker`);
      await seen.page.close();
    }
    codeSent();
    deployed('A');
    const next = await open(context, url, `the first open after a deploy with ${what}`);
    const code = codeSent();
    onJavaScript(next, `the first open after a deploy with ${what}`);
    check(next.build === 'A' && code.join() === 'main.dart.js',
      `it downloads the new JavaScript code once, the WebAssembly never (build ${next.build}, ${code.join(', ')})`);
    await next.page.close();
    deployed('B');
    await context.close();
  }

  // 9. A WebAssembly build that fails to start, in its load or in its engine's start:
  // the JavaScript one at once, never the launch mark; the next open of that build
  // goes straight to JavaScript; the next deploy tries WebAssembly again.
  const fellBack = (seen, what) => {
    check(seen.painted && seen.errors.length === 0, `${what} paints, no page errors ${seen.errors.join(' | ')}`);
    check(seen.drawing === 'canvaskit' && seen.code.includes('main.dart.js'),
      `${what} runs the JavaScript build (${seen.drawing}, ${seen.code.join(', ')})`);
    check(seen.startFailed && seen.isolated === true,
      `${what} flags the failed start for the field summary (${seen.startFailed}, isolated ${seen.isolated})`);
  };
  const broken = await browser.newContext({ serviceWorkers: 'block' });
  await broken.route('**/main.dart.wasm', (r) =>
    r.fulfill({ status: 200, contentType: 'application/wasm', body: Buffer.from('\0asm broken') }));
  const failed = await open(broken, url, '/ with its WebAssembly build broken');
  fellBack(failed, '/ with its WebAssembly build broken');
  check(failed.code.includes('main.dart.wasm'), `it tried WebAssembly first (${failed.code.join(', ')})`);
  await failed.page.close();
  const again = await open(broken, `${url}join/ABCD`, '/join/ABCD, the next open of that build');
  fellBack(again, '/join/ABCD, the next open of that build');
  check(!again.code.includes('main.dart.wasm'),
    `the next open of that build does not fetch main.dart.wasm (${again.code.join(', ')})`);
  await again.page.close();
  await broken.unroute('**/main.dart.wasm');
  deployed('A');
  const next = await open(broken, url, 'the next deploy after a remembered failure');
  onItsThread(next, 'the next deploy after a remembered failure');
  check(next.errors.length === 0, `no page errors there ${next.errors.join(' | ')}`);
  await next.page.close();
  deployed('B');
  await broken.close();

  const engine = await browser.newContext({ serviceWorkers: 'block' });
  await engine.addInitScript(engineThrows);
  const thrown = await open(engine, url, '/ with its engine start throwing');
  fellBack(thrown, '/ with its engine start throwing');
  check(thrown.code.includes('main.dart.wasm'), `the engine that threw was WebAssembly's (${thrown.code.join(', ')})`);
  await thrown.page.close();
  await engine.close();

  // 9b. The launch mark never stays over a screen: in the JavaScript build it goes as in the
  // WebAssembly one (every row above waits for it); a picture that is lost costs the
  // picture; one that never comes keeps it until the first touch.
  const door = '**/scenes/street_door.webp';
  const lost = await browser.newContext({ serviceWorkers: 'block' });
  await lost.route(door, (r) => r.abort());
  const bare = await open(lost, url, '/ with its picture lost');
  check(bare.painted, 'the launch mark goes though the picture is lost');
  await bare.page.close();
  await lost.close();
  const never = await browser.newContext({ serviceWorkers: 'block' });
  await never.route(door, () => {});
  await never.addInitScript(() => window.addEventListener('flutter-first-frame', () => { window.mvFirstFrame = true; }));
  const waiting = await never.newPage();
  await waiting.goto(url);
  // Looked at after Flutter's first frame, which is empty: before it any mark is still up.
  await waiting.waitForFunction(() => window.mvFirstFrame === true, null, { timeout: 30000 });
  const up = () => waiting.evaluate(() => !!document.getElementById('launch'));
  check(await up(), 'the launch mark waits for a picture on its way');
  const middle = waiting.viewportSize();
  for (let i = 0; i < 60 && await up(); i++) {
    await waiting.mouse.click(middle.width / 2, middle.height / 2);
    await waiting.waitForTimeout(250);
  }
  check(!await up(), 'and goes with a touch, which goes through it, when it never comes');
  await waiting.close();
  await never.close();

  // 10. A phone on main's deploy (JavaScript only, not isolated), its worker and its
  // cached page in, meets this deploy: its next open is this build, never blank.
  const phone = await browser.newContext();
  deployed('M');
  const before = await open(phone, url, "a first visit on main's deploy");
  check(before.painted && before.build === 'M' && before.drawing === 'canvaskit' && before.isolated === false,
    `main's deploy: the JavaScript build, not isolated (build ${before.build}, ${before.drawing}, isolated ${before.isolated})`);
  check(await workerActive(before.page), "main's deploy registers its service worker");
  await before.page.close();
  const held = await open(phone, url, "a return on main's deploy");
  check(held.painted && held.controlled && held.build === 'M', `a return on main's deploy is served by its worker (${held.controlled})`);
  await held.page.close();
  deployed('B');
  for (const p of ['', 'join/ABCD']) {
    const seen = await open(phone, `${url}${p}`, `/${p}: that phone's first open after this deploy`);
    check(seen.painted && seen.build === 'B', `/${p}: a phone on main's deploy opens this build, painted (build ${seen.build}, painted ${seen.painted})`);
    onItsThread(seen, `/${p}: that phone's first open after this deploy`);
    check(seen.errors.length === 0, `no page errors there ${seen.errors.join(' | ')}`);
    await seen.page.close();
  }
  await phone.close();
}

module.exports = { ISOLATION, asMain, rows };
