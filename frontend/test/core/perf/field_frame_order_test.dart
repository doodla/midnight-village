import 'dart:convert';
import 'dart:ui' show FrameTiming;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/perf/field_beacon.dart';
import 'package:midnight_village/core/perf/field_recorder.dart';
import 'package:midnight_village/core/perf/perf.dart';

FrameTiming _drawn(int frame, int start, int end) => FrameTiming(
  frameNumber: frame,
  vsyncStart: start * 1000,
  buildStart: start * 1000,
  buildFinish: (start + 1) * 1000,
  rasterStart: (start + 2) * 1000,
  rasterFinish: end * 1000,
  rasterFinishWallTime: end * 1000,
);

void main() {
  testWidgets('a vote in flight survives tab hide and the last callback '
      'counts even if Chrome pauses before the final timing batch', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox());
    var clock = 10.0;
    final recorder = FieldRecorder(
      now: () => clock,
      controlAt: (_, _) => 'main_button',
    )..install();
    addTearDown(recorder.uninstall);
    final sent = <String>[];
    final beacon = FieldBeacon(
      recorder: recorder,
      commit: 'faf62a1',
      send: (summary) {
        sent.add(summary);
        return true;
      },
    );
    recorder.screen('vote');
    recorder.takeTimings([
      _drawn(tester.platformDispatcher.frameData.frameNumber - 2, 0, 4),
    ]);
    final pointer = GestureBinding.instance.pointerRouter;
    pointer.route(
      const PointerDownEvent(timeStamp: Duration(milliseconds: 10), pointer: 1),
    );
    clock = 25;
    final vote = recorder.playerRequestStarted()!;
    pointer.route(
      const PointerUpEvent(timeStamp: Duration(milliseconds: 25), pointer: 1),
    );
    recorder.voteRoute(VoteRoute.socket, lock: true);
    beacon.hidden();
    expect((jsonDecode(sent.single) as Map)['taps'], isEmpty);
    expect(recorder.taps.single.done, isFalse);
    clock = 64;
    vote.applied();
    clock = 71;
    await tester.pumpWidget(const SizedBox(), duration: Duration.zero);
    expect(
      recorder.taps.single.done,
      isFalse,
      reason: 'timing batch outstanding',
    );
    beacon.hidden();
    final finalReport = jsonDecode(sent.last) as Map;
    expect(
      (finalReport['taps'] as Map)['vote tap main_button'],
      containsPair('total', [46.0]),
    );
    expect(finalReport.containsKey('vote_transport'), isFalse);
    expect(recorder.taps, isEmpty);
    beacon.hidden();
    expect(sent, hasLength(2));
  });

  for (final delivery in ['new timings', 'one long batch', 'waiting']) {
    testWidgets('a screen time never follows the history window ($delivery)', (
      tester,
    ) async {
      await tester.pumpWidget(const SizedBox());
      var now = 10.0;
      final recorder = FieldRecorder(now: () => now, controlAt: (_, _) => null);
      if (delivery == 'waiting') recorder.waitingShown();
      recorder
        ..socketMessage('/ws/game/', {'type': 'phase_change'})
        ..screen('vote');
      await tester.pumpWidget(const SizedBox(), duration: Duration.zero);
      final first = tester.platformDispatcher.frameData.frameNumber;
      final opening = recorder.screens.single;
      final initial = _drawn(first, 6, 18);
      if (delivery != 'one long batch') {
        recorder.takeTimings([initial]);
        expect(opening.firstFrameAt, 18);
      }
      if (delivery == 'waiting') {
        expect(opening.contentAt, isNull);
        recorder.waitingGone();
        now = 26;
        await tester.pumpWidget(const SizedBox(), duration: Duration.zero);
      }
      now = 12000;
      recorder.takeTimings([
        if (delivery == 'one long batch') initial,
        for (var i = 1; i <= 720; i++)
          _drawn(first + i, 6 + i * 16, 18 + i * 16),
      ]);
      expect(opening.toFirstFrame, 8);
      expect(opening.toContent, delivery == 'waiting' ? 24 : 8);
    });
  }

  for (final replace in [false, true]) {
    for (final batch in ['together', 'split', 'after another touch']) {
      testWidgets('older work finishing during a vote cannot answer it '
          '(replacement $replace, $batch)', (tester) async {
        await tester.pumpWidget(const SizedBox());
        var clock = 10.0;
        final recorder = FieldRecorder(
          now: () => clock,
          controlAt: (_, _) => 'main_button',
        )..install();
        addTearDown(recorder.uninstall);
        final page = tester.platformDispatcher;
        recorder.takeTimings([_drawn(page.frameData.frameNumber - 2, 0, 4)]);
        final pointer = GestureBinding.instance.pointerRouter;
        pointer.route(
          const PointerDownEvent(
            timeStamp: Duration(milliseconds: 10),
            pointer: 1,
          ),
        );
        clock = 25;
        final request = recorder.playerRequestStarted()!;
        pointer.route(
          const PointerUpEvent(
            timeStamp: Duration(milliseconds: 25),
            pointer: 1,
          ),
        );
        clock = 64;
        request.applied();
        recorder.screen('vote');
        clock = 71;
        // Flush the lift's Timer.run before checking the delayed timings.
        await tester.pumpWidget(const SizedBox(), duration: Duration.zero);
        final scene = page.frameData.frameNumber;
        final older = _drawn(scene - 1, 5, 87);
        final answer = _drawn(
          replace ? scene + 1 : scene,
          replace ? 78 : 65,
          150,
        );
        final tap = recorder.taps.single;
        final visible = recorder.screens.single;

        if (batch == 'after another touch') {
          clock = 95;
          pointer.route(
            const PointerDownEvent(
              timeStamp: Duration(milliseconds: 95),
              pointer: 2,
            ),
          );
          pointer.route(const PointerCancelEvent(pointer: 2));
        }
        if (batch == 'split') {
          clock = 90;
          recorder.takeTimings([older]);
          expect(tap.done, isFalse);
          expect(visible.firstFrameAt, isNot(87));
        }
        clock = 155;
        recorder.takeTimings([if (batch != 'split') older, answer]);
        expect(tap.done, isTrue);
        expect(tap.shownAt, 150);
        expect(tap.downFrameAt, 150);
        expect(tap.upFrameAt, 150);
        expect(tap.toShown, 86);
        expect(visible.firstFrameAt, 150);
        expect(visible.contentAt, 150);
      });
    }
  }
}
