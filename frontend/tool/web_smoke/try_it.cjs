// The app's builds in a real browser, served as Vercel serves them (routes.cjs:
// vercel.json compiled by Vercel's own routing-utils, its headers on top of Vercel's
// default of revalidating every file):
// (i) each try-it link (<app origin>/<name>/, the list in tool/try_it_build.sh) loads on
// a first visit, with the renderer and headers its line declares (/classic/: the
// JavaScript build on CanvasKit, not isolated, no multisampling), and registers no
// service worker;
// (ii) the same after the default app at / has installed its worker;
// (iii) / and a table's link: cross-origin isolated, WebAssembly drawing on its own
// thread, the worker registered, and the same on a second visit through the worker;
// (iv) `?classic` (web/flutter_bootstrap.js): the JavaScript build, remembered on the
// next plain visit, `?classic=0` back to WebAssembly; on a table's link too; and when
// the WebAssembly build fails to start at all;
// (v) a browser that cannot run the WebAssembly build gets the JavaScript one with no
// `?classic`: emulated by the two things Flutter's loader asks (the browser's answer to
// its WasmGC probe, and the browser's engine), never fetching the WebAssembly build.
//
// usage: node tool/web_smoke/try_it.cjs <build/web made by tool/vercel_build.sh>
// TRY_IT_SHOTS=<folder>: also saves each page as a picture (411x915 at 2.625).
// Headless Chrome draws WebGL in software (SwiftShader).
'use strict';
const crypto = require('crypto');
const fs = require('fs');
const http = require('http');
const path = require('path');
const { chromium } = require('playwright');
const { compile, resolve, tryItLinks } = require('./routes.cjs');

const routes = compile();
const LINKS = tryItLinks();
const build = path.resolve(process.argv[2] || 'build/web');
const shots = process.env.TRY_IT_SHOTS ? path.resolve(process.env.TRY_IT_SHOTS) : null;
for (const file of ['main.dart.wasm', ...LINKS.map(({ name }) => `${name}/index.html`)]) {
  if (!fs.existsSync(path.join(build, file))) {
    console.error(`try-it smoke: no ${file} in ${build} (build it with tool/vercel_build.sh)`);
    process.exit(2);
  }
}

const types = {
  '.js': 'text/javascript', '.mjs': 'text/javascript', '.html': 'text/html',
  '.json': 'application/json', '.wasm': 'application/wasm', '.webp': 'image/webp',
  '.png': 'image/png', '.ttf': 'font/ttf', '.otf': 'font/otf', '.txt': 'text/plain',
};
const vercelScripts = {
  '/_vercel/speed-insights/script.js': path.join(__dirname, 'vercel', 'speed-insights.js'),
  '/_vercel/insights/script.js': path.join(__dirname, 'vercel', 'insights.js'),
};
const server = http.createServer((req, res) => {
  const url = decodeURIComponent(req.url.split('?')[0]);
  if (url.startsWith('/_vercel/')) {
    res.writeHead(200, { 'Content-Type': vercelScripts[url] ? 'text/javascript' : 'application/json' });
    return res.end(vercelScripts[url] ? fs.readFileSync(vercelScripts[url]) : '{}');
  }
  const isFile = (p) => {
    const file = path.join(build, p === '/' ? 'index.html' : p);
    return file.startsWith(build) && fs.existsSync(file) && fs.statSync(file).isFile();
  };
  const answer = resolve(routes, url, isFile);
  const headers = { 'Cache-Control': 'public, max-age=0, must-revalidate', ...answer.headers };
  if (answer.redirect) {
    res.writeHead(answer.redirect.status, { Location: answer.redirect.location });
    return res.end();
  }
  if (answer.notFound) {
    res.writeHead(404, { ...headers, 'Content-Type': 'text/plain' });
    return res.end('NOT_FOUND');
  }
  const file = path.join(build, answer.file === '/' ? 'index.html' : answer.file);
  const body = fs.readFileSync(file);
  headers.ETag = `"${crypto.createHash('md5').update(body).digest('hex')}"`;
  res.writeHead(200, { ...headers, 'Content-Type': types[path.extname(file)] || 'application/octet-stream' });
  return res.end(body);
});

const failures = [];
function check(ok, what) {
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${what}`);
  if (!ok) failures.push(what);
}

function recordContexts() {
  window.mvContexts = [];
  for (const Kind of [window.HTMLCanvasElement, window.OffscreenCanvas]) {
    if (!Kind) continue;
    const original = Kind.prototype.getContext;
    Kind.prototype.getContext = function (type, attributes) {
      const context = original.call(this, type, attributes);
      if (context && /webgl/.test(type)) {
        window.mvContexts.push({
          type,
          asked: attributes ? attributes.antialias : undefined,
          antialias: context.getContextAttributes().antialias,
          samples: context.getParameter(context.SAMPLES),
        });
      }
      return context;
    };
  }
}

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

async function newContext(browser, { scripts = [], ...options } = {}) {
  const context = await browser.newContext({ viewport: { width: 411, height: 915 }, deviceScaleFactor: 2.625, ...options });
  for (const script of [recordContexts, ...scripts]) await context.addInitScript(script);
  return context;
}

async function open(context, url, label) {
  const page = await context.newPage();
  const errors = [];
  const fetched = [];
  page.on('pageerror', (e) => errors.push(e.message.slice(0, 200)));
  page.on('request', (r) => fetched.push(new URL(r.url()).pathname));
  // Whether a worker held the page as it opened. Asked later, the answer depends on how
  // fast the worker a first visit registers installs: once active it claims the open page.
  await page.addInitScript(() => {
    if (window.top === window) window.mvHeldAtOpen = !!navigator.serviceWorker && navigator.serviceWorker.controller != null;
  });
  await page.goto(url);
  const painted = await page
    .waitForFunction(() => document.getElementById('launch') === null, null, { timeout: 60000 })
    .then(() => true, () => false);
  await page.waitForTimeout(1500);
  const state = await page.evaluate(async () => {
    const skwasm = window._flutter_skwasmInstance;
    // Flutter's probe of which WebGL there is asks for nothing; the drawing contexts do.
    const app = (window.mvContexts || []).filter((c) => c.asked !== undefined);
    let remembered = null;
    try { remembered = localStorage.getItem('mv.classic'); } catch (_) { remembered = 'unreadable'; }
    return {
      path: location.pathname,
      search: location.search,
      isolated: window.crossOriginIsolated,
      renderer: skwasm ? 'skwasm' : window.flutterCanvasKit ? 'canvaskit' : 'unknown',
      ownThread: !!(skwasm && skwasm.wasmMemory && skwasm.wasmMemory.buffer instanceof SharedArrayBuffer),
      contexts: app,
      controlled: window.mvHeldAtOpen === true,
      remembered,
      workers: (await navigator.serviceWorker.getRegistrations()).map((r) => ({
        scope: new URL(r.scope).pathname,
        script: r.active ? new URL(r.active.scriptURL).pathname : null,
      })),
    };
  });
  const base = state.path.replace(/(join\/[^/]+\/?)$/, '');
  const code = ['main.dart.wasm', 'main.dart.mjs', 'main.dart.js'].filter((f) => fetched.includes(base + f));
  if (shots) {
    fs.mkdirSync(shots, { recursive: true });
    await page.screenshot({ path: path.join(shots, `${label.replace(/[^a-z0-9]+/gi, '_')}.png`) });
  }
  const gl = state.contexts.map((c) => `${c.type} antialias ${c.antialias} samples ${c.samples}`).join(', ');
  console.log(`     ${label}: ${painted ? 'painted' : 'NOT painted'} at ${state.path}${state.search},` +
    ` isolated ${state.isolated}, ${state.renderer}${state.ownThread ? ' on its own thread' : ''},` +
    ` code [${code.join(', ')}], WebGL [${gl}], served by a worker ${state.controlled},` +
    ` mv.classic ${state.remembered}, service workers ${JSON.stringify(state.workers)}`);
  await page.close();
  return { painted, errors, code, ...state };
}

async function workerActive(context, url) {
  const page = await context.newPage();
  await page.goto(url);
  let active = false;
  for (let i = 0; i < 120 && !active; i++) {
    active = await page.evaluate(async () => (await navigator.serviceWorker.getRegistration())?.active?.state === 'activated');
    if (!active) await page.waitForTimeout(500);
  }
  await page.close();
  return active;
}

function loads(seen, url) {
  check(seen.painted && seen.errors.length === 0, `${url} loads, no page errors ${seen.errors.join(' | ')}`);
}

function onItsThread(seen, url) {
  loads(seen, url);
  check(seen.isolated === true, `${url} is cross-origin isolated (${seen.isolated})`);
  check(seen.renderer === 'skwasm' && seen.ownThread, `${url} draws with WebAssembly on its own thread (${seen.renderer})`);
  check(seen.code.includes('main.dart.wasm') && !seen.code.includes('main.dart.js'),
    `${url} runs the WebAssembly build (${seen.code.join(', ')})`);
}

function onJavaScript(seen, url) {
  loads(seen, url);
  check(seen.renderer === 'canvaskit', `${url} draws with CanvasKit (${seen.renderer})`);
  check(seen.code.includes('main.dart.js') && !seen.code.includes('main.dart.wasm'),
    `${url} runs the JavaScript build, the WebAssembly one never fetched (${seen.code.join(', ')})`);
}

function judgeLink(link, seen, url, workers) {
  const isolated = Boolean(link.headers['Cross-Origin-Opener-Policy']);
  const wasm = link.flags.includes('--wasm');
  loads(seen, url);
  check(seen.path === url, `${url} stays at its address (${seen.path})`);
  check(seen.isolated === isolated, `${url} cross-origin isolated: ${seen.isolated}, wanted ${isolated}`);
  check(seen.renderer === (wasm ? 'skwasm' : 'canvaskit'), `${url} draws with ${seen.renderer}`);
  if (wasm) check(seen.ownThread, `${url} draws on its own thread`);
  if (!wasm) {
    check(seen.contexts.length > 0 && seen.contexts.every((c) => !c.antialias && c.samples === 0),
      `${url} draws into WebGL with no multisampling (0 samples)`);
  }
  check(JSON.stringify(seen.workers) === JSON.stringify(workers),
    `${url} registers no service worker of its own (${JSON.stringify(seen.workers)})`);
}

const SITE_WORKER = [{ scope: '/', script: '/flutter_service_worker.js' }];

(async () => {
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const origin = `http://localhost:${server.address().port}`;
  const browser = await chromium.launch({
    executablePath: process.env.CHROME || undefined,
    args: ['--enable-unsafe-swiftshader', '--use-angle=swiftshader'],
  });
  try {
    console.log('(i) each link on a first visit');
    for (const link of LINKS) {
      const context = await newContext(browser);
      for (const url of [`/${link.name}/`, `/${link.name}/join/ABCD`]) {
        judgeLink(link, await open(context, origin + url, `first ${url}`), url, []);
      }
      await context.close();
    }

    console.log('(ii) each link after / installed its service worker');
    for (const link of LINKS) {
      const context = await newContext(browser);
      check(await workerActive(context, `${origin}/`), `/ installed its service worker (before ${link.name})`);
      for (const url of [`/${link.name}/`, `/${link.name}/join/ABCD`]) {
        judgeLink(link, await open(context, origin + url, `after / ${url}`), url, SITE_WORKER);
      }
      await context.close();
    }

    console.log('(iii) the app: / and a table\'s link, a first visit and a return through the worker');
    for (const first of ['/', '/join/ABCD']) {
      const context = await newContext(browser);
      const seen = await open(context, origin + first, `first ${first}`);
      onItsThread(seen, first);
      check(!seen.controlled, `${first} on a first visit is not held by a service worker`);
      check(await workerActive(context, origin + first), `${first} registers the site's service worker`);
      for (const url of ['/', '/join/ABCD']) {
        const back = await open(context, origin + url, `return ${url}`);
        onItsThread(back, `${url} (a return)`);
        check(back.controlled, `${url} (a return) is served by the service worker`);
      }
      await context.close();
    }

    console.log('(iv) ?classic: the JavaScript build, remembered until ?classic=0');
    {
      const context = await newContext(browser);
      check(await workerActive(context, `${origin}/`), '/ installed its service worker');
      const asked = await open(context, `${origin}/?classic`, 'asked /?classic');
      onJavaScript(asked, '/?classic');
      check(asked.search === '' && asked.remembered === '1',
        `/?classic leaves the address as / (${asked.path}${asked.search}) and remembers it (${asked.remembered})`);
      for (const url of ['/', '/join/ABCD']) {
        onJavaScript(await open(context, origin + url, `remembered ${url}`), `${url} after ?classic`);
      }
      const cleared = await open(context, `${origin}/?classic=0`, 'cleared /?classic=0');
      onItsThread(cleared, '/?classic=0');
      check(cleared.search === '' && cleared.remembered === null,
        `/?classic=0 leaves the address as / (${cleared.search}) and forgets it (${cleared.remembered})`);
      onItsThread(await open(context, `${origin}/`, 'after ?classic=0 /'), '/ after ?classic=0');
      await context.close();
    }
    {
      const context = await newContext(browser);
      const joined = await open(context, `${origin}/join/ABCD?classic`, 'asked /join/ABCD?classic');
      onJavaScript(joined, '/join/ABCD?classic');
      check(joined.path === '/join/ABCD' && joined.search === '',
        `/join/ABCD?classic stays at the table's link (${joined.path}${joined.search})`);
      await context.close();
    }
    {
      // The WebAssembly build is broken: it fails on start, and ?classic still opens the app.
      const context = await newContext(browser, { serviceWorkers: 'block' });
      await context.route('**/main.dart.wasm', (r) =>
        r.fulfill({ status: 200, contentType: 'application/wasm', body: Buffer.from('\0asm broken') }));
      const crashed = await open(context, `${origin}/`, 'a broken WebAssembly build /');
      check(!crashed.painted, `with its WebAssembly build broken, / does not start (painted ${crashed.painted})`);
      onJavaScript(await open(context, `${origin}/?classic`, 'a broken WebAssembly build /?classic'),
        '/?classic with the WebAssembly build broken');
      await context.close();
    }

    console.log('(v) a browser that cannot run the WebAssembly build, with no ?classic');
    for (const [what, script] of [['no WasmGC', noWasmGC], ['a Safari engine', safariEngine]]) {
      const context = await newContext(browser, { scripts: [script] });
      for (const url of ['/', '/join/ABCD']) {
        const seen = await open(context, origin + url, `${what} ${url}`);
        onJavaScript(seen, `${url} in a browser with ${what}`);
        check(seen.remembered === null, `${url} in a browser with ${what} remembers nothing (${seen.remembered})`);
      }
      await context.close();
    }
  } finally {
    await browser.close();
    server.close();
  }
  if (failures.length) {
    console.log(`\n${failures.length} failed`);
    process.exit(1);
  }
  console.log('\ntry-it smoke: all passed');
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
