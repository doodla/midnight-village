// The speed run's own finger (lib/features/speed/hand.dart) lets the app build a
// picture at every turn of the screen, as a real touch does: one that moved inside the
// turn had a picture at every second one, and the run called a smooth scroll half
// smooth. The same drag of the same list (finger.dart), once by that finger and once by
// touches sent through Chromium.
'use strict';
const assert = require('node:assert');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { chromium } = require('playwright');

const FRONTEND = path.join(__dirname, '../..');
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.json': 'application/json' };
const [X, Y, FAR, MS] = [180, 500, 360, 2000];

// The turns from 300 ms after the first move to 100 ms before the last.
function read(turns) {
  const moving = turns.filter((turn, i) => i > 0 && turn[1] > turns[i - 1][1]);
  const from = turns.indexOf(moving[0]) + 18;
  const to = turns.indexOf(moving[moving.length - 1]) - 6;
  let built = 0;
  let crowded = 0;
  for (let i = from + 1; i <= to; i++) {
    if (turns[i][0] > turns[i - 1][0]) built++;
    if (turns[i][1] - turns[i - 1][1] > 1) crowded++;
  }
  return { turns: to - from, built: built / (to - from), crowded: crowded / (to - from) };
}

test("the speed run's finger has a picture built at every turn, as a real touch has", async (t) => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'finger-'));
  execFileSync('flutter', ['build', 'web', '--release', '--no-web-resources-cdn', '-t', path.join(__dirname, 'finger.dart'),
    '--output', dir], { cwd: FRONTEND, stdio: 'pipe' });
  const config = fs.readFileSync(path.join(dir, 'flutter_bootstrap.js'), 'utf8').match(/_flutter\.buildConfig = .*;/)[0];
  const page = `<!doctype html><meta name="viewport" content="width=device-width"><body><script src="/flutter.js"></script>
<script>${config} _flutter.loader.load({ config: { canvasKitBaseUrl: '/canvaskit/' } });</script>`;
  const server = http.createServer((req, res) => {
    const file = path.join(dir, path.normalize(new URL(req.url, 'http://a').pathname));
    const own = req.url === '/';
    if (!own && !fs.existsSync(file)) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': own ? TYPES['.html'] : TYPES[path.extname(file)] ?? 'application/octet-stream' });
    res.end(own ? page : fs.readFileSync(file));
  });
  await new Promise((up) => { server.listen(0, '127.0.0.1', up); });
  const browser = await chromium.launch();
  t.after(async () => {
    await browser.close();
    server.close();
    fs.rmSync(dir, { recursive: true });
  });
  const drag = async (move) => {
    const context = await browser.newContext({ viewport: { width: 360, height: 640 }, hasTouch: true, isMobile: true });
    const tab = await context.newPage();
    await tab.goto(`http://127.0.0.1:${server.address().port}/`);
    await tab.waitForFunction(() => window.pageFinger && window.turns?.at(-1)?.[0] > 0);
    await tab.waitForTimeout(500);
    await move(tab, context);
    const turns = await tab.evaluate(() => window.turns);
    await context.close();
    return read(turns);
  };
  const real = await drag(async (tab, context) => {
    const cdp = await context.newCDPSession(tab);
    const touch = (type, y) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: y === null ? [] : [{ x: X, y }] });
    await touch('touchStart', Y);
    const began = Date.now();
    for (let part = 0; part < 1; part = (Date.now() - began) / MS) {
      await touch('touchMove', Y - FAR * part);
      await new Promise((later) => { setTimeout(later, 4); });
    }
    await touch('touchEnd', null);
  });
  const own = await drag((tab) => tab.evaluate((how) => window.pageFinger(...how), [X, Y, FAR, MS]));
  const said = `a real touch ${JSON.stringify(real)}, the run's own ${JSON.stringify(own)}`;
  t.diagnostic(said);
  assert.ok(real.turns > 40 && own.turns > 40, `too few turns to tell: ${said}`);
  assert.ok(real.built > 0.85, `a real touch no longer has a picture at every turn: this check proves nothing now: ${said}`);
  assert.ok(own.built > real.built - 0.1, `the run's finger leaves turns without a picture: ${said}`);
  assert.ok(own.crowded < 0.1, `the run's finger moves twice in one turn: ${said}`);
});
