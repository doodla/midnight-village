// Starts the app in #app as web/flutter_bootstrap.js starts it for players, less the service
// worker: no such worker runs here. First the screen's own rate is measured, nothing moving.
// site.cjs puts this build's own configuration in.
'use strict';
__BUILD_CONFIG__
(function () {
  try {
    for (const key of Object.keys(localStorage)) if (key.startsWith('flutter.')) localStorage.removeItem(key);
  } catch (e) { /* no storage here: nothing to forget */ }
  const go = document.getElementById('go');
  go.addEventListener('click', () => {
    document.getElementById('start').hidden = true;
    begin();
  }, { once: true });
  const begin = () => meter.rest().then(() => _flutter.loader.load({
    onEntrypointLoaded: (engine) => engine
      .initializeEngine({ hostElement: document.getElementById('app') })
      .then((app) => app.runApp())
      .catch(truthFailed),
  })).catch(truthFailed);
})();
