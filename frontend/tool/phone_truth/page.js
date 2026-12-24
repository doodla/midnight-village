// The page around the app: it says in one line what to touch, and saves how each run went by itself,
// one row a run (saver.js), while the app stands still: writing costs time too.
'use strict';
(function () {
  const SAYS = {
    open: 'The vote comes in a moment.',
    table: 'Friends are arriving.',
    deal: 'The cards are dealt.',
    hold: 'Hold your card, then let go.',
    night: 'Night: pick Cleo.',
    talk: 'Morning. The talk begins.',
    vote: 'Vote for Cleo.',
    end: 'The end board.',
    over: 'Done.',
  };
  const STAGE = { open: 'talk', over: 'played to the end' };
  const started = performance.now();
  const errors = [];
  const steps = [];
  const workers = [];
  const find = (id) => document.getElementById(id);
  let firstFrame = null;
  let canvas = null;
  let way = null;
  let unsaved = false;

  const attempt = (read) => {
    try { return read(); } catch (error) { return `refused (${error.name})`; }
  };

  function drawer() {
    const files = performance.getEntriesByType('resource').map((entry) => new URL(entry.name).pathname);
    const name = ['skwasm.wasm', 'skwasm_heavy.wasm', 'canvaskit.wasm'].find((file) => files.some((f) => f.endsWith(file)));
    return `${name ?? 'nothing yet'}, ${workers.length ? `workers: ${workers.join(', ')}` : 'one thread'}, ${chip}`;
  }

  const chip = attempt(() => {
    const gl = document.createElement('canvas').getContext('webgl2');
    if (!gl) return 'no WebGL 2';
    const info = gl.getExtension('WEBGL_debug_renderer_info');
    const name = gl.getParameter(info ? info.UNMASKED_RENDERER_WEBGL : gl.RENDERER);
    gl.getExtension('WEBGL_lose_context')?.loseContext();
    return name;
  });

  // Each run gets a fresh page. The window's name outlives a reload, also where the page is given no
  // storage. A later run finds the phone warm, so each row says which one it was.
  const before = attempt(() => JSON.parse(self.name));
  const run = (before?.truthRun ?? 0) + 1;
  self.name = JSON.stringify({ truthRun: run - 1 });

  const tenth = (value) => (value === null ? null : Math.round(value * 10) / 10);
  const told = (m) => ({
    name: m.name, shown: m.shown, missed: m.missed, onTime: tenth(m.onTime), over50: m.over50,
    longestGapMs: tenth(m.worst), touches: m.touch.count, touchMs: tenth(m.touch.median),
    longestTouchMs: tenth(m.touch.worst), unanswered: m.touch.unanswered, scriptMs: tenth(m.script.median),
    longestScriptMs: tenth(m.script.worst), hidden: m.hidden,
  });

  function row() {
    unsaved = false;
    const { rate, whole, moments } = meter.result();
    const { name, ...all } = told(whole);
    const starts = moving.starts();
    return {
      way,
      version: `the real app, built from ${self.truthAbout.built[way]}`,
      run,
      players: self.truthAbout.players,
      screenHz: rate.hz,
      screenHzSound: rate.sound,
      screenChanged: rate.changed,
      medianGapMs: tenth(rate.running),
      ...all,
      moments: moments.map((moment) => ({
        ...told(moment),
        firstPictureMs: tenth(starts[moment.name]?.first ?? null),
        laterPicturesMs: tenth(starts[moment.name]?.later ?? null),
      })),
      size: `${innerWidth}x${innerHeight} at ${devicePixelRatio}`,
      canvas: canvas && `${canvas.width}x${canvas.height}`,
      drawnBy: drawer(),
      firstFrameMs: firstFrame,
      steps: steps.join(' '),
      errors: errors.slice(0, 5).map((error) => error.slice(0, 500)),
      reducedMotion: matchMedia('(prefers-reduced-motion: reduce)').matches,
      browser: navigator.userAgent,
    };
  }
  const saver = Saver(row, 'Midnight Village, today and new');

  function stage(name) {
    saver.stage(name);
    unsaved = true;
    if (moving.still()) saver.quiet();
  }

  // The screen's own rate, from the browser's frames while nothing is drawn; asked until it is sound.
  let asking = false;
  async function askRate() {
    if (asking || meter.result().rate.sound) return;
    asking = true;
    await meter.rest();
    asking = false;
    unsaved = true;
    if (way && moving.still()) saver.quiet();
  }

  moving.onMoment = stage;
  moving.onMoving = saver.moving;
  moving.onStill = () => {
    if (!way) return;
    if (unsaved) saver.quiet();
    askRate();
  };

  // The engine puts each finished picture on the visible canvas here, whichever thread drew it
  // (compositing/render_canvas.dart, `RenderCanvas.render`).
  const handOver = ImageBitmapRenderingContext.prototype.transferFromImageBitmap;
  ImageBitmapRenderingContext.prototype.transferFromImageBitmap = function transferFromImageBitmap(bitmap) {
    handOver.call(this, bitmap);
    if (!bitmap || !(this.canvas instanceof HTMLCanvasElement)) return;
    canvas = this.canvas;
    moving.picture();
  };

  const failed = (what) => {
    errors.push(what);
    unsaved = true;
    if (way && !firstFrame) find('line').textContent = 'This browser cannot play it.';
    if (way && moving.still()) saver.quiet();
  };
  const words = (error) => (error && (error.stack || error.message)) || String(error);

  addEventListener('error', (event) => {
    const at = event.target !== self && (event.target?.src || event.target?.href);
    failed(at ? `did not load: ${at}` : `${event.message}\n${words(event.error)}`);
  }, true);
  addEventListener('unhandledrejection', (event) => failed(words(event.reason)));
  addEventListener('securitypolicyviolation', (event) => {
    failed(`policy: ${event.violatedDirective} refused ${event.blockedURI}`);
  });
  const complain = console.error;
  console.error = (...said) => {
    failed(said.map(words).join(' '));
    complain.apply(console, said);
  };

  // The app's own field numbers have no server to go to.
  Navigator.prototype.sendBeacon = () => false;

  const RealWorker = self.Worker;
  if (RealWorker) {
    self.Worker = class Worker extends RealWorker {
      constructor(url, how) {
        super(url, how);
        workers.push(how?.name || String(url).split(':')[0]);
      }
    };
  }

  addEventListener('flutter-first-frame', () => {
    firstFrame = Math.round(performance.now() - started);
  }, { once: true });

  self.truthSaid = (step) => {
    steps.push(`${step}@${((performance.now() - started) / 1000).toFixed(1)}`);
    moving.step(step);
    if (STAGE[step]) stage(STAGE[step]);
    find('line').textContent = SAYS[step];
    find('end').hidden = step !== 'over';
  };
  self.truthFailed = (error) => failed(words(error));
  self.truthFacts = () => row();

  function play(chosen) {
    way = chosen;
    self.name = JSON.stringify({ truthRun: run });
    find('start').hidden = true;
    find('line').textContent = 'Opening';
    for (const button of document.querySelectorAll('[data-way]')) {
      button.setAttribute('aria-pressed', String(button.dataset.way === way));
    }
    saver.begin();
    unsaved = true;
    saver.quiet();
    self.truthStart(way).catch(self.truthFailed);
  }

  function choose(chosen) {
    if (!way) return play(chosen);
    self.name = JSON.stringify({ truthRun: run, truthNext: chosen });
    return location.reload();
  }
  for (const button of document.querySelectorAll('[data-way]')) {
    button.addEventListener('click', () => choose(button.dataset.way));
  }
  find('again').addEventListener('click', () => choose(way));

  addEventListener('load', () => {
    askRate();
    if (before?.truthNext) play(before.truthNext);
  });
})();
