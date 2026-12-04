import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/perf/drawing_env.dart';
import 'package:midnight_village/core/perf/perf_env.dart';

import 'perf_kit.dart';

void main() {
  test('the WebAssembly build on a cross-origin isolated page draws on its '
      'own thread: skwasm, isolated', () {
    expect(drawingEnv(wasm: true, isolated: true, startFailed: null), {
      'renderer': 'skwasm',
      'isolated': true,
    });
  });

  test('a page that lost its isolation headers says so: the WebAssembly '
      'build on the main thread', () {
    expect(drawingEnv(wasm: true, isolated: false, startFailed: null), {
      'renderer': 'skwasm',
      'isolated': false,
    });
  });

  test('a WebAssembly build that did not start, the JavaScript one in its '
      'place, sends the one word the server keeps', () {
    final env = drawingEnv(wasm: false, isolated: true, startFailed: true);
    expect(env, {
      'renderer': 'canvaskit',
      'isolated': true,
      'fallback': wasmStartFailed,
    });
    expect(quotedWords(serverFile('apps/observe/summary.py'), 'FALLBACKS'), {
      wasmStartFailed,
    });
  });

  test('anything but a yes from the page is no fallback, and an isolation '
      'the page did not state is left out', () {
    for (final odd in [null, 'true', 1]) {
      expect(drawingEnv(wasm: false, isolated: odd, startFailed: odd), {
        'renderer': 'canvaskit',
      }, reason: '$odd');
    }
    for (final no in [null, false, 'true', 1]) {
      expect(drawingEnv(wasm: false, isolated: false, startFailed: no), {
        'renderer': 'canvaskit',
        'isolated': false,
      }, reason: '$no');
    }
  });

  test('the page\'s start sets the flag the app reads, as it starts the '
      'JavaScript build in place of the WebAssembly one', () {
    final bootstrap = File('web/flutter_bootstrap.js').readAsStringSync();
    expect(
      bootstrap,
      contains(
        'window.$wasmStartFailedFlag = true;\n'
        "    _flutter.loader.load({ config: { renderer: 'canvaskit' } });",
      ),
    );
  });

  test('off the web nothing is said of the page: no isolation, no '
      'fallback', () {
    final env = perfEnvironment();
    expect(env.containsKey('isolated'), isFalse);
    expect(env.containsKey('fallback'), isFalse);
  });
}
