// The try-it links (<app origin>/<name>/, the list in tool/try_it_build.sh) in a real
// browser, served as Vercel serves them (routes.cjs: vercel.json compiled by Vercel's own
// routing-utils, its headers on top of Vercel's default of revalidating every file):
// (i) each link's pages load on a first visit, with the renderer and headers its line
// declares (--wasm: skwasm drawing on its own thread, cross-origin isolated; the msaa
// define: CanvasKit drawing into a multisampled WebGL context), and no service worker
// is registered; (ii) the same after the default app at / has installed its worker;
// (iii) / is not isolated and loads as before, on CanvasKit with no multisampling.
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
const MSAA = '--dart-define=flutter.canvaskit.msaa=true';
const build = path.resolve(process.argv[2] || 'build/web');
const shots = process.env.TRY_IT_SHOTS ? path.resolve(process.env.TRY_IT_SHOTS) : null;
for (const { name } of LINKS) {
  if (!fs.existsSync(path.join(build, name, 'index.html'))) {
    console.error(`try-it smoke: no ${name}/ in ${build} (build it with tool/vercel_build.sh)`);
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

// Every WebGL context a page makes, with what it asked for and what it got.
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

async function newContext(browser) {
  const context = await browser.newContext({ viewport: { width: 411, height: 915 }, deviceScaleFactor: 2.625 });
  await context.addInitScript(recordContexts);
  return context;
}

async function open(context, url, label) {
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message.slice(0, 200)));
  await page.goto(url);
  const painted = await page
    .waitForFunction(() => document.getElementById('launch') === null, null, { timeout: 60000 })
    .then(() => true, () => false);
  await page.waitForTimeout(1500);
  const state = await page.evaluate(async () => {
    const skwasm = window._flutter_skwasmInstance;
    // Flutter's probe of which WebGL there is asks for nothing; the drawing contexts do.
    const app = (window.mvContexts || []).filter((c) => c.asked !== undefined);
    return {
      path: location.pathname,
      isolated: window.crossOriginIsolated,
      renderer: skwasm ? 'skwasm' : window.flutterCanvasKit ? 'canvaskit' : 'unknown',
      ownThread: !!(skwasm && skwasm.wasmMemory && skwasm.wasmMemory.buffer instanceof SharedArrayBuffer),
      contexts: app,
      workers: (await navigator.serviceWorker.getRegistrations()).map((r) => ({
        scope: new URL(r.scope).pathname,
        script: r.active ? new URL(r.active.scriptURL).pathname : null,
      })),
    };
  });
  if (shots) {
    fs.mkdirSync(shots, { recursive: true });
    await page.screenshot({ path: path.join(shots, `${label.replace(/[^a-z0-9]+/gi, '_')}.png`) });
  }
  const gl = state.contexts.map((c) => `${c.type} antialias ${c.antialias} samples ${c.samples}`).join(', ');
  console.log(`     ${label}: ${painted ? 'painted' : 'NOT painted'} at ${state.path}, isolated ${state.isolated},` +
    ` ${state.renderer}${state.ownThread ? ' on its own thread' : ''}, WebGL [${gl}],` +
    ` service workers ${JSON.stringify(state.workers)}`);
  await page.close();
  return { painted, errors, ...state };
}

function judgeLink(link, seen, url, workers) {
  const isolated = Boolean(link.headers['Cross-Origin-Opener-Policy']);
  const wasm = link.flags.includes('--wasm');
  check(seen.painted && seen.errors.length === 0, `${url} loads, no page errors ${seen.errors.join(' | ')}`);
  check(seen.path === url, `${url} stays at its address (${seen.path})`);
  check(seen.isolated === isolated, `${url} cross-origin isolated: ${seen.isolated}, wanted ${isolated}`);
  check(seen.renderer === (wasm ? 'skwasm' : 'canvaskit'), `${url} draws with ${seen.renderer}`);
  if (wasm) check(seen.ownThread, `${url} draws on its own thread`);
  if (link.flags.includes(MSAA)) {
    check(seen.contexts.length > 0 && seen.contexts.every((c) => c.antialias && c.samples > 0),
      `${url} draws into a multisampled WebGL context`);
  }
  check(JSON.stringify(seen.workers) === JSON.stringify(workers),
    `${url} registers no service worker of its own (${JSON.stringify(seen.workers)})`);
}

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
      const page = await context.newPage();
      await page.goto(`${origin}/`);
      let active = false;
      for (let i = 0; i < 120 && !active; i++) {
        active = await page.evaluate(async () => (await navigator.serviceWorker.getRegistration())?.active?.state === 'activated');
        if (!active) await page.waitForTimeout(500);
      }
      check(active, `/ installed its service worker (before ${link.name})`);
      await page.close();
      const defaultWorker = [{ scope: '/', script: '/flutter_service_worker.js' }];
      for (const url of [`/${link.name}/`, `/${link.name}/join/ABCD`]) {
        judgeLink(link, await open(context, origin + url, `after / ${url}`), url, defaultWorker);
      }
      await context.close();
    }

    console.log('(iii) / as before');
    const context = await newContext(browser);
    for (const url of ['/', '/join/ABCD']) {
      const seen = await open(context, origin + url, `default ${url}`);
      check(seen.painted && seen.errors.length === 0, `${url} loads, no page errors ${seen.errors.join(' | ')}`);
      check(seen.isolated === false, `${url} is not cross-origin isolated`);
      check(seen.renderer === 'canvaskit', `${url} draws with ${seen.renderer}`);
      check(seen.contexts.length > 0 && seen.contexts.every((c) => !c.antialias),
        `${url} draws into WebGL with no multisampling`);
    }
    await context.close();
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
