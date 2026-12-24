// Starts the app in #app as web/flutter_bootstrap.js starts it for players, less the service
// worker: no such worker runs here.
// The two versions differ in the app's own code only, a folder each; site.cjs lays them out and puts
// each one's configuration in: the loader may look the code up by the fingerprint it holds.
'use strict';
const CONFIGS = __BUILD_CONFIGS__;
self.truthStart = async (way) => {
  try {
    for (const key of Object.keys(localStorage)) if (key.startsWith('flutter.')) localStorage.removeItem(key);
  } catch (e) { /* no storage here: nothing to forget */ }
  _flutter.buildConfig = CONFIGS[way];
  await _flutter.loader.load({
    config: { entrypointBaseUrl: `${way}/` },
    onEntrypointLoaded: (engine) => engine
      .initializeEngine({ hostElement: document.getElementById('app') })
      .then((app) => app.runApp())
      .catch(self.truthFailed),
  });
};
