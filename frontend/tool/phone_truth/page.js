// The page around the app: it lets nothing leave for another address, says in one line what to
// touch, and writes under the app how it ran and what the browser gave it (never what was assumed).
// It writes only while the app stands still: writing costs time too.
'use strict';
(function () {
  const HOME = new URL('.', document.baseURI).href;
  const SAYS = {
    table: 'Friends are arriving. Nothing to do yet.',
    deal: 'The cards are dealt.',
    hold: 'Hold your card to look at it, then let go.',
    night: 'Night: pick Cleo.',
    talk: 'Morning. The talk begins.',
    vote: 'Vote for Cleo.',
    end: 'The end board.',
    slide: 'A whole screen slides in.',
    over: 'Now one card, alone.',
    card: 'One card moves, alone.',
    done: 'Done.',
  };
  const started = performance.now();
  const errors = [];
  const steps = [];
  const workers = [];
  let firstFrame = null;
  let game = null;
  let closing = false;

  const attempt = (read) => {
    try { return read(); } catch (error) { return `refused (${error.name})`; }
  };

  function facts() {
    const files = performance.getEntriesByType('resource').map((entry) => entry.name);
    const loaded = (name) => files.some((file) => new URL(file).pathname.endsWith(name));
    const drawer = ['skwasm.wasm', 'skwasm_heavy.wasm', 'canvaskit.wasm'].filter(loaded);
    return [
      `origin ${self.origin} | in a frame ${self !== self.top} | secure ${isSecureContext}`,
      `crossOriginIsolated ${self.crossOriginIsolated} | SharedArrayBuffer ${typeof SharedArrayBuffer}`,
      `app ${loaded('main.dart.wasm') ? 'WebAssembly' : loaded('main.dart.js') ? 'JavaScript' : 'not loaded'}`
        + ` | drawn by ${drawer.join(', ') || 'nothing yet'} | workers started ${workers.length}`
        + `${workers.length ? ` (${workers.join(', ')})` : ''}`,
      `localStorage ${attempt(() => { localStorage.setItem('truth', '1'); localStorage.removeItem('truth'); return 'works'; })}`
        + ` | graphics ${attempt(graphics)}`,
      `screen ${innerWidth}x${innerHeight} at ${devicePixelRatio} | first picture ${firstFrame ?? 'not yet'}`
        + ` | steps ${steps.join(' ') || 'none'}`,
      navigator.userAgent,
      errors.length ? `errors ${errors.length}:\n${errors.join('\n')}` : 'errors none',
    ].join('\n');
  }

  let gpu = null;
  function graphics() {
    if (gpu) return gpu;
    const gl = document.createElement('canvas').getContext('webgl2');
    if (!gl) return (gpu = 'no WebGL 2');
    const info = gl.getExtension('WEBGL_debug_renderer_info');
    gpu = gl.getParameter(info ? info.UNMASKED_RENDERER_WEBGL : gl.RENDERER);
    gl.getExtension('WEBGL_lose_context')?.loseContext();
    return gpu;
  }

  /** The first line of what is copied: the other look's page writes the same one, so keep its words. */
  function head({ rate, whole } = meter.result()) {
    const { version, players } = self.truthAbout;
    return [
      "page: today's game",
      `version: ${version}`,
      `players: ${players}`,
      `drawn: ${workers.length ? 'worker' : "page's thread"}`,
      `screen: ${rate.sound ? `${rate.hz} a second` : 'could not tell'}`,
      `longest wait: ${whole.worst === null ? 'nothing moved' : `${Math.round(whole.worst)} ms`}`,
      `on time: ${whole.onTime === null ? 'could not tell' : `${Math.floor(whole.onTime)} of 100`}`,
    ].join(' | ');
  }

  const ms = (value) => `${Math.round(value)}`;

  /** Building at a change (its first picture) apart from moving what is built (the later ones). */
  function starts(waits) {
    const rows = Object.entries(waits).map(([name, { first, later }]) => [name, ms(first), ms(later)]);
    return [['longest wait, ms', 'first picture', 'later ones'], ...rows]
      .map(([name, first, later]) => `${name.padEnd(18)}${first.padEnd(15)}${later}`).join('\n');
  }

  const DRAWN = {
    worker: "Drawn by a second thread beside the page's own, as when you really play.",
    page: "Drawn on the page's own thread, so drawing and the game wait for each other. When you really play, a second thread draws.",
  };

  const SMOOTH = 95;
  const MOSTLY = 80;
  const MOMENT = {
    table: 'as friends arrived', deal: 'as the cards were dealt', hold: 'as you held your card',
    'card-night': 'as night came', 'night-pick': 'as you picked at night', 'night-talk': 'as morning came',
    'talk-vote': 'as the vote came', 'vote-pick': 'as you voted', 'vote-end': 'as the end board came',
  };

  /** How it ran, for someone who reads no numbers. */
  function plain(played, card) {
    const share = played.whole.onTime;
    if (share === null) return "This phone would not say how fast its screen is. The waits below still count.";
    const ran = share >= SMOOTH ? 'The game ran smoothly.'
      : share >= MOSTLY ? 'The game ran mostly smoothly.' : 'The game stuttered.';
    const longest = played.moments.reduce((a, b) => ((b.worst ?? 0) > (a.worst ?? 0) ? b : a));
    const stood = `The longest wait was ${(longest.worst / 1000).toFixed(2)} seconds, ${MOMENT[longest.name]}.`;
    if (!card || card.onTime === null) return `${ran} ${stood}`;
    const alone = card.onTime >= SMOOTH ? 'One card alone moved smoothly.' : 'One card alone did not move smoothly either.';
    return `${ran} ${stood} ${alone}`;
  }

  function write() {
    if (!moving.still() || !self.truthAbout) return;
    const played = game ?? { result: meter.result(), text: meter.text(), starts: moving.starts() };
    const card = game && meter.result().moments.find(({ name }) => name === 'card');
    document.getElementById('plain').textContent = plain(played.result, card);
    document.getElementById('score').textContent = head(played.result);
    document.getElementById('facts').textContent = [
      `${played.text}\n\n${starts(played.starts)}`,
      ...(card ? [`One card alone:\n${meter.text()}\n\n${starts(moving.starts())}`] : []),
      DRAWN[workers.length ? 'worker' : 'page'],
      facts(),
    ].join('\n\n');
  }
  const result = document.getElementById('result');
  let shown = false;
  function showResult() {
    if (shown) return;
    shown = true;
    result.hidden = false;
  }
  document.getElementById('again').addEventListener('click', () => location.reload());
  document.getElementById('hide').addEventListener('click', () => { result.hidden = true; });
  document.getElementById('copy').addEventListener('click', (event) => {
    const words = `${document.getElementById('score').textContent}\n\n${document.getElementById('facts').textContent}`;
    navigator.clipboard.writeText(words).then(
      () => { event.target.textContent = 'Copied'; },
      () => { getSelection().selectAllChildren(document.getElementById('facts')); },
    );
  });

  /** The game is over: its numbers are put aside, and the one card is counted from nothing. */
  async function gameOver() {
    closing = true;
    game = { result: await meter.finish(), text: meter.text(), starts: moving.starts() };
    self.truthRan = game.result;
    moving.reset();
    self.truthCard();
  }

  function atRest() {
    write();
    const last = steps.at(-1)?.split('@')[0];
    if (last === 'over' && !closing && self.truthCard) gameOver().catch(self.truthFailed);
    if (last === 'done') showResult();
  }
  moving.onStill = atRest;

  // The engine puts each finished picture on the visible canvas here, whichever thread drew it
  // (compositing/render_canvas.dart, `RenderCanvas.render`).
  const handOver = ImageBitmapRenderingContext.prototype.transferFromImageBitmap;
  ImageBitmapRenderingContext.prototype.transferFromImageBitmap = function transferFromImageBitmap(bitmap) {
    handOver.call(this, bitmap);
    if (bitmap && this.canvas instanceof HTMLCanvasElement) moving.picture();
  };

  const failed = (what) => {
    errors.push(what);
    write();
    if (errors.length === 1 && !firstFrame) showResult();
  };
  const told = (error) => (error && (error.stack || error.message)) || String(error);

  addEventListener('error', (event) => {
    const at = event.target !== self && (event.target?.src || event.target?.href);
    failed(at ? `did not load: ${at}` : `${event.message}\n${told(event.error)}`);
  }, true);
  addEventListener('unhandledrejection', (event) => failed(told(event.reason)));
  addEventListener('securitypolicyviolation', (event) => {
    failed(`policy: ${event.violatedDirective} refused ${event.blockedURI}`);
  });
  const complain = console.error;
  console.error = (...words) => {
    failed(words.map(told).join(' '));
    complain.apply(console, words);
  };

  const inside = (address) => {
    const url = new URL(address, document.baseURI).href;
    if (url.startsWith(HOME) || url.startsWith('blob:') || url.startsWith('data:')) return;
    failed(`stopped a request to ${url}`);
    throw new TypeError(`This page asks no other address: ${url}`);
  };
  const fetched = self.fetch.bind(self);
  self.fetch = async (what, how) => {
    inside(what instanceof Request ? what.url : what);
    return fetched(what, how);
  };
  const opened = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function open(method, url, ...rest) {
    inside(url);
    return opened.call(this, method, url, ...rest);
  };
  self.WebSocket = function WebSocket(url) { inside(url); };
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
    firstFrame = `${Math.round(performance.now() - started)} ms`;
    write();
  }, { once: true });

  self.truthSaid = (step) => {
    steps.push(`${step}@${((performance.now() - started) / 1000).toFixed(1)}`);
    moving.step(step);
    document.getElementById('line').textContent = SAYS[step];
    write();
    if (['over', 'done'].includes(step) && moving.still()) atRest();
  };
  self.truthFailed = (error) => failed(told(error));
  self.truthFacts = facts;
  write();
})();
