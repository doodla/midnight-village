// Starts the app in #app as web/flutter_bootstrap.js starts it for players, less the service
// worker: no such worker runs here.
// The two versions differ in the app's own code only, a folder each; site.cjs lays them out and puts
// the build's configuration in.
'use strict';
__BUILD_CONFIG__
self.truthStart = async (way) => {
  try {
    for (const key of Object.keys(localStorage)) if (key.startsWith('flutter.')) localStorage.removeItem(key);
  } catch (e) { /* no storage here: nothing to forget */ }
  await _flutter.loader.load({
    config: { entrypointBaseUrl: `${way}/` },
    onEntrypointLoaded: (engine) => engine
      .initializeEngine({ hostElement: document.getElementById('app') })
      .then((app) => app.runApp())
      .catch(self.truthFailed),
  });
};
