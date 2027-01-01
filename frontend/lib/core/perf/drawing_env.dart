/// The window property `web/flutter_bootstrap.js` sets to true as it starts
/// the JavaScript build because the WebAssembly one did not start.
const wasmStartFailedFlag = 'mvWasmStartFailed';

/// The one word a summary's `env.fallback` holds (the server's `FALLBACKS`).
const wasmStartFailed = 'wasm_start_failed';

Map<String, Object?> drawingEnv({
  required bool wasm,
  required Object? isolated,
  required Object? startFailed,
}) => {
  'renderer': wasm ? 'skwasm' : 'canvaskit',
  if (isolated is bool) 'isolated': isolated,
  if (startFailed == true) 'fallback': wasmStartFailed,
};

/// Whether a worker of the engine's draws the page, all in one graphics
/// context: the WebAssembly build on a cross-origin isolated page. The
/// JavaScript build, or a page not isolated, draws on the page's own thread.
bool hasDrawingThread({required bool wasm, required Object? isolated}) =>
    wasm && isolated == true;
