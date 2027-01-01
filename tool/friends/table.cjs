// The table: N phones (Chrome contexts) + one shared conversation. One process per evening.
// node table.cjs <port> <appUrl> <apiUrl> <outDir> <Name,Name,...>   (first name = host)
// Each player talks to it through `p <Name> <cmd> ...`; sees only its own phone and what is said aloud.
const { chromium } = require(process.env.NPM_ROOT + '/playwright');
const http = require('http'), fs = require('fs'), path = require('path'), crypto = require('crypto');
const [, , PORT, APP, API, OUT, NAMES] = process.argv;
const names = NAMES.split(','), host = names[0];
const W = 411, H = 915;
const UA = 'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
const LENGTHS = JSON.parse(process.env.LENGTHS || '{"card_look_seconds":120,"night_wave_seconds":300,"night_doppelganger_window_seconds":150,"discussion_seconds":1500,"voting_seconds":600,"disconnect_grace_seconds":60}');
fs.mkdirSync(path.join(OUT, 'ref'), { recursive: true });
const t0 = Date.now(), now = () => +((Date.now() - t0) / 1000).toFixed(1);
const log = (o) => fs.appendFileSync(path.join(OUT, 'ref', 'log.jsonl'), JSON.stringify({ t: now(), ...o }) + '\n');
const sleep = (ms) => new Promise(r => setTimeout(r, ms));
const PAIRS = (process.env.PAIRS || '').split(',').filter(Boolean).map(p => p.split('+')); let deals = 0;
const PLAN = process.env.PLAN ? JSON.parse(fs.readFileSync(process.env.PLAN)) : null; // [{seats:{name:role},center:[..]}]
let talkAt = 0;
const said = [];            // the shared transcript
const phones = {};          // name -> phone
let code = null, game = null, phase = null, hostToken = null, waiters = [];
const wake = () => { const w = waiters; waiters = []; w.forEach(f => f()); };

async function api(method, p, body) {
  const r = await fetch(API + '/api' + p, { method, headers: { 'Content-Type': 'application/json', ...(hostToken ? { Authorization: hostToken } : {}) }, body: body && JSON.stringify(body) });
  let j = null; try { j = await r.json(); } catch {} return { status: r.status, j };
}
const hangedIn = {}; const RIBBON = !!process.env.RIBBON;
async function ribbons() { // earlier hangings of this evening, told to every phone when a new game is dealt
  const c = {}; for (const g in hangedIn) if (g !== game) for (const n of hangedIn[g]) c[n] = (c[n] || 0) + 1;
  const s = Object.entries(c).map(([n, k]) => n + ':' + k).join(','); if (RIBBON && s) log({ ev: 'ribbons', s });
  if (RIBBON) for (const p of Object.values(phones)) { p.ribbons = s; await p.page.evaluate(s => { window.__ribbons = s; }, s).catch(() => {}); }
}
async function referee() { // the truth, for the watcher only; never handed to a player
  for (;;) {
    await sleep(1500);
    if (!game) continue;
    try {
      const { status, j } = await api('GET', `/onuw/games/${game}/debug-state/`);
      if (status !== 200 || j.game_id !== game) continue; // a new game was dealt while this answer was on its way
      for (const pl of j.players || []) delete pl.token;
      const key = game + ':' + j.phase + ':' + j.current_wave;
      if (key !== phase) {
        phase = key; if (j.phase === 'discussion') talkAt = Date.now(); if (j.phase === 'results') film(key); log({ ev: 'phase', game, phase: j.phase, wave: j.current_wave });
        fs.writeFileSync(path.join(OUT, 'ref', `state-${game}-${j.phase}-${j.current_wave}.json`), JSON.stringify(j, null, 1));
        for (const n of names) phones[n].changed = true; wake();
      }
      if (j.results) hangedIn[game] = j.results.eliminated_players.map(id => (j.players.find(p => p.user_id === id) || {}).display_name);
      if (j.phase === 'results' || j.results) fs.writeFileSync(path.join(OUT, 'ref', `end-${game}.json`), JSON.stringify(j, null, 1));
    } catch (e) { log({ ev: 'ref-error', e: String(e) }); }
  }
}
async function open(browser, name) {
  const ctx = await browser.newContext({ viewport: ((process.env.SIZES || '').split(',').filter(z => z.startsWith(name + ':')).map(z => { const [w, h] = z.split(':')[1].split('x').map(Number); return { width: w, height: h }; })[0] || { width: W, height: H }), deviceScaleFactor: +(process.env.DPR || 1), isMobile: true, hasTouch: true, userAgent: UA, serviceWorkers: 'block' });
  await ctx.addInitScript(() => { const F = window.__fr = []; const tick = () => { F.push(Date.now()); if (F.length > 900) F.splice(0, 300); requestAnimationFrame(tick); }; requestAnimationFrame(tick);
    const P = window.__pt = []; for (const k of ['pointerdown', 'pointerup']) window.addEventListener(k, e => P.push([k, Math.round(performance.timeOrigin + e.timeStamp), Date.now(), Math.round(e.clientX), Math.round(e.clientY)]), true); });
  await ctx.addInitScript(() => { window.__buzz = 0; window.__bz = []; navigator.vibrate = (p) => { window.__buzz++; window.__bz.push([Date.now(), String(p)]); return true; }; });
  if (process.env.MUTED) await ctx.addInitScript(v => { if (!localStorage.getItem('flutter.sound.muted')) localStorage.setItem('flutter.sound.muted', v); }, JSON.stringify('1'));
  if (process.env.SOUNDS) {
    const by = {}; const SAY = { gasp: 'a big shocked gasp', boo: 'a crowd booing', crickets: 'crickets chirping, as when nobody answers', drum: 'a drum roll', cat: 'a cat', clock: 'a clock ticking', door: 'a creaking door', howl: 'a wolf howling' };
    for (const f of fs.readdirSync(process.env.SOUNDS)) by[fs.statSync(path.join(process.env.SOUNDS, f)).size] = SAY[f.split('.')[0]] || f.split('.')[0];
    await ctx.exposeBinding('__struck', (_, what) => { log({ ev: 'sound', who: name, what, phase }); said.push({ who: name, text: `(no words: ${name}'s phone plays ${what})` }); wake(); });
    await ctx.addInitScript(sizes => {
      const B = BaseAudioContext.prototype, d = B.decodeAudioData, tag = new WeakMap();
      B.decodeAudioData = function (buf, ...r) { const what = sizes[buf.byteLength]; const p = d.call(this, buf, ...r); p.then(b => { if (what) tag.set(b, what); }, () => {}); return p; };
      const st = AudioBufferSourceNode.prototype.start;
      AudioBufferSourceNode.prototype.start = function (...r) { const w = this.buffer && tag.get(this.buffer); if (w) window.__struck(w); return st.apply(this, r); };
    }, by);
  }
  const page = await ctx.newPage();
  const ph = phones[name] = { name, ctx, page, cdp: await ctx.newCDPSession(page), n: 0, heard: 0, changed: false, buzz: 0, tok: crypto.createHash('sha1').update(name + (process.env.SALT || 'x')).digest('hex').slice(0, 8), dir: path.join(OUT, 'phone-' + name), q: Promise.resolve() };
  page.on('request', q => { if (q.method() === 'POST' && q.url().includes('knock')) log({ ev: 'knock', who: name, body: q.postData() }); });
  fs.mkdirSync(ph.dir, { recursive: true });
  if (process.env.CENTER) await page.addInitScript(() => { window.__center = '1'; });
  if (process.env.TRIALS) await page.addInitScript(o => { Object.assign(window, o); }, JSON.parse(process.env.TRIALS));
  page.on('domcontentloaded', () => { if (ph.ribbons) page.evaluate(s => { window.__ribbons = s; }, ph.ribbons).catch(() => {}); });
  page.on('pageerror', e => log({ ev: 'pageerror', who: name, e: String(e).slice(0, 400) }));
  page.on('console', m => { if (m.type() === 'error') log({ ev: 'console', who: name, e: m.text().slice(0, 2500) }); });
  page.on('request', r => { const a = r.headers()['authorization']; if (a) { ph.auth = a; if (name === host) hostToken = a; } });
  page.on('response', async r => {
    const q = r.request(); if (r.status() >= 400 && r.url().includes('/api/')) log({ ev: 'http', who: name, status: r.status(), url: r.url().replace(API, ''), method: q.method(), body: (await r.text().catch(() => '')).slice(0, 400) });
    if (q.method() !== 'POST' || r.status() !== 201 && r.status() !== 200) return;
    try {
      if (r.url().endsWith('/api/lobbies/')) { code = (await r.json()).code; ph.hostsTable = true; log({ ev: 'table', who: name, code });
        const set = await api('PATCH', `/lobbies/${code}/`, { settings: { ...LENGTHS, ...JSON.parse(process.env.SETTINGS || '{}') } }); log({ ev: 'lengths', status: set.status, body: set.status >= 400 ? set.j : undefined }); }
      else if (r.url().endsWith('/start/')) { game = (await r.json()).game_id; log({ ev: 'deal', who: name, game }); ribbons(); }
    } catch (e) { log({ ev: 'resp-error', e: String(e) }); }
  });
  if (name === host && (PAIRS.length || PLAN)) await page.route('**/api/onuw/lobbies/*/start/', async route => {
    const pair = PLAN ? PLAN[deals] : PAIRS[deals]; if (route.request().method() !== 'POST' || !pair) return route.continue();
    const { status, j } = await api('GET', `/lobbies/${code}/`); let f = null;
    try { if (PLAN) { f = { player_roles: {}, center: pair.center }; for (const p of j.players) f.player_roles[p.user_id ?? p.id ?? p.user?.id] = pair.seats[p.display_name ?? p.name ?? p.user?.display_name]; }
      else f = require('./deal.cjs')(j, pair, (process.env.SALT || 'x') + ':' + deals); } catch (e) { log({ ev: 'deal-error', status, e: String(e) }); return route.continue(); }
    const res = await route.fetch({ postData: JSON.stringify({ debug: { forced_assignment: f } }), headers: { ...route.request().headers(), 'content-type': 'application/json' } });
    log({ ev: 'forced', n: deals, pair, status: res.status(), body: res.status() >= 400 ? await res.text() : undefined });
    if (res.status() < 400) deals++;
    await route.fulfill({ response: res });
  });
  // What the phone does may travel on the game's socket; only what kind it was is kept, never the choice.
  page.on('websocket', ws => ws.on('framesent', f => { try { const m = JSON.parse(f.payload); if (m.type === 'action') log({ ev: m.kind === 'knock' ? 'knock' : 'sent', who: name, kind: m.kind, by: 'socket' }); } catch {} }));
  page.on('request', q => { const k = q.method() === 'POST' && q.url().match(/\/onuw\/games\/[^/]+\/([a-z-]+)\//); if (k && k[1] !== 'knock') log({ ev: 'sent', who: name, kind: k[1], by: 'http' }); });
  page.on('websocket', ws => ws.on('framereceived', f => { try { const m = JSON.parse(f.payload); const ty = m.type || m.event; log({ ev: 'ws', who: name, type: ty }); if (ty === 'phase_change') { const at = Date.now(); setTimeout(() => page.evaluate(at => ({ fr: window.__fr.filter(x => x > at - 2500 && x < at + 4500).map(x => x - at), pt: window.__pt.filter(p => p[2] > at - 3000 && p[2] < at + 5000).map(p => [p[0], p[1] - at, p[2] - at, p[3], p[4]]) }), at).then(r => log({ ev: 'edge', who: name, at, ...r }), () => {}), 5000); }
    if (name === names[1] && ['lobby_update','player_joined','player_left','game_started','progress','player_presence','night_window','phase_change','vote_reveal','game_results','again_mark','play_again','host_changed'].includes(ty)) fs.appendFileSync(path.join(OUT, 'ref', 'frames.jsonl'), JSON.stringify({ t: now(), ...m }) + '\n'); } catch {} }));
}
const STREET = process.env.STREET ? fs.readFileSync(process.env.STREET, 'utf8').trim() : null; let street = !!STREET, starting = false;
const TIDY = `h1{visibility:hidden}h1::before{content:"Midnight Village";visibility:visible}#when,small,.go{display:none!important}#begin{min-height:54px;margin-top:12px;border:0;font:600 17px Figtree;background:#e5a53a;color:#14172f;clip-path:polygon(0 5%,40% 0,100% 6%,99% 95%,60% 100%,1% 94%)}`;
async function streetUp(ph) { // the street stands in front; the real app waits behind it with everybody already on the list
  ph.app = { page: ph.page, cdp: ph.cdp }; const page = await ph.ctx.newPage(); ph.page = page; ph.cdp = await ph.ctx.newCDPSession(page);
  await page.goto(STREET); await page.addStyleTag({ content: TIDY });
  if (ph.name === host) await page.evaluate(() => { const b = document.createElement('button'); b.id = 'begin'; b.textContent = 'Start the game'; b.hidden = true; document.querySelector('main').append(b); b.onclick = () => { window.__begin = true; }; });
}
async function seatInApp() { // done for them, off stage: a name typed is not what this evening looks at
  const tapA = async (p, x, y) => { await p.cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x, y }] }); await sleep(60); await p.cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] }); await sleep(1500); };
  const h = phones[host].page; await h.goto(APP); await sleep(6000); await tapA(phones[host], 200, 618); await h.keyboard.type(host, { delay: 60 }); await sleep(800); await tapA(phones[host], 205, 752);
  for (let i = 0; i < 40 && !code; i++) await sleep(500);
  for (const n of names.slice(1)) { const p = phones[n]; await p.page.goto(`${APP}/join/${code}`); await sleep(6000); await tapA(p, 200, 727); await p.page.keyboard.type(n, { delay: 60 }); await sleep(800); await tapA(p, 205, 797); }
  await sleep(2500); for (const n of names) await phones[n].page.screenshot({ path: path.join(OUT, 'ref', 'seated-' + n + '.jpg'), type: 'jpeg' });
  const { j } = await api('GET', `/lobbies/${code}/`); log({ ev: 'seated', n: j && j.players && j.players.length });
}
async function afterTouch(ph) { // one street on six phones
  if (!street) return;
  const inn = await ph.page.evaluate(() => [...document.querySelectorAll('.h')].map(h => h.classList.contains('in')));
  const sat = [];
  for (const o of Object.values(phones)) if (o !== ph) await o.page.evaluate((inn) => { const d = []; document.querySelectorAll('.h').forEach((h, i) => { if (inn[i] && !h.classList.contains('in')) { h.click(); d.push(i); } }); return d; }, inn).then(d => { if (d.length) { o.changed = true; sat.push(...d); } });
  if (sat.length) { log({ ev: 'sat', by: ph.name, houses: [...new Set(sat)] }); wake(); }
  if (inn.every(Boolean)) await phones[host].page.evaluate(() => { document.getElementById('begin').hidden = false; });
  if (!starting && await phones[host].page.evaluate(() => !!window.__begin)) {
    starting = true; log({ ev: 'begin' });
    for (const o of Object.values(phones)) { await o.page.close(); o.page = o.app.page; o.cdp = o.app.cdp; await o.page.bringToFront(); o.changed = true; }
    street = false; await sleep(400); const c = phones[host].cdp; await c.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x: 240, y: 863 }] }); await sleep(60); await c.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] }); wake(); await sleep(1200);
  }
}
async function shot(ph, tag) {
  const f = path.join(ph.dir, String(++ph.n).padStart(3, '0') + (tag ? '-' + tag : '') + '.png');
  ph.changed = false; // before the picture: a change while it is taken must still wake a listen
  await ph.page.screenshot({ path: f, scale: 'css' });
  // the sharp copy is for the watcher's story, not for the player
  const big = path.join(OUT, 'ref', ph.name + '-' + path.basename(f, '.png') + '.jpg');
  await ph.page.screenshot({ path: big, type: 'jpeg', quality: 82 }).catch(() => {});
  return f;
}
let filmed = null; // the seconds in which the result appears, as every phone drew them
function film(key) {
  if (filmed === key) return; filmed = key;
  for (const ph of Object.values(phones)) {
    if (ph.away) continue;
    const m = ph.movie = { t0: Date.now(), fr: [], shown: false };
    const on = async f => { ph.cdp.send('Page.screencastFrameAck', { sessionId: f.sessionId }).catch(() => {}); m.fr.push([Date.now() - m.t0, f.data]); };
    ph.cdp.on('Page.screencastFrame', on);
    ph.cdp.send('Page.startScreencast', { format: 'jpeg', quality: 70, maxWidth: 411, maxHeight: 915, everyNthFrame: 4 }).catch(e => log({ ev: 'film-error', e: String(e) }));
    setTimeout(() => { ph.cdp.send('Page.stopScreencast').catch(() => {}); ph.cdp.off('Page.screencastFrame', on); m.done = true; log({ ev: 'filmed', who: ph.name, n: m.fr.length }); }, 12000);
  }
}
function strip(ph) {
  const m = ph.movie; if (!m || m.shown || Date.now() - m.t0 < 8500 || !m.fr.length) return null; m.shown = true;
  const dir = path.join(OUT, 'ref', `film-${ph.name}-${String(filmed).slice(0, 8)}`); fs.mkdirSync(dir, { recursive: true });
  m.fr.forEach(([t, d]) => fs.writeFileSync(path.join(dir, String(t).padStart(5, '0') + '.jpg'), Buffer.from(d, 'base64')));
  const out = path.join(ph.dir, String(++ph.n).padStart(3, '0') + '-moving.png');
  require('child_process').execFileSync('python3', ['-I', path.join(__dirname, 'strip.py'), dir, out]);
  log({ ev: 'strip', who: ph.name, upto: m.fr[m.fr.length - 1][0] }); return out;
}
const touch = (ph, type, x, y) => (type !== 'touchMove' && log({ ev: type, who: ph.name, ms: Date.now() })) || ph.cdp.send('Input.dispatchTouchEvent', { type, touchPoints: type === 'touchEnd' ? [] : [{ x, y }] });
function hear(ph) {
  const lines = said.slice(ph.heard).filter(l => l.who !== ph.name).map(l => `${l.who}: ${l.text}`);
  ph.heard = said.length; return lines;
}
async function buzz(ph) { const [b, z] = await ph.page.evaluate(() => [window.__buzz, window.__bz.splice(0)]).catch(() => [ph.buzz, []]); const d = b - ph.buzz; ph.buzz = b; if (z.length) log({ ev: 'buzz', who: ph.name, at: z, now: Date.now() }); return d > 0; }

async function frames(ph, n, ms) { // at least ms, and n drawn frames of this phone (5 s at most); how slow it was is logged
  const t = Date.now();
  await Promise.race([ph.page.evaluate((n) => new Promise(r => { const f = () => --n <= 0 ? r() : requestAnimationFrame(f); requestAnimationFrame(f); }), n).catch(() => {}), sleep(5000)]);
  const took = Date.now() - t; if (took < ms) await sleep(ms - took); log({ ev: 'frames', who: ph.name, n, took });
}
async function run(name, cmd, a) {
  const ph = phones[name]; const out = []; const num = (i) => Number(a[i]);
  const pic = async (label, tag) => out.push(`${label}: ${await shot(ph, tag)}`);
  const settle = () => frames(ph, 8, 1300);
  if (cmd !== 'listen') log({ ev: 'act', who: name, cmd, a, phase });
  const talkNow = String(phase || '').includes(':discussion:');
  if (cmd === 'tap' && talkNow && num(0) > 340 && num(1) > 825) ph.horn = true;
  if (cmd === "look") { await frames(ph, 3, 100); await pic("your phone"); }
  else if (cmd === 'open' && STREET) { await frames(ph, 3, 300); await pic('your phone'); }
  else if (cmd === 'open') { ph.away = false; await ph.page.goto(APP); await sleep(3500); await frames(ph, 8, 500); await pic('your phone'); }
  else if (cmd === 'scan') { // the phone's own camera, pointed at the QR on the host's screen
    if (!code) return ['There is no QR code on any screen yet.'];
    const files = []; for (const o of Object.values(phones)) if (o !== ph && !o.away) { const f = path.join(OUT, 'ref', 'scan-' + o.name + '.jpg'); await o.page.screenshot({ path: f, type: 'jpeg', quality: 90 }).then(() => files.push(f)).catch(() => {}); }
    const seen = await new Promise(r => require('child_process').execFile(process.env.QR_PYTHON || 'python3', ['-I', path.join(__dirname, 'qr.py'), ...files], (e, o) => r(o || '')));
    log({ ev: 'scan', who: name, found: seen.trim().split('\n').filter(Boolean).length });
    if (!seen.includes(code)) return ['You hold your camera up, but no phone at the table shows a code right now.'];
    if ((process.env.SLOW || '').split(',').includes(name)) { await ph.cdp.send('Network.enable'); await ph.cdp.send('Network.emulateNetworkConditions', { offline: false, latency: 250, downloadThroughput: 200000, uploadThroughput: 60000 }); }
    await ph.page.goto(`${APP}/join/${code}`, { waitUntil: 'commit' }); await sleep(700); await frames(ph, 8, 700); out.push('The code scans and the link opens.'); await pic('your phone');
  }
  else if (cmd === 'link') { // the link the host sent beforehand
    if (!code) return ['No link has come yet.'];
    log({ ev: 'link', who: name }); ph.away = false;
    await ph.page.goto(`${APP}/join/${code}`); await sleep(3500); await frames(ph, 8, 500); out.push('You tap the link in the message and it opens.'); await pic('your phone');
  }
  else if (cmd === 'tap') { await touch(ph, 'touchStart', num(0), num(1)); await sleep(60); await touch(ph, 'touchEnd'); await sleep(250); await afterTouch(ph); await settle(); await pic('your phone now', 'tap'); }
  else if (cmd === 'hold') {
    const s = Math.min(num(2) || 2, 8); await touch(ph, 'touchStart', num(0), num(1)); await frames(ph, 20, Math.max(2500, s * 1000 - 400));
    await pic('while your finger was down', 'held'); await touch(ph, 'touchEnd'); await settle(); await pic('after you let go', 'after');
  }
  else if (cmd === 'swipe') {
    const [x1, y1, x2, y2] = [0, 1, 2, 3].map(num); await touch(ph, 'touchStart', x1, y1);
    for (let i = 1; i <= 12; i++) { await touch(ph, 'touchMove', x1 + (x2 - x1) * i / 12, y1 + (y2 - y1) * i / 12); await sleep(18); }
    await touch(ph, 'touchEnd'); await settle(); await pic('your phone now', 'swipe');
  }
  else if (cmd === 'type') { await ph.page.keyboard.type(a.join(' '), { delay: 50 }); await settle(); await pic('your phone now', 'type'); }
  else if (cmd === 'erase') { for (let i = 0; i < 30; i++) await ph.page.keyboard.press('Backspace'); await settle(); await pic('your phone now', 'erase'); }
  else if (cmd === 'pocket') { ph.away = true; await ph.page.goto('about:blank'); out.push('Your phone is dark and in your pocket. P open brings the game back.'); }
  else if (cmd === 'arrive') { ph.heard = said.length; log({ ev: 'arrive', who: name }); return ['You are in the room now.']; }
  else if (cmd === 'enter') { await ph.page.keyboard.press('Enter'); await settle(); await pic('your phone now', 'enter'); }
  else if (cmd === 'back') { await ph.page.goBack().catch(() => {}); await settle(); await pic('your phone now', 'back'); }
  else if (cmd === 'say') { const text = a.join(' '); said.push({ who: name, text }); log({ ev: 'say', who: name, text, phase }); wake(); out.push('(said)'); }
  else if (cmd === 'feel') { log({ ev: 'feel', who: name, text: a.join(' '), phase }); return ['(kept to yourself)']; }
  else if (cmd === 'listen') {
    const until = Date.now() + Math.min(num(0) || 25, 90) * 1000;
    const bz = async () => (await ph.page.evaluate(() => window.__buzz).catch(() => ph.buzz)) > ph.buzz; while (Date.now() < until && ph.heard >= said.length && !ph.changed && !(await bz())) await Promise.race([new Promise(r => waiters.push(r)), sleep(Math.min(1500, until - Date.now()))]);
    await sleep(1200); log({ ev: 'listened', who: name, phase });
  }
  else return ['unknown: look | tap x y | hold x y secs | swipe x1 y1 x2 y2 | type words | erase | enter | back | open | scan | link | say words | feel words | listen secs'];
  if (await buzz(ph)) out.push('(your phone buzzed)');
  if (out.some(x => String(x).includes('.png'))) { try { const st = strip(ph); if (st) out.push(`what your phone showed as it moved, the last seconds, left to right, top row first: ${st}`); } catch (e) { log({ ev: 'strip-error', e: String(e).slice(0, 300) }); } }
  if (process.env.SWING && talkNow && !ph.horn && ph.swung !== phase && Date.now() - talkAt < 10000 && out.some(x => String(x).includes('phone'))) { ph.swung = phase; log({ ev: 'swing', who: name, phase }); out.push('(something moved for a moment on your phone: the horn at the bottom right swung once)'); }
  const l = hear(ph); if (l.length) out.push('--- said at the table ---', ...l); else if (cmd === 'listen') out.push('(nobody said anything)');
  if (ph.changed) out.push('(your phone\'s screen has changed since you last looked)');
  return out;
}
(async () => {
  const mk = () => chromium.launch({ args: ['--no-sandbox', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
  for (const n of names) await open(await mk(), n);
  fs.writeFileSync(path.join(OUT, 'ref', 'tokens.json'), JSON.stringify(Object.fromEntries(names.map(n => [n, phones[n].tok]))));
  if (STREET) { await seatInApp(); for (const n of names) await streetUp(phones[n]); }
  referee();
  http.createServer((req, res) => {
    let b = ''; req.on('data', d => b += d); req.on('end', async () => {
      try {
        const { who, tok, cmd, args } = JSON.parse(b); const ph = phones[who];
        if (!ph || ph.tok !== tok) { res.statusCode = 403; return res.end('That is not your phone.\n'); }
        const work = ph.q.then(() => run(who, cmd, args || [])); ph.q = work.catch(() => {});
        res.end((await work).join('\n') + '\n');
      } catch (e) { log({ ev: 'error', e: String(e) }); res.statusCode = 500; res.end('The phone did not answer: ' + String(e).slice(0, 200) + '\n'); }
    });
  }).listen(+PORT, '127.0.0.1', () => { log({ ev: 'open', names, LENGTHS }); console.log('table open on ' + PORT); });
})();
