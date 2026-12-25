"""The page scripts of `just hill` (hill_game.py), beside page_probe's own.

- NOTES, in every timed game: when the app asked the browser for a frame, when it handed
  its drawing thread a picture (`posts`), when that picture came back drawn, and each
  picture file it decoded. A few entries a frame: they time nothing themselves.
- COUNTS, in a counting game only (it slows every drawing call): what each frame handed
  to be drawn holds. Flutter keeps pictures and draws them again inside others, so each
  kept one is counted every time a frame shows it.
- UPLOADS, in a counting game too, inside the drawing thread: each texture handed to the
  graphics side (pictures, letters), its bytes worked out from its size. Shapes go over in
  buffers, which are not counted.
"""

NOTES = r"""
(() => {
  const H = window.__hill = {asks: [], posts: [], drawn: [], decodes: []};
  const raf = window.requestAnimationFrame.bind(window);
  window.requestAnimationFrame = function hillAsks(cb) {
    H.asks.push(performance.now()); return raf(cb); };
  const says = (data, word) =>
    !!data && typeof data === 'object' && Object.values(data).includes(word);
  const heard = new WeakSet(), post = Worker.prototype.postMessage;
  Worker.prototype.postMessage = function hillPosts(data, ...rest) {
    if (!heard.has(this)) {
      heard.add(this);
      this.addEventListener('message', function hillDrawn(e) {
        if (says(e.data, 'onRenderComplete')) H.drawn.push(performance.now()); });
    }
    if (says(data, 'renderPictures')) H.posts.push(performance.now());
    return post.call(this, data, ...rest);
  };
  if (!window.ImageDecoder) { H.decodes = null; return; }
  const decode = window.ImageDecoder.prototype.decode;
  window.ImageDecoder.prototype.decode = function hillDecodes(...args) {
    const from = performance.now();
    return decode.apply(this, args).then((r) => {
      H.decodes.push([from, performance.now(), r.image.codedWidth, r.image.codedHeight]);
      return r; });
  };
})();
"""

# `pictures`: image draws. `strokes`: a line, or any shape whose paint is a stroke.
# `draws`: every call that draws, those among them.
COUNTS = r"""
(() => {
  const out = window.__hillDrawn = [];
  const PAINT_AT = {drawLine: 5, drawPaint: 1, drawRect: 2, drawRRect: 2, drawDRRect: 3,
    drawOval: 2, drawCircle: 4, drawArc: 5, drawPath: 2, drawPoints: 4, drawVertices: 3};
  const none = () => ({layers: 0, strokes: 0, clips: 0, pictures: 0, draws: 0});
  const add = (to, from) => { for (const k in from) to[k] += from[k]; };
  const strokes = new Map(), canvases = new Map(), recorders = new Map(), kept = new Map();
  const on = (canvas) => canvases.get(canvas) || none();
  const wrapped = (name, real, memory) => {
    if (name === 'paint_create') return (...a) => {
      const paint = real(...a); strokes.set(paint, a[3] === 1); return paint; };
    if (name === 'pictureRecorder_beginRecording') return (...a) => {
      const canvas = real(...a), counts = none();
      canvases.set(canvas, counts); recorders.set(a[0], counts); return canvas; };
    if (name === 'pictureRecorder_endRecording') return (...a) => {
      const picture = real(...a); kept.set(picture, recorders.get(a[0]) || none());
      return picture; };
    if (name === 'surface_renderPictures') return (...a) => {
      const all = none(), handles = new Uint32Array(memory.buffer, a[1], a[2]);
      for (const h of handles) add(all, kept.get(h) || none());
      out.push([performance.now(), all]);
      return real(...a); };
    if (name === 'canvas_drawPicture') return (...a) => {
      add(on(a[0]), kept.get(a[1]) || none()); return real(...a); };
    if (name === 'canvas_saveLayer') return (...a) => { on(a[0]).layers++; return real(...a); };
    if (name.startsWith('canvas_clip')) return (...a) => { on(a[0]).clips++; return real(...a); };
    if (name.startsWith('canvas_draw')) {
      const kind = name.slice(7), at = PAINT_AT[kind];
      return (...a) => {
        const c = on(a[0]);
        c.draws++;
        if (kind.startsWith('drawImage') || kind === 'drawAtlas') c.pictures++;
        else if (kind === 'drawLine' || (at && strokes.get(a[at]))) c.strokes++;
        return real(...a); };
    }
    return null;
  };
  const start = WebAssembly.instantiate;
  WebAssembly.instantiate = function hillCounts(module, imports, ...rest) {
    if (imports && imports.skwasm) {
      const skwasm = {};
      for (const name in imports.skwasm) {
        const real = imports.skwasm[name];
        skwasm[name] = (typeof real === 'function' && wrapped(name, real, imports.ffi.memory)) || real;
      }
      imports = {...imports, skwasm};
    }
    return start.call(this, module, imports, ...rest);
  };
})();
"""

UPLOADS = r"""
() => {
  if (self.__hillUploads) return;
  const out = self.__hillUploads = [];
  const CHANNELS = {0x1903: 1, 0x1906: 1, 0x1909: 1, 0x8227: 2, 0x1907: 3};
  const EACH = {0x1401: 1, 0x1406: 4};
  const at = () => performance.timeOrigin + performance.now();
  const wrap = (name, wide) => {
    const real = WebGL2RenderingContext.prototype[name];
    WebGL2RenderingContext.prototype[name] = function (...a) {
      if (a.length < 9) {
        const from = a.at(-1);
        out.push([at(), (from.displayWidth || from.width) * (from.displayHeight || from.height) * 4]);
      } else if (a[8] && typeof a[8] === 'object') {
        out.push([at(), a[wide] * a[wide + 1] * (CHANNELS[a[6]] || 4) * (EACH[a[7]] || 2)]);
      }
      return real.apply(this, a);
    };
  };
  wrap('texImage2D', 3); wrap('texSubImage2D', 4);
}
"""
