import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/logging/app_logger.dart';
import 'own_decoder_stub.dart'
    if (dart.library.js_interop) 'own_decoder_web.dart';

part 'code_scanner.g.dart';

/// Why the camera cannot be used. Both end the same way for the player (one
/// calm line, then typing); they are told apart for the logs and the tests.
enum ScanProblem {
  /// The player (or the browser, or the phone's settings) said no.
  refused,

  /// No camera, a page that may not use one (not https), or a browser
  /// without the means.
  unavailable,
}

/// The light a camera has, if it has one.
enum LightState { unavailable, off, on }

/// A camera that reads QR codes while the scanner is visible. Only a tap
/// opens the scanner. The camera is released while the scanner is away
/// and a new one takes its place on return. The screen talks to
/// this, never to a plugin, so a test or a picture brings its own.
abstract class CodeScanner {
  /// The live camera, filling its room: starts the camera when it is built,
  /// calls [onText] with the text of every code it sees, and [onProblem]
  /// once, instead of showing anything, when the camera cannot be used.
  Widget view({
    required ValueChanged<String> onText,
    required ValueChanged<ScanProblem> onProblem,
  });

  /// Permission can resolve after focus was lost, without another frame.
  ValueListenable<bool> get running;

  /// Stops the camera now (a code was read); [dispose] ends the scanner.
  Future<void> stop();

  /// The camera's light, [LightState.unavailable] where there is none (the
  /// web has none).
  ValueListenable<LightState> get light;
  Future<void> toggleLight();

  void dispose();
}

/// Makes the scanner a tap on scan opens.
typedef CodeScannerFactory = CodeScanner Function();

/// The camera the app uses: `mobile_scanner` (Android and the web). Tests and
/// the screen gallery override this with their own.
@Riverpod(keepAlive: true)
CodeScannerFactory codeScannerFactory(Ref ref) => MobileCodeScanner.new;

/// [CodeScanner] on `mobile_scanner`: QR codes only, the back camera.
class MobileCodeScanner implements CodeScanner {
  MobileCodeScanner()
    : _controller = MobileScannerController(
        formats: const [BarcodeFormat.qrCode],
        facing: CameraFacing.back,
      ) {
    _controller.addListener(_changed);
    // Browsers with no built-in barcode detector decode with zxing-wasm: from
    // this app's own files, never a CDN.
    final decoder = ownDecoderUrl();
    if (decoder != null) {
      MobileScannerPlatform.instance.setBarcodeLibraryScriptUrl(decoder);
    }
  }

  final MobileScannerController _controller;
  final _light = ValueNotifier(LightState.unavailable);
  final _running = ValueNotifier(false);
  ValueChanged<ScanProblem>? _onProblem;

  void _changed() {
    final state = _controller.value;
    _running.value = state.isRunning;
    _light.value = switch (state.torchState) {
      TorchState.on => LightState.on,
      TorchState.off => LightState.off,
      _ => LightState.unavailable,
    };
    // Remember a refusal even if the page hides before errorBuilder runs.
    // The callback can dispose this controller. Let notification finish.
    final error = state.error;
    final report = _onProblem;
    if (error == null || report == null) return;
    _onProblem = null;
    logger.d('No camera (${error.errorCode})');
    final problem = error.errorCode == MobileScannerErrorCode.permissionDenied
        ? ScanProblem.refused
        : ScanProblem.unavailable;
    scheduleMicrotask(() => report(problem));
  }

  @override
  ValueListenable<LightState> get light => _light;

  @override
  Widget view({
    required ValueChanged<String> onText,
    required ValueChanged<ScanProblem> onProblem,
  }) {
    _onProblem = onProblem;
    return MobileScanner(
      controller: _controller,
      // The plugin observes lifecycle only for controllers it creates.
      // ScanView owns this one, including a start still awaiting permission.
      useAppLifecycleState: false,
      onDetect: (capture) {
        for (final code in capture.barcodes) {
          final text = code.rawValue;
          if (text != null) onText(text);
        }
      },
      errorBuilder: (_, _) => const SizedBox.shrink(),
    );
  }

  @override
  ValueListenable<bool> get running => _running;

  @override
  Future<void> stop() async {
    try {
      await _controller.stop();
    } catch (e) {
      logger.d('The camera did not stop cleanly ($e)');
    }
  }

  @override
  Future<void> toggleLight() async {
    try {
      await _controller.toggleTorch();
    } catch (e) {
      logger.d('No light ($e)');
    }
  }

  Future<void> _close() async {
    try {
      await _controller.dispose();
    } on Object catch (error) {
      // The platform owns the camera. Its failure cannot prove a stop.
      // A retry here could close a new session after the player returns.
      logger.w('Camera release failed (${error.runtimeType})');
    }
  }

  @override
  void dispose() {
    _onProblem = null;
    _controller.removeListener(_changed);
    unawaited(_close());
    _running.dispose();
    _light.dispose();
  }
}
