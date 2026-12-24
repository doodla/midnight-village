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
  if (dirty || tweens.length || ended.length) { dirty = false; draw(); meter.picture(); }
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
const NAMES = ['Ben', 'Cleo', 'Dev', 'Esme'], SIGNS = ['t_key', 't_moth', 't_bell', 't_thorn'];
const ROLE = { seer: 'Seer', robber: 'Robber', werewolf: 'Werewolf', troublemaker: 'Troublemaker', insomniac: 'Insomniac', villager: 'Villager' };
const HELD = ['werewolf', 'robber', 'villager', 'troublemaker'], CENTER = ['werewolf', 'insomniac', 'villager'];
const SPOTS = ['Left', 'Middle', 'Right'];
const SEAT = [[-150, 96], [-52, 66], [52, 66], [150, 96]], HX = [-201, -67, 67, 201];
const node = (o) => ({ x: 0, y: 0, z: 0, s: 1, rx: 0, ry: 0, rz: 0, a: 1, h: 3, ...o });
let friends, houses, cards, mine, lantern, env9, deck, moon, sun, ui, title, crows;
function reset() {
  tweens.length = 0; hurry = 1;
  Object.assign(cam, { x: 0, y: 0, z: 0 });
  Object.assign(L, { from: 'dusk', to: 'dusk', t: 1 });
  houses = HX.map((x, i) => node({ x, y: 0, z: 700 + (i % 2) * 30, win: 0.9, lift: 0 }));
  friends = NAMES.map((name, i) => ({ name, body: node({ x: HX[i], y: 0, z: 660, a: 0, s: 1 }), tag: node({ x: SEAT[i][0], y: SEAT[i][1] - 16, z: -6, a: 0 }), ready: 0, away: 1 }));
  const pile = (i) => ({ x: 74 + i * 0.3, y: 118 - i * 0.9, z: -2 });
  cards = [...HELD, ...CENTER].map((role, i) => node({ ...pile(i), role, rx: 1.05, rz: 0.12, pick: 0 }));
  mine = node({ ...pile(8), role: 'seer', rx: 1.05, rz: 0.12, pick: 0 });
  lantern = node({ x: 0, y: 112, z: -1, lit: 1, h: 5 });
  env9 = node({ x: 0, y: 214, z: -40, a: 0, open: 0, s: 0.9 });
  deck = ['seer', 'robber', 'troublemaker', 'insomniac', 'werewolf', 'villager'].map((role, i) => node({ x: ((i % 3) - 1) * 73, y: i < 3 ? 98 : 160, z: -4 - (i > 2 ? 6 : 0), rx: 0.18, rz: [-0.03, 0.02, 0.035, 0.03, -0.025, -0.02][i], a: 0, role, n: role === 'werewolf' || role === 'villager' ? 2 : 1 }));
  moon = node({ x: 175, y: -480, z: 1200, s: 1 }); sun = node({ x: -150, y: 120, z: 1500, a: 0, rz: 0 });
  crows = [0, 1, 2].map((i) => node({ x: -260 - i * 70, y: -160 - i * 34, z: 400 + i * 90, a: 0 }));
  title = { a: 0, dy: 0, text: '', next: '' };
  ui = { a: 0, dy: 40, label: '', sub: '', on: true, press: 0, hold: 0, labels: 0 };
  picks.length = 0; seen = false; pressed = null; targets = [];
}
let picks = [], seen = false, targets = [], pressed = null;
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
const CROP = { werewolf: [0.1, 0.38, 0.94, 0.77], troublemaker: [0.06, 0.18, 0.94, 0.59], villager: [0.06, 0.1, 0.94, 0.51] };
const RN = node({}), PORTRAIT = [0.02, 0.06, 0.98, 0.735];
function card(n, close) {
  at(n);
  const up = Math.cos(n.ry) < 0, w = 22, h = 29.4, d = up ? -1 : 1, lit = close ? 0 : 1;
  const lift = 2 + n.pick * 5, o = cast(n, close ? 1.2 : lift);
  rect(-w, -h, w, h, A.back, SH, n.a * now.shade * (close ? 0.7 : 1.25), 1, 0, o[0], o[1]);
  if (!up) { rect(-w, -h, w, h, A.back, WHITE, n.a, 0, lit); if (n.pick > 0) rect(-w * 1.9, -h * 1.7, w * 1.9, h * 1.7, null, GLOW, n.pick * 0.35, 2, 0); return; }
  const wolf = n.role === 'werewolf', ink = wolf ? BONE : INK, K = 5.8;
  const R = (x0, y0, x1, y1, u, c, uv) => rect(d * x0, y0, d * x1, y1, u, c, n.a, 0, lit, 0, 0, uv);
  R(-w, -h, w, h, A.face, wolf ? BLOOD : BONE);
  const mineT = n.role === 'seer', nameY = mineT ? 17 : 25.2;
  R(-19.8, -27.2, 19.8, mineT ? 9.4 : 17, A[n.role], WHITE, mineT ? PORTRAIT : wolf ? [0.02, 0.19, 0.98, 0.99] : [0.02, 0.03, 0.98, 0.83]);
  const word1 = (s, f, size, y) => { const t = T(s, f, size, K); rect(d * (-t.w / 2), y - size, d * (t.w / 2), y - size + t.h, t.u, ink, n.a, 0, 0); };
  word1(ROLE[n.role], G, n.role === 'troublemaker' ? 5.6 : 6.4, nameY);
  if (n.role === 'seer') { word1("See 1 player's card", M, 2.75, 21.9); word1('or 2 center cards.', M, 2.75, 25.6); }
}
function tag(n, name, sign, done) {
  at(n);
  const t = T(name, G, 17, 1.6), w = t.w + 34, o = cast(n, 2.4 - done * 1.4), c = done ? mix(BONE, hex('#8d8fb0'), done * 0.75) : BONE, x0 = -w / 2;
  nine(x0, -14, x0 + w, 14, A.tag, 6, SH, n.a * 0.6, 1, 0, o[0], o[1]); nine(x0, -14, x0 + w, 14, A.tag, 6, c, n.a, 0, 0.3);
  rect(x0 + 4, -11, x0 + 26, 11, A[sign], WHITE, n.a, 0, 0.2);
  rect(x0 + 28, 5.5 - 17, x0 + 28 + t.w, 5.5 - 17 + t.h, t.u, INK, n.a, 0, 0);
  if (done > 0) txt('✓', S, 13, x0 + w - 1, -7, AMBER, n.a * done, 0, 1.6);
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
  { const e0 = 0.62 + (-cam.y / 900) * 0.6, e1 = e0 - 0.62; rectSky(W, H, e0, e1); }
  N0.ui = 0;
  const night = L.to === 'night' ? L.t : L.from === 'night' ? 1 - L.t : 0;
  for (const s of STARS) { RN.x = s[0] * 1.5; RN.y = s[1]; RN.z = 1200; RN.rz = 0.78; at(RN); rect(-s[2], -s[2], s[2], s[2], A.tag, BONE, night * 0.8, 0, 0, 0, 0, [0.4, 0.4, 0.5, 0.6]); } RN.rz = 0;
  if (sun.a > 0) { glow(sun, 0, 0, 420, [1, 0.72, 0.4], 0.5 * sun.a); piece(sun, A.sun, [-105, -105, 105, 105], WHITE, 0, 6); }
  glow(moon, 0, 0, 330, [0.6, 0.65, 1], 0.32 * night); piece(moon, A.moon, [-105, -105, 105, 105], mix([1, 0.9, 0.86], WHITE, night), 0, 10, (L.to === 'day' ? 1 - L.t : 1) * (0.25 + 0.75 * night));
  [[0, -640, 1100, 330, -150], [1, -505, 1000, 300, 205], [0, -330, 1050, 260, -240]].forEach(([k, y, z, w, x], i) => { const u = A['cloud' + k]; RN.x = x + (i % 2 ? 1 : -1) * (cam.y + 300) * 0.09; RN.y = y; RN.z = z; RN.a = 1; RN.h = 9; piece(RN, u, box(u, w), mix(now.b, now.c, 0.55), 0); });
  ridge(0, 1500, -20, now.far, 1500);
  ridge(1, 1050, 0, now.mid, 1300);
  for (const [k, x, z, w] of [[0, -300, 960, 210], [1, 330, 980, 170], [0, 8, 1000, 190], [1, -134, 900, 120]]) { const u = A['tree' + k]; RN.x = x; RN.y = 34; RN.z = z; RN.h = 5; piece(RN, u, box(u, w), mix(now.mid, WHITE, 0.45), 1); }
  // the houses
  ridge(2, 790, -6, now.near, 1200);
  houses.forEach((h, i) => {
    const u = A['house' + i], w = 128, r = box(u, w), hh = -r[1]; h.h = 7; piece(h, u, r);
    const q = WINS['win' + i], x = -w / 2 + q[0] * w, y = -hh + q[1] * hh, ww = q[2] * w * 0.5, wh = q[3] * hh * 0.5, l = Math.max(h.win * (0.35 + 0.65 * Math.min(1, now.lamp)), h.lift);
    rect(x - ww, y - wh, x + ww, y + wh, A['win' + i], WHITE, l, 0, 0); glow(h, x, y, 60, GLOW, 0.42 * l * Math.min(1, now.lamp + 0.1));
  });
  ridge(1, 560, 34, now.ground, 1000, 4);
  for (const [k, x, y, z, w] of [['fence', -205, 60, 540, 130], ['fence', 215, 60, 530, 120], ['grass', -92, 62, 500, 50], ['grass', 120, 66, 480, 58]]) { const u = A[k]; RN.x = x; RN.y = y; RN.z = z; RN.h = 4; piece(RN, u, box(u, w), mix(now.near, WHITE, 0.6), 1); }
  // cards and names that are at the houses (behind the table)
  const far = (n) => n.z > 200;
  friends.forEach((f, i) => { if (far(f.body)) figure(f, i); });
  cards.forEach((c) => { if (far(c)) card(c); });
  friends.forEach((f, i) => { if (far(f.tag)) tag(f.tag, f.name, SIGNS[i], 0); });
  [1, 2, 0, 3].forEach((i) => { if (!far(friends[i].body)) figure(friends[i], i); });
  // the table: the board of the whole game
  { const u = A.table, w = 390; RN.x = 0; RN.y = 330; RN.z = 0; at(RN); const r = box(u, w); RN.h = 9; const o = cast(RN, 8); rect(...r, u, SH, now.shade, 1, 0, o[0], o[1] + 5); rect(...r, u, [1.18, 1.1, 1.08], 1, 0, 1); }
  deck.forEach((d) => { if (d.a > 0) slip(d); });
  cards.forEach((c) => { if (!far(c) && c.z > -300) card(c); });
  if (mine.z > -120) card(mine);
  friends.forEach((f, i) => { if (!far(f.tag)) tag(f.tag, f.name, SIGNS[i], f.ready); });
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
function figure(f, i) {
  const u = A['man' + i], w = 106 * (u[3] / 300), b = f.body; b.h = 6;
  piece(b, u, box(u, w), WHITE, 1);
}
function lamp() {
  const u = A.lantern; at(lantern);
  const w = 34, r = box(u, w), l = Math.min(1, now.lamp) * lantern.lit;
  glow(lantern, 0, -22, 95, GLOW, 0.5 * l); const o = cast(RN, 3);
  at(lantern); rect(...r, u, SH, 0.5, 1, 0, 2, 2); rect(...r, u, WHITE, 1, 0, 0.35); glow(lantern, 0, -20, 24, [1, 0.8, 0.4], 0.75 * l);
}
function slip(d) {
  at(d);
  const w = 33, wolf = d.role === 'werewolf', o = cast(d, 3), c = wolf ? BLOOD : BONE;
  if (d.n > 1) { d.rz += 0.07; at(d); rect(-w, -28, w, 27, A.face, SH, d.a * 0.5, 1, 0, o[0], o[1]); rect(-w, -28, w, 27, A.face, c, d.a, 0, 0.5); d.rz -= 0.07; at(d); }
  rect(-w, -28, w, 27, A.face, SH, d.a * 0.55, 1, 0, o[0], o[1]); rect(-w, -28, w, 27, A.face, c, d.a, 0, 0.4);
  rect(-30, -25, 30, 12, A[d.role], WHITE, d.a, 0, 0.3, 0, 0, CROP[d.role] || [0.06, 0.14, 0.94, 0.55]);
  const name = d.n > 1 ? '2 ' + (wolf ? 'Werewolves' : 'Villagers') : ROLE[d.role];
  txt(name, S, name.length > 11 ? 9.6 : 10.4, 0, 22.4, wolf ? BONE : INK, d.a, 0, 1.5);
}
function letter() {
  const n = env9, u = A.envelope; at(n); const o = cast(n, 4), r = [-62, -41, 62, 41];
  if (n.open < 1) { rect(...r, u, SH, n.a * 0.6, 1, 0, o[0], o[1]); rect(...r, u, WHITE, n.a, 0, 0.3); txt('My night', G, 15, 0, 35, INK, n.a, 0, 1.5); }
  if (n.open > 0) {
    const e = n.open, y = -34 * e; rect(-92, -40 + y, 92, 46 + y, A.note, SH, e * 0.6, 1, 0, o[0], o[1]); rect(-92, -40 + y, 92, 46 + y, A.note, BONE, e, 0, 0.1);
    story.forEach((s, i) => txt(s, i ? M : G, i ? 12.5 : 15, 0, y + (story.length > 1 ? -8 : 6) + i * 22, INK, e, 0, 1.5));
  }
}
let story = [''];
const flat = node({ ui: 1, h: 3 });
function hud(W, H) {
  flat.x = W / 2; flat.s = 1;
  if (title.a > 0) { flat.y = 56 + title.dy; at(flat); const w = T(title.text, G, 27, 1).w / 2 + 22; nine(-w, -27, w, 27, A.slip, 12, SH, title.a * 0.55, 1, 0, 4, 5); nine(-w, -27, w, 27, A.slip, 12, BONE, title.a, 0, 0); txt(title.text, G, 27, 0, 9, INK, title.a); }
  if (ui.labels > 0) {
    const label = (s) => { const w = T(s, M, 15, 1).w / 2 + 12; nine(-w, -14, w, 14, A.tag, 6, SH, ui.labels * 0.5, 1, 0, 2, 3); nine(-w, -14, w, 14, A.tag, 6, NAVY, ui.labels, 0, 0); txt(s, M, 15, 0, 5, BONE, ui.labels); };
    flat.y = 105; at(flat); label('1 player');
    flat.y = P.project(0, 30, 0)[1]; at(flat); label('or 2 center cards');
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
const show = (label, on = true, sub = '') => { ui.label = label; ui.on = on; ui.sub = sub; wake(); speakButtons(); if (ui.a < 1) to(ui, { a: 1, dy: 0 }, 260); };
const hide = () => to(ui, { a: 0, dy: 40 }, 180);
const head = async (s) => { if (title.a > 0) await to(title, { a: 0, dy: -8 }, 160); title.text = s; title.dy = 8; $('say').textContent = s; to(title, { a: 1, dy: 0 }, 300); };
let held = null, tapped = null, holdTimer = 0, flipped = null;
const button = () => ({ id: 'main', say: () => ui.label + (ui.sub ? ', ' + ui.sub : ''), hit: (x, y) => Math.abs(x - view.w / 2) < 165 && Math.abs(y - (view.h - 62)) < 40, box: () => [view.w / 2 - 152, view.h - 91, 304, 58] });
const around = (n, w, h, oy = 0) => () => { const p = P.project(n.x, n.y, n.z), s = p[2] * n.s; const W = Math.max(48, w * s), H = Math.max(48, h * s); return [p[0] - W / 2, p[1] + oy * s - H / 2, W, H]; };
const inBox = (b) => (x, y) => { const r = b(); return x >= r[0] && x <= r[0] + r[2] && y >= r[1] && y <= r[1] + r[3]; };
const thing = (id, say, b, o) => ({ id, say: () => say, box: b, hit: inBox(b), ...o });
let resolve = null;
// Waits for one of the things on the scene to be used; each says itself to a screen reader too.
const choose = (list) => { targets = list; speakButtons(); return new Promise((r) => { resolve = r; }); };
const use = (t) => { const r = resolve; resolve = null; if (r) r(t); };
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
function start(x, y) { if (!night) return; { const s0 = 1000 / (1000 + lantern.z - cam.z), s1 = 1000 / (1400 - cam.z); lantern.x = cam.x + (lantern.x - cam.x) * s0 / s1; lantern.y = cam.y + (lantern.y - cam.y) * s0 / s1; lantern.z = 400; } drag.on = true; drag.tx = x; drag.ty = y; wake(); for (const t of tweens) if (t.o === lantern) t.p = {}; }
function follow() {
  if (!drag.on) return false;
  const z = lantern.z, s = P.F / (P.F + z - cam.z), x = cam.x + (drag.tx - view.w / 2) / s, y = cam.y + (drag.ty - 34 - view.h / 2) / s + 24 * lantern.s;
  const k = still.matches ? 1 : 0.55; lantern.x += (x - lantern.x) * k; lantern.y += (y - lantern.y) * k; return true;
}
const home = () => { if (!picks.length) to(lantern, { x: 0, y: 72, z: 6 }, 300); };

// ---- the hand: a card comes so near the camera that it fills the phone
const near = (px, py, w) => { const s = w / 44, z = P.F / s - P.F + cam.z; return (o = {}) => ({ x: cam.x + (px - view.w / 2) / s, y: cam.y + (py - view.h / 2) / s, z, s: 1, rx: 0, rz: 0, ...o }); };
const handW = () => Math.min(262, (view.h - 330) * 0.75);
function holder(n, after) {
  held = n;
  return thing('card', 'Your card, hidden. Activate to show.', around(n, 44, 59), {
    hold(on, now) {
      clearTimeout(holdTimer);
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
  const come = (f, i, ms, d) => { const [x, y] = SEAT[i]; f.body.a = 0; return Promise.all([to(f.body, { a: 1 }, 160, E.lin, d), to(f.body, { x, y: y + 6, z: 30 }, ms, E.io, d), to(f.tag, { a: 1 }, 220, E.out, d + ms - 160)]); };
  Object.assign(friends[0].body, { x: SEAT[0][0], y: SEAT[0][1] + 6, z: 30, a: 1 }); friends[0].tag.a = 1;
  await travel(Promise.all([1, 2, 3].map((i) => come(friends[i], i, 900, 250 + i * 330))));
  show('Start the game');
  rested ??= meter.rest();
  await choose([button()]);

  // everyone gets a card, and night falls
  phase('deal'); hide(); to(title, { a: 0, dy: -8 }, 200);
  const give = [];
  const order = [0, 1, 2, 3, 'me', 4, 5, 6];
  order.forEach((k, j) => {
    const c = k === 'me' ? mine : cards[k], spot = k === 'me' ? { x: 0, y: 186 } : k < 4 ? { x: SEAT[k][0] * 0.78, y: SEAT[k][1] + 30 } : { x: (k - 5) * 48 - 0, y: 138 };
    give.push(to(c, { ...spot, z: -2, rz: k === 'me' || k > 3 ? 0 : (k - 1.5) * 0.12, rx: 0.8 }, 330, E.out, j * 75));
  });
  to(lantern, { y: 104 }, 300);
  await travel((async () => {
    await Promise.all(give);
    lightTo('night', 1500);
    friends.forEach((f, i) => goHome(f, i, i * 90));
    to(lantern, { y: 100 }, 900); to(moon, { x: 255, y: -1090 }, 1500, E.io, 150);
    // the camera climbs to the moon, your card in your hand
    to(cam, { y: -470, z: 0 }, 1500, E.io, 150);
    const w = handW(), c0 = { ...cam }; Object.assign(cam, { y: -470, z: 0 }); const h = near(view.w / 2, 122 + w * 0.67, w)(); Object.assign(cam, c0);
    await to(mine, h, 1500, E.io, 150);
  })());

  // your card
  phase('hold');
  head('Your card'); seen = false; show('Look first', false); to(ui, { hold: 1 }, 250);
  const main = button(); main.locked = () => { to(ui, { hold: 1 }, 150); };
  await choose([main, holder(mine, () => { if (!seen) { seen = true; show('Ready'); } })]);

  // down to the houses
  phase('card-night'); hide(); to(title, { a: 0, dy: -8 }, 160);
  const nightCam = { x: 0, y: nightY(), z: 300 };
  await travel(Promise.all([
    to(cam, nightCam, 950, E.io), to(moon, { x: 185, y: -480 }, 950, E.io), to(mine, { x: 0, y: 176, z: -30, ry: 0, s: 1, rx: 0.8, a: view.h < 830 ? 0 : 1 }, 800, E.io),
    to(lantern, { x: 0, y: 72, z: 6, s: 1.1, r: 230 }, 900, E.io),
    ...cards.slice(4).map((c, i) => to(c, { x: (i - 1) * 76, y: 98, z: -10, rx: 0.42, s: 1.12 }, 900, E.io)),
  ]));
  head('Look at cards'); to(ui, { labels: 1 }, 250); show('Choose a card', false);

  // one choice, with a finger
  phase('night-pick'); night = true;
  const pickCard = (i) => () => {
    const house = i < 4, was = picks.indexOf(i);
    if (was >= 0) { if (tapped !== i) { settle(); return; } picks.splice(was, 1); } else if (house) picks = [i]; else picks = [...picks.filter((p) => p > 3), i].slice(-2);
    tapped = i; settle();
    const say = picks.map((p) => (p < 4 ? NAMES[p] : SPOTS[p - 4])).sort((a, b) => SPOTS.indexOf(a) - SPOTS.indexOf(b));
    if (!picks.length) show('Choose a card', false); else if (picks[0] > 3 && picks.length < 2) show('Choose 1 more', false); else show('See ' + say.join(' and '));
  };
  const settle = () => {
    cards.forEach((c, j) => { const on = picks.includes(j); to(c, { pick: on ? 1 : 0, s: on ? (j < 4 ? 2.05 : 1.24) : j < 4 ? 1.75 : 1.12 }, 220, E.back); });
    houses.forEach((h, j) => to(h, { lift: picks.includes(j) ? 1 : 0 }, 220));
    const p = picks[picks.length - 1]; if (p === undefined) return void home();
    const c = cards[p]; to(lantern, p < 4 ? { x: c.x + 44, y: c.y + 58, z: 400 } : { x: c.x + (c.x > 0 ? -38 : 38), y: 74, z: 6 }, 260);
  };
  const spots = cards.map((c, i) => thing('p' + i, i < 4 ? NAMES[i] : SPOTS[i - 4], i < 4 ? around(houses[i], 132, 440, -190) : around(c, 58, 74), { pick: pickCard(i) }));
  await choose([button(), ...spots]);
  night = false;
  const looks = [...picks].sort(); hide(); to(ui, { labels: 0 }, 160); to(title, { a: 0 }, 160);
  const back = looks.map((i) => ({ ...cards[i] })), two = looks.length > 1, w = two ? 176 : handW();
  await travel(Promise.all(looks.map((i, j) => to(cards[i], near(two ? view.w / 2 + (j - 0.5) * 190 : view.w / 2, 130 + handW() * 0.67, w)({ pick: 0 }), 520, E.io, j * 70))));
  const words = looks.map((i) => (i < 4 ? NAMES[i] + "'s card" : SPOTS[i - 4]));
  head(words.join(' and ')); const sawAll = new Set(); show('Look first', false);
  const done = button(); done.locked = () => {};
  await choose([done, ...looks.map((i) => { const h = holder(cards[i], () => { sawAll.add(i); if (sawAll.size === looks.length) show('Ready'); }); h.id = 'look' + i; h.say = () => words[looks.indexOf(i)] + ', hidden. Activate to show.'; return h; })]);
  story = two ? ['You saw 2 center cards.', looks.map((i) => ROLE[cards[i].role]).join(', ')] : [`${NAMES[looks[0]]}'s card`, `was the ${ROLE[cards[looks[0]].role]}.`];

  // dawn: the light comes, the friends come back, the camera steps away
  phase('night-talk'); hide(); to(title, { a: 0 }, 160);
  looks.forEach((i, j) => to(cards[i], { ...back[j], ry: 0, pick: 0 }, 420, E.io));
  houses.forEach((h) => to(h, { lift: 0, win: 0.25 }, 700));
  lightTo('day', 2200); sun.a = 1;
  to(sun, { y: -470, rz: 0.5 }, 2200, E.out); to(moon, { y: -900 }, 1600, E.io);
  crows.forEach((c, i) => { c.a = 1; to(c, { x: 420 + i * 50, y: -330 - i * 40 }, 2100, E.soft, i * 110).then(() => { c.a = 0; }); });
  to(lantern, { x: 128, y: 178, z: -12, s: 0.95, lit: 0 }, 1100, E.io, 200);
  friends.forEach((f, i) => { to(cards[i], { x: SEAT[i][0] * 0.78, y: SEAT[i][1] + 30, z: -2, s: 1, rx: 1, a: 0 }, 1100, E.io, 420 + i * 80); const x = [-114, -40, 40, 114][i], y = SEAT[i][1]; to(f.body, { a: 1 }, 200, E.lin, 600 + i * 90); to(f.body, { x, y: y + 6, z: 30, s: 1 }, 1200, E.io, 600 + i * 90); to(f.tag, { x: x * 1.02, y: i % 3 ? y - 24 : y - 50, z: -6, s: 0.86 }, 1200, E.io, 600 + i * 90); });
  cards.slice(4).forEach((c) => to(c, { a: 0, y: 60 }, 500, E.io, 900));
  to(mine, { a: 0 }, 300, E.lin, 500);
  const talkZ = 235, talkS = 1000 / (1000 - talkZ);
  await travel(to(cam, { x: 0, y: 120 - (Math.min(view.h * 0.575, view.h - 330) - view.h / 2) / talkS, z: talkZ }, 2200, E.io));
  head('The village wakes');

  // the talk, on the same table
  phase('talk');
  deck.forEach((d, i) => { const y = d.y; d.y = y - 70; to(d, { y, a: 1 }, 380, E.out, i * 60); });
  env9.y = 262; to(env9, { a: 1, y: 226 }, 380, E.out, 300);
  let ready = 0, me = false; const sub = () => `${ready} of 5 ready`;
  show('Ready to vote', true, sub());
  const all = new Promise((r) => { const go = async () => { for (const i of [2, 0, 3, 1]) { await wait(me ? 380 : 2600); await Promise.race([wait(0), Promise.resolve()]); ready++; to(friends[i], { ready: 1 }, 240); show(me ? 'Ready ✓' : 'Ready to vote', !me, sub()); } r(); }; go(); });
  const letterT = thing('night', 'My night, sealed. Activate to read.', around(env9, 130, 86), { hold(on, now) { to(env9, { open: on ? 1 : 0 }, 200); if (on && now) $('say').textContent = story.join(' '); } });
  await choose([button(), letterT]);
  me = true; ready++; show('Ready ✓', false, sub()); targets = [letterT]; speakButtons();
  await all; await wait(500); targets = []; speakButtons();
  hide(); to(title, { a: 0 }, 200); deck.forEach((d, i) => to(d, { a: 0, y: d.y - 40 }, 260, E.io, i * 25)); to(env9, { a: 0 }, 200);
  await travel(to(cam, { y: -90, z: -260 }, 1100, E.io));
  await rested; finish();
}
const nightY = () => { const top = 118, s = 1000 / 1400; return -300 * 0 - (top + 396 * s - view.h / 2) / s; };
function goHome(f, i, d) {
  const b = f.body, c = cards[i], h = houses[i];
  to(b, { x: h.x, y: 14, z: 660 }, 1000, E.io, d); to(b, { a: 0 }, 180, E.lin, d + 900);
  to(f.tag, { x: h.x, y: 26, z: 640, s: 1.36 }, 1050, E.io, d);
  to(c, { x: h.x, y: -58, z: 650, s: 1.75, rx: 0, rz: 0 }, 1050, E.io, d);
  to(h, { win: 0.55 }, 500, E.lin, d + 900);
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
  for (let i = 0; i < 6; i++) T(`${i} of 5 ready`, S, 13, 1);
  NAMES.forEach((n) => T(n, G, 17, 1.6)); T('✓', S, 13, 1.6); T('1 player', M, 15, 1); T('or 2 center cards', M, 15, 1); T('Hold', G, 19, 1);
  for (const r in ROLE) { T(ROLE[r], G, r === 'troublemaker' ? 5.6 : 6.4, 5.8); }
  T("See 1 player's card", M, 2.75, 5.8); T('or 2 center cards.', M, 2.75, 5.8); T('My night', G, 15, 1.5);
  T('You saw 2 center cards.', G, 15, 1.5); NAMES.forEach((n) => T(n + "'s card", G, 15, 1.5)); HELD.forEach((x) => T(`was the ${ROLE[x]}.`, M, 12.5, 1.5));
  for (const [a, b] of [[0, 1], [0, 2], [1, 2]]) T(`${ROLE[CENTER[a]]}, ${ROLE[CENTER[b]]}`, M, 12.5, 1.5);
  for (const d of deck) { const n = d.n > 1 ? '2 ' + (d.role === 'werewolf' ? 'Werewolves' : 'Villagers') : ROLE[d.role]; T(n, S, n.length > 11 ? 9.6 : 10.4, 1.5); }
}

let sized = 0;
addEventListener('resize', () => { clearTimeout(sized); sized = setTimeout(() => { P.size(); allWords(); wake(); speakButtons(); }, 60); });
document.addEventListener('visibilitychange', () => { last = 0; if (!document.hidden) wake(); });
(async () => {
  try {
    await Promise.all([...[['Gloock', '400'], ['Figtree', '600'], ['Figtree', '500']].map(([f, w]) => document.fonts.load(`${w} 20px ${f}`)), P.open(canvas, ['a/props.webp', 'a/cards.webp'], wake)]);
    reset(); allWords(); for (let i = 0; i < 3; i++) { draw(); await new Promise(requestAnimationFrame); } $('wait').remove(); play();
  } catch (e) { $('waitsay').textContent = 'This browser cannot draw the village.'; console.error(e); }
})();
globalThis.trial = { get ui() { return ui; }, get targets() { return targets.map((t) => ({ id: t.id, box: t.box() })); }, view, cam, meter, get moving() { return moving; }, get running() { return running; }, details, L };
}
