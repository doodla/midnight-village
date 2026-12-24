// The page around the app: it lets nothing leave for another address, says in one line what to
// touch, and writes under the app how it ran and what the browser gave it (never what was assumed).
// It writes only while the app stands still: writing costs time too.
'use strict';
(function () {
  const HOME = new URL('.', document.baseURI).href;
  const SAYS = {
    open: 'The talk. The vote comes in a moment.',
    table: 'Friends are arriving. Nothing to do yet.',
    deal: 'The cards are dealt.',
    hold: 'Hold your card to look at it, then let go.',
    night: 'Night: pick Cleo.',
    talk: 'Morning. The talk begins.',
    vote: 'Vote for Cleo.',
    end: 'The end board.',
    over: 'Done.',
  };
  const started = performance.now();
  const errors = [];
  const steps = [];
  const workers = [];
  let firstFrame = null;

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

  const VERSIONS = { today: 'Today', new: 'New' };
  const ms = (value) => `${Math.round(value)}`;

  /** Building at a change (its first picture) apart from moving what is built (the later ones). */
  function starts() {
    const rows = Object.entries(moving.starts()).map(([name, { first, later }]) => [name, ms(first), ms(later)]);
    return [['longest wait, ms', 'first picture', 'later ones'], ...rows]
      .map(([name, first, later]) => `${name.padEnd(18)}${first.padEnd(15)}${later}`).join('\n');
  }

  const SMOOTH = 95;
  const MOSTLY = 80;
  const MOMENT = {
    table: 'as friends arrived', deal: 'as the cards were dealt', hold: 'as you held your card',
    'card-night': 'as night came', 'night-pick': 'as you picked at night', 'night-talk': 'as morning came',
    'talk-vote': 'as the vote came', 'vote-pick': 'as you voted', 'vote-end': 'as the end board came',
  };

  /** How it ran, for someone who reads no numbers. */
  function plain({ whole, moments }) {
    if (whole.worst === null) return 'Nothing moved.';
    const longest = moments.reduce((a, b) => ((b.worst ?? 0) > (a.worst ?? 0) ? b : a));
    const waited = `The longest wait was ${(longest.worst / 1000).toFixed(2)} seconds, ${MOMENT[longest.name]}.`;
    if (whole.onTime === null) return `This phone would not say how fast its screen is. ${waited}`;
    const ran = whole.onTime >= SMOOTH ? 'ran smoothly' : whole.onTime >= MOSTLY ? 'ran mostly smoothly' : 'stuttered';
    return `The game ${ran}. ${waited}`;
  }

  function line({ whole }, play) {
    return [
      `version: ${self.truthVersion}`,
      `players: ${self.truthAbout.players}`,
      `longest wait: ${whole.worst === null ? 'nothing moved' : `${ms(whole.worst)} ms`}`,
      `on time: ${whole.onTime === null ? 'could not tell' : `${Math.floor(whole.onTime)} of 100`}`,
      `play: ${play}`,
    ].join(' | ');
  }

  // Each play gets a fresh page. The window's name outlives a reload, also where the page is given no
  // storage. Every play is kept, with its number: a later one finds the phone warm.
  const kept = attempt(() => JSON.parse(self.name));
  const plays = kept?.truthPlays ?? [];
  const before = plays.length;
  const keep = (next) => { self.name = JSON.stringify({ truthPlays: plays, truthNext: next }); };
  self.truthNext = kept?.truthNext;
  if (self.truthNext) keep();

  function write() {
    if (!moving.still() || !self.truthVersion) return;
    const ran = meter.result();
    plays[before] = {
      version: self.truthVersion,
      plain: plain(ran),
      line: line(ran, before + 1),
      facts: `${meter.text()}\n\n${starts()}\n\nbuilt from ${self.truthAbout.built[self.truthVersion]}\n${facts()}`,
    };
    show();
  }

  function part(tag, kind, content) {
    const element = document.createElement(tag);
    element.className = kind;
    element.append(...[content].flat());
    return element;
  }

  const numbers = ({ line: short, facts: long }) => `${short}\n${long}`;

  /** The two versions side by side, the last play on top; the numbers behind them after. */
  function show() {
    const columns = Object.entries(VERSIONS).map(([version, name]) => part('div', version, [
      part('h2', '', name),
      ...plays.filter((play) => play.version === version).reverse()
        .flatMap((play) => [part('div', 'plain-words', play.plain), part('div', 'line', play.line)]),
    ]));
    document.getElementById('results').replaceChildren(
      part('div', 'both', columns), ...plays.map((play) => part('div', 'facts', numbers(play))));
  }

  const copied = () => [plays.map((play) => play.line).join('\n'), ...plays.map(numbers)].join('\n\n\n');

  const result = document.getElementById('result');
  let shown = false;
  function showResult() {
    if (shown) return;
    shown = true;
    result.hidden = false;
  }
  for (const button of document.querySelectorAll('[data-again]')) {
    button.addEventListener('click', () => {
      keep(button.dataset.again);
      location.reload();
    });
  }
  document.getElementById('hide').addEventListener('click', () => { result.hidden = true; });
  document.getElementById('copy').addEventListener('click', (event) => {
    navigator.clipboard.writeText(copied()).then(
      () => { event.target.textContent = 'Copied'; },
      () => { getSelection().selectAllChildren(document.getElementById('results')); },
    );
  });

  async function finished() {
    await meter.finish();
    write();
    keep();
    document.querySelector(`[data-again="${self.truthVersion}"]`).classList.add('plain');
    showResult();
  }

  function atRest() {
    write();
    if (steps.at(-1)?.startsWith('over')) finished().catch(self.truthFailed);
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
    if (step === 'over' && moving.still()) atRest();
  };
  self.truthFailed = (error) => failed(told(error));
  self.truthFacts = facts;
  write();
})();
