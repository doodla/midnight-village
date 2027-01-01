// Rows of the web smoke (smoke.cjs) for the scanned link's name page (web/index.html):
// it asks a phone the game does not know, and no other; the name typed on it is handed to
// the app, and the page goes when the table is on the glass; and when the app never comes (the line breaks after Join) it
// says so, keeps the name, and "Try again" brings the app.
'use strict';
const fs = require('fs');
const path = require('path');

const LINK = 'join/ABCDEF';
const UP = () => document.getElementById('launch') === null;
const GONE = () => !document.getElementById('mv-name');

// The table's own answers, as the server gave them (contract_samples/).
const SAMPLES = path.resolve(__dirname, '../../../contract_samples/http');
const sample = (name) => JSON.parse(fs.readFileSync(path.join(SAMPLES, `${name}.json`), 'utf8'));

// What the app has on the glass, small: every canvas of it, drawn as they lie.
const GLASS = () => {
  const all = [];
  const look = (at) => at.querySelectorAll('*').forEach((e) => {
    if (e.tagName === 'CANVAS' && e.width > 100) all.push(e);
    if (e.shadowRoot) look(e.shadowRoot);
  });
  look(document);
  const small = new OffscreenCanvas(40, 80).getContext('2d');
  all.forEach((c) => small.drawImage(c, 0, 0, 40, 80));
  return small.getImageData(0, 0, 40, 80).data;
};

// The rule: from Join until the table is on the glass, the app's own first page is never the top
// picture. Join is tapped at each time of WHEN (ms after the link opens; null: once the app is up),
// on a quick line and a slow one, three phones at once, so that they are slow to draw too
// (a phone still loading takes seconds over its first picture). Looked at in every frame.
const WHEN = [300, 600, 1000, 2000, 4000, null];

// `refuses`: a browser that keeps nothing for the page (site data blocked).
// Gives how far from the table (as it stands 4 s later) the furthest picture without the name page
// was, and how far the app's own first page is ([first], or what lay under the name page at Join).
async function seated({ browser, url, first, when = null, slow = false, refuses = false, noArt = false }) {
  const table = sample('lobby/joined');
  const ben = table.players.map((p) => p.user).find((u) => u.display_name === 'Ben');
  const answers = [
    [/\/auth\/guest\/$/, 201, { ...sample('auth/guest_created'), user: ben }],
    [/\/lobbies\/\w+\/(join\/)?$/, 200, table],
    [/\/me\/table\/$/, 200, null],
  ];
  const context = await browser.newContext({ serviceWorkers: 'block', viewport: { width: 411, height: 869 } });
  await context.route((u) => u.origin !== new URL(url).origin, async (route) => {
    const found = answers.find(([at]) => at.test(new URL(route.request().url()).pathname));
    const headers = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
    if (route.request().method() === 'OPTIONS') return route.fulfill({ status: 204, headers });
    if (slow) await new Promise((r) => setTimeout(r, 300));
    return route.fulfill({ status: found ? found[1] : 404, headers, contentType: 'application/json', body: JSON.stringify(found ? found[2] : {}) }).catch(() => {});
  });
  await context.routeWebSocket(/\/ws\//, () => {});
  if (refuses) {
    await context.addInitScript(() => ['localStorage', 'sessionStorage'].forEach((kept) =>
      Object.defineProperty(window, kept, { get() { throw new DOMException('refused', 'SecurityError'); } })));
  }
  const page = await context.newPage();
  if (slow) {
    // The files come as they are here, packed on the live server: a third of this is a poor line.
    const line = await context.newCDPSession(page);
    await line.send('Network.enable');
    await line.send('Network.emulateNetworkConditions', { offline: false, latency: 150, downloadThroughput: 5e6 / 8, uploadThroughput: 1e6 / 8 });
  }
  if (noArt) await page.route(/\/assets\/.*\.(webp|png)$/, (r) => r.abort());
  const from = Date.now();
  await page.goto(`${url}join/${table.code}`, { waitUntil: 'commit' });
  await page.waitForSelector('#mv-name input');
  await page.fill('#mv-name input', 'Ben');
  if (when === null) {
    await page.waitForFunction(UP, null, { timeout: 120000 });
    await page.waitForTimeout(3000);
  } else {
    await page.waitForTimeout(Math.max(0, when - (Date.now() - from)));
  }
  await page.evaluate(`(() => {
    const glass = ${GLASS};
    const seen = window.mvSeen = { under: glass(), frames: 0, bare: [] };
    const look = () => {
      if (seen.done) return;
      seen.frames++;
      const over = document.getElementById('mv-name');
      if (!over || !over.open || over.classList.contains('off')) seen.bare.push(glass());
      requestAnimationFrame(look);
    };
    look();
    document.querySelector('#mv-name button').click();
  })()`);
  await page.waitForFunction(GONE, null, { timeout: 120000 });
  await page.waitForTimeout(4000);
  const seen = await page.evaluate((first) => {
    const { under, bare, frames } = window.mvSeen;
    window.mvSeen.done = true;
    const table = bare[bare.length - 1];
    const apart = (a) => a.reduce((sum, v, i) => sum + Math.abs(v - table[i]), 0) / a.length;
    return { worst: Math.max(...bare.map(apart)), far: apart(first || under), first: first || Array.from(under), frames, bare: bare.length };
  }, first);
  await context.close();
  return seen;
}

async function never({ browser, url, check }) {
  let first;
  const look = async (how) => {
    const { worst, far, frames, bare, first: page } = await seated({ browser, url, first, ...how });
    const at = how.when == null ? 'once the app is up' : `at ${how.when / 1000} s`;
    check(far > 10 && worst < far / 4,
      `Join ${at}${how.slow ? ' on a slow line' : ''}${how.refuses ? ' where nothing is kept' : ''}${how.noArt ? ' when no picture of the app comes' : ''}: only the table is seen after the name page (${worst.toFixed(1)} from it at most, the app's first page ${far.toFixed(1)}; ${frames} frames, ${bare} without the name page)`);
    first = page;
  };
  await look({ refuses: true });
  await look({ when: 600, noArt: true });
  for (const slow of [false, true]) {
    for (const at of [0, 3]) await Promise.all(WHEN.slice(at, at + 3).map((when) => look({ when, slow })));
  }
}

async function rows({ browser, url, check }) {
  const context = await browser.newContext({ serviceWorkers: 'block' });
  let up = true;
  await context.route(/\/main\.dart\.(js|mjs|wasm)$/, (r) => (up ? r.continue() : r.abort('internetdisconnected')));
  const visit = async () => {
    const page = await context.newPage();
    await page.goto(url + LINK, { waitUntil: 'commit' });
    await page.waitForSelector('#mv-name input');
    await page.fill('#mv-name input', 'Dora');
    await page.click('#mv-name button');
    return page;
  };
  const soon = (page, what, timeout = 30000) => page.waitForFunction(what, null, { timeout }).then(() => true, () => false);

  let brings;
  const slow = new Promise((resolve) => { brings = resolve; });
  await context.route(/\/main\.dart\.(js|mjs|wasm)$/, async (r) => { await slow; await r.fallback(); });
  const joined = await visit();
  const quick = await joined.evaluate(async () => { await new Promise((r) => setTimeout(r, 400)); return [...document.querySelectorAll('#mv-name .lit')].filter((e) => getComputedStyle(e).opacity > 0).length; });
  check(quick === 0, `a phone that is quick lights nothing (${quick})`);
  const lit = () => [...document.querySelectorAll('#mv-name .lit')].filter((e) => getComputedStyle(e).opacity > 0.5).length;
  const one = await soon(joined, () => document.querySelectorAll('#mv-name .lit').length === 5) && await joined.waitForTimeout(1300).then(() => joined.evaluate(lit));
  await joined.waitForTimeout(4700);
  const all = await joined.evaluate(lit);
  check(one >= 1 && one < all && all >= 4, `while the app is on its way the village lights up, window by window (${one}, then ${all})`);
  brings();
  check(await soon(joined, UP) && await soon(joined, GONE), "a scanned link asks for the name first, and the page goes when the app has it");
  await joined.close();

  // Join tapped before the page's picture is there: the pulse says it, then the lights start from dark.
  const bare = await context.newPage();
  let draws;
  const drawn = new Promise((resolve) => { draws = resolve; });
  await bare.route(/name-door\.webp$/, async (r) => { await drawn; await r.fallback(); });
  await bare.route(/\/main\.dart\.(js|mjs|wasm)$/, () => {});
  await bare.goto(url + LINK, { waitUntil: 'commit' });
  await bare.waitForSelector('#mv-name input');
  await bare.fill('#mv-name input', 'Dora');
  await bare.click('#mv-name button');
  await bare.waitForTimeout(1100);
  const pulse = await bare.evaluate(() => getComputedStyle(document.querySelector('#mv-name [type=submit] span')).animationName);
  draws();
  await bare.waitForFunction(() => document.querySelector('#mv-name.lights'));
  await bare.waitForTimeout(200);
  const soonLit = await bare.evaluate(lit);
  await bare.waitForTimeout(1200);
  const later = await bare.evaluate(lit);
  check(pulse === 'mv-wait' && soonLit === 0 && later >= 1 && later < 5, `a picture that comes after Join lights up from dark (${pulse}, ${soonLit}, then ${later})`);
  await bare.close();

  up = false;
  const lost = await visit();
  const says = await soon(lost, () => document.querySelector('#mv-name .said').textContent !== '');
  const seen = await lost.evaluate(() => ['.said', 'button span'].map((at) => document.querySelector(`#mv-name ${at}`).textContent));
  check(says && seen.join() === 'Not connected,Try again', `the app that never comes is said on the page (${seen.join(', ')})`);
  check(await lost.inputValue('#mv-name input') === 'Dora', 'the name is kept');
  // The village is lit while Join is on its way, and dark when the line is lost.
  const lights = (page) => page.evaluate(() => [...document.querySelectorAll('#mv-name .lit')].map((e) => +getComputedStyle(e).opacity));
  await lost.waitForTimeout(700);
  const dark = await lights(lost);
  check(dark.length === 5 && dark.every((o) => o === 0), `no window is lit when the line is lost (${dark})`);
  check(await lost.evaluate(() => {
    document.querySelector('#mv-name button').click();
    return document.querySelector('#mv-name .said').textContent === '';
  }), '"Try again" tries');
  await lost.waitForTimeout(500);
  check(await soon(lost, () => document.querySelector('#mv-name .said').textContent !== ''), 'tried again with no line it says so again');
  await lost.fill('#mv-name input', 'An');
  check(await lost.evaluate(() => {
    window.dispatchEvent(new Event('online'));
    return !document.querySelector('#mv-name input').readOnly;
  }), 'the line is back: a name being typed is not sent by itself');
  await lost.waitForTimeout(800);
  await lost.fill('#mv-name input', 'Anna');
  up = true;
  await lost.click('#mv-name button');
  check(await soon(lost, UP) && await soon(lost, GONE), '"Try again" brings the app, with nothing loaded anew');
  await lost.close();

  const notes = await context.newPage();
  await notes.goto(url + LINK, { waitUntil: 'commit' });
  await notes.waitForSelector('#mv-name input');
  const released = await notes.evaluate(() => {
    const join = document.querySelector('#mv-name [type=submit]');
    const contact = () => join.classList.contains('contact');
    const finger = (type) => join.dispatchEvent(new PointerEvent(type, { isPrimary: true, button: 0 }));
    for (const type of ['pointercancel', 'lostpointercapture', 'pointerleave', 'pointerup', 'visibilitychange', 'blur']) {
      finger('pointerdown');
      if (!contact()) return false;
      if (type === 'blur') window.dispatchEvent(new Event(type));
      else if (type === 'visibilitychange') document.dispatchEvent(new Event(type));
      else finger(type);
      if (contact()) return false;
    }
    return !join.closest('form').classList.contains('busy');
  });
  check(released, 'contact lights on press and clears on lift or interruption without submitting');
  const slip = () => notes.evaluate(() => document.querySelector('#mv-notes').open);
  const line = await notes.evaluate(() => { const r = document.querySelector('.notes').getBoundingClientRect(); return r.height; });
  check(line >= 48, `the notes line is a finger high (${line})`);
  for (const width of [411, 360]) {
    await notes.setViewportSize({ width, height: 640 });
    // With a twentieth to spare: a browser that sets letters on whole pixels sets them wider.
    const { rows, takes } = await notes.evaluate(async () => {
      await document.fonts.load('16px MvTitle');
      const line = document.querySelector('.notes');
      const words = document.createRange();
      words.selectNodeContents(line);
      const rows = words.getClientRects().length;
      return { rows, takes: words.getBoundingClientRect().width / line.getBoundingClientRect().width };
    });
    check(rows === 1 && takes < 0.96, `the notes line is one row at ${width}, with room to spare (${rows}, ${takes.toFixed(3)} of the width)`);
  }
  await notes.click('#mv-name .notes');
  check(await slip(), 'a tap on the notes line says what is in them');
  await notes.click('#mv-notes button');
  check(!(await slip()), 'a tap puts it away');
  await notes.click('#mv-name .notes');
  await notes.keyboard.press('Escape');
  await notes.waitForTimeout(100);
  check(!(await slip()) && await notes.evaluate(() => document.querySelector('#mv-name').open), 'Back puts it away and stays on the page');
  await notes.addStyleTag({ content: 'html { font-size: 32px }' });
  await notes.click('#mv-name .notes');
  check(await notes.evaluate(() => { const s = document.querySelector('#mv-notes'); return s.scrollHeight > s.clientHeight && s.scrollTop === 0; }),
    'at large text what is in them opens at its first words');
  await notes.close();

  const large = await context.newPage();
  await large.goto(url + LINK, { waitUntil: 'commit' });
  await large.waitForSelector('#mv-name input');
  await large.addStyleTag({ content: 'html { font-size: 32px }' });
  await large.setViewportSize({ width: 360, height: 640 });
  await large.fill('#mv-name input', 'Konstantinopoulos Wm');
  check(await large.evaluate(() => { const f = document.querySelector('#mv-name input'); return f.scrollWidth <= f.clientWidth; }),
    'the longest name stands whole in its field, at large text on a narrow phone');
  await context.close();

  const known = await browser.newContext({ serviceWorkers: 'block' });
  await known.addInitScript(() => localStorage.setItem('FlutterSecureStorage.x', 'y'));
  const page = await known.newPage();
  await page.goto(url + LINK);
  check(await page.evaluate(GONE) && await soon(page, UP), 'a phone with a sign-in never sees the page');
  await known.close();

  await never({ browser, url, check });
}

module.exports = { rows, never };
