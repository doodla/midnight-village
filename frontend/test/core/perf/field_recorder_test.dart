import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show SizedBox;
import 'package:midnight_village/core/perf/field_recorder.dart';
import 'package:midnight_village/core/perf/field_summary.dart';
import 'package:midnight_village/core/perf/perf.dart';
import 'package:midnight_village/core/perf/perf_records.dart';
import 'package:midnight_village/design_system/perf/control_kind.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../helpers/finger.dart';
import '../../helpers/shell_setup.dart';

/// The test's clock, as the page's: ms on the fake clock.
double _now(WidgetTester tester) =>
    tester.binding.clock.now().microsecondsSinceEpoch / 1000;

Duration _stamp(WidgetTester tester) =>
    Duration(microseconds: tester.binding.clock.now().microsecondsSinceEpoch);

/// Switches the recorder on for one test, and off again after it.
FieldRecorder _on(WidgetTester tester) {
  final recorder = FieldRecorder(now: () => _now(tester), controlAt: controlAt)
    ..install();
  Perf.recorder = recorder;
  addTearDown(() {
    recorder.uninstall();
    Perf.recorder = const PerfOff();
  });
  return recorder;
}

/// 08 at the talk, signed in through the app's own home (`HomeGate`).
Future<ShellSetup> _talk(WidgetTester tester) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_discussion_choose_seer'),
    learned: {...Cue.values},
    appRoutes: true,
    before: (s) =>
        s.answerPost('/night-results/seen/', 'game/night_results_seen'),
  );
  await s.settle(tester);
  return s;
}

/// "Ready to vote", pressed as a finger does, each event with its own time
/// stamp; then frames until the tap has finished.
Future<void> _pressReady(WidgetTester tester, ShellSetup s) async {
  s.answerPost('/ready/', 'game/ready_talk');
  final at = tester.getCenter(find.byType(PrimaryButton).last);
  final finger = await tester.createGesture();
  await finger.down(at, timeStamp: _stamp(tester));
  for (var i = 0; i < fingerFrames; i++) {
    tester.binding.scheduleFrame();
    await tester.pump(fingerFrame);
  }
  await finger.up(timeStamp: _stamp(tester));
  for (var i = 0; i < 6; i++) {
    await tester.pump(fingerFrame);
  }
}

void main() {
  testWidgets('a tap is recorded with every leg, in order: the finger, the '
      'app handling it, its frame, its request leaving and answered, the '
      'answer applied and the frame after', (tester) async {
    final recorder = _on(tester);
    final s = await _talk(tester);

    await _pressReady(tester, s);

    final tap = recorder.taps.singleWhere((t) => t.control == 'main_button');
    expect(tap.done, isTrue);
    expect(tap.screen, 'talk');
    final request = tap.request!;
    expect(request.method, 'POST');
    expect(request.path, endsWith('/ready/'));
    expect(request.path, isNot(matches(RegExp(r'\d'))));
    expect(request.cause, 'tap');
    final legs = [
      tap.downAt,
      tap.upAt!,
      tap.heardUpAt!,
      request.queuedAt,
      request.leftAt!,
      request.doneAt!,
      tap.appliedAt!,
      tap.shownAt!,
    ];
    for (var i = 1; i < legs.length; i++) {
      expect(legs[i], greaterThanOrEqualTo(legs[i - 1]), reason: 'leg $i');
    }
    expect(tap.upFrameAt!, greaterThanOrEqualTo(tap.heardUpAt!));
    expect(tap.upFrameAt! - tap.downAt, greaterThan(0));
    expect(tap.shownAt! - tap.appliedAt!, greaterThan(0));

    await s.settle(tester);
    await s.close(tester);
  });

  testWidgets('where the engine reports frame timings, a tap\'s frames are '
      'the engine\'s own raster finish, and the tap finishes only on them', (
    tester,
  ) async {
    final recorder = _on(tester);
    final s = await _talk(tester);
    FrameTiming drawn(double endMs) {
      final end = (endMs * 1000).round();
      return FrameTiming(
        frameNumber: tester.platformDispatcher.frameData.frameNumber,
        vsyncStart: end - 3000,
        buildStart: end - 3000,
        buildFinish: end - 2000,
        rasterStart: end - 2000,
        rasterFinish: end,
        rasterFinishWallTime: end,
      );
    }

    // The engine reports here: from now a tap waits for its frames' timings.
    recorder.takeTimings([drawn(_now(tester) - 500)]);
    await _pressReady(tester, s);
    final tap = recorder.taps.singleWhere((t) => t.control == 'main_button');
    expect(tap.done, isFalse, reason: 'its frames\' timings are not in yet');

    // The frames were finished 7 ms after each stand-in's mark.
    final later = _now(tester) + 7;
    recorder.takeTimings([drawn(later)]);
    expect(tap.done, isTrue);
    expect(tap.shownAt, later);
    expect(tap.upFrameAt, later);

    await s.settle(tester);
    await s.close(tester);
  });

  test('frames are counted per screen, by length, and at rest', () {
    var t = 0.0;
    final recorder = FieldRecorder(now: () => t, controlAt: (_, _) => null);
    recorder.screen('vote');
    FrameTiming frame(double startMs, double totalMs) => FrameTiming(
      vsyncStart: (startMs * 1000).round(),
      buildStart: (startMs * 1000).round(),
      buildFinish: (startMs * 1000 + 2000).round(),
      rasterStart: (startMs * 1000 + 2000).round(),
      rasterFinish: ((startMs + totalMs) * 1000).round(),
      rasterFinishWallTime: ((startMs + totalMs) * 1000).round(),
    );
    recorder.takeTimings([frame(100, 10), frame(200, 40), frame(5000, 120)]);
    t = 65000;
    recorder.settleRest();
    final f = recorder.frames['vote']!;
    expect(f.frames, 3);
    expect([f.over16, f.over32, f.over50, f.over100], [2, 2, 1, 1]);
    expect(f.worst, 120);
    expect(f.restFrames, 1, reason: 'the frame at 5 s came with nothing new');
    // At rest from 1 s (a second after the screen came) to 65 s.
    expect(f.restPerMinute, closeTo(60 / 64, 0.001));
  });

  test('the frames drawn while a change moves are also counted under its '
      'name, long ones among them; none after it settles', () {
    var t = 0.0;
    final recorder = FieldRecorder(now: () => t, controlAt: (_, _) => null);
    recorder.screen('talk');
    FrameTiming frame(double startMs, double totalMs) => FrameTiming(
      vsyncStart: (startMs * 1000).round(),
      buildStart: (startMs * 1000).round(),
      buildFinish: (startMs * 1000 + 2000).round(),
      rasterStart: (startMs * 1000 + 2000).round(),
      rasterFinish: ((startMs + totalMs) * 1000).round(),
      rasterFinishWallTime: ((startMs + totalMs) * 1000).round(),
    );
    t = 100;
    recorder.moving(#shell, 'dawn');
    t = 400;
    recorder.moving(#shell, null);
    recorder.takeTimings([frame(50, 10), frame(150, 40), frame(300, 8)]);
    recorder.takeTimings([frame(500, 60)]);
    final dawn = recorder.moves['dawn']!;
    expect(dawn.frames, 2);
    expect([dawn.over16, dawn.over32, dawn.over50], [1, 1, 0]);
    expect(dawn.worst, 40);
    expect(recorder.frames['talk']!.frames, 4, reason: 'and per screen');
    recorder.clear();
    expect(recorder.moves, isEmpty);
  });

  test('two switchers moving at once: each settles only its own change', () {
    var t = 0.0;
    final recorder = FieldRecorder(now: () => t, controlAt: (_, _) => null);
    FrameTiming frame(double startMs) => FrameTiming(
      vsyncStart: (startMs * 1000).round(),
      buildStart: (startMs * 1000).round(),
      buildFinish: (startMs * 1000 + 2000).round(),
      rasterStart: (startMs * 1000 + 2000).round(),
      rasterFinish: (startMs * 1000 + 8000).round(),
      rasterFinishWallTime: (startMs * 1000 + 8000).round(),
    );
    t = 100;
    recorder.moving(#home, 'crossfade');
    recorder.moving(#shell, 'dawn');
    t = 200;
    recorder.moving(#home, null);
    t = 400;
    recorder.moving(#shell, null);
    recorder.takeTimings([frame(150), frame(300)]);
    expect(recorder.moves['crossfade']!.frames, 1);
    expect(recorder.moves['dawn']!.frames, 2);
  });

  test('a path loses its ids, codes and query', () {
    expect(
      cleanPath('https://x.example/api/onuw/games/123/vote/?t=abc'),
      '/api/onuw/games/·/vote/',
    );
    expect(cleanPath('/api/lobbies/QWERTY/join/'), '/api/lobbies/·/join/');
    expect(serverTiming('connect;dur=12.5, total;dur=50'), (
      connect: 12.5,
      total: 50.0,
    ));
  });

  test('a touch on nothing that takes a tap is no tap', () {
    final recorder = FieldRecorder(now: () => 0, controlAt: (_, _) => null)
      ..install();
    addTearDown(recorder.uninstall);
    for (final x in [1.0, 20.0]) {
      GestureBinding.instance.pointerRouter.route(
        PointerDownEvent(position: Offset(x, 1)),
      );
    }
    expect(recorder.taps, isEmpty);
  });

  // The 29 Nov report (`field_report.txt`): "nightBoard > yourCard (socket
  // game_started) 139305 ms", the last socket message 139 s before.
  testWidgets('a screen change with no tap or socket message within a second '
      'before it has no cause: counted apart, never timed', (tester) async {
    var t = 0.0;
    final recorder = FieldRecorder(now: () => t, controlAt: (_, _) => null);
    recorder.screen('nightBoard');
    recorder.socketMessage('wss://x/ws/game/7/', '{"type":"game_started"}');
    t = 139305;
    recorder.screen('yourCard');
    t = 140000;
    recorder.socketMessage('wss://x/ws/game/7/', '{"type":"night_window"}');
    t = 140300;
    recorder.screen('nightBoard');

    final [_, stale, prompt] = recorder.screens;
    expect(stale.cause, 'none');
    expect(stale.causeAt, 139305);
    expect(prompt.cause, 'socket night_window');
    expect(prompt.causeAt, 140000);
    tester.binding.scheduleFrame();
    await tester.pump();

    final mark = recorder.httpQueued()!..left(RequestOptions(path: '/me/'));
    await mark.watch(Future.value(null));
    final summary = fieldSummary(recorder, commit: 'faf62a1', end: 'hidden')!;
    final screens = summary['screens']! as Map<String, Object?>;
    expect(screens['nightBoard > yourCard (none)'], {'n': 1});
    expect(
      (screens['yourCard > nightBoard (socket night_window)']!
          as Map<String, Object?>)['first'],
      isNotEmpty,
    );
    expect(summary['cause_within_ms'], FieldRecorder.busyFor);
  });

  testWidgets('a screen change an answer brings is timed from the socket '
      'message or tap that asked, while each step came within a second', (
    tester,
  ) async {
    var t = 0.0;
    final recorder = FieldRecorder(now: () => t, controlAt: (_, _) => null);
    recorder.socketMessage('wss://x/ws/game/7/', '{"type":"game_started"}');
    t = 40;
    final mark = recorder.httpQueued()!..left(RequestOptions(path: '/me/'));
    t = 1800;
    await mark.watch(Future.value(null));
    t = 1830;
    recorder.screen('yourCard');
    t = 5000;
    recorder.screen('nightBoard');

    expect(recorder.requests.single.origin, (
      cause: 'socket game_started',
      at: 0.0,
    ));
    expect(recorder.screens.first.cause, 'socket game_started');
    expect(recorder.screens.first.causeAt, 0);
    expect(recorder.screens.last.cause, 'none');
    await tester.pump();
  });

  // The 29 Nov report: "table tap other [android chrome] x18: 822/3132", a
  // touch on bare paper timed to whatever frame came next.
  testWidgets('a tap that starts nothing (no request, screen change or frame '
      'asked for) is counted, not timed; one that asks for a frame is timed', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox());
    final recorder = FieldRecorder(
      now: () => _now(tester),
      controlAt: (_, _) => 'other',
    )..install();
    addTearDown(recorder.uninstall);
    recorder.screen('table');
    await tester.pumpAndSettle();

    Future<TapRecord> touch({required bool draws}) async {
      final router = GestureBinding.instance.pointerRouter;
      router.route(PointerDownEvent(timeStamp: _stamp(tester), pointer: 1));
      router.route(PointerUpEvent(timeStamp: _stamp(tester), pointer: 1));
      if (draws) SchedulerBinding.instance.scheduleFrame();
      await tester.pump(Duration.zero);
      return recorder.taps.last;
    }

    final bare = await touch(draws: false);
    await tester.pump(const Duration(seconds: 3));
    final drawn = await touch(draws: true);
    await tester.pump();

    expect(bare.done, isTrue);
    expect(bare.idle, isTrue);
    expect(bare.toScreen, isNull);
    expect(bare.total, isNull);
    expect(drawn.idle, isFalse);
    expect(drawn.toScreen, isNotNull);
    final taps =
        fieldSummary(recorder, commit: 'faf62a1', end: 'hidden')!['taps']!
            as Map<String, Object?>;
    final other = taps['table tap other']! as Map<String, Object?>;
    expect(other['n'], 2);
    expect(other['idle'], 1);
    expect(other['total'], hasLength(1));
  });

  test('where the browser gives it, a request splits into a new '
      'connection, the time before it went (a preflight) and the wait for '
      'its first byte; where it does not, only the round trip', () async {
    var t = 1000.0;
    NetTiming? net = (
      start: 1002,
      end: 1700,
      setup: 120,
      requestAt: 1400,
      firstByteAt: 1650,
    );
    final recorder = FieldRecorder(
      now: () => t,
      controlAt: (_, _) => null,
      resourceTiming: (_, _) => net,
    );
    Future<HttpRecord> ask() async {
      final mark = recorder.httpQueued()!
        ..left(RequestOptions(path: 'https://api.example/api/me/table/'));
      t += 710;
      await mark.watch(Future.value(null));
      return recorder.requests.last;
    }

    final told = await ask();
    expect(told.setup, 120);
    expect(told.before, 280, reason: '1400 - 1000 - 120');
    expect(told.wait, 250);
    expect(told.roundTrip, 698);

    net = (
      start: 1712,
      end: 2400,
      setup: null,
      requestAt: null,
      firstByteAt: null,
    );
    final hidden = await ask();
    expect([hidden.setup, hidden.before, hidden.wait], [null, null, null]);
    expect(hidden.roundTrip, 688);
  });
}
