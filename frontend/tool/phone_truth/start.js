// Starts the app in #app as web/flutter_bootstrap.js starts it for players, less the service
// worker: no such worker runs here. First the screen's own rate is measured, nothing moving.
// The two versions differ in the app's own code only, a folder each; site.cjs lays them out and puts
// the build's configuration in.
'use strict';
__BUILD_CONFIG__
(function () {
  try {
    for (const key of Object.keys(localStorage)) if (key.startsWith('flutter.')) localStorage.removeItem(key);
  } catch (e) { /* no storage here: nothing to forget */ }
  document.querySelector(`[data-from="${self.truthAbout.from}"]`).hidden = false;
  const play = (version) => {
    self.truthVersion = version;
    document.getElementById('start').hidden = true;
    begin();
  };
  for (const button of document.querySelectorAll('[data-version]')) {
    button.addEventListener('click', () => play(button.dataset.version));
  }
  const begin = () => meter.rest().then(() => _flutter.loader.load({
    config: { entrypointBaseUrl: `${self.truthVersion}/` },
    onEntrypointLoaded: (engine) => engine
      .initializeEngine({ hostElement: document.getElementById('app') })
      .then((app) => app.runApp())
      .catch(truthFailed),
  })).catch(truthFailed);
  if (self.truthNext) play(self.truthNext);
})();
