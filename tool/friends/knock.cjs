// node press.cjs <app> <api> <out> <offsets ms,comma> : three phones per table; wolf and Seer press (205,788) at offset after the night's phase_change; every frame kept
const { chromium } = require(process.env.NPM_ROOT + '/playwright'); const fs = require('fs'), path = require('path');
const [, , APP, API, OUT, OFF] = process.argv; const sleep = ms => new Promise(r => setTimeout(r, ms));
const D = (process.env.DOOR || '618,753,704,773').split(',').map(Number);
const N = ['Ada', 'Ben', 'Cas', 'Dov'], ROLE = { Ada: 'Villager', Ben: 'Villager', Cas: 'Villager', Dov: 'Werewolf' };
const SET = { deck: 'custom', roles: { Werewolf: 2, Seer: 1, Robber: 1, Villager: 3 }, card_look_seconds: 60, night_wave_seconds: 30, night_doppelganger_window_seconds: 10, discussion_seconds: 300, voting_seconds: 120, disconnect_grace_seconds: 25 };
async function tap(p, x, y, hold = 60) { const at = Date.now(); await p.cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x, y }] }); await sleep(hold); await p.cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] }); return at; }
(async () => { fs.mkdirSync(OUT, { recursive: true });
  const b = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required'] });
  for (const [k, off] of OFF.split(',').map(Number).entries()) {
    const P = {}; let code, tok; const dir = path.join(OUT, `${k}-${off}`); fs.mkdirSync(dir, { recursive: true });
    const api = async (m, u, body) => { const r = await fetch(API + '/api' + u, { method: m, headers: { 'Content-Type': 'application/json', Authorization: tok }, body: body && JSON.stringify(body) }); return { s: r.status, j: await r.json().catch(() => null) }; };
    try {
    for (const n of N) { const ctx = await b.newContext({ viewport: { width: 411, height: 915 }, isMobile: true, hasTouch: true, serviceWorkers: 'block' });
      await ctx.addInitScript(() => { window.__buzz = 0; navigator.vibrate = () => true; const P = window.__pt = []; for (const k of ['pointerdown', 'pointerup']) window.addEventListener(k, e => P.push([k, Math.round(performance.timeOrigin + e.timeStamp), Date.now()]), true); });
      const page = await ctx.newPage(); const p = P[n] = { page, cdp: await ctx.newCDPSession(page), req: [], fr: [] };
      page.on('request', r => { const a = r.headers().authorization; if (a && n === 'Ada') tok = a; if (r.method() === 'POST') p.req.push([Date.now(), r.url().replace(API, ''), r.postData()]); });
      page.on('response', async r => { if (n === 'Ada' && r.url().endsWith('/api/lobbies/') && r.request().method() === 'POST') code = (await r.json()).code; });
      page.on('websocket', ws => ws.on('framereceived', f => { try { const m = JSON.parse(f.payload); p.ws && p.ws(m); if ((m.type || m.event) === 'night_window' && !p.night) { p.night = Date.now(); p.msg = f.payload.slice(0, 300); p.go && p.go(); } } catch {} })); }
    const pic = (n, t) => P[n].page.screenshot({ path: path.join(dir, `${n}-${t}.jpg`), type: 'jpeg', quality: 70 });
    await P.Ada.page.goto(APP); await sleep(6000); await tap(P.Ada, 200, D[0]); await P.Ada.page.keyboard.type('Ada', { delay: 50 }); await sleep(800); await pic('Ada', 'door'); await tap(P.Ada, 205, D[1]);
    for (let i = 0; i < 40 && !code; i++) await sleep(300); if (!code) throw 'no table';
    const st = await api('PATCH', `/lobbies/${code}/`, { settings: SET }); if (st.s >= 400) throw JSON.stringify(st);
    await Promise.all(N.slice(1).map(async n => { const p = P[n]; await p.page.goto(`${APP}/join/${code}`); await sleep(9000); await tap(p, 200, D[2]); await p.page.keyboard.type(n, { delay: 50 }); await sleep(800); await pic(n, 'door'); await tap(p, 205, D[3]); }));
    await sleep(3000); const { j } = await api('GET', `/lobbies/${code}/`); if (j.players.length !== 4) throw 'seats ' + j.players.length;
    const f = { player_roles: {}, center: ['Werewolf', 'Seer', 'Robber'] }; for (const q of j.players) f.player_roles[q.user_id ?? q.id ?? q.user?.id] = ROLE[q.display_name ?? q.name ?? q.user?.display_name];
    const go = await api('POST', `/onuw/lobbies/${code}/start/`, { debug: { forced_assignment: f } }); if (go.s >= 400) throw JSON.stringify(go);
    await sleep(6000);
    await Promise.all(N.map(n => tap(P[n], 205, 430, 2500))); await sleep(500); await pic('Ada', 'look');
    let day, vote; P.Ada.ws = m => { const t = JSON.stringify(m); if (!day && /"discussion"/.test(t)) day = Date.now(); if (!vote && (m.type || m.event) === 'phase_change' && /"voting"/.test(t)) vote = Date.now(); };
    for (const n of N) await tap(P[n], 205, 788);
    for (let i = 0; i < 260 && !day; i++) await sleep(250); if (!day) throw 'no day';
    await sleep(5000); for (const n of ['Ada', 'Ben', 'Cas']) await tap(P[n], 205, 862); await sleep(2500); await pic('Ada', 'one-left'); await pic('Dov', 'one-left');
    const [X, Y, br] = require('child_process').execFileSync('python3', ['-I', path.join(__dirname, 'bright.py'), path.join(dir, 'Ada-one-left.jpg')]).toString().trim().split(' ').map(Number); let k0 = 0;
    if (k === 0) { for (const n of ['Ada', 'Dov']) { const p = P[n]; p.cdp.on('Page.screencastFrame', f => { p.cdp.send('Page.screencastFrameAck', { sessionId: f.sessionId }).catch(() => {}); p.fr.push([Math.round(f.metadata.timestamp * 1000), f.data]); }); await p.cdp.send('Page.startScreencast', { format: 'jpeg', quality: 70, maxWidth: 411, maxHeight: 915, everyNthFrame: 1 }); }
      await sleep(600); k0 = await tap(P.Ada, X, Y); await sleep(2500);
      for (const n of ['Ada', 'Dov']) { await P[n].cdp.send('Page.stopScreencast'); for (const [t, d] of P[n].fr) fs.writeFileSync(path.join(dir, `${n}-f${String(t - k0 + 10000).padStart(5, '0')}.jpg`), Buffer.from(d, 'base64')); } await sleep(4000); }
    await tap(P.Dov, 205, 862); for (let i = 0; i < 100 && !vote; i++) await sleep(20); if (!vote) throw 'no vote';
    await sleep(Math.max(0, off - (Date.now() - vote))); const at = await tap(P.Ada, X, Y, +(process.env.HOLD||60)); await sleep(2500); await pic('Ada', 'after');
    console.log(JSON.stringify({ off, X, Y, br, tap: at - vote, knocks: P.Ada.req.filter(q => q[1].includes('knock')).map(q => q[0] - vote) }));
    } catch (e) { console.log('TROUBLE', off, String(e).slice(0, 500)); for (const n of ['Ada','Ben']) if (P[n]) await P[n].page.screenshot({ path: path.join(dir, `${n}-trouble.jpg`), type: 'jpeg' }).catch(() => {}); }
    for (const n of N) if (P[n]) await P[n].page.context().close().catch(() => {}); }
  await b.close(); console.log('DONE'); })();
