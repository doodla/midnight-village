{{flutter_js}}
{{flutter_build_config}}

// The launch mark in index.html lies over the app, touches going through it,
// until the app says its first screen is drawn (lib/design_system/first_screen.dart):
// Flutter's first frame is empty. Then it goes at once. An app that has
// started and meets an error may never say so: that takes the mark away too.
window.mvScreenDrawn = function () {
  var launch = document.getElementById('launch');
  if (launch) launch.remove();
};
var mvAppStarted = false;
window.addEventListener('flutter-first-frame', function () {
  mvAppStarted = true;
  window.addEventListener('error', window.mvScreenDrawn);
  window.addEventListener('unhandledrejection', window.mvScreenDrawn);
}, { once: true });

// Flutter's loader runs the WebAssembly build where the browser can and the
// JavaScript one elsewhere. A WebAssembly build that fails to start, in its
// load or in its engine's start, before its first frame, starts the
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

function mvLoad(settings, version) {
  var fellBack = false;
  function fallBack(error) {
    if (fellBack || settings.config || mvAppStarted || !mvRanWasm()) {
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
  // for the next visits, is registered once the app's own start is in (01
  // drawn and the secrets' files read: lib/core/web/start_done_web.dart
  // calls this), since its install would compete with that start.
  mvLoad(settings, version);
  if (workers && version) {
    window.mvStarted = function () {
      window.mvStarted = undefined;
      mvNoteBuild().then(function () {
        workers.register('flutter_service_worker.js?v=' + version)
          .catch(function () {});
      });
    };
  }
})();
