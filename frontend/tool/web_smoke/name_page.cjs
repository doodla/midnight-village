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
  return Array.from(small.getImageData(0, 0, 40, 80).data);
};

// Joined, the page goes when the table is on the glass: the app's own first page is never seen.
// `refuses`: a browser that keeps nothing for the page (site data blocked).
async function seated({ browser, url, check, refuses = false }) {
  const table = sample('lobby/joined');
  const ben = table.players.map((p) => p.user).find((u) => u.display_name === 'Ben');
  const answers = [
    [/\/auth\/guest\/$/, 201, { ...sample('auth/guest_created'), user: ben }],
    [/\/lobbies\/\w+\/(join\/)?$/, 200, table],
    [/\/me\/table\/$/, 200, null],
  ];
  const context = await browser.newContext({ serviceWorkers: 'block', viewport: { width: 411, height: 869 } });
  await context.route((u) => u.origin !== new URL(url).origin, (route) => {
    const found = answers.find(([at]) => at.test(new URL(route.request().url()).pathname));
    const headers = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
    if (route.request().method() === 'OPTIONS') return route.fulfill({ status: 204, headers });
    return route.fulfill({ status: found ? found[1] : 404, headers, contentType: 'application/json', body: JSON.stringify(found ? found[2] : {}) });
  });
  await context.routeWebSocket(/\/ws\//, () => {});
  if (refuses) {
    await context.addInitScript(() => ['localStorage', 'sessionStorage'].forEach((kept) =>
      Object.defineProperty(window, kept, { get() { throw new DOMException('refused', 'SecurityError'); } })));
  }
  const page = await context.newPage();
  await page.goto(`${url}join/${table.code}`);
  await page.waitForFunction(UP);
  await page.waitForTimeout(1500);
  await page.fill('#mv-name input', 'Ben');
  await page.evaluate(`(() => {
    const glass = ${GLASS};
    window.mvFirst = glass();
    const close = window.mvNamePage.close;
    window.mvNamePage.close = () => { window.mvAsItGoes = glass(); close(); };
  })()`);
  await page.click('#mv-name button');
  await page.waitForFunction(() => window.mvAsItGoes && !document.getElementById('mv-name'));
  await page.waitForTimeout(3000);
  const [first, going] = await page.evaluate(`(() => {
    const table = (${GLASS})();
    const from = (a) => a.reduce((sum, v, i) => sum + Math.abs(v - table[i]), 0) / a.length;
    return [from(window.mvFirst), from(window.mvAsItGoes)];
  })()`);
  check(first > 10 && going < first / 4,
    `${refuses ? 'where nothing is kept, ' : ''}as the name page goes, the table is there (${going.toFixed(1)} from it, the app's first page ${first.toFixed(1)})`);
  await context.close();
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

  const joined = await visit();
  check(await soon(joined, UP) && await soon(joined, GONE), "a scanned link asks for the name first, and the page goes when the app has it");
  await joined.close();

  up = false;
  const lost = await visit();
  const says = await soon(lost, () => document.querySelector('#mv-name .said').textContent !== '');
  const seen = await lost.evaluate(() => ['.said', 'button span'].map((at) => document.querySelector(`#mv-name ${at}`).textContent));
  check(says && seen.join() === 'Not connected,Try again', `the app that never comes is said on the page (${seen.join(', ')})`);
  check(await lost.inputValue('#mv-name input') === 'Dora', 'the name is kept');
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
  const slip = () => notes.evaluate(() => document.querySelector('#mv-notes').open);
  const line = await notes.evaluate(() => { const r = document.querySelector('.notes').getBoundingClientRect(); return r.height; });
  check(line >= 48, `the notes line is a finger high (${line})`);
  for (const width of [411, 360]) {
    await notes.setViewportSize({ width, height: 640 });
    const rows = await notes.evaluate(async () => {
      await document.fonts.ready;
      const words = document.createRange();
      words.selectNodeContents(document.querySelector('.notes'));
      return words.getClientRects().length;
    });
    check(rows === 1, `the notes line is one row at ${width} (${rows})`);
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

  await seated({ browser, url, check });
  await seated({ browser, url, check, refuses: true });
}

module.exports = { rows, seated };
