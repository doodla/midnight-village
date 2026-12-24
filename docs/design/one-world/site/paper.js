// The paper theatre: one WebGL2 program, one buffer, one draw call a frame.
// Everything is a flat piece of paper standing in a deep box, seen by one camera.
const Paper = (() => {
  const FLOATS = 16, MAX = 2400;
  const VS = `#version 300 es
  layout(location=0) in vec4 p; layout(location=1) in vec2 uv; layout(location=2) in vec4 c;
  layout(location=3) in vec3 w; layout(location=4) in vec3 m;
  out vec2 vUv; out vec4 vC; out vec3 vW; flat out vec3 vM;
  void main(){ gl_Position=p; vUv=uv; vC=c; vW=w; vM=m; }`;
  const FS = `#version 300 es
  precision highp float; precision highp int;
  in vec2 vUv; in vec4 vC; in vec3 vW; flat in vec3 vM; out vec4 o;
  uniform sampler2D t0,t1,t2,t3; uniform vec3 amb, lampC, skyA, skyB, skyC; uniform vec4 lamp, grain; uniform vec3 sun, skyE;
  vec4 tx(vec2 u, float b){ int s=int(vM.x); return s==0?texture(t0,u,b):s==1?texture(t1,u,b):s==2?texture(t2,u,b):texture(t3,u,b); }
  void main(){
    int k=int(vM.y);
    if(k==1){ float a=tx(vUv,1.6).a*vC.a; o=vec4(vC.rgb*a,a); return; }             // a cast shadow
    if(k==2){ float d=length(vUv); float g=max(0.,1.-d); g=g*g*vC.a; o=vec4(vC.rgb*g,0.); return; } // light in the air
    if(k==3){                                                                          // the sky
      float e=clamp(mix(skyE.x,skyE.y,vUv.y),0.,1.); vec3 s=e<.5?mix(skyC,skyB,e*2.):mix(skyB,skyA,e*2.-1.);
      vec2 g=grain.xy+grain.zw*(abs(fract((vW.xy+vec2(0.,skyE.z))/320.)*2.-1.)*.96+.02);
      o=vec4(s*(.62+.45*textureLod(t0,g,1.).r),1.); return; }
    vec4 t=tx(vUv,-.4); vec3 c=t.rgb*vC.rgb;
    if(vM.z>0.){
      vec3 d=lamp.xyz-vW; float r=dot(d,d)/(lamp.w*lamp.w); float f=1./(1.+r*r*1.6+r);
      vec2 dir=normalize(mix(sun.xy,vec2(d.xy),clamp(f*2.*lampC.r,0.,1.))+1e-4);
      vec2 px=1.4/vec2(2048.);                                                         // raking light on the grain
      float re=dot(t.rgb-tx(vUv+vec2(dir.x,dir.y)*px,-.4).rgb,vec3(.8));
      vec3 L=amb*(1.+re*sun.z)+lampC*f*(1.+re*2.4);
      c*=mix(vec3(1.),L,vM.z);
    }
    float a=t.a*vC.a; o=vec4(c*a,a);
  }`;
  let gl, cv, prog, U, buf, vao, tex = [], n = 0, src = [], text, tc, tx = 0, ty = 0, th = 0, words = {}, textDirty = false;
  const data = new Float32Array(MAX * 4 * FLOATS);
  const cam = { x: 0, y: 0, z: 0 };
  const view = { w: 411, h: 800, k: 1, dpr: 1 };
  const env = { amb: [1, 1, 1], lampC: [0, 0, 0], lamp: [0, 0, 0, 260], skyA: [0, 0, 0], skyB: [0, 0, 0], skyC: [0, 0, 0], sun: [-0.7, -0.7, 1], shade: [0.02, 0.02, 0.07, 0.5] };
  const SHEET = [0, 1, 3]; // the third is the words' own
  const F = 1000, skyE = [1, 0, 0];

  function build() {
    gl = cv.getContext('webgl2', { alpha: false, antialias: false, depth: false, stencil: false, powerPreference: 'high-performance', desynchronized: false });
    if (!gl) throw new Error('no webgl2');
    const sh = (t, s) => { const x = gl.createShader(t); gl.shaderSource(x, s); gl.compileShader(x); if (!gl.getShaderParameter(x, gl.COMPILE_STATUS) && !gl.isContextLost()) throw new Error(gl.getShaderInfoLog(x)); return x; };
    prog = gl.createProgram();
    gl.attachShader(prog, sh(gl.VERTEX_SHADER, VS)); gl.attachShader(prog, sh(gl.FRAGMENT_SHADER, FS)); gl.linkProgram(prog); gl.useProgram(prog);
    U = Object.fromEntries(['t0', 't1', 't2', 't3', 'amb', 'lamp', 'lampC', 'skyA', 'skyB', 'skyC', 'sun', 'grain', 'skyE'].map((k) => [k, gl.getUniformLocation(prog, k)]));
    vao = gl.createVertexArray(); gl.bindVertexArray(vao);
    buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, buf); gl.bufferData(gl.ARRAY_BUFFER, data.byteLength, gl.DYNAMIC_DRAW);
    let off = 0;
    [4, 2, 4, 3, 3].forEach((s, i) => { gl.enableVertexAttribArray(i); gl.vertexAttribPointer(i, s, gl.FLOAT, false, FLOATS * 4, off * 4); off += s; });
    const ix = new Uint16Array(MAX * 6);
    for (let i = 0; i < MAX; i++) ix.set([0, 1, 2, 2, 1, 3].map((v) => v + i * 4), i * 6);
    gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, ix, gl.STATIC_DRAW);
    gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); gl.disable(gl.DEPTH_TEST);
    gl.uniform1i(U.t0, 0); gl.uniform1i(U.t1, 1); gl.uniform1i(U.t2, 2); gl.uniform1i(U.t3, 3);
    const g = ATLAS.paper; gl.uniform4f(U.grain, g[1] / 2048, g[2] / 2048, g[3] / 2048, g[4] / 2048);
    tex = [0, 1, 2, 3].map((i) => {
      const t = gl.createTexture(); gl.activeTexture(gl.TEXTURE0 + i); gl.bindTexture(gl.TEXTURE_2D, t);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      return t;
    });
    // Straight (not premultiplied) pictures: the paper's colour runs on under the clear pixels, so small sizes keep clean edges.
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
    src.forEach((im, i) => { gl.activeTexture(gl.TEXTURE0 + SHEET[i]); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, im); gl.generateMipmap(gl.TEXTURE_2D); });
    textDirty = true;
  }

  // The fair test: as if nothing had been made before. Words go, and with `pictures` the sheets are sent to the graphics chip again.
  function forget(pictures) { clearWords(); textDirty = true; if (pictures) src.forEach((im, i) => { gl.activeTexture(gl.TEXTURE0 + SHEET[i]); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, im); gl.generateMipmap(gl.TEXTURE_2D); }); }
  const TW = 2048;
  function clearWords() { words = {}; tx = ty = th = 0; tc.clearRect(0, 0, TW, TW); }
  // A word is drawn once, at the largest size it is ever shown, then it is one more piece of paper.
  function word(s, font, size, scale = 1) {
    const id = s + '|' + font + '|' + size + '|' + scale;
    if (words[id]) return words[id];
    const px = size * view.k * view.dpr * scale, [fam, wt] = font.split('|'), css = `${wt || ''}${px}px ${fam}, serif`;
    tc.font = css; tc.textBaseline = 'alphabetic'; tc.fillStyle = '#fff';
    const m = tc.measureText(s), pad = 4, w = Math.ceil(m.width) + pad * 2, h = Math.ceil(px * 1.35) + pad;
    if (tx + w > TW) { tx = 0; ty += th; th = 0; }
    if (ty + h > TW) { clearWords(); tc.font = css; tc.fillStyle = '#fff'; }
    tc.fillText(s, tx + pad, ty + pad + px * 0.98);
    const r = (words[id] = { u: [2, tx, ty, w, h], w: w / (view.k * view.dpr * scale), h: h / (view.k * view.dpr * scale) });
    tx += w + 4; th = Math.max(th, h + 4); textDirty = true;
    return r;
  }

  function size() {
    const r = cv.getBoundingClientRect(), dpr = Math.min(devicePixelRatio || 1, 3);
    cv.width = Math.round(r.width * dpr); cv.height = Math.round(r.height * dpr);
    view.dpr = dpr; view.k = r.width / 411; view.w = 411; view.h = r.height / view.k;
    clearWords();
  }

  // ---- drawing: node = {x,y,z,s,rx,ry,rz,a,ui}; local rectangles go through it.
  let sx, cx, sy, cy, sz, cz, N;
  function at(node) {
    N = node; sx = Math.sin(node.rx || 0); cx = Math.cos(node.rx || 0); sy = Math.sin(node.ry || 0); cy = Math.cos(node.ry || 0); sz = Math.sin(node.rz || 0); cz = Math.cos(node.rz || 0);
  }
  function put(i, lx, ly, u, v, r, g, b, a, sheet, mode, lit, ox, oy) {
    lx *= N.s; ly *= N.s;
    let x = lx * cz - ly * sz, y = lx * sz + ly * cz, z = 0;
    const y2 = y * cx; z = -y * sx;                 // leaning back: the top goes away
    const x2 = x * cy; z += x * sy;
    x = N.x + x2 + ox; y = N.y + y2 + oy; z = N.z + z;
    let X, Y, W;
    if (N.ui) { X = x / (view.w / 2) - 1; Y = 1 - y / (view.h / 2); W = 1; }
    else { const d = Math.max(20, F + z - cam.z); W = d / F; X = (x - cam.x) / (view.w / 2); Y = -(y - cam.y) / (view.h / 2); }
    const o = i * FLOATS;
    data[o] = X; data[o + 1] = Y; data[o + 2] = 0; data[o + 3] = W; data[o + 4] = u; data[o + 5] = v;
    data[o + 6] = r; data[o + 7] = g; data[o + 8] = b; data[o + 9] = a; data[o + 10] = x; data[o + 11] = y; data[o + 12] = z;
    data[o + 13] = sheet; data[o + 14] = mode; data[o + 15] = lit;
  }
  function rect(x0, y0, x1, y1, u, c, a, mode, lit, ox = 0, oy = 0, uv) {
    if (n >= MAX || a <= 0.003) return;
    let u0 = 0, v0 = 0, u1 = 1, v1 = 1, sh = 0;
    if (mode === 2) { u0 = v0 = -1; } else if (mode !== 3) {
      sh = u[0]; const q = uv || [0, 0, 1, 1];
      u0 = (u[1] + q[0] * u[3]) / 2048; v0 = (u[2] + q[1] * u[4]) / 2048; u1 = (u[1] + q[2] * u[3]) / 2048; v1 = (u[2] + q[3] * u[4]) / 2048;
    }
    const i = n * 4; n++;
    put(i, x0, y0, u0, v0, c[0], c[1], c[2], a, sh, mode, lit, ox, oy);
    put(i + 1, x1, y0, u1, v0, c[0], c[1], c[2], a, sh, mode, lit, ox, oy);
    put(i + 2, x0, y1, u0, v1, c[0], c[1], c[2], a, sh, mode, lit, ox, oy);
    put(i + 3, x1, y1, u1, v1, c[0], c[1], c[2], a, sh, mode, lit, ox, oy);
  }
  // Paper of any size from one torn slip: its corners keep their size.
  function nine(x0, y0, x1, y1, u, e, c, a, mode, lit, ox, oy) {
    const ex = 0.09, ey = 0.36, X = [x0, x0 + e, x1 - e, x1], Y = [y0, y0 + e, y1 - e, y1], A = [0, ex, 1 - ex, 1], B = [0, ey, 1 - ey, 1];
    for (let j = 0; j < 3; j++) for (let i = 0; i < 3; i++) rect(X[i], Y[j], X[i + 1], Y[j + 1], u, c, a, mode, lit, ox, oy, [A[i], B[j], A[i + 1], B[j + 1]]);
  }
  // Which way a piece throws its shadow: away from the lamp when it is near, else from the sky's light.
  const out = [0, 0];
  function cast(node, h) {
    let dx = -env.sun[0], dy = -env.sun[1];
    if (!node.ui) {
      const lx = node.x - env.lamp[0], ly = node.y - env.lamp[1], l = Math.hypot(lx, ly) + 1, f = Math.min(1, env.lampC[0] * Math.exp(-l / 260));
      dx = dx * (1 - f) + (lx / l) * f; dy = dy * (1 - f) + (ly / l) * f;
    }
    out[0] = dx * h; out[1] = dy * h; return out;
  }
  function begin() { n = 0; }
  function end() {
    if (gl.isContextLost()) return;
    if (textDirty) { gl.activeTexture(gl.TEXTURE2); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, text); gl.generateMipmap(gl.TEXTURE_2D); textDirty = false; }
    gl.viewport(0, 0, cv.width, cv.height);
    gl.uniform3fv(U.amb, env.amb); gl.uniform4fv(U.lamp, env.lamp); gl.uniform3fv(U.lampC, env.lampC); gl.uniform3fv(U.sun, env.sun);
    gl.uniform3fv(U.skyA, env.skyA); gl.uniform3fv(U.skyE, skyE); gl.uniform3fv(U.skyB, env.skyB); gl.uniform3fv(U.skyC, env.skyC);
    gl.bufferSubData(gl.ARRAY_BUFFER, 0, data, 0, n * 4 * FLOATS);
    gl.drawElements(gl.TRIANGLES, n * 6, gl.UNSIGNED_SHORT, 0);
  }
  const project = (x, y, z) => { const s = F / Math.max(20, F + z - cam.z); return [view.w / 2 + (x - cam.x) * s, view.h / 2 + (y - cam.y) * s, s]; };
  return {
    async open(canvas, files, onLost) {
      cv = canvas; text = document.createElement('canvas'); text.width = text.height = TW; tc = text.getContext('2d', { willReadFrequently: true });
      src = await Promise.all(files.map(async (f) => createImageBitmap(await (await fetch(f)).blob(), { premultiplyAlpha: 'none', colorSpaceConversion: 'none' })));
      size(); build();
      cv.addEventListener('webglcontextlost', (e) => e.preventDefault());
      cv.addEventListener('webglcontextrestored', () => { build(); onLost(); });
    },
    size, word, forget, at, sky(a, b, c) { skyE[0] = a; skyE[1] = b; skyE[2] = c; }, rect, nine, cast, begin, end, project, cam, view, env, F,
    get quads() { return n; },
    chip() { const x = gl.getExtension('WEBGL_debug_renderer_info'); return x ? gl.getParameter(x.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER); },
  };
})();
