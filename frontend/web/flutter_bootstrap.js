{{flutter_js}}
{{flutter_build_config}}

// The WebAssembly files, a first visit's biggest, are also in the build compressed as far as
// Brotli goes (<name>.br, web_worker/fill.cjs makes one for each name here; vercel.json says
// what they are): the host's own compression of the plain ones is a quick one, a quarter larger.
// The phone asks for the small one, and for the plain file when the small one is
// not there or does not arrive as WebAssembly (`no-cache` tells our worker not to answer with
// the small one again). A phone that holds the plain file uses that: it came with the
// main.dart.mjs the worker gives, and a WebAssembly file runs only with its own.
var MV_PACKED = ["main.dart.wasm", "canvaskit/skwasm.wasm", "canvaskit/canvaskit.wasm", "canvaskit/chromium/canvaskit.wasm"];
(function () {
  var ask = window.fetch;
  var compile = WebAssembly.compileStreaming;
  if (!compile) return;
  window.fetch = function (file) {
    var packed = typeof file === 'string' && MV_PACKED.some(function (name) {
      return file === name || file.endsWith('/' + name);
    });
    if (!packed) return ask.apply(window, arguments);
    return holds(file).then(function (held) {
      if (held) return ask(file);
      return ask(file + '.br').then(function (answer) {
        if (answer.ok && answer.headers.get('Content-Type') === 'application/wasm') return answer;
        if (answer.body) answer.body.cancel();
        return ask(file, { cache: 'no-cache' });
      });
    });
  };
  async function holds(file) {
    try {
      return !!navigator.serviceWorker.controller && !!await caches.match(file, { cacheName: 'flutter-app-cache' });
    } catch (e) {
      return false;
    }
  }
  WebAssembly.compileStreaming = function (source, options) {
    return Promise.resolve(source).then(function (answer) {
      return compile.call(WebAssembly, answer, options).catch(function (error) {
        if (!answer.url.endsWith('.wasm.br')) throw error;
        console.warn('A compressed file did not arrive as WebAssembly; asking for the plain one.', error);
        return compile.call(WebAssembly, ask(answer.url.slice(0, -3), { cache: 'no-cache' }), options);
      });
    });
  };
})();

// The launch mark in index.html stays under Flutter's view until the app's
// first frame is painted, then goes (nothing is waited for).
window.addEventListener('flutter-first-frame', function () {
  var launch = document.getElementById('launch');
  if (launch) launch.remove();
}, { once: true });

// Flutter's loader runs the WebAssembly build where the browser can and the
// JavaScript one elsewhere. A WebAssembly build that fails to start, in its
// load or in its engine's start, before its first picture, starts the
// JavaScript one in its place at once, so the page never stays on the launch
// mark. The flag goes in the app's field summary (lib/core/perf/drawing_env.dart).
// The failure is kept with this build's version: the next opens of the same
// build go straight to JavaScript; a new deploy tries WebAssembly again.
var MV_FAILED_KEY = 'mvWasmStartFailed';
var MV_JS = { renderer: 'canvaskit' };

function mvFailedBefore(version) {
  try {
    return !!version && localStorage.getItem(MV_FAILED_KEY) === version;
  } catch (e) {
    return false;
  }
}

function mvRanWasm() {
  return performance.getEntriesByType('resource').some(function (entry) {
    return /\/main\.dart\.mjs$/.test(new URL(entry.name).pathname);
  });
}

// Which of the two builds this phone runs, noted for the service worker, whose
// install then downloads that one only (web_worker/flutter_service_worker.js).
// A phone whose WebAssembly start failed is left unknown: it needs the
// JavaScript build now and tries WebAssembly again after the next deploy.
var MV_RAN_BUILD = 'mv-ran-build';

async function mvNoteBuild() {
  try {
    var noted = await caches.open(MV_RAN_BUILD);
    if (window.mvWasmStartFailed) await noted.delete('/' + MV_RAN_BUILD);
    else await noted.put('/' + MV_RAN_BUILD, new Response(mvRanWasm() ? 'wasm' : 'js'));
  } catch (e) {}
}

// The files of this site among [entries], by the names the service worker knows them by.
function mvNames(entries) {
  var site = location.origin + '/';
  return entries
    .filter(function (entry) { return entry.name.startsWith(site); })
    .map(function (entry) { return entry.name.slice(site.length) || '/'; });
}

// A first visit's files pass no worker until one holds the page, so the page names them for the
// worker's `keep`: those in as it takes the page, then each still on its way, as it arrives.
// Listened for from the start, since the browser's own list is no record: the app empties it
// (lib/core/perf/perf_env_web.dart), and a refreshed page may be taken before its start is in.
function mvKeepVisit(workers) {
  var names = [];
  var listening = true;
  function add(entries) {
    mvNames(entries).forEach(function (name) { if (names.indexOf(name) < 0) names.push(name); });
  }
  function tell() {
    if (!workers.controller || !names.length) return;
    // The browser also lists a compressed file the page refused: the plain one beside it was used.
    workers.controller.postMessage({ keep: names.filter(function (name) {
      return !name.endsWith('.br') || names.indexOf(name.slice(0, -3)) < 0;
    }) });
    names = [];
  }
  try {
    new PerformanceObserver(function (list) {
      add(list.getEntries().filter(function (entry) { return !entry.workerStart; }));
      tell();
    }).observe({ type: 'resource', buffered: true });
  } catch (e) {
    listening = false;
  }
  workers.addEventListener('controllerchange', function () {
    if (!listening) add(performance.getEntriesByType('resource'));
    names = mvNames(performance.getEntriesByType('navigation')).concat(names);
    tell();
  }, { once: true });
}

function mvLoad(settings, version) {
  var fellBack = false;
  function fallBack(error) {
    if (fellBack || settings.config || !document.getElementById('launch') || !mvRanWasm()) {
      console.error(error);
      return;
    }
    fellBack = true;
    console.warn('The WebAssembly build did not start; starting the JavaScript build.', error);
    window.mvWasmStartFailed = true;
    try {
      if (version) localStorage.setItem(MV_FAILED_KEY, version);
    } catch (e) {}
    mvLoad({ config: MV_JS }, version);
  }
  settings.onEntrypointLoaded = function (engineInitializer) {
    engineInitializer.initializeEngine(settings.config || {})
      .then(function (appRunner) { return appRunner.runApp(); })
      .catch(fallBack);
  };
  _flutter.loader.load(settings).catch(fallBack);
}

// Flutter's service worker serves repeat visits from its cache. This script
// is inlined in index.html (which the worker always fetches from the network
// first), so it always knows this build's version.
(function () {
  var version = {{flutter_service_worker_version}};
  var workers = navigator.serviceWorker;
  var settings = {};
  if (mvFailedBefore(version)) {
    window.mvWasmStartFailed = true;
    settings.config = MV_JS;
  }
  if (workers && workers.controller) {
    // A returning phone: Flutter's own check. When the worker is this
    // build's (the usual open), there is nothing to wait for; after a deploy
    // the worker is updated first (Flutter's loader, at most 4 s), so the new
    // build loads, not the one in the cache.
    settings.serviceWorkerSettings = { serviceWorkerVersion: version };
    window.mvStarted = mvNoteBuild;
    mvLoad(settings, version);
    return;
  }
  // A first visit: the app loads at once, nothing waited for. The worker,
  // for the next visits, is registered once the app's own start is in (its
  // first picture and the secrets' art: lib/core/web/start_done_web.dart
  // calls this), since its install would compete with that start.
  mvLoad(settings, version);
  if (workers && version) {
    mvKeepVisit(workers);
    window.mvStarted = function () {
      window.mvStarted = undefined;
      mvNoteBuild().then(function () {
        workers.register('flutter_service_worker.js?v=' + version)
          .catch(function () {});
      });
    };
  }
})();
