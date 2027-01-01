// Runs in front of the app's drawing thread (programs_page.js puts it there): every graphics
// program made, and for each picture drawn, which programs drew it.
(() => {
  const P = WebGL2RenderingContext.prototype;
  const programs = [], pictures = [];
  const texts = new WeakMap(), attached = new WeakMap(), known = new WeakMap();
  let picture = null, used = null, blends = false, blend = '';
  const now = () => performance.timeOrigin + performance.now();
  addEventListener('message', (e) => {
    const words = e.data && typeof e.data === 'object' ? Object.values(e.data) : [];
    const page = words.includes('renderPictures');
    if (!page && !words.includes('rasterizeImage')) return;
    picture = {page, at: now(), ms: 0, made: [], used: new Set()};
    pictures.push(picture);
  });
  const wrap = (name, f) => { const real = P[name]; P[name] = function (...a) { return f.call(this, real, a); }; };
  // The calls in which a thread may wait for a program to be built.
  const timed = (real, on, a) => { const s = performance.now(); const r = real.apply(on, a);
    if (picture) picture.ms += performance.now() - s; return r; };
  for (const name of ['compileShader', 'getProgramParameter', 'getProgramInfoLog', 'getUniformLocation', 'getAttribLocation'])
    wrap(name, function (real, a) { return timed(real, this, a); });
  wrap('shaderSource', function (real, a) { texts.set(a[0], a[1]); return timed(real, this, a); });
  wrap('attachShader', function (real, a) { attached.set(a[0], (attached.get(a[0]) || '') + texts.get(a[1])); return real.apply(this, a); });
  wrap('linkProgram', function (real, a) {
    known.set(a[0], programs.length);
    programs.push({text: attached.get(a[0]), blend: null});
    if (picture) picture.made.push(programs.length - 1);
    return timed(real, this, a);
  });
  wrap('useProgram', function (real, a) { used = a[0] ? known.get(a[0]) : null; return real.apply(this, a); });
  wrap('enable', function (real, a) { if (a[0] === 0x0BE2) blends = true; return real.apply(this, a); });
  wrap('disable', function (real, a) { if (a[0] === 0x0BE2) blends = false; return real.apply(this, a); });
  wrap('blendFunc', function (real, a) { blend = a.join(','); return real.apply(this, a); });
  for (const name of ['drawArrays', 'drawElements', 'drawArraysInstanced', 'drawElementsInstanced', 'drawRangeElements'])
    wrap(name, function (real, a) {
      if (used != null) { if (picture) picture.used.add(used); programs[used].blend ??= blends ? blend : 'off'; }
      return timed(real, this, a);
    });
  // Ends once no picture has begun for `ms`.
  self.__pfQuiet = async (ms) => {
    for (let left = ms; left > 0; left = (pictures.at(-1)?.at ?? 0) + ms - now())
      await new Promise((done) => setTimeout(done, left));
    return pictures.length;
  };
  self.__pfTold = () => pictures.length && ({programs, pictures: pictures.map((p) => ({...p, used: [...p.used]}))});
})();
