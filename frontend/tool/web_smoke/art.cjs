// The release app with and without the dedicated WebP decoder. Observe the
// browser interfaces rather than adding a test switch to a player's game.
'use strict';
const vm = require('node:vm');

// A worker can lack APIs that its page has. Run the shipped script with
// each missing in turn, independently of the page's startup timeout.
function checkMissingApis(script, check) {
  for (const missing of ['ImageDecoder', 'createImageBitmap']) {
    let closed = false, ready = false;
    const scope = {
      ImageDecoder() {}, createImageBitmap() {},
      close() { closed = true; }, postMessage() { ready = true; },
    };
    delete scope[missing];
    vm.runInNewContext(script, { ...scope, self: scope });
    check(closed && !ready, 'the worker closes without announcing readiness if it lacks ' + missing);
  }
}

function watch(mode) {
  const seen = window.art = {
    started: 0, terminated: 0, sent: 0, received: 0, adopted: 0,
    thumbnails: 0, native: 0, rejected: 0, recovered: 0,
  };
  navigator.serviceWorker.ready.then(() => { seen.installed = true; });
  // At DPR 1 secretArt asks for each 576×768 role at quarter size, too.
  // Neither the opening village nor the card back can satisfy this check.
  const thumbnail = (bitmap) => bitmap.width === 144 && bitmap.height === 192;
  const jobs = new Set();
  const create = window.createImageBitmap;
  window.createImageBitmap = function (source, ...rest) {
    const result = create.call(this, source, ...rest);
    if (source instanceof VideoFrame && source.displayWidth === 576 && source.displayHeight === 768) {
      const afterFailure = seen.rejected || seen.terminated;
      return result.then((bitmap) => {
        if (thumbnail(bitmap)) {
          seen.native++;
          if (afterFailure) seen.recovered++;
        }
        return bitmap;
      });
    }
    return result;
  };
  if (mode === 'no WebCodecs') {
    Object.defineProperty(window, 'ImageDecoder', { value: undefined });
  }
  const decoded = new WeakSet();
  const Worker = window.Worker;
  window.Worker = class extends Worker {
    constructor(script, options) {
      super(script, options);
      this.isArt = String(script).endsWith('art_resize.js');
      if (!this.isArt) return;
      seen.started++;
      // CanvasKit consumes the bitmap on this thread, via a lazy texture
      // (WebGL) or a direct copy (software). Count only successful imports.
      const kit = window.flutterCanvasKit;
      for (const name of ['MakeLazyImageFromTextureSource', 'MakeImageFromCanvasImageSource']) {
        const make = kit?.[name];
        if (!make) continue;
        kit[name] = function (source, ...args) {
          const image = make.call(this, source, ...args);
          if (image && decoded.has(source)) seen.adopted++;
          return image;
        };
      }
      this.addEventListener('message', ({ data }) => {
        if (data.id === 0) seen.ready = true;
        if (jobs.has(data.id) && data.bitmap === null) seen.rejected++;
        if (data.bitmap instanceof ImageBitmap) {
          if (thumbnail(data.bitmap)) decoded.add(data.bitmap);
          seen.received++;
        }
      });
    }
    terminate() {
      if (this.isArt) seen.terminated++;
      super.terminate();
    }
    postMessage(message, options) {
      if (this.isArt) {
        seen.sent++;
        if (message.width === 144) {
          jobs.add(message.id);
          seen.thumbnails++;
        }
      }
      // The same object should then be transferred to skwasm. Simply
      // receiving a bitmap would pass even if Flutter rejected them all.
      const transfer = Array.isArray(options) ? options : options?.transfer;
      super.postMessage(message, options);
      if (transfer?.some((item) => decoded.has(item))) seen.adopted++;
    }
  };
}

async function rows({ browser, url, open, check }) {
  for (const mode of ['worker', 'JavaScript', 'blocked', 'silent', 'stalled', 'decoder failed', 'no WebCodecs']) {
    const context = await browser.newContext(mode === 'JavaScript' ? { reducedMotion: 'reduce' } : {});
    try {
      await context.addInitScript(watch, mode);
      if (mode === 'JavaScript') {
        // Break only the initial WebAssembly load, not service-worker install.
        await context.route('**/main.dart.wasm', (r) => r.fulfill({
          contentType: 'application/wasm', body: Buffer.from('\0asm broken'),
        }), { times: 1 });
      }
      if (mode === 'blocked') await context.route('**/art_resize.js', (r) => r.abort());
      const scripts = {
        silent: '/* never ready */',
        stalled: 'postMessage({ id: 0 })',
        'decoder failed': 'self.onmessage = e => postMessage({ id: e.data.id, bitmap: null }); postMessage({ id: 0 })',
      };
      if (scripts[mode]) {
        await context.route('**/art_resize.js', (r) => r.fulfill({
          contentType: 'text/javascript',
          headers: { 'Cross-Origin-Embedder-Policy': 'credentialless' },
          body: scripts[mode],
        }));
      }
      if (mode === 'worker' || mode === 'JavaScript' || mode === 'stalled' || mode === 'decoder failed') {
        // On loopback every file could win the race with worker startup.
        // Hold just the role files until these cases can exercise the worker.
        await context.route('**/roles/*.webp', async (r) => {
          if (r.request().serviceWorker()) return r.continue();
          const page = r.request().frame().page();
          await page.waitForFunction(() => window.art.ready, null, { timeout: 10000 }).catch(() => {});
          await r.continue();
        });
      }
      const { page, painted, errors, answered, drawing, code } = await open(context, url, 'art: ' + mode);
      // The first visit installs the service worker after preparing the
      // secret artwork, so a first Flutter frame alone is insufficient.
      const complete = await page.waitForFunction(
        () => !window.mvStarted && window.art.installed,
        null, { timeout: 30000 },
      ).then(() => true, () => false);
      if (mode === 'silent') {
        await page.waitForFunction(() => window.art.terminated, null, { timeout: 6000 }).catch(() => {});
      }
      const seen = await page.evaluate(() => window.art);
      check(painted && complete && errors.length === 0 && answered.has('/assets/assets/skins/shadow_paper/scenes/street_door.webp'),
        mode + ' opens, prepares the cards and installs the service worker without errors ' + errors.join(', '));
      const details = JSON.stringify(seen);
      check(seen.started === (mode === 'no WebCodecs' ? 0 : 1), mode + ' starts at most one art worker ' + details);
      if (mode === 'worker' || mode === 'JavaScript') {
        if (mode === 'worker') {
          checkMissingApis(await page.evaluate(async () => (await fetch('art_resize.js')).text()), check);
        } else {
          check(drawing === 'canvaskit' && code.includes('main.dart.js'), 'the JavaScript fallback drew the page');
        }
        check(seen.terminated === 0, 'a ready worker stays available ' + details);
        check(seen.adopted > 0, drawing + ' takes ownership of a decoded role thumbnail ' + details);
      } else if (mode === 'decoder failed' || mode === 'stalled') {
        const failed = mode === 'stalled' ? seen.terminated === 1 : seen.rejected === seen.thumbnails;
        check(failed && seen.thumbnails > 0 && seen.recovered >= seen.thumbnails,
          mode + ' recovers the role thumbnails with the browser decoder ' + details);
      } else {
        if (mode === 'silent') check(seen.terminated === 1, 'a silent worker is terminated ' + details);
        check(seen.sent === 0 && (mode === 'no WebCodecs' || seen.native > 0),
          mode + ' leaves all pictures with Flutter ' + details);
      }
    } finally {
      await context.close();
    }
  }
}

module.exports = { rows };
