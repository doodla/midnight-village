// Rows of the web smoke (smoke.cjs) for the scanned link's name page (web/index.html):
// it asks a phone the game does not know, and no other; the name typed on it is handed to
// the app, and the page goes; and when the app never comes (the line breaks after Join) it
// says so, keeps the name, and "Try again" brings the app.
'use strict';

const LINK = 'join/ABCDEF';
const UP = () => document.getElementById('launch') === null;
const GONE = () => !document.getElementById('mv-name');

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
  await lost.evaluate(() => window.dispatchEvent(new Event('online')));
  await lost.waitForTimeout(800);
  check(await lost.evaluate(() => !document.querySelector('#mv-name input').readOnly), 'the line is back: a name being typed is not sent by itself');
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
}

module.exports = { rows };
