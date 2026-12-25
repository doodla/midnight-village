// leave.cjs app api out act("x,y,gapms,count" or none) leavers : host with an own set, open table; friends leave; host taps
const { chromium } = require(process.env.NPM_ROOT + '/playwright'); const fs = require('fs');
const [, , APP, API, OUT, ACTS, LEAVERS = '1'] = process.argv; const sleep = ms => new Promise(r => setTimeout(r, ms));
const N = ['Ada', 'Ben', 'Cas', 'Dov', 'Eva', 'Fay'];
const tap = async (p, x, y, h = 60) => { await p.cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x, y }] }); await sleep(h); await p.cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] }); };
(async () => { fs.mkdirSync(OUT, { recursive: true }); const b = await chromium.launch(); const P = {}; let code;
 try { for (const n of N) { const ctx = await b.newContext({ viewport: { width: 411, height: 915 }, isMobile: true, hasTouch: true, serviceWorkers: 'block' });
  const page = await ctx.newPage(); const p = P[n] = { page, cdp: await ctx.newCDPSession(page), log: [] };
  page.on('request', r => { const a = r.headers().authorization; if (a) p.tok = a; });
  page.on('response', async r => { const m = r.request().method(); if (m !== 'GET' && /\/api\//.test(r.url())) p.log.push([Date.now(), m, r.url().replace(API, ''), r.status(), (r.request().postData() || '').slice(0, 160)]);
    if (n === 'Ada' && r.url().endsWith('/api/lobbies/') && m === 'POST') code = (await r.json()).code; }); }
 const api = async (n, m, u, body) => { const r = await fetch(API + '/api' + u, { method: m, headers: { 'Content-Type': 'application/json', Authorization: P[n].tok }, body: body && JSON.stringify(body) }); return { s: r.status, j: await r.json().catch(() => null) }; };
 const pic = (n, t) => P[n].page.screenshot({ path: `${OUT}/${n}-${t}.png` });
 await P.Ada.page.goto(APP); await sleep(6000); await tap(P.Ada, 200, +(process.env.HY || 618)); await P.Ada.page.keyboard.type('Ada', { delay: 50 }); await sleep(600); await pic('Ada', '0door'); await tap(P.Ada, 205, +(process.env.SY || 753));
 for (let i = 0; i < 30 && !code; i++) await sleep(300); if (!code) throw 'no table';
 await Promise.all(N.slice(1).map(async n => { const p = P[n]; await p.page.goto(`${APP}/join/${code}`); await sleep(8000); await tap(p, 200, +(process.env.NY || 618)); await p.page.keyboard.type(n, { delay: 50 }); await sleep(600); await pic(n, '0door'); await tap(p, 205, +(process.env.JY || 704)); }));
 await sleep(2500); let g = await api('Ada', 'GET', `/lobbies/${code}/`); console.log('seats', g.j.players.length); if (g.j.players.length !== 6) throw 'seats';
 const s = await api('Ada', 'PATCH', `/lobbies/${code}/`, { settings: { ...(process.env.SEATS ? { seats: +process.env.SEATS } : {}), deck: 'custom', roles: { Werewolf: 2, Seer: 1, Robber: 1, Troublemaker: 1, Drunk: 1, Hunter: 1, Insomniac: 1, Villager: 1 } } }); console.log('set', s.s, JSON.stringify(s.j.deal));
 await sleep(1500); await pic('Ada', '1full');
 for (const n of N.slice(-LEAVERS)) { const r = await api(n, 'POST', `/lobbies/${code}/leave/`); console.log('leave', n, r.s); await sleep(700); }
 await sleep(1500); g = await api('Ada', 'GET', `/lobbies/${code}/`); console.log(JSON.stringify(g.j.deal), JSON.stringify(g.j.settings && g.j.settings.roles)); await pic('Ada', '2left'); await pic('Ben', '2left');
 let k = 3; for (const a of (ACTS || '').split(';').filter(Boolean)) { const [x, y, gap, c] = a.split(',').map(Number); P.Ada.log.length = 0; for (let i = 0; i < c; i++) { await tap(P.Ada, x, y, 40); if (i < c - 1) await sleep(gap); }
  await sleep(1800); await pic('Ada', k + 'tap'); g = await api('Ada', 'GET', `/lobbies/${code}/`); console.log('tap', a, JSON.stringify(P.Ada.log.map(l => l.slice(1))), JSON.stringify(g.j.deal), JSON.stringify(g.j.settings && g.j.settings.roles), g.j.status); k++; }
 await pic('Ben', 'end'); } catch (e) { console.log('ERR', String(e).slice(0, 300)); } await b.close(); })();
