import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/perf/field_pacing.dart';
import 'package:midnight_village/core/perf/field_recorder.dart';
import 'package:midnight_village/core/perf/field_summary.dart';
import 'package:midnight_village/core/perf/perf.dart';

const _step = 1000 / 60;

/// Picture [number], finished at [finish] (ms), its build and its raster as
/// long as said.
FrameTiming _picture(
  int number,
  double finish, {
  double build = 3,
  double raster = 5,
}) {
  int us(double ms) => (ms * 1000).round();
  final drawn = finish - raster;
  return FrameTiming(
    frameNumber: number,
    vsyncStart: us(drawn - build),
    buildStart: us(drawn - build),
    buildFinish: us(drawn),
    rasterStart: us(drawn),
    rasterFinish: us(finish),
    rasterFinishWallTime: us(finish),
  );
}

List<num> _counts(PaceStats p) => [
  p.pictures,
  p.late,
  p.over50,
  p.over100,
  p.page,
  p.drawing,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late double t;
  late FieldPacing pacing;
  setUp(() {
    t = 0;
    pacing = FieldPacing(
      now: () => t,
      screenAt: (_) => 'talk',
      movesAt: (_) => const [],
    );
  });

  void draw(
    int number,
    double finish, {
    bool more = false,
    double build = 3,
    double raster = 5,
  }) {
    pacing
      ..frameEnded(number, wantsMore: more)
      ..timings([_picture(number, finish, build: build, raster: raster)]);
  }

  void finger(double at, {bool asked = true}) {
    t = at;
    pacing.fingerMoved(at, asked: asked);
  }

  test('a still screen counts nothing, however long between its pictures', () {
    for (var i = 0; i < 5; i++) {
      draw(i, 100 + i * 1000);
    }
    expect(pacing.screens, isEmpty);
  });

  test('a steady animation counts every gap and none late; its first picture '
      'has none before it', () {
    for (var i = 0; i <= 60; i++) {
      draw(i, 100 + i * _step, more: i < 60);
    }
    draw(61, 9000);
    final talk = pacing.screens['talk']!;
    expect(_counts(talk), [60, 0, 0, 0, 0, 0]);
    expect(talk.ms, closeTo(1000, 0.1));
    expect(talk.worst, closeTo(_step, 0.01));
  });

  group('one stall is one late picture, with the side that was late', () {
    for (final (what, build, raster, page, drawing) in [
      ('the page', 90.0, 5.0, 1, 0),
      ('the drawing worker', 3.0, 90.0, 0, 1),
      ('both', 50.0, 50.0, 1, 1),
      ('neither', 3.0, 5.0, 0, 0),
    ]) {
      test(what, () {
        draw(1, 100, more: true);
        draw(2, 100 + _step, more: true);
        draw(3, 230, more: true, build: build, raster: raster);
        draw(4, 230 + _step);
        final talk = pacing.screens['talk']!;
        expect(_counts(talk), [3, 1, 1, 1, page, drawing]);
        expect(talk.worst, closeTo(230 - 100 - _step, 0.01));
      });
    }
  });

  test('late, over 50 and over 100 ms each start past their own mark', () {
    var at = 100.0;
    draw(0, at, more: true);
    for (final (i, gap) in [25.0, 26.0, 50.0, 51.0, 100.0, 101.0].indexed) {
      draw(i + 1, at += gap, more: true);
    }
    expect(_counts(pacing.screens['talk']!), [6, 5, 3, 1, 0, 0]);
  });

  test('a finger moving counts from its first move, then picture to picture, '
      'also where the move came before the last picture was out', () {
    draw(1, 100);
    for (var i = 0; i < 4; i++) {
      finger(1000 + i * _step);
      draw(2 + i, 1020 + i * _step);
    }
    final talk = pacing.screens['talk']!;
    expect(_counts(talk), [4, 0, 0, 0, 0, 0]);
    expect(talk.worst, closeTo(20, 0.01));
    expect(talk.ms, closeTo(20 + 3 * _step, 0.01));
  });

  test('a quick phone\'s drag counts whole gaps, not from each move', () {
    draw(1, 100);
    for (var i = 0; i < 4; i++) {
      finger(1000 + i * _step);
      draw(2 + i, 1010 + i * _step);
    }
    expect(pacing.screens['talk']!.ms, closeTo(10 + 3 * _step, 0.01));
  });

  test('a finger that rests, then moves again, counts no rest', () {
    draw(1, 100);
    finger(1000);
    draw(2, 1012);
    draw(3, 3000);
    finger(5000);
    draw(4, 5012);
    final talk = pacing.screens['talk']!;
    expect(_counts(talk), [2, 0, 0, 0, 0, 0]);
    expect(talk.worst, closeTo(12, 0.01));
  });

  test('a finger moving over nothing that answers it counts nothing', () {
    draw(1, 100);
    for (var i = 0; i < 100; i++) {
      finger(200 + i * _step, asked: false);
    }
    draw(2, 2000);
    expect(pacing.screens, isEmpty);
  });

  test('a stall under a moving finger is late', () {
    draw(1, 100);
    finger(1000);
    draw(2, 1012);
    for (var i = 1; i < 8; i++) {
      finger(1000 + i * _step);
    }
    draw(3, 1150, build: 110);
    expect(_counts(pacing.screens['talk']!), [2, 1, 1, 1, 1, 0]);
  });

  test('frames the engine replaced have no picture: the gap runs across', () {
    draw(1, 100, more: true);
    pacing
      ..frameEnded(2, wantsMore: true)
      ..frameEnded(3, wantsMore: true);
    draw(4, 100 + 3 * _step);
    final talk = pacing.screens['talk']!;
    expect(_counts(talk), [1, 1, 0, 0, 0, 0]);
    expect(talk.worst, closeTo(50, 0.01));
  });

  test('pictures are taken in order, also across batches', () {
    for (var i = 1; i <= 4; i++) {
      pacing.frameEnded(i, wantsMore: true);
    }
    pacing
      ..timings([_picture(2, 116), _picture(1, 100)])
      ..timings([_picture(2, 116), _picture(4, 148), _picture(3, 132)]);
    expect(pacing.screens['talk']!.pictures, 3);
    expect(pacing.screens['talk']!.ms, closeTo(48, 0.01));
  });

  test('a gap the page was hidden in is not counted; the next is', () {
    draw(1, 100, more: true);
    t = 105;
    pacing.hidden();
    draw(2, 112, more: true);
    t = 60000;
    pacing.shown();
    draw(3, 60010, more: true);
    draw(4, 60026);
    expect(_counts(pacing.screens['talk']!), [1, 0, 0, 0, 0, 0]);
  });

  test('a report sent in the middle of a movement loses no gap', () {
    draw(1, 100, more: true);
    draw(2, 116, more: true);
    pacing.clear();
    draw(3, 132);
    expect(pacing.screens['talk']!.pictures, 1);
  });

  group('in the recorder', () {
    FieldRecorder recorderOf(double Function() now) =>
        FieldRecorder(now: now, controlAt: (_, _) => null);

    void drawn(FieldRecorder r, int number, double finish) {
      r.pacing.frameEnded(number, wantsMore: true);
      r.takeTimings([_picture(number, finish)]);
    }

    test('each change of screen counts its own pictures, and the screen all; '
        'one still moving when a report goes out stays', () {
      final recorder = recorderOf(() => t)..screen('talk');
      t = 100;
      recorder.moving(#home, 'crossfade');
      recorder.moving(#shell, 'dawn');
      t = 200;
      recorder.moving(#home, null);
      for (final (i, at) in [90.0, 150.0, 300.0].indexed) {
        drawn(recorder, i, at);
      }
      recorder.clear(keepPending: true);
      expect(recorder.pacing.screens, isEmpty);
      t = 400;
      recorder.moving(#shell, null);
      drawn(recorder, 3, 390);
      drawn(recorder, 4, 500);
      expect(recorder.pacing.changes.keys, ['dawn']);
      expect(recorder.pacing.changes['dawn']!.pictures, 1);
      expect(recorder.pacing.screens['talk']!.pictures, 2);
    });

    test('two switchers moving at once: each settles only its own change', () {
      final recorder = recorderOf(() => t);
      t = 100;
      recorder.moving(#home, 'crossfade');
      recorder.moving(#shell, 'dawn');
      t = 200;
      recorder.moving(#home, null);
      for (final (i, at) in [90.0, 150.0, 300.0].indexed) {
        drawn(recorder, i, at);
      }
      expect(recorder.pacing.changes['crossfade']!.pictures, 1);
      expect(recorder.pacing.changes['dawn']!.pictures, 2);
    });

    testWidgets('it reads the app\'s own frames, finger and lifecycle, and '
        'asks for no frame', (tester) async {
      double clock() =>
          tester.binding.clock.now().microsecondsSinceEpoch / 1000;
      final recorder = recorderOf(clock)..install();
      addTearDown(recorder.uninstall);
      int frame() => tester.platformDispatcher.frameData.frameNumber;
      final x = ValueNotifier<double>(0);
      addTearDown(x.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) => x.value += d.delta.dx,
            child: ListenableBuilder(
              listenable: x,
              builder: (_, _) => Text('${x.value}'),
            ),
          ),
        ),
      );
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
      recorder.takeTimings([_picture(frame(), clock())]);

      final finger = await tester.startGesture(const Offset(100, 100));
      Duration stamp() => Duration(microseconds: (clock() * 1000).round());
      await tester.pump(const Duration(seconds: 1));
      await finger.moveBy(const Offset(60, 0), timeStamp: stamp());
      await finger.moveBy(const Offset(60, 0), timeStamp: stamp());
      final moved = clock();
      await tester.pump(const Duration(milliseconds: 16));
      recorder.takeTimings([_picture(frame() + 1, moved + 24)]);
      expect(recorder.pacing.screens['opening']!.pictures, 1);
      expect(recorder.pacing.screens['opening']!.ms, closeTo(24, 0.01));
      await finger.up();

      recorder.pacing.clear();
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      recorder.pacing.frameEnded(frame() + 1, wantsMore: true);
      await tester.pump(const Duration(seconds: 5));
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      recorder.takeTimings([_picture(frame() + 2, clock() + 20)]);
      expect(recorder.pacing.screens, isEmpty);
    });

    testWidgets('a frame that leaves an animation running says it wants '
        'another', (tester) async {
      final recorder = recorderOf(() => 0)..install();
      addTearDown(recorder.uninstall);
      final controller = AnimationController(
        vsync: tester,
        duration: const Duration(milliseconds: 100),
      );
      controller.forward();
      await tester.pump();
      final number = tester.platformDispatcher.frameData.frameNumber;
      recorder.takeTimings([_picture(number, 100), _picture(number + 1, 116)]);
      expect(recorder.pacing.screens['opening']!.pictures, 1);
      controller.dispose();
    });
  });

  test('a summary sends the gaps per screen and change, keeping the vote when '
      'it must cut; none moved, no key', () {
    final recorder = FieldRecorder(now: () => t, controlAt: (_, _) => null)
      ..voteRoute(VoteRoute.accepted, lock: true);
    Map<String, Object?> sent({int entries = mostEntries}) => fieldSummary(
      recorder,
      commit: 'faf62a1',
      end: 'hidden',
      entries: entries,
    )!;
    expect(sent(), isNot(contains('pace')));

    PaceStats some(int pictures) {
      final stats = PaceStats();
      for (var i = 0; i < pictures; i++) {
        stats.add(i == 0 ? 60 : 16.66, build: 2, raster: i == 0 ? 40 : 4);
      }
      return stats;
    }

    recorder.pacing.screens.addAll({
      for (final (i, name) in ['talk', 'table', 'vote'].indexed)
        name: some(9 - i),
    });
    recorder.pacing.changes.addAll({
      for (final (i, name) in [
        'nightfall',
        'dawn',
        'vote_opens',
        'vote_ends',
      ].indexed)
        name: some(9 - i),
    });
    final pace = sent(entries: 2)['pace']! as Map<String, Object?>;
    final screens = pace['screens']! as Map<String, Object?>;
    expect(screens.keys, unorderedEquals(['vote', 'talk']));
    expect(screens['talk'], {
      'pictures': 9,
      'ms': 193.3,
      'late': 1,
      'over_50': 1,
      'over_100': 0,
      'worst': 60.0,
      'page': 0,
      'drawing': 1,
    });
    expect((pace['changes']! as Map).keys, ['vote_opens', 'vote_ends']);
  });
}
