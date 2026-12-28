{{flutter_js}}
{{flutter_build_config}}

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
    workers.controller.postMessage({ keep: names });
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

// Neither build came (the line broke in the lift): the app is asked for again on
// `window.mvAgain`, which the scanned link's name page puts under "Try again"
// (index.html), and by itself when the phone says it is back on a line. Nothing is
// reloaded, so nothing typed is lost. What failed was the line, not WebAssembly.
function mvLost(version) {
  if (window.mvAgain || !document.getElementById('launch')) return;
  try { localStorage.removeItem(MV_FAILED_KEY); } catch (e) {}
  window.mvAgain = function () {
    window.mvAgain = undefined;
    window.removeEventListener('online', back);
    window.mvWasmStartFailed = undefined;
    mvLoad({}, version);
  };
  function back() {
    if (!(window.mvNamePage && window.mvNamePage.again())) window.mvAgain();
  }
  window.addEventListener('online', back);
  if (window.mvNamePage) window.mvNamePage.lost();
}

function mvLoad(settings, version) {
  var fellBack = false;
  // Flutter's loader says nothing when the JavaScript build's own file does not come.
  function noScript(event) {
    if (event.target && event.target.tagName === 'SCRIPT' && /\/main\.dart\.js$/.test(event.target.src)) {
      fallBack(new Error('main.dart.js did not come'));
    }
  }
  window.addEventListener('error', noScript, true);
  function fallBack(error) {
    window.removeEventListener('error', noScript, true);
    if (fellBack || settings.config || !document.getElementById('launch') || !mvRanWasm()) {
      console.error(error);
      if (!fellBack) mvLost(version);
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

// Both engines wait for the font manifest, then its fonts, before the
// first frame. On a cold visit overlap those two trips with loading the app.
// The engine uses fetch(), including for fonts, so the hints must match
// its request mode and credentials. Leave room for the link's name page.
function mvHintFonts() {
  [
    'FontManifest.json',
    'fonts/MaterialIcons-Regular.otf',
    'assets/fonts/gloock/Gloock-Regular.ttf',
    'assets/fonts/figtree/Figtree-Regular.ttf',
    'assets/fonts/figtree/Figtree-Medium.ttf',
    'assets/fonts/figtree/Figtree-SemiBold.ttf',
    'assets/fonts/figtree/Figtree-Bold.ttf',
  ].forEach(function (asset) {
    var hint = document.createElement('link');
    hint.rel = 'preload';
    hint.as = 'fetch';
    hint.crossOrigin = 'anonymous';
    hint.fetchPriority = 'low';
    hint.href = 'assets/' + asset;
    document.head.appendChild(hint);
  });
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
  // Never hint through a returning phone's worker before its update check.
  if (version) mvHintFonts();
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
