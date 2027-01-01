// The built web page in a real browser, served as Vercel serves it: the
// routing is frontend/vercel.json compiled by Vercel's own routing-utils and
// walked in Vercel's order (routes.cjs: redirects, then files, then the
// rewrite, else 404; its headers on top of Vercel's default of
// revalidating every file). A first visit loads, a return loads (from
// Flutter's service worker), and a second build served in the first one's
// place (a deploy) runs on its first open, each cross-origin isolated and drawing
// with WebAssembly on its own thread; neither downloads the code twice, or the build the
// phone does not run; a table's link
// (`/join/<code>`) opens the app, as a return and as a first visit that
// registers the whole site's worker; a made-up picture is a 404 and
// `/commit.txt` is the commit built; and an app left open on the old build
// reloads itself for the new one when it is resumed (once, never in a loop,
// even when the shell it reloads into is still the old one); and Vercel's two
// scripts (recorded copies, vercel/) send a table link's route pattern, never
// its code, in their bodies or their Referer; and a picture still on its way as the first
// visit's worker takes the page is kept as the others are. The phones the WebAssembly build is
// not for, a WebAssembly build that fails to start, and a phone that held main's
// JavaScript-only deploy: fallback.cjs. The scanned link's name page: name_page.cjs.
//
// usage: node tool/web_smoke/smoke.cjs <release build/web>
// Needs the `playwright` package (NODE_PATH, or installed beside this file)
// and its Chromium. No backend: the app opens on 01 with nothing signed in.
// The build must have been made with BUILD_COMMIT=<40 times "a"> (run.sh).
'use strict';
const crypto = require('crypto');
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const { chromium } = require('playwright');

// The commits of the deploys. The build under test was made with
// BUILD_COMMIT=<COMMIT_A> (tool/web_smoke/run.sh); the deploys carry their own.
const COMMIT_A = 'a'.repeat(40);
const COMMIT_B = 'b'.repeat(40);
const { compile, resolve } = require('./routes.cjs');
const fallback = require('./fallback.cjs');
const namePage = require('./name_page.cjs');
// vercel.json as Vercel compiles and walks it (routes.cjs), not read by hand.
const routes = compile();

const build = path.resolve(process.argv[2] || 'build/web');
// The deployed build is both: WebAssembly (main.dart.mjs loads main.dart.wasm) where
// the browser runs it, JavaScript (main.dart.js) elsewhere (tool/vercel_build.sh).
const CODE = ['main.dart.js', 'main.dart.mjs', 'main.dart.wasm'];
const SCRIPTS = ['main.dart.js', 'main.dart.mjs'];
// A picture and a font a first visit loads, which B changes, and the drawing engine, which it does not.
const CHANGED = ['assets/assets/skins/shadow_paper/scenes/street_door.webp', 'assets/assets/fonts/gloock/Gloock-Regular.ttf'];
const engine = '/canvaskit/skwasm.wasm';
// A picture 01 loads ahead, after its first frame.
const LATE = '/assets/assets/skins/shadow_paper/layers/night_village/clouds_cream.webp';
for (const name of CODE) {
  if (!fs.existsSync(path.join(build, name))) {
    console.error(`web-smoke: no ${name} in ${build} (a --wasm build: tool/web_smoke/run.sh)`);
    process.exit(2);
  }
}
for (const name of ['main.dart.js', 'main.dart.wasm']) {
  if (!fs.readFileSync(path.join(build, name)).includes(COMMIT_A)) {
    console.error(`web-smoke: ${name} was not made with BUILD_COMMIT=${COMMIT_A} (tool/web_smoke/run.sh)`);
    process.exit(2);
  }
}

// Deploys of the same build, told apart by a line at the end of its scripts
// (`window.mvBuild`) and the commit compiled into it (as text in both builds, the
// same length: the WebAssembly stays whole). B's service worker lists the changed
// files with their new hashes and its page a new worker version, as a real deploy
// that changed the app would: the worker updates and drops the old copy. `commit`
// is what /commit.txt says; `appCommit` the build id inside the app (C: a shell
// that is still the old build's under the new commit.txt).
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'web-smoke-'));
const md5 = (file) => crypto.createHash('md5').update(fs.readFileSync(file)).digest('hex');
function swap(bytes, from, to) {
  const parts = [];
  let at = 0;
  for (let i = bytes.indexOf(from); i >= 0; i = bytes.indexOf(from, at)) {
    parts.push(bytes.subarray(at, i), to);
    at = i + from.length;
  }
  parts.push(bytes.subarray(at));
  return Buffer.concat(parts);
}
function deploy(name, version, commit, appCommit = commit, changed = []) {
  const dir = path.join(root, name);
  fs.cpSync(build, dir, { recursive: true });
  const worker = path.join(dir, 'flutter_service_worker.js');
  let text = fs.readFileSync(worker, 'utf8');
  for (const code of [...CODE, ...changed]) {
    const file = path.join(dir, code);
    fs.writeFileSync(file, swap(fs.readFileSync(file), Buffer.from(COMMIT_A), Buffer.from(appCommit)));
    if (SCRIPTS.includes(code)) fs.appendFileSync(file, `\n;window.mvBuild=${JSON.stringify(name)};\n`);
    if (changed.includes(code)) fs.appendFileSync(file, '\n');
    const key = code.replace(/\./g, '\\.');
    text = text.replace(new RegExp(`"${key}": "[0-9a-f]+"`), `"${code}": "${md5(file)}"`);
  }
  fs.writeFileSync(path.join(dir, 'commit.txt'), `${commit}\n`);
  const index = path.join(dir, 'index.html');
  fs.writeFileSync(
    index,
    fs.readFileSync(index, 'utf8').replace(/var version = "\d+"/, `var version = "${version}"`),
  );
  fs.writeFileSync(worker, text.replace(/"(\/|index\.html)": "[0-9a-f]+"/g, (_, page) => `"${page}": "${md5(index)}"`));
}
deploy('A', '1111', COMMIT_A);
deploy('B', '2222', COMMIT_B, COMMIT_B, CHANGED);
deploy('C', '3333', COMMIT_B, COMMIT_A);
deploy('M', '5555', COMMIT_A);
fallback.asMain(path.join(root, 'M'));

let current = 'A';
// The app's code sent in full (a 304 is not) since the last ask, to the page or its worker.
let sent = [];
const codeSent = () => sent.splice(0).sort();
// Every file asked for since the last ask, unchanged or not, and a deploy that lands as
// the worker's script is asked for (step 6b).
let asked = [];
let lands = null;
// The network is gone: every request is dropped.
let unreachable = false;
// A file answered late: given a path, what its answer waits for (step 11).
let slow = null;
const types = {
  '.js': 'text/javascript', '.mjs': 'text/javascript', '.html': 'text/html',
  '.json': 'application/json', '.wasm': 'application/wasm', '.webp': 'image/webp',
  '.png': 'image/png', '.ttf': 'font/ttf', '.woff2': 'font/woff2', '.otf': 'font/otf', '.txt': 'text/plain',
};
// Vercel's own paths (/_vercel/...), answered as Vercel does before any route:
// its two scripts (recorded copies, tool/web_smoke/vercel/), and their intake,
// whose bodies are kept here to be read (step 7).
const vercelScripts = {
  '/_vercel/speed-insights/script.js': path.join(__dirname, 'vercel', 'speed-insights.js'),
  '/_vercel/insights/script.js': path.join(__dirname, 'vercel', 'insights.js'),
};
const vercelSent = [];
const server = http.createServer(async (req, res) => {
  if (unreachable) return req.socket.destroy();
  const url = decodeURIComponent(req.url.split('?')[0]);
  if (slow) await slow(url);
  if (url.startsWith('/_vercel/')) {
    if (vercelScripts[url]) {
      res.writeHead(200, { 'Content-Type': 'text/javascript' });
      return res.end(fs.readFileSync(vercelScripts[url]));
    }
    let body = '';
    req.on('data', (c) => { body += c; });
    req.on('end', () => {
      if (req.method === 'POST') {
        vercelSent.push({ path: url, body, referer: req.headers.referer || '' });
      }
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end('{}');
    });
    return undefined;
  }
  asked.push(url);
  if (lands && url === '/flutter_service_worker.js') [current, lands] = [lands, null];
  const dir = path.join(root, current);
  const isFile = (p) => {
    const file = path.join(dir, p === '/' ? 'index.html' : p);
    return file.startsWith(dir) && fs.existsSync(file) && fs.statSync(file).isFile();
  };
  // Vercel's default is to revalidate every file; the routes add their own headers.
  const answer = resolve(routes, url, isFile);
  const headers = { 'Cache-Control': 'public, max-age=0, must-revalidate', ...answer.headers };
  // main's deploy (M) was not cross-origin isolated.
  if (current === 'M') for (const name of fallback.ISOLATION) delete headers[name];
  if (answer.redirect) {
    res.writeHead(answer.redirect.status, { Location: answer.redirect.location });
    return res.end();
  }
  if (answer.notFound) {
    res.writeHead(404, { 'Content-Type': 'text/plain' });
    return res.end('NOT_FOUND');
  }
  const file = path.join(dir, answer.file === '/' ? 'index.html' : answer.file);
  const body = fs.readFileSync(file);
  const etag = `"${crypto.createHash('md5').update(body).digest('hex')}"`;
  headers.ETag = etag;
  if (req.headers['if-none-match'] === etag) {
    res.writeHead(304, headers);
    return res.end();
  }
  if (CODE.includes(url.slice(1))) sent.push(url.slice(1));
  res.writeHead(200, { ...headers, 'Content-Type': types[path.extname(file)] || 'application/octet-stream' });
  res.end(body);
});

const failures = [];
function check(ok, what) {
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${what}`);
  if (!ok) failures.push(what);
}

async function open(context, url, label) {
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message.slice(0, 200)));
  const logs = [];
  page.on('console', (m) => logs.push(m.text().slice(0, 120)));
  const fetched = [];
  page.on('request', (r) => fetched.push(new URL(r.url()).pathname));
  const answered = new Set();
  page.on('response', (r) => answered.add(new URL(r.url()).pathname));
  // What the tab itself asks for, in its order. Loads: the page asked for anew (the app writing
  // its own address into the tab is not one, nor is the worker's own fetch of the page). Looks:
  // which build is live (/commit.txt), when the last one came, and how many the last load followed.
  const tab = { loads: 0, looks: 0, lookedAt: 0, loadedAfter: 0 };
  page.on('request', (r) => {
    if (r.isNavigationRequest() && r.frame() === page.mainFrame()) [tab.loads, tab.loadedAfter] = [tab.loads + 1, tab.looks];
    if (new URL(r.url()).pathname === '/commit.txt') [tab.looks, tab.lookedAt] = [tab.looks + 1, Date.now()];
  });
  const started = Date.now();
  // Whether a worker held the page as it opened. Asked later, the answer depends on how
  // fast the worker a first visit registers installs: once active it claims the open page.
  await page.addInitScript(() => {
    if (window.top === window) window.mvHeldAtOpen = !!navigator.serviceWorker && navigator.serviceWorker.controller != null;
  });
  await page.goto(url);
  // The launch mark goes once Flutter has rasterized a picture (webFirstPicture).
  const painted = await page
    .waitForFunction(() => document.getElementById('launch') === null, null, { timeout: 30000 })
    .then(() => true, () => false);
  const state = await page.evaluate(async () => {
    const r = await navigator.serviceWorker.getRegistration();
    const skwasm = window._flutter_skwasmInstance;
    return {
      build: window.mvBuild ?? null,
      controlled: window.mvHeldAtOpen === true,
      worker: r?.active?.scriptURL?.split('/').pop() ?? null,
      isolated: window.crossOriginIsolated,
      startFailed: window.mvWasmStartFailed === true,
      // CanvasKit first: a WebAssembly build that failed to start may have left its skwasm.
      drawing: window.flutterCanvasKit ? 'canvaskit'
        : skwasm && skwasm.wasmMemory && skwasm.wasmMemory.buffer instanceof SharedArrayBuffer
          ? 'skwasm on its own thread' : skwasm ? 'skwasm' : 'unknown',
    };
  });
  const code = ['main.dart.wasm', 'main.dart.mjs', 'main.dart.js'].filter((f) => fetched.includes(`/${f}`));
  if (process.env.WEB_SMOKE_DEBUG) console.log(JSON.stringify(state), logs.join(' | '));
  console.log(`     ${label}: ${painted ? `first frame in ${Date.now() - started} ms` : 'no first frame'}, ` +
    `build ${state.build}, served by the worker: ${state.controlled}, isolated ${state.isolated}, ${state.drawing}, ` +
    `code [${code.join(', ')}]`);
  return { page, painted, errors, tab, code, answered, ...state };
}

// The default app: WebAssembly drawing on its own thread, which needs the page
// cross-origin isolated (frontend/vercel.json), on every visit, worker or not.
function onItsThread(seen, what) {
  check(seen.isolated === true && seen.drawing === 'skwasm on its own thread',
    `${what} is cross-origin isolated and draws on its own thread (${seen.isolated}, ${seen.drawing})`);
  check(!seen.startFailed, `${what} reports no failed WebAssembly start`);
  check(seen.code.includes('main.dart.wasm') && !seen.code.includes('main.dart.js'),
    `${what} runs the WebAssembly build, never the JavaScript one (${seen.code.join(', ')})`);
}

// The tab comes back to the foreground: what Flutter turns into the app's
// resume (the page's visibility goes hidden, then visible).
async function resume(page) {
  await page.evaluate(() => {
    const set = (v) => {
      Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => v });
      Object.defineProperty(document, 'hidden', { configurable: true, get: () => v === 'hidden' });
      document.dispatchEvent(new Event('visibilitychange'));
    };
    set('hidden');
    set('visible');
  });
}

// The names in the worker's cache once it holds all that [wanted] names, asked each time (a page
// goes on loading), and neither has grown for a second, each with whether it is, byte for byte,
// the file of the deploy [deployed]. One that never comes is a failure.
async function kept(page, wanted, deployed) {
  let last = '';
  let missing = [];
  for (let i = 0; i < 60; i++) {
    const files = await page.evaluate(async () => {
      if (!(await caches.has('flutter-app-cache'))) return {};
      const cache = await caches.open('flutter-app-cache');
      const files = {};
      for (const request of await cache.keys()) {
        const sum = await crypto.subtle.digest('SHA-256', await (await cache.match(request)).arrayBuffer());
        files[new URL(request.url).pathname] = Array.from(new Uint8Array(sum), (b) => b.toString(16).padStart(2, '0')).join('');
      }
      return files;
    });
    const names = wanted();
    const now = [...Object.keys(files).sort(), '', ...names].join();
    missing = names.filter((name) => !(name in files));
    if (missing.length === 0 && now === last) {
      return new Map(Object.entries(files).map(([file, sum]) => {
        const bytes = fs.readFileSync(path.join(root, deployed, file === '/' ? 'index.html' : file));
        return [file, sum === crypto.createHash('sha256').update(bytes).digest('hex')];
      }));
    }
    last = now;
    await page.waitForTimeout(1000);
  }
  check(false, `the worker's files are all in within a minute (missing: ${missing.join(', ')})`);
  return new Map();
}

// After a release to B the phone holds B's picture and font, and no file that is not B's.
async function allOfB(page, what) {
  const all = [...CHANGED.map((file) => `/${file}`), engine];
  const files = await kept(page, () => all, 'B');
  const wrong = [...files].filter(([, same]) => !same).map(([file]) => file);
  const missing = all.filter((file) => !files.has(file));
  check(wrong.length === 0 && missing.length === 0,
    `${what} holds all of the new build and none of the old (old: ${wrong.join(', ')}; missing: ${missing.join(', ')})`);
}

// Only ends a run that hangs: the app takes as long as a slow line needs to bring its worker
// up to date (lib/core/update/worker_renewal.dart), so no wait here is a guess of that. Once one
// wait was in vain the run is red, and the others are short: it ends before GitHub ends the job.
let bound = 300000;

async function until(so) {
  const end = Date.now() + bound;
  let last; // a page asked as it reloads throws, and one that hangs never answers
  const ask = () => {
    let late;
    const inTime = new Promise((r) => { late = setTimeout(r, end - Date.now(), false); });
    return Promise.race([(async () => so())().catch((e) => { last = e; return false; }), inTime]).finally(() => clearTimeout(late));
  };
  let is = await ask();
  while (!is && Date.now() < end) {
    await new Promise((r) => setTimeout(r, 100));
    is = await ask();
  }
  if (!is) {
    bound = 15000;
    console.log(`     waited in vain${last ? `, last error: ${last.message.split('\n')[0]}` : ''}`);
  }
  return is;
}

// Once the page's worker is installed: the address it holds, else null.
const workerScope = (page) => until(() => page.evaluate(async () => {
  const r = await navigator.serviceWorker.getRegistration();
  return r?.active?.state === 'activated' ? r.scope : null;
}));

// The tab comes back once, when the app may look again: 10 s after its last look
// (`NewBuild.gap`). True once it has looked.
async function comeBack({ page, tab }) {
  await until(() => Date.now() - tab.lookedAt > 10500);
  const before = tab.looks;
  await resume(page);
  return until(() => tab.looks > before);
}

// The tab reloads for the look it just took. A second look first means that it gave up, and that
// only its slow timer (`NewBuild.every`) would bring the new build.
async function reloads({ tab }, loads, what) {
  const looks = tab.looks;
  await until(() => tab.loads > loads || tab.looks > looks);
  check(tab.loads > loads && tab.loadedAfter === looks, `${what}, for that look and not a later one`);
  check(await until(() => tab.looks > looks), '...and the page it gets looks too');
}

(async () => {
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const url = `http://localhost:${server.address().port}/`;
  // Headless Chrome draws WebGL in software (SwiftShader).
  const browser = await chromium.launch({ args: ['--enable-unsafe-swiftshader', '--use-angle=swiftshader'] });
  const context = await browser.newContext();
  try {
    // 1. A first visit: the app paints, nothing waited for.
    const first = await open(context, url, 'first visit');
    check(first.painted && first.build === 'A', 'a first visit loads the app');
    check(!first.controlled, 'a first visit is not held by a service worker');
    onItsThread(first, 'a first visit');
    // The worker is registered once the app's own start is in.
    check(await workerScope(first.page), 'the first visit then registers the service worker');
    const firstCode = codeSent();
    check(firstCode.join() === 'main.dart.mjs,main.dart.wasm',
      `a first visit and its worker download the WebAssembly code once, the JavaScript never (${firstCode.join(', ')})`);
    check(first.errors.length === 0, `no page errors on the first visit ${first.errors.join(' | ')}`);
    const listed = fs.readFileSync(path.join(root, 'A', 'flutter_service_worker.js'), 'utf8');
    const askedFor = () => [...new Set([...asked, LATE])].filter((file) => !['/', '/index.html'].includes(file) && listed.includes(`"${file.slice(1)}": "`));
    let loaded = new Set();
    const firstKept = await kept(first.page, () => [...(loaded = new Set(askedFor()))], 'A');
    const pageLoaded = [...loaded].filter((file) => first.answered.has(file));
    check(firstKept.has(engine) && [...firstKept.values()].every(Boolean),
      `the worker then keeps what that visit loaded, as it was sent (${firstKept.size} files)`);
    check(CHANGED.every((file) => firstKept.has(`/${file}`)), '...the picture and the font the next deploy changes among them');
    check(!firstKept.has('/main.dart.js'), '...and not the build the phone does not run');
    await first.page.close();

    // 1b. The same evening with no network: the address opens the app from the phone.
    unreachable = true;
    const offline = await open(context, url, 'no network, after a first visit').catch((e) => ({ why: e.message.split('\n')[0] }));
    check(offline.painted === true && offline.build === 'A', `...and it opens with no network (${offline.why ?? offline.build})`);
    await Promise.all(context.pages().map((page) => page.close()));
    unreachable = false;
    asked = [];

    // 2. A return: the worker serves it.
    const back = await open(context, url, 'return');
    check(back.painted && back.build === 'A', 'a return loads the app');
    check(back.controlled, 'a return is served by the service worker');
    onItsThread(back, 'a return through the worker');
    check(back.errors.length === 0, `no page errors on the return ${back.errors.join(' | ')}`);
    let unasked = pageLoaded;
    for (let i = 0; i < 120 && unasked.length; i++) {
      unasked = pageLoaded.filter((file) => !back.answered.has(file));
      if (unasked.length) await back.page.waitForTimeout(500);
    }
    check(pageLoaded.includes(LATE) && unasked.length === 0,
      `a return loads the ${pageLoaded.length} files the first visit's page loaded (not yet: ${unasked.join(', ')})`);
    const reasked = asked.filter((file) => loaded.has(file));
    check(loaded.has(engine) && reasked.length === 0,
      `a return asks again for none of the ${loaded.size} files the first visit loaded (${reasked.join(', ')})`);
    await back.page.close();

    // 3. A deploy: B served in A's place. Its first open runs B.
    current = 'B';
    codeSent();
    asked = [];
    const deployed = await open(context, url, 'first open after a deploy');
    const newCode = codeSent();
    check(newCode.join() === 'main.dart.mjs,main.dart.wasm',
      `the first open after a deploy downloads the WebAssembly code once, the JavaScript never (${newCode.join(', ')})`);
    check(deployed.painted && deployed.build === 'B', 'the first open after a deploy runs the new build');
    check(deployed.errors.length === 0, `no page errors after the deploy ${deployed.errors.join(' | ')}`);
    onItsThread(deployed, 'the first open after a deploy');
    await allOfB(deployed.page, 'a phone that kept files, after a deploy,');
    check(!asked.includes(engine), '...and does not ask again for a file the deploy left as it was');
    await deployed.page.close();

    // 4. And it stays the new build, served by the new worker.
    const again = await open(context, url, 'return after the deploy');
    check(again.painted && again.build === 'B', 'a return after the deploy runs the new build');
    check(again.controlled, 'the new build is served by the service worker');
    onItsThread(again, 'a return after the deploy');
    await again.page.close();

    // 5. A table's link (`/join/<code>`, a path) is the app too.
    const link = await open(context, `${url}join/ABCD`, 'a join link');
    check(link.painted && link.build === 'B', "a table's link opens the app");
    check(link.controlled, "a table's link is served by the service worker");
    onItsThread(link, "a table's link through the worker");
    await link.page.close();

    // 5b. A file that is not there looks missing; commit.txt names the build;
    // /app still redirects and app routes still get the page.
    const status = async (p, init) => (await fetch(`${url}${p}`, { redirect: 'manual', ...init }));
    const missing = await status('assets/assets/skins/shadow_paper/roles/no-such-picture.webp');
    check(missing.status === 404, `a made-up picture is a 404, not the page (${missing.status})`);
    const missingFile = await status('somewhere/else.png');
    check(missingFile.status === 404, `any made-up file with an extension is a 404 (${missingFile.status})`);
    const commit = await status('commit.txt');
    check(commit.status === 200 && (await commit.text()).trim() === COMMIT_B, '/commit.txt is the commit built');
    check(commit.headers.get('cache-control') === 'no-cache', '/commit.txt is never kept without asking');
    const route = await status('join/ABCD');
    check(route.status === 200 && (await route.text()).includes('flutter'), 'an app route still gets the app');
    const app = await status('app');
    check(app.status === 307 && /android-latest/.test(app.headers.get('location') || ''), '/app still redirects');
    const links = await status('.well-known/assetlinks.json');
    check(links.status === 200 && links.headers.get('content-type') === 'application/json', 'assetlinks.json is still served as JSON');

    // 7. A tab left open on A while B goes live (its worker registered, as an
    // old tab's is): resumed, it reloads itself for B (nothing typed, nothing
    // in flight, on 01), and the reload gets B, not the old worker's copy of A.
    const open1 = await browser.newContext();
    current = 'A';
    const left = await open(open1, url, 'a tab left open on A');
    check(left.build === 'A' && await workerScope(left.page), 'a tab on A, its worker registered');
    check(await until(() => left.answered.has('/commit.txt')), '...and it has looked which build is live');
    const before = left.tab.loads;
    current = 'B';
    asked = [];
    check(await comeBack(left), 'an open tab looks again when resumed, once');
    await reloads(left, before, 'an open tab on the old build reloads itself for the new one when resumed');
    check(await until(() => left.page.evaluate(() => window.mvBuild === 'B')),
      `...and runs it (the new worker asked for: ${asked.includes('/flutter_service_worker.js')})`);
    await left.page.waitForTimeout(1000);
    check(left.tab.loads - before === 1, `...with one reload (${left.tab.loads - before} page loads)`);
    // The worker was updated, never let go of (a dropped connection at that moment would
    // otherwise leave the browser's offline page): it held the new page as that opened. Being
    // registered says nothing: a page without one registers its own.
    check(await left.page.evaluate(() => window.mvHeldAtOpen === true).catch(() => false), 'the reload kept the service worker registered');
    await open1.close();

    // 7b. No loop: a deploy whose commit.txt names a new build but whose shell
    // is still the old build (C). The tab reloads once and then leaves it.
    const stale = await browser.newContext();
    current = 'A';
    const old = await open(stale, url, 'open on A');
    check(old.build === 'A' && await workerScope(old.page) && await until(() => old.answered.has('/commit.txt')),
      'a fresh tab on A, its worker registered');
    current = 'C';
    const mark = old.tab.loads;
    check(await comeBack(old), 'it looks when resumed');
    await reloads(old, mark, '...reloads');
    check(await comeBack(old), '...and looks when resumed again');
    await old.page.waitForTimeout(3000);
    const loads = old.tab.loads - mark;
    check(loads === 1, `a shell that stays old is reloaded for once, never in a loop (${loads} page loads)`);
    await stale.close();
    current = 'B';

    // 6. A phone whose first visit is a table's link: the worker it then
    // registers is the whole site's, not the link's folder.
    const fresh = await browser.newContext();
    const linked = await open(fresh, `${url}join/ABCD`, 'a first visit by a join link');
    check(linked.painted && linked.build === 'B', "a first visit by a table's link loads the app");
    check(!linked.controlled, "a first visit by a table's link is not held by a service worker");
    onItsThread(linked, "a first visit by a table's link");
    const scope = await workerScope(linked.page);
    check(scope === url, `that visit registers the site's service worker (scope ${scope})`);
    check(linked.errors.length === 0, `no page errors on that visit ${linked.errors.join(' | ')}`);
    await fresh.close();

    // 6b. A deploy lands between a first visit's page and its worker: the page is A's, the
    // worker B's, and it keeps no file of A's that B changed. The worker's script waits until
    // the page has heard that A is live, or it would rightly reload for B.
    const between = await browser.newContext();
    let heard;
    const hasHeard = new Promise((done) => { heard = done; });
    between.on('response', (r) => { if (new URL(r.url()).pathname === '/commit.txt') heard(); });
    current = 'A';
    lands = 'B';
    slow = (file) => (file === '/flutter_service_worker.js' ? hasHeard : undefined);
    const early = await open(between, url, 'a first visit on A as B is deployed');
    const mixed = await kept(early.page, () => [engine], 'B');
    check(early.build === 'A' && lands === null && mixed.has(engine) && [...mixed.values()].every(Boolean),
      `the new worker keeps only its own build's files (${[...mixed].filter(([, same]) => !same).map(([file]) => file).join(', ')})`);
    slow = null;
    await early.page.close();
    const after = await open(between, url, 'that phone comes back');
    check(after.painted && after.build === 'B', 'that phone comes back to the new build');
    await allOfB(after.page, 'that phone');
    await between.close();

    // 8-10. The phones the WebAssembly build is not for, a WebAssembly build that
    // fails to start, a phone on main's JavaScript-only deploy (fallback.cjs).
    await fallback.rows({
      browser, url, open, check, onItsThread, codeSent, deployed: (name) => { current = name; },
    });
    current = 'B';

    // 7. What Vercel's two scripts send for a table's link: the route pattern,
    // never the code. Both scripts send nothing to a browser that says it is
    // driven (navigator.webdriver, "Headless" in its name), so this phone says
    // neither. The tab is then hidden: Speed Insights sends its numbers then.
    const phone = await browser.newContext({
      userAgent:
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) ' +
        'Chrome/131.0.0.0 Mobile Safari/537.36',
    });
    await phone.addInitScript(() => {
      Object.defineProperty(Navigator.prototype, 'webdriver', { get: () => false });
    });
    const code = 'K7QX9P';
    const tabled = await open(phone, `${url}join/${code}`, 'a table link with Vercel\'s scripts');
    const sentTo = (p) => vercelSent.filter((s) => s.path.startsWith(p));
    for (let i = 0; i < 60 && sentTo('/_vercel/insights/').length === 0; i++) {
      await tabled.page.waitForTimeout(500);
    }
    await tabled.page.evaluate(() => {
      Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => 'hidden' });
      Object.defineProperty(document, 'hidden', { configurable: true, get: () => true });
      document.dispatchEvent(new Event('visibilitychange'));
      window.dispatchEvent(new Event('pagehide'));
    });
    for (let i = 0; i < 40 && sentTo('/_vercel/speed-insights/').length === 0; i++) {
      await tabled.page.waitForTimeout(500);
    }
    const views = sentTo('/_vercel/insights/');
    const vitals = sentTo('/_vercel/speed-insights/');
    check(views.length > 0, `Web Analytics sends a page view (${views.length})`);
    check(vitals.length > 0, `Speed Insights sends its numbers when the tab is hidden (${vitals.length})`);
    const all = [...views, ...vitals];
    check(
      all.every((s) => !s.body.includes(code) && !s.referer.includes(code)),
      'no request of theirs holds the table\'s code, in its body or its Referer',
    );
    check(
      views.some((s) => s.body.includes('/join/[code]')) && vitals.some((s) => s.body.includes('/join/[code]')),
      'each reports the route pattern /join/[code]',
    );
    if (process.env.WEB_SMOKE_DEBUG) console.log(JSON.stringify(all));
    await phone.close();

    // The scanned link's name page, and the app that never comes (name_page.cjs).
    current = 'A';
    await namePage.rows({ browser, url, check });

    // 11. A picture still on its way as the worker takes the page: the worker's script waits
    // until this page (no earlier one's late request) asks for the picture, the picture until
    // the worker holds the page.
    const slowly = await browser.newContext();
    await slowly.addInitScript(() => {
      navigator.serviceWorker?.addEventListener('controllerchange', () => setTimeout(() => { window.mvTaken = true; }));
    });
    current = 'A';
    let wanted;
    let arrive;
    const isWanted = new Promise((done) => { wanted = done; });
    const mayArrive = new Promise((done) => { arrive = done; });
    slowly.on('request', (r) => { if (new URL(r.url()).pathname === LATE) wanted(); });
    slow = (file) => (file === LATE ? mayArrive : file === '/flutter_service_worker.js' ? isWanted : undefined);
    const waiting = await open(slowly, url, 'a first visit, one picture slow');
    const taken = await until(() => waiting.page.evaluate(() => window.mvTaken === true));
    arrive();
    slow = null;
    check(taken && (await kept(waiting.page, () => [LATE], 'A')).get(LATE) === true,
      `a picture that arrives after the worker took the page is kept too (taken: ${taken})`);
    await slowly.close();
    await require('./art.cjs').rows({ browser, url, open, check });
  } finally {
    await browser.close();
    server.close();
    fs.rmSync(root, { recursive: true, force: true });
  }
  if (failures.length) {
    console.error(`web-smoke: ${failures.length} failed`);
    process.exit(1);
  }
  console.log('web-smoke: all passed');
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
