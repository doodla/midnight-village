// The phones of one run (phones.py starts it and hands it commands): real Chromium phones with
// touch, 411 x 915, and bots that play over the API. README.md has every command.
// node phones.cjs <pictures> <server port> <app port> <own port>
'use strict';
const fs = require('fs');
const http = require('http');
const { chromium } = require('playwright');

const [, , pictures, server, app, own] = process.argv;
const API = `http://127.0.0.1:${server}/api`;
const AGENT = 'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
const phones = {}, bots = {};
let browser, forced = null, taken = fs.readdirSync(pictures).length;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const picture = (kind = '') => `${pictures}/${String(++taken).padStart(3, '0')}${kind}.png`;

function phone(name) {
  if (!phones[name]) throw Error(`no phone ${name}; there are: ${Object.keys(phones).join(' ') || 'none'}`);
  return phones[name];
}

function bot(name) {
  if (!bots[name]) throw Error(`no bot ${name}; there are: ${Object.keys(bots).join(' ') || 'none'}`);
  return bots[name];
}

async function call(method, path, headers, body) {
  const r = await fetch(API + path, {
    method, headers: { 'content-type': 'application/json', ...headers }, body: body && JSON.stringify(body),
  });
  const text = await r.text();
  try { return { status: r.status, body: JSON.parse(text) }; } catch { return { status: r.status, body: text.slice(0, 200) }; }
}

const touch = (P, type, x, y) => P.cdp.send('Input.dispatchTouchEvent', {
  type, touchPoints: type === 'touchEnd' ? [] : [{ x: +x, y: +y, radiusX: 6, radiusY: 6, force: 1 }],
});

async function sheet(file, width, html) {
  const page = await browser.newPage({ viewport: { width, height: 100 } });
  await page.setContent(`<body style="margin:0;background:#555;color:#fff;font:14px sans-serif;display:flex;flex-wrap:wrap;gap:10px">${html}`);
  await page.screenshot({ path: file, fullPage: true });
  await page.close();
  return file;
}

// In the page: each stretch without a frame or with the script standing still (`times`), by a
// clock that `clock` does not shift.
function watchStalls() {
  addEventListener('flutter-first-frame', () => { window.phonesDrawn = true; });
  const time = () => Math.round(performance.timeOrigin + performance.now());
  let frame = time(), tick = frame;
  const drawn = () => {
    const now = time();
    if (now - frame > 500) console.log(`GAP ${now} no frame for ${now - frame} ms, ${document.visibilityState}`);
    frame = now; requestAnimationFrame(drawn);
  };
  requestAnimationFrame(drawn);
  setInterval(() => {
    const now = time();
    if (now - tick > 600) console.log(`GAP ${now} script stood still for ${now - tick - 100} ms`);
    tick = now;
  }, 100);
}

function keepNothing() {
  for (const k of ['localStorage', 'sessionStorage', 'indexedDB']) {
    Object.defineProperty(window, k, { get() { throw new DOMException('denied', 'SecurityError'); } });
  }
  Object.defineProperty(document, 'cookie', { get: () => '', set() {} });
}

function shiftClock(ms) {
  const Real = Date;
  window.Date = class extends Real {
    constructor(...a) { super(...(a.length ? a : [Real.now() + ms])); }
    static now() { return Real.now() + ms; }
  };
}

const PICKS = {
  seer: () => [{ center_index: 0 }, { center_index: 1 }], drunk: () => [{ center_index: 0 }],
  lone_werewolf: () => [{ center_index: 2 }], robber: (o) => [o[0]], doppelganger: (o) => [o[0]],
  troublemaker: (o) => [o[0], o[1]],
};

async function botTurn(b) {
  const me = (await call('GET', `/onuw/games/${b.game}/me/`, b.headers)).body;
  const act = (what, body) => call('POST', `/onuw/games/${b.game}/${what}/`, b.headers, { ...body, stage: me.stage });
  // Said once a stage: each repeat is another message to every phone.
  const once = async (what, body) => {
    if (b.said !== `${b.game} ${me.stage}` && (await act(what, body)).status < 400) b.said = `${b.game} ${me.stage}`;
  };
  const others = (me.players || []).filter((p) => p.player_id !== me.player_id).map(({ player_id }) => ({ player_id }));
  const asked = me.action_prompt || {};
  if (me.phase === 'night' && asked.chooses_left > 0 && PICKS[asked.kind]) {
    await act('action', { action_type: 'choose', picks: PICKS[asked.kind](others), chosen: asked.chosen || 0 });
  } else if (me.phase === 'voting') await once('vote', { target_player_id: others[0].player_id, lock: true });
  else if (me.phase !== 'night' || String(me.stage).startsWith('look')) await once('ready', { ready: true });
}

async function play(b) {
  for (;; await sleep(1200)) {
    try {
      if (b.game && b.on) await botTurn(b);
      const table = JSON.stringify((await call('GET', '/me/table/', b.headers)).body);
      b.game = (table.match(/"game_id":\s*"?([\w-]+)/) || [])[1]?.replace('null', '') || b.game;
    } catch (e) { b.error = String(e); }
  }
}

const COMMANDS = {
  async new(name, keeps) {
    const ctx = await browser.newContext({
      viewport: { width: 411, height: 915 }, isMobile: true, hasTouch: true, serviceWorkers: 'block', userAgent: AGENT,
    });
    await ctx.addInitScript(watchStalls);
    if (keeps === 'nostore') await ctx.addInitScript(keepNothing);
    const page = await ctx.newPage();
    const P = phones[name] = { ctx, page, log: [], times: [], cdp: await ctx.newCDPSession(page) };
    page.on('websocket', (w) => {
      P.times.push(`${Date.now()} socket open`);
      w.on('close', () => P.times.push(`${Date.now()} socket closed`));
      w.on('framereceived', ({ payload }) => {
        const text = String(payload).replace(/\s+/g, ' ');
        P.times.push(`${Date.now()} got ${text.slice(0, 90)} ... ${(text.match(/"phase": ?"(\w+)"/) || [])[1] || ''}`);
      });
    });
    page.on('console', (m) => {
      if (m.text().startsWith('GAP ')) P.times.push(m.text().slice(4));
      else if (['error', 'warning'].includes(m.type()) && !m.text().includes('blocked by Playwright')) P.log.push(`${m.type()} ${m.text().slice(0, 300)}`);
    });
    page.on('pageerror', (e) => P.log.push(`ERROR ${String(e).slice(0, 300)}`));
    page.on('response', async (r) => {
      const [method, path] = [r.request().method(), r.url().split('/api')[1]];
      if (path === '/lobbies/' && method === 'POST') P.code = (await r.json().catch(() => ({}))).code;
      if (path && r.status() >= 400) P.log.push(`${r.status()} ${method} ${path}`);
    });
    await page.route(/\/api\/onuw\/lobbies\/[^/]+\/start\/$/, (r) => {
      if (!forced || r.request().method() !== 'POST') return r.continue();
      const body = JSON.parse(r.request().postData() || '{}');
      return r.continue({ postData: JSON.stringify({ ...body, debug: { seed: 246, forced_assignment: forced } }) });
    });
    return `phone ${name}`;
  },
  async open(n, path = '/') {
    await phone(n).page.goto(`http://127.0.0.1:${app}${path}`, { waitUntil: 'commit' });
    return `opening ${path}`;
  },
  async drawn(n) {
    await phone(n).page.waitForFunction('window.phonesDrawn', null, { timeout: 90000 });
    const status = await phone(n).page.evaluate((url) => fetch(url).then((r) => r.status), `${API}/health/`);
    if (status !== 200) throw Error(`the server answered the phone ${status}`);
    return 'the app is drawn and the server answers this phone';
  },
  async tap(n, x, y) { await touch(phone(n), 'touchStart', x, y); await sleep(70); await touch(phone(n), 'touchEnd'); return 'ok'; },
  async taps(n, ...xy) {
    for (let i = 0; i < xy.length; i += 2) { await COMMANDS.tap(n, xy[i], xy[i + 1]); await sleep(40); }
    return 'ok';
  },
  async press(n, x, y) { await touch(phone(n), 'touchStart', x, y); return 'finger down'; },
  async lift(n) { await touch(phone(n), 'touchEnd'); return 'finger up'; },
  async drag(n, x, y, x2, y2) {
    await touch(phone(n), 'touchStart', x, y);
    for (let i = 1; i <= 12; i++) { await touch(phone(n), 'touchMove', +x + (x2 - x) * i / 12, +y + (y2 - y) * i / 12); await sleep(16); }
    await touch(phone(n), 'touchEnd');
    return 'ok';
  },
  async type(n, ...words) { await phone(n).page.keyboard.type(words.join(' '), { delay: 40 }); return 'typed'; },
  async key(n, key) { await phone(n).page.keyboard.press(key); return 'ok'; },
  async back(n) { await phone(n).page.goBack({ waitUntil: 'commit' }); return 'ok'; },
  async reload(n) { await phone(n).page.reload({ waitUntil: 'commit' }); return 'ok'; },
  async close(n) { await phone(n).ctx.close(); delete phones[n]; return 'closed'; },
  async offline(n, on) { await phone(n).ctx.setOffline(on !== 'off'); return `offline ${on !== 'off'}`; },
  async slow(n, ms) {
    await phone(n).cdp.send('Network.enable');
    await phone(n).cdp.send('Network.emulateNetworkConditions', { offline: false, latency: +ms, downloadThroughput: -1, uploadThroughput: -1 });
    return `each answer ${ms} ms late`;
  },
  async clock(n, s) { await phone(n).ctx.addInitScript(shiftClock, s * 1000); return `clock ${s} s off from the next open or reload`; },
  async see(...names) {
    const each = names.length ? names : Object.keys(phones);
    const shots = await Promise.all(each.map((n) => phone(n).page.screenshot({ timeout: 20000 }).then((b) => b.toString('base64'), () => '')));
    return sheet(picture(), 421 * each.length, each.map((n, i) => `<div style="width:411px">${
      shots[i] ? `<img width=411 src="data:image/png;base64,${shots[i]}">` : '(no picture: the page is busy or closed)'}<div>${n}</div></div>`).join(''));
  },
  async film(n, s, every = 0.25) {
    const shots = [], began = Date.now();
    while (Date.now() - began < s * 1000 && shots.length < 24) {
      const at = Date.now() - began;
      const b = await phone(n).page.screenshot({ type: 'jpeg', quality: 60, scale: 'css' });
      shots.push(`<div>+${at} ms<br><img width=200 src="data:image/jpeg;base64,${b.toString('base64')}"></div>`);
      await sleep(Math.max(0, every * 1000 - (Date.now() - began - at)));
    }
    return sheet(picture('-film'), 1260, shots.join(''));
  },
  async wait(s) { await sleep(Math.min(+s, 60) * 1000); return 'ok'; },
  async table(n) { return phone(n).code || '(this phone made no table)'; },
  async times(n) { return phone(n).times.splice(0).join('\n') || '(nothing)'; },
  async log(n) { return phone(n).log.splice(0).join('\n') || '(nothing)'; },
  async bots(code, ...names) {
    for (const n of names) {
      const guest = (await call('POST', '/auth/guest/', {}, { display_name: n })).body;
      const headers = { Authorization: `Bearer ${guest.access}` };
      const r = await call('POST', `/lobbies/${code}/join/`, headers);
      if (r.status >= 400) throw Error(`${n} was refused: ${r.status} ${JSON.stringify(r.body)}`);
      play(bots[n] = { headers, on: true });
    }
    return `seated: ${names.join(', ')}`;
  },
  async bot(n, what) { bot(n).on = what !== 'stop'; return `${n} ${bot(n).on ? 'plays' : 'does nothing'}`; },
  async botsay(n) { return JSON.stringify((await call('GET', `/onuw/games/${bot(n).game}/me/`, bot(n).headers)).body).slice(0, 1500); },
  async who(code) {
    const table = (await call('GET', `/lobbies/${code}/`, Object.values(bots)[0].headers)).body;
    const cards = Object.entries(table.deck_cards).map(([role, n]) => `${n} ${role}`);
    return `${table.players.map(({ user }) => `${user.id}=${user.display_name}`).join(' ')}; cards: ${cards.join(', ')}`;
  },
  async deal(...said) {
    forced = null;
    if (!said.length || said[0] === 'chance') return 'dealt by chance';
    const [seats, center] = said.join(' ').split('/').map((x) => x.trim().split(/\s+/));
    forced = { player_roles: Object.fromEntries(seats.map((x) => x.split('='))), center };
    return `next deals: ${JSON.stringify(forced)}`;
  },
};

async function answer(request, response) {
  let body = '';
  for await (const part of request) body += part;
  try {
    const [name, ...args] = JSON.parse(body || '[]');
    if (!COMMANDS[name]) throw Error(`the commands are: ${Object.keys(COMMANDS).join(' ')}`);
    response.end(String(await COMMANDS[name](...args)));
  } catch (e) { response.end(request.method === 'GET' ? 'ready' : `ERROR ${String(e.message || e).slice(0, 400)}`); }
}

(async () => {
  browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] });
  http.createServer(answer).listen(+own, '127.0.0.1');
})();
