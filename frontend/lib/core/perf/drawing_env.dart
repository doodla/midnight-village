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
