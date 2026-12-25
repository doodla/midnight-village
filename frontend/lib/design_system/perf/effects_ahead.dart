import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'effect_samples.dart';

/// Draws the deal's effects once, off the screen, while [child] (the table)
/// stands still, so the deal does not stop to build them.
///
/// One at a time, the next only when the one before is back, and none while
/// anything on the page moves or once [stop] says so: a frame of the page's
/// own never waits for more than one. Each is drawn once for as long as the
/// app is open. Only on the web, where they are built as they are first drawn.
class EffectsAhead extends StatefulWidget {
  const EffectsAhead({super.key, required this.child, this.stop = false});

  final Widget child;
  final bool stop;

  @override
  State<EffectsAhead> createState() => _EffectsAheadState();
}

class _EffectsAheadState extends State<EffectsAhead> {
  static final _drawn = <EffectSample>{};

  @override
  void initState() {
    super.initState();
    if (kIsWeb) unawaited(_draw());
  }

  Future<void> _draw() async {
    ui.Image? art;
    await drawAhead(
      effectSamples,
      drawn: _drawn,
      stop: () => !mounted || widget.stop,
      draw: (sample) async {
        final picture = sample.record(art ??= await _art());
        final image = picture.toImageSync(sample.side, sample.side);
        picture.dispose();
        await image.toByteData();
        image.dispose();
      },
    );
    art?.dispose();
  }

  /// A picture of its own: none of the game's is touched, or waited for.
  static Future<ui.Image> _art() {
    const side = 32;
    final done = Completer<ui.Image>();
    final pixels = Uint8List(side * side * 4)
      ..fillRange(0, side * side * 4, 0x90);
    ui.decodeImageFromPixels(
      pixels,
      side,
      side,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Gives each of [samples] not yet in [drawn] to [draw], in order, one at a
/// time, until [stop]. While anything moves it waits for a frame in which
/// nothing does.
@visibleForTesting
Future<void> drawAhead(
  Iterable<EffectSample> samples, {
  required Set<EffectSample> drawn,
  required bool Function() stop,
  required Future<void> Function(EffectSample) draw,
}) async {
  final scheduler = SchedulerBinding.instance;
  await scheduler.endOfFrame;
  for (final sample in samples) {
    while (!stop() && scheduler.transientCallbackCount > 0) {
      await scheduler.endOfFrame;
    }
    if (stop()) return;
    if (drawn.add(sample)) await draw(sample);
  }
}
