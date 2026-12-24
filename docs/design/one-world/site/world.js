// One village, one camera. The table, the houses, the friends and the cards are the same objects from
// the first picture to the last; only the camera and the light travel.
{
const P = Paper, { rect, nine, at, cast, word, cam, view, env } = P, A = ATLAS;
const $ = (i) => document.getElementById(i);
const still = matchMedia('(prefers-reduced-motion: reduce)');
const hex = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16) / 255);
const BONE = hex('#f4eee0'), INK = hex('#14172f'), AMBER = hex('#eeb04a'), NAVY = hex('#2c3264'), QUIET = hex('#aab0cf'), BLOOD = hex('#9c2f27'), WHITE = [1, 1, 1], GLOW = [1, 0.62, 0.22];
const G = 'Gloock', S = '600 Figtree', M = '500 Figtree';
const font = (f) => (f === G ? 'Gloock' : 'Figtree');
const T = (s, f, size, scale) => { const w = f === G ? '' : f.split(' ')[0] + ' '; return wordAs(s, w, font(f), size, scale); };
const wordAs = (s, w, fam, size, scale) => P.word(s, fam + (w ? '|' + w : ''), size, scale);

// ---- motion
const tweens = [];
const E = { io: (t) => (t < 0.5 ? 4 * t * t * t : 1 - (-2 * t + 2) ** 3 / 2), out: (t) => 1 - (1 - t) ** 3, soft: (t) => t * t * (3 - 2 * t), back: (t) => 1 + 2.2 * (t - 1) ** 3 + 1.2 * (t - 1) ** 2, lin: (t) => t };
let hurry = 1, dirty = true, running = false, last = 0;
function to(o, props, ms = 400, ease = E.out, delay = 0) {
  if (still.matches) { ms = 0; delay = 0; }
  props = Object.fromEntries(Object.entries(props).filter(([k, v]) => typeof v === 'number' && v === v && typeof o[k] === 'number'));
  for (const t of tweens) if (t.o === o) for (const k in props) delete t.p[k];
  return new Promise((done) => { tweens.push({ o, p: { ...props }, f: null, t: -delay, ms, ease, done }); wake(); });
}
const wait = (ms) => new Promise((r) => setTimeout(r, still.matches ? Math.min(ms, 300) : ms));
// The meter runs exactly while something moves; a rest is not counted.
let moment = 'table', metered = null;
function phase(name) { moment = name; if (metered) { meter.end(metered); meter.start((metered = name)); } }
function wake() { dirty = true; if (!running) { running = true; last = 0; meter.start((metered = moment)); requestAnimationFrame(frame); } }
function frame(ts) {
  const dt = last ? Math.min(ts - last, 60) * hurry : 1000 / 60;
  last = ts;
  const ended = [];
  for (let i = 0; i < tweens.length; i++) {
    const w = tweens[i]; w.t += dt;
    if (w.t < 0) continue;
    if (!w.f) { w.f = {}; for (const k in w.p) w.f[k] = w.o[k]; }
    const u = w.ms ? Math.min(1, w.t / w.ms) : 1, e = w.ease(u);
    for (const k in w.p) w.o[k] = u === 1 ? w.p[k] : w.f[k] + (w.p[k] - w.f[k]) * e;
    if (u === 1) ended.push(w);
  }
  for (const w of ended) tweens.splice(tweens.indexOf(w), 1);
  if (follow()) dirty = true;
  if (dirty || tweens.length || ended.length) { dirty = false; try { draw(); } catch (e) { P.end(); console.error(e); } meter.picture(); }
  const more = tweens.length > 0 || drag.on;
  for (const w of ended) w.done();
  if (more || dirty || tweens.length) requestAnimationFrame(frame); else { running = false; meter.end(metered); metered = null; }
}

// ---- the light of the day: three settings, and every moment between them
const LIGHTS = {
  dusk: { amb: [0.8, 0.7, 0.82], a: hex('#2b2650'), b: hex('#6c4668'), c: hex('#c98668'), far: hex('#7d5670'), mid: hex('#4b3c63'), near: hex('#2f2a50'), ground: hex('#3a3158'), sx: -0.6, sy: -0.75, shade: 0.42, lamp: 0.55 },
  night: { amb: [0.42, 0.45, 0.74], a: hex('#10122c'), b: hex('#1f2250'), c: hex('#34376f'), far: hex('#3a3f78'), mid: hex('#292d5e'), near: hex('#1e2149'), ground: hex('#272b5a'), sx: -0.6, sy: -0.75, shade: 0.6, lamp: 1.5 },
  day: { amb: [1.04, 0.97, 0.95], a: hex('#8f87b4'), b: hex('#d9b3ae'), c: hex('#f6cf9f'), far: hex('#b99bb0'), mid: hex('#8c7a9f'), near: hex('#6b6190'), ground: hex('#9a86a0'), sx: 0.6, sy: -0.75, shade: 0.34, lamp: 0 },
};
const L = { from: 'dusk', to: 'dusk', t: 1 }, now = {};
const mix = (a, b, t) => (typeof a === 'number' ? a + (b - a) * t : a.map((v, i) => v + (b[i] - v) * t));
function light() { const a = LIGHTS[L.from], b = LIGHTS[L.to]; for (const k in a) now[k] = mix(a[k], b[k], L.t); }
const lightTo = (name, ms) => { L.from = L.to; L.to = name; L.t = 0; return to(L, { t: 1 }, ms, E.soft); };

// ---- the objects
// The table's size comes from the address (#table-3 to #table-10; five by default), long names with #long-10.
const asked = /^#(table|long)-(\d+)$/.exec(location.hash) || [], K = Math.max(3, Math.min(10, +asked[2] || 5)) - 1;
const NAMES = (asked[1] === 'long' ? ['Christabelle', 'Bartholomew', 'Maximiliana', 'Anne-Sophie', 'Konstantinos', 'Evangeline', 'Montgomery', 'Wilhelmina', 'Bartholomeus'] : ['Ben', 'Cleo', 'Dev', 'Esme', 'Rosa Maria', 'Maximilian', 'Finn', 'Gus', 'Hana']).slice(0, K);
const SIGNS = ['t_key', 't_moth', 't_bell', 't_thorn', 't_broom', 't_kettle', 't_hare', 't_scythe', 't_teapot'];
const ROLE = { seer: 'Seer', robber: 'Robber', werewolf: 'Werewolf', troublemaker: 'Troublemaker', insomniac: 'Insomniac', villager: 'Villager', minion: 'Minion', hunter: 'Hunter', drunk: 'Drunk', mason: 'Mason', tanner: 'Tanner', doppelganger: 'Doppelganger' };
const PLURAL = { werewolf: 'Werewolves', villager: 'Villagers', mason: 'Masons' };
// Your own Seer apart: every other card on the table, the friends' first, the three center cards last.
const REST = { 2: ['werewolf', 'robber', 'werewolf', 'insomniac', 'villager'], 4: ['werewolf', 'robber', 'villager', 'troublemaker', 'werewolf', 'insomniac', 'villager'], 7: ['werewolf', 'robber', 'villager', 'troublemaker', 'minion', 'hunter', 'drunk', 'werewolf', 'insomniac', 'villager'], 9: ['werewolf', 'robber', 'mason', 'troublemaker', 'minion', 'hunter', 'drunk', 'mason', 'tanner', 'werewolf', 'insomniac', 'villager'] };
const POOL = REST[K] || [...REST[9].filter((x) => x !== 'mason').slice(0, K), 'werewolf', 'insomniac', 'villager'];
const CENTER = POOL.slice(K), INPLAY = [...new Set(['seer', ...POOL])].sort((a, b) => Object.keys(ROLE).indexOf(a) - Object.keys(ROLE).indexOf(b));
const count = (x) => POOL.filter((y) => y === x).length + (x === 'seer');
const SPOTS = ['Left', 'Middle', 'Right'];
const node = (o) => ({ x: 0, y: 0, z: 0, s: 1, rx: 0, ry: 0, rz: 0, a: 1, h: 3, ...o });
// ---- where everything goes: said in the phone's own measure (411 wide), then set back into the deep box
const place = (x, y, s, z, c) => { const d = (P.F + z - c.z) / P.F; return { x: c.x + (x - 205.5) * d, y: c.y + (y - view.h / 2) * d, z, s: s * d }; };
let lay;
function layout() {
  const H = view.h, w0 = NAMES.map((n) => T(n, G, 17, 1.6).w + 34);
  // Rows of friends in seat order: as few as hold every name whole.
  let rows, ts = 1;
  const split = (r) => { const out = []; let i = 0; for (let q = 0; q < r; q++) { const n = Math.floor((K - i) / (r - q)); out.push(Array.from({ length: n }, (_, j) => i + j)); i += n; } return out; };
  search: for (ts of [1, 0.86, 0.72]) for (let r = 1; r <= 3; r++) { rows = split(r); if (rows.every((l) => l.length <= 5 && l.reduce((a, i) => a + w0[i] * ts + 5, 0) <= 405)) break search; }
  const R = rows.length, xs = [], row = [];
  rows.forEach((l, q) => { const free = Math.max(3, (411 - l.reduce((a, i) => a + w0[i] * ts, 0)) / (l.length + 1)); let x = free; for (const i of l) { xs[i] = x + (w0[i] * ts) / 2; row[i] = q; x += w0[i] * ts + free; } });
  const fs = [1, 0.8, 0.62][R - 1], each = (f) => NAMES.map((_, i) => f(i, row[i], R - 1 - row[i])), sag = (i) => (R === 1 && K > 2 ? 28 * ((xs[i] - 205.5) / 150) ** 2 : 0);
  // standing at the table
  const c0 = { x: 0, y: 0, z: 0 }, yT = H / 2 + 68, stepT = R > 1 ? Math.min(100, (yT - 96 - 96 * fs) / (R - 1)) : 0;
  const table = each((i, q, b) => ({ tag: place(xs[i], yT + sag(i) - b * stepT, ts, -6 + b, c0), body: place(xs[i], yT + sag(i) - b * stepT + (b ? 20 : 46), fs, 30 + b * 30, c0) }));
  // the houses at night, the three center cards under them, all above the button
  const top = 122, room = H - 100 - 86 - 40 - top, pitch = Math.min(338, room / R), hh = pitch - (R > 1 ? 12 : 38), y0 = top + Math.min(46, (room - pitch * R) * 0.35), foot = (q) => y0 + pitch * (q + 1) - 34;
  const cy = foot(R - 1) + 34 + 38 + 40, nightCam = { x: 0, z: 300, y: 98 - ((cy - H / 2) * 690) / 1000 }, ch = Math.min(84, hh * 0.38);
  const night = each((i, q, b) => { const u = A['house' + (i % 4)], z = 700 + b * 110, f = foot(q); return { house: place(xs[i], f, hh / ((128 * u[4]) / u[3]), z, nightCam), card: place(xs[i], f - ch / 2 - 3, ch / 58.8, z - 50, nightCam), tag: place(xs[i], f + 17, ts, z - 60, nightCam) }; });
  const ground = night[K - 1].house.y;
  // your card, held up to the sky: the friends' names clear of the button
  const low = night[K - 1].tag, cardCam = { x: 0, z: 0, y: low.y - ((H - 122 - H / 2) * (P.F + low.z)) / P.F };
  // the talk: button, letter, roles, friends, from the bottom up
  const per = INPLAY.length > 6 ? 4 : 3, dr = Math.ceil(INPLAY.length / per), slipH = dr > 2 ? 62 : 74, yE = H - 148, yD = yE - 50 - slipH / 2, z = 235, dayY = yD - (dr - 1) * slipH - slipH / 2 - 22;
  const talkCam = { x: 0, z, y: 124 - ((yD - ((dr - 1) * slipH) / 2 - H / 2) * (P.F - z)) / P.F }, stepD = R > 1 ? Math.min(92, (dayY - 100 - 96 * fs) / (R - 1)) : 0;
  const day = each((i, q, b) => ({ tag: place(xs[i], dayY + (R === 1 ? sag(i) * 0.2 : 0) - b * stepD, ts, -6 + b, talkCam), body: place(xs[i], dayY + 26 - b * stepD, fs * (R === 1 ? 1.25 : 1), 30 + b * 30, talkCam) }));
  const slips = INPLAY.map((role, i) => { const q = Math.floor(i / per), n = Math.min(per, INPLAY.length - q * per), dx = per === 4 ? 98 : 104; return place(205.5 + ((i % per) - (n - 1) / 2) * dx, yD - (dr - 1 - q) * slipH, slipH / 58, -4 - q * 3, talkCam); });
  lay = { R, row, ts, fs, table, night, nightCam, cardCam, talkCam, day, slips, ground, cy, foot, hh, letter: place(205.5, yE, 0.9 * 1.3, -40, talkCam), feet: [...new Set(row)].map((q) => { const i = row.indexOf(q); return [night[i].house.y, night[i].house.z]; }), mineRoom: H - 91 - (cy + 44) };
}
const onTable = (i) => { const a = Math.PI * (1 + (i + 0.5) / K); return { x: Math.cos(a) * 148, y: 128 + Math.sin(a) * 46, s: K > 5 ? 0.72 : 0.92 }; };
let friends, houses, cards, mine, lantern, env9, deck, moon, sun, ui, title, crows;
function reset() {
  tweens.length = 0; hurry = 1;
  Object.assign(cam, { x: 0, y: 0, z: 0 });
  Object.assign(L, { from: 'dusk', to: 'dusk', t: 1 });
  layout();
  houses = lay.night.map((n) => node({ ...n.house, win: 0.9, lift: 0 }));
  friends = NAMES.map((name, i) => ({ name, body: node({ ...lay.night[i].house, z: lay.night[i].house.z - 40, s: 1, a: 0 }), tag: node({ ...lay.table[i].tag, a: 0 }), ready: 0 }));
  const pile = (i) => ({ x: 74 + i * 0.3, y: 118 - i * 0.9, z: -2 });
  cards = POOL.map((role, i) => node({ ...pile(i), role, rx: 1.05, rz: 0.12, pick: 0 }));
  mine = node({ ...pile(8), role: 'seer', rx: 1.05, rz: 0.12, pick: 0 });
  lantern = node({ x: -104, y: 172, z: -1, lit: 1, h: 5 });
  env9 = node({ ...lay.letter, a: 0, open: 0 });
  deck = INPLAY.map((role, i) => node({ ...lay.slips[i], rx: 0.18, rz: [-0.03, 0.02, 0.035, 0.03, -0.025, -0.02][i % 6], a: 0, role, n: count(role) }));
  moon = node({ ...place(285, 170, 0.45, 1200, cam) }); sun = node({ ...place(140, view.h * 0.62, 0.4, 1500, lay.talkCam), a: 0 });
  crows = [0, 1, 2].map((i) => node({ x: -260 - i * 70, y: -160 - i * 34, z: 400 + i * 90, a: 0 }));
  title = { a: 0, dy: 0, text: '', next: '' };
  ui = { a: 0, dy: 40, label: '', sub: '', on: true, press: 0, hold: 0, labels: 0 };
  picks.length = 0; seen = false; pressed = null; targets = [];
}
const picks = []; let seen = false, targets = [], pressed = null;
const drag = { on: false, x: 0, y: 0, tx: 0, ty: 0 };

// ---- drawing, back to front
const STARS = Array.from({ length: 26 }, (_, i) => [((i * 197) % 620) - 310, -300 - ((i * 311) % 720), 2.2 + (i % 4) * 0.9]);
const box = (u, w) => [-w / 2, (-w * u[4]) / u[3], w / 2, 0];
function piece(n, u, r, c = WHITE, lit = 1, h = n.h, a = n.a) {
  at(n);
  if (h > 0.2) { const o = cast(n, h); rect(...r, u, SH, a * now.shade, 1, 0, o[0], o[1]); }
  rect(...r, u, c, a, 0, lit);
}
const SH = [0.02, 0.02, 0.07];
function txt(s, f, size, x, y, c, a, lit = 0, scale = 1, align = 0) {
  const w = T(s, f, size, scale), x0 = align === 0 ? x - w.w / 2 : align < 0 ? x - 4 / (view.k * view.dpr * scale) : x - w.w;
  rect(x0, y - size, x0 + w.w, y - size + w.h, w.u, c, a, 0, lit); return w.w;
}
function glow(n, x, y, r, c, a) { at(n); rect(x - r, y - r, x + r, y + r, null, c, a, 2, 0); }
function ridge(k, z, y, c, w = 1150, deep = 1) { const u = A['ridge' + k], n = RN; n.x = 0; n.y = y; n.z = z; at(n); const h = (w * u[4]) / u[3]; const o = cast(n, 5); rect(-w / 2, 0, w / 2, h, u, SH, now.shade * 0.7, 1, 0, o[0], o[1] - 6); rect(-w / 2, 0, w / 2, h, u, c, 1, 0, 0.35); for (let j = 0, q = 190; j < deep; j++) for (let i = -3; i < 3; i++) { const m = i & 1, v = j & 1; rect(i * q, h - 1 + j * q, (i + 1) * q + 0.6, h - 1 + (j + 1) * q + 0.6, A.paper, [c[0] * 1.02, c[1] * 1.02, c[2] * 1.02], 1, 0, 0.35, 0, 0, [m ? 0.99 : 0.01, v ? 0.99 : 0.01, m ? 0.01 : 0.99, v ? 0.01 : 0.99]); } }
const LONGR = (r) => ROLE[r].length > 10;
const CROP = { minion: [0.06, 0.42, 0.94, 0.83], werewolf: [0.1, 0.38, 0.94, 0.77], troublemaker: [0.06, 0.18, 0.94, 0.59], villager: [0.06, 0.1, 0.94, 0.51] };
const RN = node({}), PORTRAIT = [0.02, 0.06, 0.98, 0.735];
function card(n, close) {
  at(n);
  const up = Math.cos(n.ry) < 0, w = 22, h = 29.4, d = up ? -1 : 1, lit = close ? 0 : 1;
  const lift = 2 + n.pick * 5, o = cast(n, close ? 1.2 : lift);
  rect(-w, -h, w, h, A.back, SH, n.a * now.shade * (close ? 0.7 : 1.25), 1, 0, o[0], o[1]);
  if (!up) { rect(-w, -h, w, h, A.back, WHITE, n.a, 0, lit); if (n.pick > 0) rect(-w * 1.9, -h * 1.7, w * 1.9, h * 1.7, null, GLOW, n.pick * 0.35, 2, 0); return; }
  const wolf = n.role === 'werewolf' || n.role === 'minion', ink = wolf ? BONE : INK, K = 5.8;
  const R = (x0, y0, x1, y1, u, c, uv) => rect(d * x0, y0, d * x1, y1, u, c, n.a, 0, lit, 0, 0, uv);
  R(-w, -h, w, h, A.face, wolf ? BLOOD : BONE);
  const mineT = n.role === 'seer', nameY = mineT ? 17 : 25.2;
  R(-19.8, -27.2, 19.8, mineT ? 9.4 : 17, A[n.role], WHITE, mineT ? PORTRAIT : n.role === 'werewolf' ? [0.02, 0.19, 0.98, 0.99] : [0.02, 0.03, 0.98, 0.83]);
  const word1 = (s, f, size, y) => { const t = T(s, f, size, K); rect(d * (-t.w / 2), y - size, d * (t.w / 2), y - size + t.h, t.u, ink, n.a, 0, 0); };
  word1(ROLE[n.role], G, LONGR(n.role) ? 5.4 : 6.4, nameY);
  if (n.role === 'seer') { word1("See 1 player's card", M, 2.75, 21.9); word1('or 2 center cards.', M, 2.75, 25.6); }
}
function tag(n, name, sign, done) {
  at(n);
  const t = T(name, G, 17, 1.6), w = t.w + 34, o = cast(n, 2.4 - done * 1.4), c = BONE, x0 = -w / 2;
  nine(x0, -14, x0 + w, 14, A.tag, 6, SH, n.a * 0.6, 1, 0, o[0], o[1]); nine(x0, -14, x0 + w, 14, A.tag, 6, c, n.a, 0, 0.3);
  rect(x0 + 4, -11, x0 + 26, 11, A[sign], WHITE, n.a, 0, 0.2);
  rect(x0 + 28, 5.5 - 17, x0 + 28 + t.w, 5.5 - 17 + t.h, t.u, INK, n.a, 0, 0);
  if (done > 0) { const k = 11 * (1.5 - done * 0.5), X = x0 + w + 2, Y = -13; rect(X - k, Y - k, X + k, Y + k, A.moon, SH, n.a * done * 0.6, 1, 0, 2, 3); rect(X - k, Y - k, X + k, Y + k, A.moon, BLOOD, n.a * done, 0, 0.3); txt('✓', S, 13, X, Y + 5, BONE, n.a * done, 0, 1.6); }
}
function draw() {
  light();
  const W = view.w, H = view.h;
  env.amb = now.amb; env.skyA = now.a; env.skyB = now.b; env.skyC = now.c; env.sun[0] = now.sx; env.sun[1] = now.sy; env.sun[2] = 1.1;
  const li = now.lamp * lantern.lit; env.lampC[0] = 1.25 * li; env.lampC[1] = 0.78 * li; env.lampC[2] = 0.36 * li;
  env.lamp[0] = lantern.x; env.lamp[1] = lantern.y - 24 * lantern.s; env.lamp[2] = lantern.z - 40; env.lamp[3] = lantern.r || 150;
  P.begin();
  // the sky, one sheet, seen lower or higher as the camera climbs
  const N0 = RN; Object.assign(N0, { x: 0, y: 0, z: 0, ui: 1 }); at(N0);
  const GY = lay.ground;
  { const e0 = 0.62 + (-cam.y / 900) * 0.6, e1 = e0 - 0.62; rectSky(W, H, e0, e1); }
  N0.ui = 0;
  const night = L.to === 'night' ? L.t : L.from === 'night' ? 1 - L.t : 0;
  for (const s of STARS) { RN.x = s[0] * 1.5; RN.y = s[1]; RN.z = 1200; RN.rz = 0.78; at(RN); rect(-s[2], -s[2], s[2], s[2], A.tag, BONE, night * 0.8, 0, 0, 0, 0, [0.4, 0.4, 0.5, 0.6]); } RN.rz = 0;
  if (sun.a > 0) { glow(sun, 0, 0, 420, [1, 0.72, 0.4], 0.5 * sun.a); piece(sun, A.sun, [-105, -105, 105, 105], WHITE, 0, 6); }
  glow(moon, 0, 0, 330, [0.6, 0.65, 1], 0.32 * night); piece(moon, A.moon, [-105, -105, 105, 105], mix([1, 0.9, 0.86], WHITE, night), 0, 10, (L.to === 'day' ? 1 - L.t : 1) * (0.25 + 0.75 * night));
  [[0, -640, 1100, 330, -150], [1, -505, 1000, 300, 205], [0, -330, 1050, 260, -240]].forEach(([k, y, z, w, x], i) => { const u = A['cloud' + k]; RN.x = x + (i % 2 ? 1 : -1) * (cam.y + 300) * 0.09; RN.y = y; RN.z = z; RN.a = 1; RN.h = 9; piece(RN, u, box(u, w), mix(now.b, now.c, 0.55), 0); });
  ridge(0, 1500, GY - 20 - (lay.R - 1) * 170, now.far, 1500);
  ridge(1, 1050, GY - (lay.R - 1) * 130, now.mid, 1300);
  for (const [k, x, z, w] of [[0, -300, 960, 210], [1, 330, 980, 170], [0, 8, 1000, 190], [1, -134, 900, 120]]) { const u = A['tree' + k]; RN.x = x; RN.y = GY + 34; RN.z = z; RN.h = 5; piece(RN, u, box(u, w), mix(now.mid, WHITE, 0.45), 1); }
  // the houses
  lay.feet.forEach(([y, z], q) => { ridge(q % 2 ? 0 : 2, z + 50, y - 10, mix(now.near, now.mid, (lay.feet.length - 1 - q) * 0.4), 1200);
  houses.forEach((h, i) => {
    if (lay.row[i] !== q) return;
    const j = i % 4, u = A['house' + j], w = 128, r = box(u, w), hh = -r[1]; h.h = 7; piece(h, u, r);
    const g = WINS['win' + j], x = -w / 2 + g[0] * w, y = -hh + g[1] * hh, ww = g[2] * w * 0.5, wh = g[3] * hh * 0.5, l = Math.max(h.win * (0.35 + 0.65 * Math.min(1, now.lamp)), h.lift);
    rect(x - ww, y - wh, x + ww, y + wh, A['win' + j], WHITE, l, 0, 0); glow(h, x, y, 60, GLOW, 0.42 * l * Math.min(1, now.lamp + 0.1));
  });
  if (q === lay.R - 1) for (const [k, x, y, z, w] of [['fence', -205, 60, 540, 130], ['fence', 215, 60, 530, 120], ['grass', -92, 62, 500, 50], ['grass', 120, 66, 480, 58]]) { const u = A[k]; RN.x = x; RN.y = GY + y; RN.z = z; RN.h = 4; piece(RN, u, box(u, w), mix(now.near, WHITE, 0.6), 1); }
  const far = (n) => n.z > 200, at = (f) => lay.row[friends.indexOf(f)] === q;
  friends.forEach((f, i) => { if (at(f) && far(f.body)) figure(f, i); });
  cards.forEach((c, i) => { if (i < K && lay.row[i] === q && far(c)) card(c); });
  });
  ridge(1, 560, GY + 34, now.ground, 1000, 5);
  const far = (n) => n.z > 200;
  friends.forEach((f, i) => { if (far(f.tag)) tag(f.tag, f.name, SIGNS[i], 0); });
  for (let q = 0; q < lay.R; q++) { ORDER.forEach((i) => { if (i < K && lay.row[i] === q && !far(friends[i].body)) figure(friends[i], i); }); if (q < lay.R - 1) friends.forEach((f, i) => { if (lay.row[i] === q && !far(f.tag)) tag(f.tag, f.name, SIGNS[i], f.ready); }); }
  // the table: the board of the whole game
  { const u = A.table, w = 390; RN.x = 0; RN.y = 330; RN.z = 0; at(RN); const r = box(u, w); RN.h = 9; const o = cast(RN, 8); rect(...r, u, SH, now.shade, 1, 0, o[0], o[1] + 5); rect(...r, u, [1.18, 1.1, 1.08], 1, 0, 1); }
  deck.forEach((d) => { if (d.a > 0) slip(d); });
  cards.forEach((c) => { if (!far(c) && c.z > -300) card(c); });
  if (mine.z > -120) card(mine);
  friends.forEach((f, i) => { if (lay.row[i] === lay.R - 1 && !far(f.tag)) tag(f.tag, f.name, SIGNS[i], f.ready); });
  if (env9.a > 0) letter();
  lamp();
  crows.forEach((c, i) => { if (c.a > 0) piece(c, A['crow' + [1, 5, 2][i]], [-26, -22, 26, 22], WHITE, 0, 0); });
  cards.forEach((c) => { if (c.z <= -300) card(c, 1); });
  if (mine.z <= -120) card(mine, 1);
  hud(W, H);
  P.end();
}
function rectSky(W, H, e0, e1) { // e: height in the sky, 0 at the ground
  P.rect(0, 0, W, H, null, [1, 1, 1], 1, 3, 0); P.sky(e0, e1, -cam.y * 0.3);
}
const ORDER = [1, 2, 0, 3, 5, 6, 4, 7, 8];
function figure(f, i) {
  const u = A['man' + (i % 5)], w = 106 * (u[3] / 300), b = f.body; b.h = 6; const r = box(u, w);
  piece(b, u, i > 4 ? [r[2], r[1], r[0], r[3]] : r, WHITE, 1);
}
function lamp() {
  const u = A.lantern; at(lantern);
  const w = 34, r = box(u, w), l = Math.min(1, now.lamp) * lantern.lit;
  glow(lantern, 0, -22, 95, GLOW, 0.5 * l); const o = cast(RN, 3);
  at(lantern); rect(...r, u, SH, 0.5, 1, 0, 2, 2); rect(...r, u, WHITE, 1, 0, 0.35); glow(lantern, 0, -20, 24, [1, 0.8, 0.4], 0.75 * l);
}
const slipName = (d) => (d.n > 1 ? `${d.n} ${PLURAL[d.role]}` : ROLE[d.role]);
function slip(d) {
  at(d);
  const w = 33, wolf = d.role === 'werewolf' || d.role === 'minion', o = cast(d, 3), c = wolf ? BLOOD : BONE;
  if (d.n > 1) { d.rz += 0.07; at(d); rect(-w, -28, w, 27, A.face, SH, d.a * 0.5, 1, 0, o[0], o[1]); rect(-w, -28, w, 27, A.face, c, d.a, 0, 0.5); d.rz -= 0.07; at(d); }
  rect(-w, -28, w, 27, A.face, SH, d.a * 0.55, 1, 0, o[0], o[1]); rect(-w, -28, w, 27, A.face, c, d.a, 0, 0.4);
  rect(-30, -25, 30, 12, A[d.role], WHITE, d.a, 0, 0.3, 0, 0, CROP[d.role] || [0.06, 0.14, 0.94, 0.55]);
  const name = slipName(d);
  txt(name, S, name.length > 11 ? 9.6 : 10.4, 0, 22.4, wolf ? BONE : INK, d.a, 0, 1.5);
}
function letter() {
  const n = env9, u = A.envelope; at(n); const o = cast(n, 4), r = [-62, -41, 62, 41];
  if (n.open < 1) { rect(...r, u, SH, n.a * 0.6, 1, 0, o[0], o[1]); rect(...r, u, WHITE, n.a, 0, 0.3); txt('My night', G, 14, 0, 32, INK, n.a, 0, 1.5); }
  if (n.open > 0) {
    const e = n.open, y = -34 * e; rect(-92, -66 + y, 92, 46 + y, A.note, SH, e * 0.6, 1, 0, o[0], o[1]); rect(-92, -66 + y, 92, 46 + y, A.note, BONE, e, 0, 0.1);
    txt(saw.length > 1 ? 'Center cards' : story[0], G, 15, 0, y - 42, INK, e, 0, 1.5);
    saw.forEach((role, i) => slip(node({ x: n.x + (i - (saw.length - 1) / 2) * 76 * n.s, y: n.y + (y + 4) * n.s, z: n.z, s: n.s, rz: i ? 0.03 : -0.03, a: e, role, n: 1 })));
  }
}
let story = [''], saw = [];
const flat = node({ ui: 1, h: 3 });
function hud(W, H) {
  flat.x = W / 2; flat.s = 1;
  if (title.a > 0) { flat.y = 56 + title.dy; at(flat); const w = T(title.text, G, 27, 1).w / 2 + 22; nine(-w, -27, w, 27, A.slip, 12, SH, title.a * 0.55, 1, 0, 4, 5); nine(-w, -27, w, 27, A.slip, 12, BONE, title.a, 0, 0); txt(title.text, G, 27, 0, 9, INK, title.a); }
  if (ui.labels > 0) {
    const label = (s) => { const w = T(s, M, 15, 1).w / 2 + 12; nine(-w, -14, w, 14, A.tag, 6, SH, ui.labels * 0.5, 1, 0, 2, 3); nine(-w, -14, w, 14, A.tag, 6, NAVY, ui.labels, 0, 0); txt(s, M, 15, 0, 5, BONE, ui.labels); };
    flat.y = 105; at(flat); label('1 player');
    flat.y = lay.cy - 62; at(flat); label('or 2 center cards');
  }
  if (ui.hold > 0) { const p = P.project(mine.x, mine.y, mine.z), n = held || mine, q = P.project(n.x, n.y, n.z); flat.x = q[0]; flat.y = q[1] + 118; at(flat); nine(-42, -20, 42, 20, A.slip, 9, SH, ui.hold * 0.6, 1, 0, 2, 3); nine(-42, -20, 42, 20, A.slip, 9, BONE, ui.hold, 0, 0); txt('Hold', G, 19, 0, 6.5, INK, ui.hold); flat.x = W / 2; }
  if (ui.a > 0) {
    const w = 152, p = ui.press; flat.y = H - 62 + ui.dy + p * 3; at(flat);
    const c = ui.on ? AMBER : NAVY, k = ui.on ? INK : BONE, e = 5 - p * 4;
    nine(-w, -29, w, 29, A.slip, 13, ui.on ? hex('#4a120f') : SH, ui.a * 0.95, 1, 0, e, e); nine(-w, -29, w, 29, A.slip, 13, c, ui.a, 0, 0);
    txt(ui.label, G, 20, 0, ui.sub ? 1 : 7, k, ui.a); if (ui.sub) txt(ui.sub, S, 13, 0, 19, k, ui.a);
  }
}

// ---- touch
const show = (label, on = true, sub = '') => { ui.label = ui.word = label; ui.on = on; ui.sub = sub; wake(); speakButtons(); to(ui, { a: 1, dy: 0 }, 260); };
const quiet = (label) => { ui.word = label; ui.on = false; speakButtons(); if (ui.a > 0) hide(); };
const hide = () => to(ui, { a: 0, dy: 40 }, 180);
const head = async (s) => { if (title.a > 0) await to(title, { a: 0, dy: -8 }, 160); title.text = s; title.dy = 8; $('say').textContent = s; to(title, { a: 1, dy: 0 }, 300); };
let held = null, tapped = null, holdTimer = 0, flipped = null;
const button = () => ({ id: 'main', say: () => ui.word + (ui.sub ? ', ' + ui.sub : ''), hit: (x, y) => Math.abs(x - view.w / 2) < 165 && Math.abs(y - (view.h - 62)) < 40, box: () => [view.w / 2 - 152, view.h - 91, 304, 58] });
const around = (n, w, h, oy = 0) => () => { const p = P.project(n.x, n.y, n.z), s = p[2] * n.s; const W = Math.max(48, w * s), H = Math.max(48, h * s); return [p[0] - W / 2, p[1] + oy * s - H / 2, W, H]; };
const inBox = (b) => (x, y) => { const r = b(); return x >= r[0] && x <= r[0] + r[2] && y >= r[1] && y <= r[1] + r[3]; };
const thing = (id, say, b, o) => ({ id, say: () => say, box: b, hit: inBox(b), ...o });
let resolve = null;
// Waits for one of the things on the scene to be used; each says itself to a screen reader too.
const choose = (list) => { targets = list; speakButtons(); return new Promise((r) => { resolve = r; }); };
const use = (t) => { if (flipped) { clearTimeout(holdTimer); to(flipped, { ry: 0, s: 1 }, 160, E.io); flipped = null; } const r = resolve; resolve = null; if (r) r(t); };
const canvas = $('c');
const pos = (e) => { const r = canvas.getBoundingClientRect(); return [(e.clientX - r.left) / view.k, (e.clientY - r.top) / view.k]; };
canvas.addEventListener('pointerdown', (e) => {
  const [x, y] = pos(e); try { canvas.setPointerCapture(e.pointerId); } catch {}
  const t = targets.find((t) => t.hit(x, y));
  if (!t) { if (moving) { hurry = 7; } if (night && !moving) start(x, y); return; }
  pressed = t;
  if (t.id === 'main') to(ui, { press: 1 }, 1);
  if (t.hold) t.hold(true);
  if (t.pick) start(x, y);
});
canvas.addEventListener('pointermove', (e) => { if (drag.on) { [drag.tx, drag.ty] = pos(e); wake(); } });
const up = (e) => {
  const [x, y] = pos(e), t = pressed; pressed = null;
  if (drag.on) { drag.on = false; const n = targets.filter((t) => t.pick).find((t) => t.hit(x, y)); if (n) n.pick(); else home(); }
  if (!t) return;
  if (t.id === 'main') { to(ui, { press: 0 }, 140); if (e.type === 'pointerup' && t.hit(x, y)) { if (ui.on) use(t); else if (t.locked) t.locked(); } }
  if (t.hold) t.hold(false);
};
canvas.addEventListener('pointerup', up); canvas.addEventListener('pointercancel', up);
canvas.addEventListener('contextmenu', (e) => e.preventDefault());

// Every touchable thing is also a real button for a screen reader and a keyboard.
function speakButtons() {
  const host = $('spoken'), old = host.contains(document.activeElement) ? document.activeElement.dataset.id : null; host.textContent = '';
  for (const t of targets) {
    const b = document.createElement('button'), r = t.box(); b.dataset.id = t.id; b.textContent = t.say(); if (t.id === 'main') b.setAttribute('aria-disabled', String(!ui.on));
    b.style.cssText = `left:${r[0] * view.k}px;top:${r[1] * view.k}px;width:${r[2] * view.k}px;height:${r[3] * view.k}px`;
    b.onclick = () => { if (t.id === 'main') { if (ui.on) use(t); } else if (t.hold) { t.open = !t.open; t.hold(t.open, true); } else if (t.pick) t.pick(); };
    host.append(b); if (old === t.id) b.focus();
  }
}

// ---- the lantern follows the finger: the light with it, on the next frame
let night = false;
function start(x, y) { if (!night) return; { const s0 = 1000 / (1000 + lantern.z - cam.z), s1 = 1000 / (1400 - cam.z); lantern.x = cam.x + (lantern.x - cam.x) * s0 / s1; lantern.y = cam.y + (lantern.y - cam.y) * s0 / s1; lantern.s *= s0 / s1; lantern.z = 400; } drag.on = true; drag.tx = x; drag.ty = y; wake(); for (const t of tweens) if (t.o === lantern) t.p = {}; }
function follow() {
  if (!drag.on) return false;
  const z = lantern.z, s = P.F / (P.F + z - cam.z), x = cam.x + (drag.tx - view.w / 2) / s, y = cam.y + (drag.ty - 34 - view.h / 2) / s + 24 * lantern.s;
  const k = still.matches ? 1 : 0.55; lantern.x += (x - lantern.x) * k; lantern.y += (y - lantern.y) * k; return true;
}
const rest = () => place(383, lay.cy + 36, 1.35, 6, lay.nightCam);
const home = () => { if (!picks.length) to(lantern, rest(), 300); };

// ---- the hand: a card comes so near the camera that it fills the phone
const near = (px, py, w) => { const s = w / 44, z = P.F / s - P.F + cam.z; return (o = {}) => ({ x: cam.x + (px - view.w / 2) / s, y: cam.y + (py - view.h / 2) / s, z, s: 1, rx: 0, rz: 0, ...o }); };
const handW = () => Math.min(262, (view.h - 330) * 0.75);
function holder(n, after) {
  held = n;
  return thing('card', 'Your card, hidden. Activate to show.', around(n, 44, 59), {
    hold(on, now) {
      clearTimeout(holdTimer);
      flipped = on ? n : null;
      if (on) { ui.hold > 0 && to(ui, { hold: 0 }, 120); to(n, { s: 0.965 }, 60); holdTimer = setTimeout(() => { to(n, { ry: Math.PI, s: 1 }, 260, E.io).then(() => { if (n.ry > 3) { if (now) $('say').textContent = ROLE[n.role]; after(); } }); }, now ? 0 : 120); }
      else { to(n, { ry: 0, s: 1 }, 220, E.io); }
    },
  });
}

// ---- one night
let moving = false, rested = null;
const travel = async (p) => { moving = true; targets = []; speakButtons(); await p; moving = false; hurry = 1; };
async function play() {
  reset(); meter.reset(); wake();
  // the table
  phase('table');
  head('Midnight Village');
  const come = (f, i, ms, d) => Promise.all([to(f.body, { a: 1 }, 160, E.lin, d), to(f.body, lay.table[i].body, ms, E.io, d), to(f.tag, { a: 1 }, 220, E.out, d + ms - 160)]);
  Object.assign(friends[0].body, lay.table[0].body, { a: 1 }); friends[0].tag.a = 1;
  await travel(Promise.all(friends.slice(1).map((f, i) => come(f, i + 1, 900, 580 + i * (990 / (K - 1))))));
  show('Start the game');
  rested ??= meter.rest();
  await choose([button()]);

  // everyone gets a card, and night falls
  phase('deal'); hide(); to(title, { a: 0, dy: -8 }, 200);
  const give = [];
  const order = [...NAMES.map((_, i) => i), 'me', K, K + 1, K + 2];
  order.forEach((k, j) => {
    const c = k === 'me' ? mine : cards[k], spot = k === 'me' ? { x: 0, y: 186 } : k < K ? onTable(k) : { x: (k - K - 1) * 46, y: 142, s: 0.92 };
    give.push(to(c, { ...spot, z: -2, rz: k === 'me' || k >= K ? 0 : (k - (K - 1) / 2) * (0.36 / K), rx: 0.8 }, 330, E.out, j * (600 / (K + 4))));
  });
  await travel((async () => {
    await Promise.all(give);
    lightTo('night', 1500);
    friends.forEach((f, i) => goHome(f, i, i * (270 / K)));
    to(lantern, { y: Math.max(100, lay.cardCam.y + view.h / 2 + 90) }, 1100, E.io, 150); to(moon, place(330, 120, 0.45, 1200, lay.cardCam), 1500, E.io, 150);
    // the camera climbs to the moon, your card in your hand
    to(cam, lay.cardCam, 1500, E.io, 150);
    const w = handW(), c0 = { ...cam }; Object.assign(cam, lay.cardCam); const h = near(view.w / 2, 122 + w * 0.67, w)(); Object.assign(cam, c0);
    await to(mine, h, 1500, E.io, 150);
  })());

  // your card
  phase('hold');
  head('Your card'); seen = false; quiet('Look first'); to(ui, { hold: 1 }, 250);
  const main = button(); main.locked = () => { to(ui, { hold: 1 }, 150); };
  await choose([main, holder(mine, () => { if (!seen) { seen = true; show('Ready'); } })]);

  // down to the houses
  phase('card-night'); hide(); to(title, { a: 0, dy: -8 }, 160);
  await travel(Promise.all([
    to(cam, lay.nightCam, 950, E.io), to(moon, place(322, 132, 0.5, 1200, lay.nightCam), 950, E.io), to(mine, { ...place(205.5, lay.cy + 44 + Math.max(lay.mineRoom, 60) / 2, 1.1, -30, lay.nightCam), ry: 0, rx: 0.8 }, 800, E.io), to(mine, { a: lay.mineRoom > 78 ? 1 : 0 }, 200, E.lin, 600),
    to(lantern, { ...rest(), r: 230 }, 900, E.io),
    ...cards.slice(K).map((c, i) => to(c, { x: (i - 1) * 74, y: 98, z: -10, rx: 0.42, s: 1.12 }, 900, E.io)),
  ]));
  head('Look at cards'); to(ui, { labels: 1 }, 250); quiet('Choose a card');

  // one choice, with a finger
  phase('night-pick'); night = true;
  const pickCard = (i) => () => {
    const house = i < K, was = picks.indexOf(i);
    if (was >= 0) { if (tapped !== i) { settle(); return; } picks.splice(was, 1); } else if (house) picks.splice(0, 9, i); else picks.splice(0, 9, ...[...picks.filter((p) => p >= K), i].slice(-2));
    tapped = i; settle();
    const say = picks.map((p) => (p < K ? NAMES[p] : SPOTS[p - K])).sort((a, b) => SPOTS.indexOf(a) - SPOTS.indexOf(b));
    if (!picks.length) quiet('Choose a card'); else if (picks[0] >= K && picks.length < 2) show('Choose 1 more', false); else show('See ' + say.join(' and '));
  };
  const settle = () => {
    cards.forEach((c, j) => { const on = picks.includes(j); to(c, { pick: on ? 1 : 0, s: (j < K ? lay.night[j].card.s : 1.12) * (on ? 1.13 : 1) }, 220, E.back); });
    houses.forEach((h, j) => to(h, { lift: picks.includes(j) ? 1 : 0 }, 220));
    const p = picks[picks.length - 1]; if (p === undefined) return void home();
    const c = cards[p]; const q = P.project(c.x, c.y, c.z), h = lay.night[p]?.card.s * q[2]; to(lantern, p < K ? place(q[0] + 20 * h, q[1] + 27 * h, Math.min(1.1, 0.75 * h), 400, lay.nightCam) : rest(), 260);
  };
  const cell = (i) => () => { const p = P.project(houses[i].x, houses[i].y, houses[i].z), w = Math.max(60, friends[i].tag.s * P.project(0, 0, friends[i].tag.z)[2] * (T(NAMES[i], G, 17, 1.6).w + 38)), h = lay.hh * (lay.R > 1 ? 0.8 : 1); return [p[0] - w / 2, p[1] - h, w, h + 32]; };
  const spots = cards.map((c, i) => thing('p' + i, i < K ? NAMES[i] : SPOTS[i - K], i < K ? cell(i) : around(c, 58, 74), { pick: pickCard(i) }));
  await choose([button(), ...spots]);
  night = false;
  const looks = [...picks].sort((a, b) => a - b); hide(); to(ui, { labels: 0 }, 160); to(title, { a: 0 }, 160);
  const back = looks.map((i) => ({ ...cards[i] })), two = looks.length > 1, w = two ? 176 : handW();
  await travel(Promise.all(looks.map((i, j) => to(cards[i], near(two ? view.w / 2 + (j - 0.5) * 190 : view.w / 2, 130 + handW() * 0.67, w)({ pick: 0 }), 520, E.io, j * 70))));
  const words = looks.map((i) => (i < K ? NAMES[i] + "'s card" : SPOTS[i - K]));
  head(words.join(' and ')); const sawAll = new Set(); quiet('Look first');
  const done = button(); done.locked = () => {};
  await choose([done, ...looks.map((i) => { const h = holder(cards[i], () => { sawAll.add(i); if (sawAll.size === looks.length) show('Ready'); }); h.id = 'look' + i; h.say = () => words[looks.indexOf(i)] + ', hidden. Activate to show.'; return h; })]);
  saw = looks.map((i) => cards[i].role);
  story = two ? ['You saw 2 center cards.', looks.map((i) => ROLE[cards[i].role]).join(', ')] : [`${NAMES[looks[0]]}'s card`, `was the ${ROLE[cards[looks[0]].role]}.`];

  // dawn: the light comes, the friends come back, the camera steps away
  phase('night-talk'); hide(); to(title, { a: 0 }, 160);
  looks.forEach((i, j) => { const { x, y, z, s, rx, rz } = back[j]; to(cards[i], { x, y, z, s, rx, rz, ry: 0, pick: 0 }, 420, E.io); });
  houses.forEach((h) => to(h, { lift: 0, win: 0.25 }, 700));
  lightTo('day', 2200); sun.a = 1;
  to(sun, place(140, 150, 0.42, 1500, lay.talkCam), 2200, E.out); to(moon, { y: moon.y - 500 }, 1600, E.io);
  crows.forEach((c, i) => { c.a = 1; to(c, { x: 420 + i * 50, y: -330 - i * 40 }, 2100, E.soft, i * 110).then(() => { c.a = 0; }); });
  to(lantern, { ...place(376, lay.R > 1 || INPLAY.length > 6 ? view.h - 112 : view.h - 196, 1.2, -12, lay.talkCam), lit: 0 }, 1100, E.io, 200);
  friends.forEach((f, i) => { const d = i * (360 / K), p = onTable(i); to(cards[i], { x: p.x, y: p.y, s: p.s, z: -2, rx: 0.8 }, 1100, E.io, 420 + d); to(cards[i], { a: 0 }, 160, E.lin, 1400 + d); to(f.body, { a: 1 }, 200, E.lin, 600 + d); to(f.body, lay.day[i].body, 1200, E.io, 600 + d); to(f.tag, lay.day[i].tag, 1200, E.io, 600 + d); });
  cards.slice(K).forEach((c) => { to(c, { y: 60 }, 500, E.io, 900); to(c, { a: 0 }, 160, E.lin, 1260); });
  to(mine, { a: 0 }, 300, E.lin, 500);
  await travel(to(cam, lay.talkCam, 2200, E.io));
  head('The village wakes');

  // the talk, on the same table
  phase('talk');
  deck.forEach((d, i) => { const y = d.y; d.y = y - 70; to(d, { y, a: 1 }, 380, E.out, i * (300 / INPLAY.length)); });
  env9.y = lay.letter.y + 36; to(env9, { a: 1, y: lay.letter.y }, 380, E.out, 300);
  let ready = 0, me = false; const sub = () => `${ready} of ${K + 1} ready`;
  show('Ready to vote', true, sub());
  const all = new Promise((r) => { const go = async () => { for (const i of [2, 0, 3, 1, 5, 8, 4, 7, 6].filter((i) => i < K)) { await wait((me ? 1500 : 9000) / K); ready++; to(friends[i], { ready: 1 }, 240); show(me ? 'Ready ✓' : 'Ready to vote', !me, sub()); } r(); }; go(); });
  const letterT = thing('night', 'My night, sealed. Activate to read.', around(env9, 130, 86), { hold(on, now) { to(env9, { open: on ? 1 : 0 }, 200); if (on && now) $('say').textContent = story.join(' '); } });
  await choose([button(), letterT]);
  me = true; ready++; show('Ready ✓', false, sub()); targets = [letterT]; speakButtons();
  await all; await wait(500); targets = []; speakButtons();
  hide(); to(title, { a: 0 }, 200); deck.forEach((d, i) => to(d, { a: 0, y: d.y - 40 }, 260, E.io, i * 25)); to(env9, { a: 0 }, 200);
  await travel(to(cam, { x: 0, y: -120, z: -300 }, 1100, E.io));
  await rested; finish();
}
function goHome(f, i, d) {
  const b = f.body, c = cards[i], h = houses[i], n = lay.night[i];
  to(b, { x: h.x, y: h.y + 14, z: h.z - 40, s: h.s * 0.9 }, 1000, E.io, d); to(b, { a: 0 }, 180, E.lin, d + 900);
  to(f.tag, n.tag, 1050, E.io, d); to(c, { ...n.card, rx: 0, rz: 0 }, 1050, E.io, d); to(h, { win: 0.55 }, 500, E.lin, d + 900);
}
function finish() {
  $('line').textContent = meter.line(); $('end').hidden = false; $('raw').hidden = true; $('copy').textContent = 'Copy details'; $('copy').focus({ preventScroll: true });
}
const details = () => ['One village trial', meter.text(), `page ${innerWidth}x${innerHeight} at ${devicePixelRatio}, canvas ${canvas.width}x${canvas.height}`, `drawn by: WebGL2, one thread, ${P.chip()}`, `reduced motion: ${still.matches ? 'on' : 'off'}`, navigator.userAgent].join('\n');
$('copy').onclick = async () => { try { await navigator.clipboard.writeText(details()); $('copy').textContent = 'Copied'; } catch { $('raw').hidden = false; $('raw').value = details(); $('raw').select(); } };
$('again').onclick = () => { $('end').hidden = true; play(); };

// ---- opening: everything is decoded, drawn once and on the graphics chip before the first picture
function allWords() {
  for (const s of ['Midnight Village', 'Your card', 'Look at cards', 'The village wakes', ...NAMES.map((n) => n + "'s card"), 'Left and Middle', 'Left and Right', 'Middle and Right']) T(s, G, 27, 1);
  for (const s of ['Start the game', 'Look first', 'Ready', 'Choose a card', 'Choose 1 more', 'Ready to vote', 'Ready ✓', ...[...NAMES, 'Left and Middle', 'Left and Right', 'Middle and Right'].map((n) => 'See ' + n)]) T(s, G, 20, 1);
  for (let i = 0; i < K + 2; i++) T(`${i} of ${K + 1} ready`, S, 13, 1);
  NAMES.forEach((n) => T(n, G, 17, 1.6)); T('✓', S, 13, 1.6); T('1 player', M, 15, 1); T('or 2 center cards', M, 15, 1); T('Hold', G, 19, 1);
  for (const r in ROLE) { T(ROLE[r], G, LONGR(r) ? 5.4 : 6.4, 5.8); }
  T("See 1 player's card", M, 2.75, 5.8); T('or 2 center cards.', M, 2.75, 5.8); T('My night', G, 14, 1.5);
  T('Center cards', G, 15, 1.5); for (const r in ROLE) T(ROLE[r], S, ROLE[r].length > 11 ? 9.6 : 10.4, 1.5); NAMES.forEach((n) => T(n + "'s card", G, 15, 1.5));
  for (const d of deck) { const n = slipName(d); T(n, S, n.length > 11 ? 9.6 : 10.4, 1.5); }
}

let sized = 0;
addEventListener('resize', () => { clearTimeout(sized); sized = setTimeout(() => { P.size(); allWords(); layout(); wake(); speakButtons(); }, 60); });
document.addEventListener('visibilitychange', () => { last = 0; if (!document.hidden) wake(); });
(async () => {
  try {
    await Promise.all([...[['Gloock', '400'], ['Figtree', '600'], ['Figtree', '500']].map(([f, w]) => document.fonts.load(`${w} 20px ${f}`)), P.open(canvas, ['a/props.webp', 'a/cards.webp'], wake)]);
    reset(); allWords(); for (let i = 0; i < 3; i++) { draw(); await new Promise(requestAnimationFrame); } $('wait').remove(); play();
  } catch (e) { $('waitsay').textContent = 'This browser cannot draw the village.'; console.error(e); }
})();
globalThis.trial = { get ui() { return ui; }, get targets() { return targets.map((t) => ({ id: t.id, box: t.box() })); }, view, cam, meter, get moving() { return moving; }, get running() { return running; }, details, L };
}
