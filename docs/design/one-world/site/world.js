// One village, one camera. The board, the houses, the signs and the cards are the same objects from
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
let moment = 'arrive', metered = null;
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
LIGHTS.vote = { ...LIGHTS.day, amb: [0.98, 0.86, 0.86], a: hex('#6d6390'), b: hex('#b98797'), c: hex('#eea77c'), sx: 0.75, sy: -0.5, shade: 0.42 };
const L = { from: 'dusk', to: 'dusk', t: 1 }, now = {};
const mix = (a, b, t) => (typeof a === 'number' ? a + (b - a) * t : a.map((v, i) => v + (b[i] - v) * t));
function light() { const a = LIGHTS[L.from], b = LIGHTS[L.to]; for (const k in a) now[k] = mix(a[k], b[k], L.t); }
const lightTo = (name, ms) => { L.from = L.to; L.to = name; L.t = 0; return to(L, { t: 1 }, ms, E.soft); };

// ---- who plays
const FIVE = [['Ben', 'hare'], ['Cleo', 'key'], ['Dev', 'scythe'], ['Esme', 'bell']];
const TEN = [['Maximiliano', 'hare'], ['Jo', 'key'], ['Esmeralda', 'scythe'], ['Bartholomew', 'bell'], ['Ida', 'crow'], ['Rosalind Fairweather', 'thorn'], ['Gus', 'lantern'], ['Wolfgang', 'broom'], ['Penelope', 'kettle']];
const ROLE = { seer: 'Seer', robber: 'Robber', werewolf: 'Werewolf', troublemaker: 'Troublemaker', insomniac: 'Insomniac', villager: 'Villager', minion: 'Minion', hunter: 'Hunter', drunk: 'Drunk', mason: 'Mason', tanner: 'Tanner', doppelganger: 'Doppelganger' };
const PLURAL = { werewolf: 'Werewolves', villager: 'Villagers', mason: 'Masons' };
// Every card but your own Seer: the friends' first, the three center cards last.
const DEALT = { 4: ['werewolf', 'robber', 'villager', 'troublemaker', 'werewolf', 'insomniac', 'villager'], 9: ['werewolf', 'robber', 'mason', 'troublemaker', 'minion', 'hunter', 'drunk', 'mason', 'tanner', 'werewolf', 'insomniac', 'villager'] };
const SPOTS = ['Left', 'Middle', 'Right'], ORDER = Object.keys(ROLE);
let who, K, NAMES, POOL, CENTER, INPLAY;
const count = (x) => POOL.filter((y) => y === x).length + (x === 'seer');
function table(n) { who = n === 10 ? TEN : FIVE; K = who.length; NAMES = who.map((w) => w[0]); POOL = DEALT[K]; CENTER = POOL.slice(K); INPLAY = [...new Set(['seer', ...POOL])].sort((a, b) => ORDER.indexOf(a) - ORDER.indexOf(b)); }

function rectSky(W, H, e0, e1) { // e: height in the sky, 0 at the ground
  P.rect(0, 0, W, H, null, [1, 1, 1], 1, 3, 0); P.sky(e0, e1, -cam.y * 0.3);
}
// ---- where everything is: one board, and on it one fixed place for every friend, all game long.
// The camera's near view is the phone's own measure (411 wide), so a place is said as it is seen there.
const node = (o) => ({ x: 0, y: 0, z: 0, s: 1, rx: 0, ry: 0, rz: 0, a: 1, h: 3, ...o });
const place = (x, y, s, z, c) => { const d = (P.F + z - c.z) / P.F; return { x: c.x + (x - 205.5) * d, y: c.y + (y - view.h / 2) * d, z, s: s * d }; };
const W0 = (x, y) => ({ x: x - 205.5, y: y - view.h / 2 });
let lay;
// A name keeps every letter: two words may take two lines, a long one is set smaller.
function fitName(name, room, size) {
  const w = (s) => T(s, G, size, 1.3).w;
  let lines = w(name) <= room ? [name] : name.includes(' ') ? [name.slice(0, name.lastIndexOf(' ')), name.slice(name.lastIndexOf(' ') + 1)] : [name];
  return { lines, k: Math.min(1, room / Math.max(...lines.map(w))), size };
}
function layout() {
  const H = view.h, T0 = 92, B0 = H - 98, sy = (B0 - T0) / 1686, sx = 373 / 899, cx0 = 19, top = T0 + 78 * sy, h = 1536 * sy, low = top + h - 8;
  // friends down both sides, the left filled first; the middle is for cards, roles and the rope
  const n = Math.ceil(K / 2), pitch = Math.min(h * 0.31, (h * 0.965) / n), y0 = top + h * 0.022, size = K > 4 ? 17 : 21, X = [cx0 + 373 * 0.137, cx0 + 373 * 0.863];
  const fits = NAMES.map((name) => fitName(name, K > 4 ? 98 : 110, size)), lh = size * 1.02, th1 = lh + 7;
  const thm = Math.max(...fits.map((f) => f.lines.length)) * lh + 7, D = Math.min(pitch - thm - 4, 92), ch = Math.min(pitch - 13, 104), d = Math.max(30, ch * 0.4);
  const places = NAMES.map((name, i) => {
    const f = fits[i], side = i < n ? 0 : 1, x = X[side], y = y0 + (side ? i - n : i) * pitch, th = f.lines.length * lh + 7, tw = Math.max(...f.lines.map((s) => T(s, G, size, 1.3).w)) * f.k + 20;
    const small = { ...W0(x + (side ? -1 : 1) * ch * 0.375, y + d * 0.42), d };
    return { ...f, lh, th, tw, box: [x - 60, y - 2, 120, pitch], tag: W0(x, y + D + 1 + th1 / 2 + (th - th1) / 2), low: W0(x, y + ch - 3 - (th - th1) / 2), big: { ...W0(x, y + D / 2), d: D }, small, side: { ...W0(x + (side ? -1 : 1) * D * 0.56, y + d * 0.34), d: d * 0.84 }, up: { ...W0(x, y + D / 2 + 1), s: (D + 2) / 56 }, card: { ...W0(x, y + ch / 2), s: ch / 58.8 } };
  });
  const dr = Math.ceil(INPLAY.length / 2), noteH = 48, rowH = Math.min(70, (low - noteH - 10 - top - 8) / dr), sk = Math.min(K > 4 ? 1.02 : 1.17, (rowH - 3) / 55), span = low - noteH - 10 - top - 8;
  const slips = INPLAY.map((role, i) => { const q = Math.floor(i / 2), two = q < dr - 1 || INPLAY.length % 2 === 0; return { ...W0(205.5 + (two ? (i % 2 ? 34.5 : -34.5) * sk : 0), top + 10 + Math.min(30, (span - dr * rowH) / 2) + (q + 0.5) * rowH), s: sk }; });
  const nearCam = { x: 0, y: 0, z: 0 }, roofTop = T0 - H / 2, farCam = { x: 0, y: roofTop - (178 - H / 2) / 0.8, z: -250 }, cardCam = { x: 0, y: roofTop - (H - 118 - H / 2), z: 0 };
  const midY = top + h * 0.36, hankH = h * 0.42, hankW = (hankH * 374) / 1434, mineY = top + h * 0.83;
  // the village, set round the board as the far view sees it
  const V = (k, x, y, h, z) => ({ k, ...place(x, y, h, z, farCam) }), u = H / 800;
  const village = [V('tall', 24, 250 * u, 84, 1100), V('low', 108, 232 * u, 72, 1180), V('broad', 196, 224 * u, 74, 1240), V('tall', 286, 232 * u, 80, 1180), V('low', 376, 250 * u, 82, 1100), V('broad', 26, 372 * u, 104, 700), V('tall', 392, 380 * u, 116, 680), V('low', 14, 520 * u, 132, 400), V('broad', 404, 528 * u, 128, 390)];
  lay = { H, T0, B0, sx, sy, cx0, top, h, low, places, slips, nearCam, farCam, cardCam, village, hill: place(0, 236 * u, 1, 1250, farCam), street: place(0, 372 * u, 1, 700, farCam), foot: B0 + 34 - H / 2,
    center: [0, 1, 2].map((i) => ({ ...W0(205.5 + (i - 1) * 53, midY + 44), s: 66 / 58.8 })), you: { ...W0(205.5, mineY), s: 80 / 58.8 }, youTag: W0(205.5, mineY + 42), youSign: W0(205.5, mineY + 2), plate: W0(205.5, midY - 8), one: W0(205.5, top + 20), note: { ...W0(205.5, low - noteH / 2 - 2), s: 1 }, nail: W0(205.5, top + h * 0.02), hankH, hankW, from: W0(203, top + h * 0.02 + hankH * 0.93), chips: [W0(205.5, top + h * 0.44), W0(205.5, top + h * 0.56)], rest: { ...W0(384, H - 36), z: -4, s: 1.12 } };
}
// ---- what there is
let friends, cards, mine, deck, lantern, moon, sun, crows, title, ui, env9, rope, you, chips, houses;
function reset() {
  tweens.length = 0; hurry = 1; layout();
  Object.assign(cam, lay.farCam); Object.assign(L, { from: 'dusk', to: 'dusk', t: 1 });
  houses = lay.village.map((h, i) => ({ ...h, win: 1, light: 1 + (i % 3) }));
  friends = who.map(([name, sign]) => node({ name, sign: 't_' + sign, a: 0, m: 0, drop: 0, ready: 0, sel: 0, press: 0 }));
  cards = POOL.map((role, i) => node({ ...W0(205, view.h + 200), role, rz: 0.2, pick: 0, turned: 0 }));
  mine = node({ ...W0(205, view.h + 200), role: 'seer', pick: 0 });
  lantern = node({ ...lay.rest, lit: 1, h: 5, r: 190 });
  env9 = node({ ...lay.note, a: 0, open: 0 });
  deck = INPLAY.map((role, i) => node({ ...lay.slips[i], rz: [-0.03, 0.02, 0.035, 0.03, -0.025, -0.02][i % 6], a: 0, role, n: count(role) }));
  rope = node({ ...lay.nail, a: 0, on: 0, tx: lay.from.x, ty: lay.from.y, r: 0, sel: 0 }); you = node({ a: 0 });
  chips = lay.chips.map((c, i) => node({ ...c, a: 0, n: i ? 10 : 5 }));
  moon = node({ ...place(312, 128, 0.42, 1500, lay.farCam) }); sun = node({ ...place(88, view.h * 0.5, 0.44, 1500, lay.farCam), a: 0 });
  crows = [0, 1, 2].map((i) => node({ x: -330 - i * 80, y: -120 - i * 34, z: -60 + i * 90, a: 0 }));
  title = { a: 0, dy: 0, text: '' };
  ui = { a: 0, dy: 40, label: '', word: '', sub: '', on: true, press: 0, hold: 0, labels: 0 };
  picks.length = 0; vote = null; given = false; seen = false; pressed = null; targets = []; night = false; roping = false;
}
const picks = []; let seen = false, targets = [], pressed = null, vote = null, given = false, roping = false;
const drag = { on: false, x: 0, y: 0, tx: 0, ty: 0 };

// ---- drawing, back to front
const STARS = Array.from({ length: 30 }, (_, i) => [((i * 197) % 900) - 450, -120 - ((i * 311) % 900), 2 + (i % 4) * 0.8]);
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

const PANE = { broad: [0.306, 0.416, 0.697, 0.904], low: [0.305, 0.512, 0.698, 0.915], tall: [0.307, 0.543, 0.695, 0.915] };
function house(h) {
  const u = A['h_' + h.k], k = h.s / 100, H = 100, w = (H * u[3]) / u[4], r = [-w / 2, -H, w / 2, 0], b = PANE[h.k];
  RN.x = h.x; RN.y = h.y; RN.z = h.z; RN.s = h.s / 100; RN.h = 5; RN.a = 1; void k;
  piece(RN, u, r, mix([1.5, 1.36, 1.34], [1.12, 1.12, 1.14], now.shade)); const l = h.win * Math.min(1, 0.25 + now.lamp);
  if (l > 0) { const q = [r[0] + b[0] * w, -H + b[1] * H, r[0] + b[2] * w, -H + b[3] * H]; rect(...q, A['l_' + h.light], [1.1, 1.05, 0.9], l, 0, 0); glow(RN, (q[0] + q[2]) / 2, (q[1] + q[3]) / 2, 74, GLOW, 0.34 * l * Math.min(1, now.lamp)); }
  RN.s = 1;
}
function board() {
  const h = view.h / 2, { sx, sy, cx0, T0, B0, top } = lay, x0 = cx0 - 205.5 - 66 * sx, y0 = T0 - h, x1 = x0 + 1017 * sx, y1 = y0 + 1782 * sy, yb = B0 - h, g = RN;
  Object.assign(g, { x: 0, y: 0, z: 0, s: 1, a: 1, h: 12 }); at(g);
  for (const s of [-1, 1]) { rect(s * 158 - 13, yb - 12, s * 158 + 13, yb + 74, A.post, SH, now.shade, 1, 0, 9, 4); rect(s * 158 - 13, yb - 12, s * 158 + 13, yb + 74, A.post, [0.8, 0.76, 0.78], 1, 0, 1); }
  const o = cast(g, 13); rect(x0 + 5, y0 + 2, x1 - 5, yb - 1, A.paper, SH, now.shade, 1, 0, Math.abs(o[0]) + 3, Math.abs(o[1]) + 4);
  rect(cx0 - 205.5, top - h, cx0 - 205.5 + 899 * sx, top - h + 1536 * sy, A.cloth, CLOTH, 1, 0, 1); rect(x0, y0, x1, y1, A.frame, CLOTH, 1, 0, 1);
}
const CLOTH = [1.24, 1.18, 1.22];
const mid2 = (a, b, t) => a + (b - a) * t;
// Where a friend's sign hangs now: large on its own, small on a card, at the corner of a card turned up.
function signAt(f, p) { const a = f.m <= 1 ? p.big : p.small, b = f.m <= 1 ? p.small : p.side, t = f.m <= 1 ? f.m : f.m - 1; return { x: mid2(a.x, b.x, t), y: mid2(a.y, b.y, t) + f.drop, d: mid2(a.d, b.d, t) * (1 + 0.06 * f.sel) }; }
function friend(f, i) {
  if (f.a <= 0) return;
  const p = lay.places[i], g = signAt(f, p), r = g.d / 2;
  Object.assign(RN, { x: g.x, y: g.y, z: 0, s: 1 - f.press * 0.04, rz: f.rz, a: f.a, h: 3 }); at(RN); const o = cast(RN, 3 + f.sel * 4);
  rect(-r, -r, r, r, A[f.sign], SH, f.a * now.shade * 1.2, 1, 0, o[0], o[1]); rect(-r - 1.6, -r - 1.6, r + 1.6, r + 1.6, A.moon, BONE, f.a, 0, 0.75); rect(-r, -r, r, r, A[f.sign], [1.1, 1.08, 1.05], f.a, 0, 0.7);
  if (f.ready > 0) { const k = 11.5 * (1.5 - f.ready * 0.5), X = (g.x < 0 ? -1 : 1) * r * 0.78, Y = -r * 0.74; rect(X - k, Y - k, X + k, Y + k, A.moon, SH, f.ready * 0.6, 1, 0, 2, 3); rect(X - k, Y - k, X + k, Y + k, A.moon, AMBER, f.ready, 0, 0.2); txt('✓', S, 13, X, Y + 5, INK, f.ready, 0, 1.6); }
}
function nameTag(f, i) {
  if (f.a <= 0) return;
  const p = lay.places[i]; const m = f.m > 1 ? 2 - f.m : f.m; Object.assign(RN, { x: p.tag.x, y: mid2(p.tag.y, p.low.y, m) + f.drop, z: -0.5, s: 1, rz: f.rz * 0.6 + (i % 2 ? 0.012 : -0.014), a: f.a, h: 2.4 }); at(RN);
  const o = cast(RN, 2.4 + f.sel * 2), w = p.tw / 2, h = p.th / 2;
  nine(-w, -h, w, h, A.tag, 6, SH, f.a * 0.6, 1, 0, o[0], o[1]); const red = given && f.sel > 0; nine(-w, -h, w, h, A.tag, 6, red ? mix(BONE, BLOOD, f.sel) : BONE, f.a, 0, 0.35);
  p.lines.forEach((s, j) => { const t = T(s, G, p.size, 1.3), y = -h + 3.5 + (j + 0.8) * p.lh; rect((-t.w / 2) * p.k, y - p.size * p.k, (t.w / 2) * p.k, y + (t.h - p.size) * p.k, t.u, red && f.sel > 0.5 ? BONE : INK, f.a, 0, 0); });
}
// ---- the rope: from its nail to the friend you name, one cord of short twists
const SEG = 16;
let run = 0;
function cord(x0, y0, x1, y1, shadow) {
  const l = Math.hypot(x1 - x0, y1 - y0); if (l < 0.3) return;
  Object.assign(RN, { x: (x0 + x1) / 2, y: (y0 + y1) / 2, z: -1.5, s: 1, rz: Math.atan2(y1 - y0, x1 - x0), a: 1 }); at(RN);
  const du = Math.min(0.45, l / 150); if (run + du > 1) run = 0;
  rect(-l / 2 - 0.9, -4.2, l / 2 + 0.9, 4.2, A.rope, shadow ? SH : [1.25, 1.2, 1.15], shadow ? 0.6 : 1, shadow ? 1 : 0, shadow ? 0 : 0.5, shadow ? 3 : 0, shadow ? 5 : 0, [run, 0, run + du, 1]); run += du; RN.rz = 0;
}
function drawRope(loop) {
  const n = rope; if (n.a <= 0) return; const F0 = lay.from, fx = F0.x, fy = F0.y + n.y - lay.nail.y;
  if (n.on > 0) {
    const pts = [], dx = n.tx - fx, dy = n.ty - fy, len = Math.hypot(dx, dy) + 1, ux = dx / len, uy = dy / len, ex = n.tx - ux * n.r, ey = n.ty - uy * n.r, sag = Math.min(46, 10 + len * 0.16);
    for (let i = 0; i <= SEG; i++) { const t = i / SEG, b = Math.sin(t * Math.PI); pts.push([fx + (ex - fx) * t, fy + (ey - fy) * t + b * sag]); }
    const ring = []; if (n.r > 1) for (let i = 0; i <= 24; i++) { const t = Math.atan2(-uy, -ux) + (i / 24) * Math.PI * 2; ring.push([n.tx + Math.cos(t) * n.r, n.ty + Math.sin(t) * n.r]); }
    for (const sh of [1, 0]) for (const l of [loop ? ring : pts]) { run = 0; for (let i = 1; i < l.length; i++) cord(...l[i - 1], ...l[i], sh); }
  }
  if (loop) return;
  Object.assign(RN, { x: n.x, y: n.y, z: -1, s: 1, rz: n.rz, a: n.a, h: 5 }); at(RN); const w = lay.hankW / 2, o = cast(RN, 5);
  rect(-w, -6, w, lay.hankH - 6, A.hank, SH, n.a * 0.6, 1, 0, o[0], o[1]); rect(-w, -6, w, lay.hankH - 6, A.hank, [1.25, 1.2, 1.15], n.a, 0, 0.5);
  const t = T('No one', G, 21, 1.3), y = lay.hankH * 0.37, q = t.w / 2 + 11, on = vote === 'none' && given; nine(-q, y - 15, q, y + 15, A.tag, 6, SH, n.a * 0.6, 1, 0, 2, 3); nine(-q, y - 15, q, y + 15, A.tag, 6, on ? BLOOD : BONE, n.a, 0, 0.35); txt('No one', G, 21, 0, y + 7, on ? BONE : INK, n.a, 0, 1.3);
}
function draw() {
  light();
  const W = view.w, H = view.h, h = H / 2;
  env.amb = now.amb; env.skyA = now.a; env.skyB = now.b; env.skyC = now.c; env.sun[0] = now.sx; env.sun[1] = now.sy; env.sun[2] = 1.1;
  const li = now.lamp * lantern.lit; env.lampC[0] = 1.25 * li; env.lampC[1] = 0.78 * li; env.lampC[2] = 0.36 * li;
  env.lamp[0] = lantern.x; env.lamp[1] = lantern.y - 24 * lantern.s; env.lamp[2] = lantern.z - 50; env.lamp[3] = lantern.r;
  P.begin();
  Object.assign(RN, { x: 0, y: 0, z: 0, s: 1, rz: 0, rx: 0, a: 1, ui: 1 }); at(RN);
  { const e0 = 0.62 + (-cam.y / 900) * 0.6, e1 = e0 - 0.62; rectSky(W, H, e0, e1); } RN.ui = 0;
  const dark = L.to === 'night' ? L.t : L.from === 'night' ? 1 - L.t : 0;
  for (const s of STARS) { RN.x = s[0]; RN.y = s[1]; RN.z = 1200; RN.rz = 0.78; at(RN); rect(-s[2], -s[2], s[2], s[2], A.tag, BONE, dark * 0.8, 0, 0, 0, 0, [0.4, 0.4, 0.5, 0.6]); } RN.rz = 0;
  if (sun.a > 0) { glow(sun, 0, 0, 420, [1, 0.72, 0.4], 0.5 * sun.a); piece(sun, A.sun, [-105, -105, 105, 105], WHITE, 0, 6); }
  glow(moon, 0, 0, 330, [0.6, 0.65, 1], 0.3 * dark * moon.a); piece(moon, A.moon, [-105, -105, 105, 105], mix([1, 0.9, 0.86], WHITE, dark), 0, 10, moon.a * (0.3 + 0.7 * dark));
  [[0, -330, 1100, 330, -190], [1, -230, 1000, 300, 230], [0, -620, 1050, 260, -120]].forEach(([k, y, z, w, x], i) => { const u = A['cloud' + k]; RN.x = x + (i % 2 ? 1 : -1) * (cam.y + 300) * 0.09; RN.y = y; RN.z = z; RN.a = 1; RN.h = 9; piece(RN, u, box(u, w), mix(now.b, now.c, 0.55), 0); });
  // the village, far to near
  ridge(0, 1700, lay.hill.y - 60, now.far, 1700); ridge(1, 1260, lay.hill.y - 34, now.mid, 1500, 2);
  for (let i = 0; i < 5; i++) house(houses[i]);
  ridge(2, 720, lay.street.y - 46, mix(now.near, now.mid, 0.5), 1200, 3);
  for (const [k, x, z, w] of [[0, -205, 640, 150], [1, 210, 645, 130]]) { const u = A['tree' + k]; RN.x = x; RN.y = lay.street.y + 6; RN.z = z + 60; RN.h = 5; RN.a = 1; piece(RN, u, box(u, w), mix(now.mid, WHITE, 0.45), 1); }
  house(houses[5]); house(houses[6]);
  ridge(0, 440, houses[7].y - 26, now.near, 1000, 3); house(houses[7]); house(houses[8]);
  // the square: today's stones
  { const u = A.cobbles, w = 330, q = (w * u[4]) / u[3]; for (let j = 0; j < 3; j++) for (let i = -2; i <= 1; i++) { RN.x = 0; RN.y = lay.foot; RN.z = 24; RN.h = 0; RN.a = 1; at(RN); const x = i * (w - 14) + (j % 2) * 90 - 40, y = j * (q - 12); if (j === 0) rect(x, y, x + w, y + q, u, SH, now.shade, 1, 0, 0, -6); rect(x, y, x + w, y + q, u, [0.95, 0.9, 1], 1, 0, 0.9); } }
  board();
  chips.forEach((c) => { if (c.a > 0) { at(c); const on = c.n === K + 1, o = cast(c, on ? 4 : 1.5); nine(-66, -23, 66, 23, A.slip, 10, SH, c.a * 0.6, 1, 0, o[0], o[1]); nine(-66, -23, 66, 23, A.slip, 10, on ? BONE : NAVY, c.a, 0, 0.35); txt(`${c.n} players`, G, 20, 0, 7, on ? INK : BONE, c.a, 0, 1.2); } });
  drawRope(false);
  cards.forEach((c) => { if (c.z > -300 && c.turned < 1) card(c); }); if (mine.z > -120) card(mine);
  cards.forEach((c, i) => { if (c.turned >= 1 && i < K) { const n = shown[i]; const q = lay.places[i].up; Object.assign(n, { x: q.x, y: q.y, z: -0.3, s: q.s, ry: c.turned - 2, a: 1, role: c.role, n: 1 }); n.ry = (c.turned - 2) * 1.55; slip(n); } });
  friends.forEach(friend); drawRope(true); friends.forEach(nameTag);
  if (ui.labels > 0) {
    const p = lay.youTag; Object.assign(RN, { x: p.x, y: p.y, z: -0.5, s: 1, rz: 0, a: 1, h: 2 }); at(RN); nine(-26, -12, 26, 12, A.tag, 6, BONE, ui.labels, 0, 0.35); txt('You', G, 16, 0, 5.5, INK, ui.labels, 0, 1.2);
    for (const [q, s] of [[lay.one, '1 player'], [lay.plate, 'or 2 center cards']]) { Object.assign(RN, { x: q.x, y: q.y, z: -1 }); at(RN); const w = T(s, M, 15, 1).w / 2 + 12; nine(-w, -13, w, 13, A.tag, 6, SH, ui.labels * 0.6, 1, 0, 2, 3); nine(-w, -13, w, 13, A.tag, 6, BONE, ui.labels, 0, 0.3); txt(s, M, 15, 0, 5, INK, ui.labels); }
  }
  if (you.a > 0) { const q = lay.youSign; Object.assign(RN, { x: q.x, y: q.y, z: -0.5, s: 1, rz: 0, a: you.a, h: 3 }); at(RN); rect(-23, -23, 23, 23, A.moon, AMBER, you.a, 0, 0.3); rect(-20.5, -20.5, 20.5, 20.5, A.t_moth, [1.15, 1.12, 1.1], you.a, 0, 0.4); }
  deck.forEach((d) => { if (d.a > 0) slip(d); });
  if (env9.a > 0) letter();
  lamp();
  crows.forEach((c, i) => { if (c.a > 0) piece(c, A['crow' + [1, 5, 2][i]], [-26, -22, 26, 22], WHITE, 0, 0); });
  cards.forEach((c) => { if (c.z <= -300) card(c, 1); }); if (mine.z <= -120) card(mine, 1);
  hud(W, H); P.end();
}
const shown = Array.from({ length: 9 }, () => node({}));
function lamp() {
  const u = A.lantern; at(lantern);
  const w = 34, r = box(u, w), l = Math.min(1, now.lamp) * lantern.lit;
  glow(lantern, 0, -22, 95, GLOW, 0.5 * l); const o = cast(RN, 3);
  at(lantern); rect(...r, u, SH, 0.5, 1, 0, 2, 2); rect(...r, u, WHITE, 1, 0, 0.35); glow(lantern, 0, -20, 24, [1, 0.8, 0.4], 0.75 * l);
}
// ---- my night: a sealed note, read while held
let story = [''], saw = [];
function letter() {
  const n = env9; at(n); const o = cast(n, 4);
  if (n.open < 1) { nine(-84, -22, 84, 22, A.slip, 10, SH, n.a * 0.6, 1, 0, o[0], o[1]); nine(-84, -22, 84, 22, A.slip, 10, BONE, n.a, 0, 0.35); rect(-73, -15.5, -42, 15.5, A.t_moth, WHITE, n.a, 0, 0.3); txt('My night', G, 19, 16, 6.5, INK, n.a, 0, 1.3); }
  if (n.open > 0) {
    const e = n.open, y = -34 * e; rect(-92, -66 + y, 92, 46 + y, A.note, SH, e * 0.6, 1, 0, o[0], o[1]); rect(-92, -66 + y, 92, 46 + y, A.note, BONE, e, 0, 0.1);
    const t = T(story[0], G, 15, 1.5), k = Math.min(1, 168 / t.w); rect((-t.w / 2) * k, y - 42 - 15 * k, (t.w / 2) * k, y - 42 + (t.h - 15) * k, t.u, INK, e, 0, 0);
    saw.forEach((role, i) => slip(node({ x: n.x + (i - (saw.length - 1) / 2) * 76, y: n.y + y + 4, z: n.z, rz: i ? 0.03 : -0.03, a: e, role, n: 1 })));
  }
}
const flat = node({ ui: 1, h: 3 });
function hud(W, H) {
  flat.x = W / 2; flat.s = 1;
  if (title.a > 0) { flat.y = 56 + title.dy; at(flat); const t = T(title.text, G, 27, 1), k = Math.min(1, 340 / t.w), w = (t.w * k) / 2 + 22; nine(-w, -27, w, 27, A.slip, 12, SH, title.a * 0.55, 1, 0, 4, 5); nine(-w, -27, w, 27, A.slip, 12, BONE, title.a, 0, 0); rect((-t.w / 2) * k, 9 - 27 * k, (t.w / 2) * k, 9 + (t.h - 27) * k, t.u, INK, title.a, 0, 0); }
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
  if (t.tap && e.type === 'pointerup' && t.hit(x, y)) use(t);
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
    b.onclick = () => { if (t.id === 'main') { if (ui.on) use(t); } else if (t.tap) use(t); else if (t.hold) { t.open = !t.open; t.hold(t.open, true); } else if (t.pick) t.pick(); };
    host.append(b); if (old === t.id) b.focus();
  }
}

// ---- the lantern follows the finger, and so does the rope's end: both on the next frame
let night = false;
function start(x, y) {
  if (roping) { drag.on = true; drag.tx = x; drag.ty = y; to(rope, { on: 1, r: 0 }, 90); wake(); return; }
  if (!night) return; drag.on = true; drag.tx = x; drag.ty = y; wake(); for (const t of tweens) if (t.o === lantern) t.p = {};
}
function follow() {
  if (!drag.on) return false;
  const k = still.matches ? 1 : 0.6, x = drag.tx - view.w / 2, y = drag.ty - view.h / 2;
  if (roping) { rope.tx += (x - rope.tx) * k; rope.ty += (y - 20 - rope.ty) * k; return true; }
  lantern.x += (x - lantern.x) * k; lantern.y += (y - 10 - lantern.y) * k; return true;
}
const home = () => { if (roping) { if (vote === null || vote === 'none') to(rope, { on: 0, tx: lay.from.x, ty: lay.from.y, r: 0 }, 260); else tie(vote); } else if (!picks.length) to(lantern, lay.rest, 300); };
const tie = (i, ms = 260) => { const g = signAt(friends[i], lay.places[i]); return to(rope, { on: 1, tx: g.x, ty: g.y, r: g.d / 2 + 5 }, ms, E.out); };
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
let moving = false, rested = null, benching = false;
const travel = async (p) => { moving = true; targets = []; speakButtons(); await p; moving = false; hurry = 1; };
const where = (i) => () => lay.places[i].box;
const spin = (c, ms, d) => to(c, { turned: 1 }, ms, E.lin, d);
async function arrive() {
  head('Midnight Village');
  await travel(Promise.all(friends.map((f, i) => { f.drop = -46; f.rz = i % 2 ? 0.16 : -0.16; const d = 200 + i * (900 / K); to(f, { a: 1 }, 120, E.lin, d); to(f, { drop: 0 }, 420, E.out, d); return to(f, { rz: 0 }, 760, E.back, d); })));
  chips.forEach((c, i) => to(c, { a: 1 }, 200, E.lin, i * 60)); show('Start the game');
}
async function play() {
  for (;;) {
    reset(); meter.reset(); wake(); phase('arrive'); await arrive();
    rested ??= meter.rest();
    const t = await choose([button(), ...chips.map((c) => ({ id: 'n' + c.n, say: () => `${c.n} players`, box: () => { const p = P.project(c.x, c.y, 0); return [p[0] - 62, p[1] - 24, 124, 48]; }, get hit() { return inBox(this.box); }, tap: true }))]);
    if (t.id === 'main') break; const n = +t.id.slice(1); if (n !== K + 1) table(n);
  }
  // everyone gets a card, and night falls
  phase('deal'); hide(); to(title, { a: 0, dy: -8 }, 200); chips.forEach((c) => to(c, { a: 0 }, 120));
  const order = [...NAMES.map((_, i) => i), 'me', K, K + 1, K + 2], give = order.map((k, j) => { const c = k === 'me' ? mine : cards[k], s = k === 'me' ? lay.you : k < K ? lay.places[k].card : lay.center[k - K], d = j * (640 / (K + 4)); if (k < K) to(friends[k], { m: 1 }, 300, E.io, d + 60); return to(c, { ...s, rz: 0 }, 380, E.out, d); });
  await travel((async () => {
    await Promise.all(give); lightTo('night', 1400);
    to(moon, place(330, 122, 0.45, 1500, lay.cardCam), 1450, E.io, 60); to(cam, lay.cardCam, 1450, E.io, 60);
    const w = handW(), c0 = { ...cam }; Object.assign(cam, lay.cardCam); const h = near(view.w / 2, 122 + w * 0.67, w)(); Object.assign(cam, c0);
    await to(mine, h, 1450, E.io, 60);
  })());
  // your card
  phase('hold'); head('Your card'); seen = false; show('Hold the card', false); to(ui, { hold: 1 }, 250);
  const main = button(); main.locked = () => { to(ui, { hold: 1 }, 150); };
  await choose([main, holder(mine, () => { if (!seen) { seen = true; show('Ready'); } })]);
  // down to the board
  phase('card-night'); hide(); to(title, { a: 0, dy: -8 }, 160);
  await travel(Promise.all([to(cam, lay.nearCam, 950, E.io), to(moon, place(330, 40, 0.45, 1500, lay.nearCam), 950, E.io), to(mine, { ...lay.you, z: 0, ry: 0 }, 850, E.io)]));
  head('Look at cards'); to(ui, { labels: 1 }, 250); quiet('Choose a card');
  // one choice, with a finger
  phase('night-pick'); night = true;
  const pickCard = (i) => () => {
    const friendly = i < K, was = picks.indexOf(i);
    if (was >= 0) { if (tapped !== i) { settle(); return; } picks.splice(was, 1); } else if (friendly) picks.splice(0, 9, i); else picks.splice(0, 9, ...[...picks.filter((p) => p >= K), i].slice(-2));
    tapped = i; settle();
    const say = [...picks].sort((a, b) => a - b).map((p) => (p < K ? NAMES[p] : SPOTS[p - K]));
    if (!picks.length) quiet('Choose a card'); else if (picks[0] >= K && picks.length < 2) show('Choose 1 more', false); else show('See ' + say.join(' and '));
  };
  const spot = (i) => (i < K ? lay.places[i].card : lay.center[i - K]);
  const settle = () => {
    cards.forEach((c, j) => { const on = picks.includes(j); to(c, { pick: on ? 1 : 0, s: spot(j).s * (on ? 1.1 : 1) }, 220, E.back); if (j < K) to(friends[j], { sel: on ? 1 : 0 }, 200); });
    const p = picks[picks.length - 1]; if (p === undefined) return void home();
    const c = spot(p); to(lantern, { x: c.x + (c.x > 60 ? -25 : 25) * c.s, y: c.y + 22 * c.s, z: -4, s: Math.min(1, 0.62 * c.s) }, 260);
  };
  await choose([button(), ...cards.map((c, i) => thing('p' + i, i < K ? NAMES[i] : SPOTS[i - K], i < K ? where(i) : around(c, 52, 66), { pick: pickCard(i) }))]);
  night = false; to(lantern, lay.rest, 500, E.io);
  const looks = [...picks].sort((a, b) => a - b); hide(); to(ui, { labels: 0 }, 160); to(title, { a: 0 }, 160);
  const two = looks.length > 1, w = two ? 176 : handW();
  await travel(Promise.all(looks.map((i, j) => to(cards[i], near(two ? view.w / 2 + (j - 0.5) * 190 : view.w / 2, 130 + handW() * 0.67, w)({ pick: 0 }), 520, E.io, j * 70))));
  const words = looks.map((i) => (i < K ? NAMES[i] + "'s card" : SPOTS[i - K]));
  head(words.join(' and ')); const sawAll = new Set(); show('Hold the card', false);
  const done = button(); done.locked = () => {};
  await choose([done, ...looks.map((i) => { const h = holder(cards[i], () => { sawAll.add(i); if (sawAll.size === looks.length) show('Ready'); }); h.id = 'look' + i; h.say = () => words[looks.indexOf(i)] + ', hidden. Activate to show.'; return h; })]);
  saw = looks.map((i) => cards[i].role); story = [two ? 'Center cards' : `${NAMES[looks[0]]}'s card`, saw.map((r) => ROLE[r]).join(', ')];
  // dawn: the light comes, the camera steps back to see it and in again, the cards go, the signs grow
  phase('night-talk'); hide(); to(title, { a: 0 }, 160);
  looks.forEach((i) => { const { x, y, s } = spot(i); to(cards[i], { x, y, s, z: 0, ry: 0, pick: 0 }, 460, E.io); });
  friends.forEach((f, i) => { to(f, { sel: 0 }, 200); to(f, { m: 0 }, 480, E.io, 620 + i * (300 / K)); });
  lightTo('day', 2200); sun.a = 1; to(lantern, { lit: 0 }, 900, E.lin, 300); houses.forEach((h, i) => to(h, { win: 0 }, 300, E.lin, 300 + i * 110));
  to(sun, place(88, 132, 0.44, 1500, lay.farCam), 1500, E.out); to(moon, { y: moon.y - 400, a: 0 }, 1200, E.io);
  crows.forEach((c, i) => { c.a = 1; to(c, { x: 420 + i * 50, y: -390 - i * 40 }, 2100, E.soft, i * 110).then(() => { c.a = 0; }); });
  [...cards, mine].forEach((c, i) => to(c, { y: view.h / 2 + 260, rz: i % 2 ? 0.5 : -0.4 }, 620, (t) => t * t, 560 + i * (240 / K)));
  await travel((async () => { await to(cam, { ...lay.farCam, y: lay.farCam.y - 14 }, 1050, E.soft); await to(cam, lay.nearCam, 1150, E.soft); })());
  head('The village wakes');
  // the talk
  phase('talk');
  deck.forEach((d, i) => { const y = d.y; d.y = y - 46; to(d, { y }, 360, E.out, i * (320 / INPLAY.length)); to(d, { a: 1 }, 90, E.lin, i * (320 / INPLAY.length)); });
  env9.y = lay.note.y + 30; to(env9, { a: 1, y: lay.note.y }, 340, E.out, 300);
  const letterT = thing('night', 'My night, sealed. Activate to read.', around(env9, 170, 48), { hold(on, now) { to(env9, { open: on ? 1 : 0 }, 200); if (on && now) $('say').textContent = story.join(': '); } });
  await everyone('Ready to vote', 'Ready ✓', 'ready', [letterT]);
  // the vote: the slips drop, the rope hangs from its nail
  phase('talk-vote'); hide(); to(title, { a: 0 }, 160); lightTo('vote', 900);
  deck.forEach((d, i) => { to(d, { y: view.h / 2 + 150, rz: i % 2 ? 0.7 : -0.6 }, 520, (t) => t * t, i * 24).then(() => { d.a = 0; }); }); to(env9, { y: view.h / 2 + 150, rz: 0.2 }, 480, (t) => t * t, 120).then(() => { env9.a = 0; });
  friends.forEach((f) => to(f, { ready: 0 }, 160)); rope.y -= 60; to(rope, { a: 1 }, 100, E.lin, 420); to(you, { a: 1 }, 160, E.lin, 460); 
  await travel(Promise.all([to(rope, { y: lay.nail.y }, 420, E.back, 420), wait(860)]));
  head('Who dies today?'); quiet('Pick a name');
  phase('vote-pick'); roping = true; rope.tx = lay.from.x; rope.ty = lay.from.y;
  const cast1 = (i) => () => { vote = i; friends.forEach((f, j) => to(f, { sel: j === i ? 1 : 0 }, 200)); if (i === 'none') to(rope, { on: 0, tx: lay.from.x, ty: lay.from.y, r: 0 }, 260); else tie(i); show(i === 'none' ? 'Vote for no one' : 'Vote for ' + NAMES[i]); };
  await choose([button(), ...NAMES.map((n, i) => thing('p' + i, n, where(i), { pick: cast1(i) })), thing('p' + K, 'No one', () => { const q = P.project(rope.x, rope.y, 0); return [q[0] - 50, q[1] - 10, 100, lay.hankH + 10]; }, { pick: cast1('none') })]);
  roping = false; given = true; phase('voted'); await everyone(null, 'Voted ✓', 'voted', []);
  // the end: the rope goes to the one most named, and every card turns up under its sign
  phase('vote-end'); hide(); to(title, { a: 0 }, 160); friends.forEach((f) => to(f, { ready: 0, sel: 0 }, 160));
  cards.forEach((c, i) => { Object.assign(c, { ...W0(205, view.h + 120), z: 0, ry: 0, rz: 0.3, turned: 0, a: 1 }); if (i < K) { Object.assign(c, { s: spot(i).s }); to(c, { ...spot(i), rz: 0 }, 420, E.out, 260 + i * 40); to(friends[i], { m: 1 }, 260, E.io, 300 + i * 40); } });
  await travel((async () => { await tie(0, 520); await wait(300); { const p = lay.places[0].side; to(rope, { tx: p.x, ty: p.y, r: p.d / 2 + 4 }, 300, E.io); } await Promise.all(NAMES.map((_, i) => { to(friends[i], { m: 2 }, 300, E.io, i * 70); return to(cards[i], { ry: Math.PI / 2 }, 170, E.lin, i * 70).then(() => { cards[i].turned = 1; return to(cards[i], { turned: 2 }, 220, E.out); }); })); })());
  head(`${NAMES[0]} hanged`);
  await wait(1400); await rested; await meter.finish(); const ran = meter.result(); played = details(); show('How it ran'); await choose([button()]); hide(); finish(ran);
}
// The others go one by one; you when you like. No wait is added: with your tap the rest follow quickly.
async function everyone(label, after, verb, more) {
  let n = 0, me = !label; const sub = () => `${n} of ${K + 1} ${verb}`;
  if (me) { n = 1; show(after, false, sub()); targets = more; speakButtons(); } else show(label, true, sub());
  const all = (async () => { for (const i of [2, 0, 3, 1, 5, 8, 4, 7, 6].filter((i) => i < K)) { await wait((me ? 1300 : 9000) / K); n++; to(friends[i], { ready: 1 }, 240); show(me ? after : label, !me, sub()); } })();
  if (!me) { await choose([button(), ...more]); me = true; n++; show(after, false, sub()); targets = more; speakButtons(); }
  await all; await wait(350); targets = []; speakButtons();
}
// ---- the speed test: a card moves; a whole board of ten slides in, ready before; then with its words made at that moment; then its pictures too
const MADE = [['one card', 'One card moves'], ['ready', 'Full board, ready before'], ['words', 'Words made at the change'], ['all', 'Words and pictures made at the change']];
async function bench() {
  benching = true; $('end').hidden = true; const was = K + 1; table(10); reset(); allWords(); draw(); await meter.finish(); meter.reset(); await wait(300);
  const full = () => { layout(); L.from = L.to = 'day'; L.t = 1; friends.forEach((f, i) => Object.assign(f, { a: 1, ready: i % 2 })); deck.forEach((d) => { d.a = 1; }); env9.a = 1; lantern.lit = 0; title = { a: 1, dy: 0, text: 'The village wakes' }; Object.assign(ui, { a: 1, dy: 0, label: 'Ready to vote', sub: '4 of 10 ready' }); };
  for (const [name] of MADE) for (let r = 0; r < 3; r++) {
    reset(); Object.assign(cam, lay.nearCam); L.from = L.to = 'day'; title.a = 0;
    if (name === 'one card') { Object.assign(mine, W0(80, view.h * 0.7), { s: 1.6 }); wake(); await wait(200); phase(name); await to(mine, { ...W0(330, view.h * 0.3), rz: 0.4 }, 900, E.io); }
    else { full(); friends.forEach((f) => { f.a = 0; }); deck.forEach((d) => { d.a = 0; }); env9.a = 0; title.a = 0; ui.a = 0; wake(); await wait(260);
      phase(name); const go = to(cam, { x: 1 }, 1, E.lin); if (name !== 'ready') P.forget(name === 'all'); full(); cam.x = -440; await go; cam.x = -440; await to(cam, { x: 0 }, 850, E.out); }
    phase('between'); await wait(180);
  }
  await meter.finish(); const r = meter.result(), rows = MADE.map(([k, s]) => { const m = r.moments.find((m) => m.name === k); return `${s}: ${m.onTime === null ? '' : `${Math.floor(m.onTime)} of 100, `}longest wait ${Math.round(m.worst)} ms`; });
  tested = ['Speed test, each 3 times', first(r, 10), ...rows, meter.text()].join('\n');
  benching = false; $('line').textContent = 'Speed test'; $('fine').innerText = rows.join('\n'); $('end').hidden = false; table(was); reset(); Object.assign(cam, lay.farCam); wake();
}
let tested = '';
let played = '';
function finish(r) {
  $('line').textContent = r.rate.sound ? `${Math.floor(r.whole.onTime)} of 100 frames on time` : meter.line(r); $('fine').textContent = `Longest wait ${Math.round(r.whole.worst)} ms. Screen ${r.rate.hz} a second. ${K + 1} players.${r.rate.sound ? '' : ' This rate is not to be trusted.'}`;
  $('end').hidden = false; $('raw').hidden = true; $('copy').textContent = 'Copy details'; $('again').focus({ preventScroll: true });
}
const first = (r, n) => `page: One World | version: round 2C | players: ${n} | drawn: page's thread | screen: ${r.rate.hz} a second${r.rate.sound ? '' : ' (not to be trusted)'} | longest wait: ${Math.round(r.whole.worst)} ms | on time: ${r.whole.onTime === null ? 'not known' : Math.floor(r.whole.onTime) + ' of 100'}`;
const details = () => [first(meter.result(), K + 1), 'one village, lively board, friends at the sides', meter.text(), `page ${innerWidth}x${innerHeight} at ${devicePixelRatio}, canvas ${canvas.width}x${canvas.height}`, `drawn by: WebGL2, one thread, ${P.chip()}`, `pieces drawn in the last picture: ${P.quads}`, `reduced motion: ${still.matches ? 'on' : 'off'}`, navigator.userAgent].join('\n');
$('copy').onclick = async () => { const s = [played, tested].filter(Boolean).join('\n\n'); try { await navigator.clipboard.writeText(s); $('copy').textContent = 'Copied'; } catch { $('raw').hidden = false; $('raw').value = s; $('raw').select(); } };
$('again').onclick = () => { $('end').hidden = true; play(); };
$('test').onclick = () => bench();

// ---- opening: everything is decoded, drawn once and on the graphics chip before the first picture
function allWords() {
  const was = K + 1, all = [...FIVE, ...TEN].map((w) => w[0]), pairs = ['Left and Middle', 'Left and Right', 'Middle and Right'];
  for (const s of ['Midnight Village', 'Your card', 'Look at cards', 'The village wakes', 'Who dies today?', FIVE[0][0] + ' hanged', TEN[0][0] + ' hanged', ...all.map((n) => n + "'s card"), ...pairs]) T(s, G, 27, 1);
  for (const s of ['Start the game', 'Ready', 'Choose 1 more', 'Ready to vote', 'Ready ✓', 'Voted ✓', 'Vote for no one', ...[...all, ...pairs].map((n) => 'See ' + n), ...all.map((n) => 'Vote for ' + n)]) T(s, G, 20, 1);
  for (const n of [5, 10]) { table(n); layout(); T(`${n} players`, G, 20, 1.2); for (let i = 0; i <= n; i++) { T(`${i} of ${n} ready`, S, 13, 1); T(`${i} of ${n} voted`, S, 13, 1); } for (const role of INPLAY) { const s = slipName({ role, n: count(role) }); T(s, S, s.length > 11 ? 9.6 : 10.4, 1.5); } }
  for (const r in ROLE) { T(ROLE[r], G, LONGR(r) ? 5.4 : 6.4, 5.8); T(ROLE[r], S, ROLE[r].length > 11 ? 9.6 : 10.4, 1.5); }
  T('✓', S, 13, 1.6); T('✓', S, 20, 1.2); T('No one', G, 21, 1.3); T('You', G, 16, 1.2); T('1 player', M, 15, 1); T('or 2 center cards', M, 15, 1); T('Hold', G, 19, 1);
  T("See 1 player's card", M, 2.75, 5.8); T('or 2 center cards.', M, 2.75, 5.8); T('My night', G, 19, 1.3); T('Center cards', G, 15, 1.5); all.forEach((n) => T(n + "'s card", G, 15, 1.5));
  table(was); layout();
}

let sized = 0;
addEventListener('resize', () => { clearTimeout(sized); sized = setTimeout(() => { P.size(); allWords(); layout(); wake(); speakButtons(); }, 60); });
document.addEventListener('visibilitychange', () => { last = 0; if (!document.hidden) wake(); });
(async () => {
  try {
    await Promise.all([...[['Gloock', '400'], ['Figtree', '600'], ['Figtree', '500']].map(([f, w]) => document.fonts.load(`${w} 20px ${f}`)), P.open(canvas, ['a/props.webp', 'a/cards.webp', 'a/board.webp'], wake)]);
    table(location.hash === '#five' ? 5 : 10); reset(); allWords(); for (let i = 0; i < 3; i++) { draw(); await new Promise(requestAnimationFrame); } $('wait').remove(); play();
  } catch (e) { $('waitsay').textContent = 'This browser cannot draw the village.'; console.error(e); }
})();
globalThis.trial = { get ui() { return ui; }, get targets() { return targets.map((t) => ({ id: t.id, box: t.box() })); }, view, cam, meter, get moving() { return moving; }, get running() { return running; }, details, bench, get tested() { return tested; }, L };
}
