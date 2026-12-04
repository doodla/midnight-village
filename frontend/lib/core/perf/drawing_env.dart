/// The window property `web/flutter_bootstrap.js` sets to true as it starts
/// the JavaScript build because the WebAssembly one did not start.
const wasmStartFailedFlag = 'mvWasmStartFailed';

/// The one word a summary's `env.fallback` holds (the server's `FALLBACKS`).
const wasmStartFailed = 'wasm_start_failed';

/// How the page draws, as a summary says it: the renderer, whether the page
/// is cross-origin isolated (WebAssembly draws on its own thread only then;
/// false is a page that lost its headers), and the fallback when the
/// JavaScript build runs because the WebAssembly one did not start. What the
/// page did not state plainly is left out.
Map<String, Object?> drawingEnv({
  required bool wasm,
  required Object? isolated,
  required Object? startFailed,
}) => {
  'renderer': wasm ? 'skwasm' : 'canvaskit',
  if (isolated is bool) 'isolated': isolated,
  if (startFailed == true) 'fallback': wasmStartFailed,
};
