import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/perf/effect_samples.dart';
import 'package:midnight_village/design_system/perf/effects_ahead.dart';

/// Counts what is drawn ahead of a change of screen; it times nothing.
void main() {
  test('every effect is drawn ahead once', () {
    expect(effectSamples.toSet(), hasLength(effectSamples.length));
    // Each is a program built on the drawing thread while the table stands: a
    // list that grows is measured again.
    expect(effectSamples, hasLength(21));
  });

  testWidgets('every effect marks its picture', (tester) async {
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFF909090), BlendMode.src);
      final art = recorder.endRecording().toImageSync(32, 32);
      for (final sample in effectSamples) {
        final image = sample.record(art).toImageSync(sample.side, sample.side);
        final bytes = (await image.toByteData())!.buffer.asUint8List();
        expect(bytes.any((b) => b != 0), isTrue, reason: '$sample is empty');
        image.dispose();
      }
      art.dispose();
    });
  });

  testWidgets('one at a time, the next only when the one before is back', (
    tester,
  ) async {
    final started = <EffectSample>[];
    var back = Completer<void>();
    unawaited(
      drawAhead(
        effectSamples,
        drawn: {},
        stop: () => false,
        draw: (sample) {
          started.add(sample);
          return back.future;
        },
      ),
    );
    expect(started, isEmpty, reason: 'the page draws its own first');
    await tester.pump();
    for (var i = 1; i <= 3; i++) {
      await tester.pump(const Duration(seconds: 1));
      expect(started, hasLength(i));
      final done = back;
      back = Completer<void>();
      done.complete();
      await tester.pump();
    }
  });

  testWidgets('none while the page moves, and none after it is left', (
    tester,
  ) async {
    final drawn = <EffectSample>{};
    final started = <EffectSample>[];
    var left = false;
    final moving = Ticker((_) {})..start();
    unawaited(
      drawAhead(
        effectSamples,
        drawn: drawn,
        stop: () => left,
        draw: (sample) async {
          started.add(sample);
          if (started.length == 2) left = true;
        },
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(started, isEmpty);
    moving.dispose();
    await tester.pump();
    await tester.pump();
    expect(started, hasLength(2));
    expect(drawn, started.toSet());
  });

  testWidgets('a page seen again draws nothing twice', (tester) async {
    final drawn = <EffectSample>{};
    var count = 0;
    for (var i = 0; i < 2; i++) {
      final done = drawAhead(
        effectSamples,
        drawn: drawn,
        stop: () => false,
        draw: (_) async => count++,
      );
      tester.binding.scheduleFrame();
      await tester.pump();
      await done;
    }
    expect(count, effectSamples.length);
  });
}
