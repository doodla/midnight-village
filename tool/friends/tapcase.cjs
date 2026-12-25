// node press.cjs <app> <api> <out> <offsets ms,comma> : three phones per table; wolf and Seer press (205,788) at offset after the night's phase_change; every frame kept
const { chromium } = require(process.env.NPM_ROOT + '/playwright'); const fs = require('fs'), path = require('path');
const [, , APP, API, OUT, OFF] = process.argv; const sleep = ms => new Promise(r => setTimeout(r, ms));
const D = (process.env.DOOR || '618,753,704,773').split(',').map(Number);
const N = ['Ada', 'Ben', 'Cas', 'Dov', 'Eva', 'Fay'], ROLE = { Ada: 'Werewolf', Ben: 'Seer', Cas: 'Villager', Dov: 'Villager', Eva: 'Troublemaker', Fay: 'Insomniac' };
const SET = { deck: 'custom', roles: { Werewolf: 2, Seer: 1, Insomniac: 1, Robber: 1, Villager: 3, Troublemaker: 1 }, card_look_seconds: 60, night_wave_seconds: 30, night_doppelganger_window_seconds: 10, discussion_seconds: 300, voting_seconds: 120, disconnect_grace_seconds: 25 };
async function tap(p, x, y, hold = 60) { const at = Date.now(); await p.cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x, y }] }); await sleep(hold); await p.cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] }); return at; }
const LEFT = [205, 710], MID = [265, 710], RIGHT = [330, 710], P1 = [82, 225], P2 = [205, 225], COPYP = [329, 225];
(async () => { fs.mkdirSync(OUT, { recursive: true });
  const b = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required'] });
  const CASES = {
    D: { roles: { Ada: 'Werewolf', Ben: 'Doppelganger', Cas: 'Seer', Dov: 'Robber', Eva: 'Troublemaker', Fay: 'Insomniac' }, center: ['Werewolf', 'Villager', 'Villager'], acts: [[4, 'Ben', 'copy'], [6, 'Ben', [205, 864]]], pics: [5, 8, 11, 14, 20, 28, 42, 55] },
    E: { roles: { Ada: 'Werewolf', Ben: 'Doppelganger', Cas: 'Seer', Dov: 'Robber', Eva: 'Troublemaker', Fay: 'Insomniac' }, center: ['Werewolf', 'Villager', 'Villager'], acts: [[4, 'Ben', 'copy'], [17, 'Ben', [205, 300]]], pics: [5, 11, 14, 18.5, 22, 28, 42, 55] },
    A: { roles: { Ada: 'Werewolf', Ben: 'Seer', Cas: 'Robber', Dov: 'Troublemaker', Eva: 'Villager', Fay: 'Insomniac' }, center: ['Werewolf', 'Villager', 'Villager'],
      acts: [[4, 'Ada', LEFT], [28.7, 'Ada', RIGHT], [4, 'Ben', LEFT], [4, 'Cas', P1], [8, 'Cas', P1], [4, 'Dov', P1]], pics: [6, 10, 26, 29.6, 31.5, 35, 42] },
    B: { roles: { Ada: 'Werewolf', Ben: 'Seer', Cas: 'Robber', Dov: 'Troublemaker', Eva: 'Villager', Fay: 'Insomniac' }, center: ['Werewolf', 'Villager', 'Villager'],
      acts: [[4, 'Ada', LEFT], [4.1, 'Ada', 'cut'], [16, 'Ada', 'back'], [4, 'Ben', P1], [4.1, 'Ben', 'cut'], [50, 'Ben', 'back'], [4, 'Cas', P1], [5, 'Cas', 'reload'], [4, 'Dov', P1], [5, 'Dov', P2]], pics: [6, 14, 24, 31.5, 36, 44, 58] },
    C: { roles: { Ada: 'Werewolf', Ben: 'Doppelganger', Cas: 'Seer', Dov: 'Villager', Eva: 'Troublemaker', Fay: 'Insomniac' }, center: ['Werewolf', 'Villager', 'Villager'],
      acts: [[4, 'Ben', process.env.COPY ? COPYP : P1]], pics: [6, 9, 11, 14, 20, 28, 42, 55], dg: true } };
  const [ONLY] = [OFF.split(',')];
  for (const k of ONLY) { const C = CASES[k]; const ROLE = C.roles;
    const SETT = JSON.parse(JSON.stringify(SET)); SETT.roles = {}; for (const r of [...Object.values(ROLE), ...C.center]) SETT.roles[r] = (SETT.roles[r] || 0) + 1;
    const P = {}; let code, tok; const dir = path.join(OUT, k); fs.mkdirSync(dir, { recursive: true });
    const api = async (m, u, body) => { const r = await fetch(API + '/api' + u, { method: m, headers: { 'Content-Type': 'application/json', Authorization: tok }, body: body && JSON.stringify(body) }); return { s: r.status, j: await r.json().catch(() => null) }; };
    try {
    for (const n of N) { const ctx = await b.newContext({ viewport: { width: 411, height: 915 }, isMobile: true, hasTouch: true, serviceWorkers: 'block' });
      await ctx.addInitScript(() => { window.__buzz = 0; navigator.vibrate = () => true; const P = window.__pt = []; for (const k of ['pointerdown', 'pointerup']) window.addEventListener(k, e => P.push([k, Math.round(performance.timeOrigin + e.timeStamp), Date.now()]), true); });
      const page = await ctx.newPage(); const p = P[n] = { page, cdp: await ctx.newCDPSession(page), req: [], fr: [] };
      page.on('request', r => { const a = r.headers().authorization; if (a && n === 'Ada') tok = a; if (r.method() === 'POST') p.req.push([Date.now(), r.url().replace(API, ''), r.postData()]); });
      page.on('response', async r => { if (n === 'Ada' && r.url().endsWith('/api/lobbies/') && r.request().method() === 'POST') code = (await r.json()).code; });
      page.on('websocket', ws => ws.on('framereceived', f => { try { const m = JSON.parse(f.payload); if (((m.type || m.event) === 'night_window' || ((m.type || m.event) === 'phase_change' && /night/.test(f.payload)))  && !p.night) { p.night = Date.now(); p.msg = f.payload.slice(0, 300); p.go && p.go(); } } catch {} })); }
    const pic = (n, t) => P[n].page.screenshot({ path: path.join(dir, `${n}-${t}.jpg`), type: 'jpeg', quality: 70 });
    await P.Ada.page.goto(APP); await sleep(6000); await tap(P.Ada, 200, D[0]); await P.Ada.page.keyboard.type('Ada', { delay: 50 }); await sleep(800); await pic('Ada', 'door'); await tap(P.Ada, 205, D[1]);
    for (let i = 0; i < 40 && !code; i++) await sleep(300); if (!code) throw 'no table';
    const st = await api('PATCH', `/lobbies/${code}/`, { settings: SETT }); if (st.s >= 400) throw JSON.stringify(st);
    await Promise.all(N.slice(1).map(async n => { const p = P[n]; await p.page.goto(`${APP}/join/${code}`); await sleep(9000); await tap(p, 200, D[2]); await p.page.keyboard.type(n, { delay: 50 }); await sleep(800); await pic(n, 'door'); await tap(p, 205, D[3]); }));
    await sleep(3000); const { j } = await api('GET', `/lobbies/${code}/`); if (j.players.length !== 6) throw 'seats ' + j.players.length;
    const f = { player_roles: {}, center: C.center }; for (const q of j.players) f.player_roles[q.user_id ?? q.id ?? q.user?.id] = ROLE[q.display_name ?? q.name ?? q.user?.display_name];
    const SPOT = n => { const o = j.players.map(q => q.display_name ?? q.name ?? q.user?.display_name).filter(x => x !== 'Ben'); return [[82, 225], [205, 225], [329, 225], [133, 455], [276, 455]][o.indexOf(n)]; };
    const go = await api('POST', `/onuw/lobbies/${code}/start/`, { debug: { forced_assignment: f } }); if (go.s >= 400) throw JSON.stringify(go);
    await sleep(6000);
    await Promise.all(N.map(n => tap(P[n], 205, 430, 2500))); await sleep(500); await pic('Ada', 'look');
    const gid = go.j.game_id || go.j.id || (go.j.game && go.j.game.id);
    for (const n of N) await tap(P[n], 205, 788); for (let i = 0; i < 40 && !P.Ada.night; i++) await sleep(250); if (!P.Ada.night) throw 'no night'; const t0 = P.Ada.night;
    const at = async t => { const d = t0 + t * 1000 - Date.now(); if (d > 0) await sleep(d); };
    await Promise.race([sleep(66000), Promise.all([...C.acts.map(async ([t, n, w]) => { await at(t); const p = P[n];
      if (w === 'cut') await p.page.context().setOffline(true); else if (w === 'back') await p.page.context().setOffline(false); else if (w === 'reload') await p.page.reload({ waitUntil: 'commit' }); else await tap(p, ...(w === 'copy' ? SPOT(process.env.WHO || 'Cas') : w)); }),
      ...C.pics.map(async t => { await at(t); await Promise.all([...new Set(C.acts.map(a => a[1]))].map(n => pic(n, String(Math.round(t * 10)).padStart(4, '0')).catch(() => {}))); })])]);
    const d = await api('GET', `/onuw/games/${gid}/debug-state/`); const who = {}; for (const q of d.j.players || []) who[q.id ?? q.player_id] = q.display_name ?? q.name;
    fs.writeFileSync(path.join(dir, 'state.json'), JSON.stringify(d.j, null, 1));
    for (const l of d.j.night_actions_log) console.log(k, who[l.player_id] || l.player_id, l.role_acting_as, l.action_type, JSON.stringify(l.targets), JSON.stringify(l.result), 'server:' + l.made_by_server);
    for (const n of N) for (const r of P[n].req) if (r[0] > t0 && /action/.test(r[1])) console.log(k, n, r[0] - t0, r[2]);
    } catch (e) { console.log('TROUBLE', k, String(e).slice(0, 500)); for (const n of ['Ada','Ben']) if (P[n]) await P[n].page.screenshot({ path: path.join(dir, `${n}-trouble.jpg`), type: 'jpeg' }).catch(() => {}); }
    for (const n of N) if (P[n]) await P[n].page.context().close().catch(() => {}); }
  await b.close(); console.log('DONE'); })();
