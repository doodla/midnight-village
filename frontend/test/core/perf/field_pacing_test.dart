import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/perf/field_pacing.dart';
import 'package:midnight_village/core/perf/field_recorder.dart';
import 'package:midnight_village/core/perf/field_summary.dart';
import 'package:midnight_village/core/perf/perf.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';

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

class _SlowToOpen extends StatefulWidget {
  const _SlowToOpen({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  State<_SlowToOpen> createState() => _SlowToOpenState();
}

class _SlowToOpenState extends State<_SlowToOpen> {
  @override
  void initState() {
    super.initState();
    widget.onOpen();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late double t;
  late FieldPacing pacing;
  void setUpPacing() {
    t = 0;
    pacing = FieldPacing(
      now: () => t,
      screenAt: (_) => 'talk',
      movesAt: (_) => const [],
    );
  }

  setUp(setUpPacing);

  void draw(
    int number,
    double finish, {
    bool more = false,
    double build = 3,
    double? page,
    double raster = 5,
  }) {
    t = finish - raster - build + (page ?? build);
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

  group(
    'the picture a movement starts with counts from its frame\'s start',
    () {
      test('after rest', () {
        draw(1, 100);
        draw(2, 5000, more: true, build: 80, raster: 10);
        draw(3, 5000 + _step);
        final talk = pacing.screens['talk']!;
        expect(_counts(talk), [2, 1, 1, 0, 1, 0]);
        expect(talk.worst, closeTo(90, 0.01));
        expect((talk.due, talk.missed), (6, 4));
      });

      test('from the picture before when that was still being drawn', () {
        draw(1, 100);
        draw(2, 130, more: true, build: 20, raster: 20);
        expect(pacing.screens['talk']!.ms, closeTo(30, 0.01));
      });

      test(
        'a tab hidden and shown again during the rest takes nothing away',
        () {
          draw(1, 100);
          t = 200;
          pacing.hidden();
          t = 900;
          pacing.shown();
          draw(2, 1000, more: true);
          expect(pacing.screens['talk']!.ms, closeTo(8, 0.01));
        },
      );
    },
  );

  group('the slots of a 60-a-second screen', () {
    PaceStats run(Iterable<double> finishes) {
      for (final (i, finish) in finishes.indexed) {
        draw(i, finish, more: true);
      }
      return pacing.screens['talk']!;
    }

    for (final seed in [1, 2, 3]) {
      test('a steady run with 3 ms of jitter misses none (seed $seed)', () {
        final random = Random(seed);
        final talk = run([
          for (var i = 0; i <= 1800; i++)
            100 + i * 16.7 + random.nextDouble() * 6 - 3,
        ]);
        expect(talk.missed, 0);
        expect(talk.due, closeTo(1800, 5));
      });

      test('nor when its first picture came at another moment of the slot '
          '(seed $seed)', () {
        final random = Random(seed);
        for (final late in [4.0, 8.0, 12.0]) {
          final talk = run([
            100 + late,
            for (var i = 1; i <= 120; i++)
              100 + i * _step + random.nextDouble() * 6 - 3,
          ]);
          expect(talk.missed, lessThanOrEqualTo(1), reason: '$late ms');
          setUpPacing();
        }
      });
    }

    test('a steady 22 ms misses about a quarter, and is never late', () {
      final talk = run([for (var i = 0; i <= 600; i++) 100 + i * 22.0]);
      expect(talk.late, 0);
      expect(talk.missed / talk.due, closeTo(1 - _step / 22, 0.01));
    });

    test('one stall of 200 ms misses 11', () {
      final talk = run([
        for (var i = 0; i <= 30; i++) 100 + i * _step,
        for (var i = 0; i <= 30; i++) 800 + i * _step,
      ]);
      expect((talk.due, talk.missed), (30 + 12 + 30, 11));
    });

    test('pictures in pairs fill one slot of two', () {
      final talk = run([
        for (var i = 0; i < 60; i++) ...[
          100 + i * 2 * _step,
          104 + i * 2 * _step,
        ],
      ]);
      expect(talk.missed / talk.due, closeTo(0.5, 0.02));
    });

    for (final rate in [90, 120]) {
      test('a $rate Hz phone fills them all, and its own are counted too', () {
        final own = 1000 / rate;
        pacing = FieldPacing(
          now: () => t,
          screenAt: (_) => 'talk',
          movesAt: (_) => const [],
          intervals: [PaceStats.sixty, own],
        );
        final talk = run([
          for (var i = 0; i <= rate; i++) 100 + i * own,
          for (var i = 1; i <= 60; i++) 1100 + i * _step,
        ]);
        expect(talk.missed, 0);
        expect(talk.due, closeTo(120, 1));
        expect(talk.slots[own]!.due, closeTo(2 * rate, 1));
        expect(talk.slots[own]!.missed, closeTo(rate - 60, 1));
      });
    }

    test('a rest between two movements is no missed slot', () {
      draw(1, 100, more: true);
      draw(2, 100 + _step);
      draw(3, 3000, more: true);
      draw(4, 3000 + _step);
      final talk = pacing.screens['talk']!;
      expect((talk.due, talk.missed), (3, 0));
    });
  });

  group('the side a late picture waited for', () {
    test('a picture queued behind a 40 ms drawing: the drawing only', () {
      draw(1, 100, more: true);
      draw(2, 140, more: true, build: 45, page: 4, raster: 40);
      expect(_counts(pacing.screens['talk']!), [1, 1, 0, 0, 0, 1]);
    });

    test('a page busy with the picture\'s own frame: the page', () {
      draw(1, 100, more: true);
      draw(2, 150, more: true, build: 40, page: 38, raster: 5);
      expect(_counts(pacing.screens['talk']!), [1, 1, 0, 0, 1, 0]);
    });

    test('a page too busy to take the picture back: the drawing', () {
      draw(1, 100, more: true);
      draw(2, 200, more: true, page: 3, raster: 90);
      expect(_counts(pacing.screens['talk']!), [1, 1, 1, 0, 0, 1]);
    });
  });

  group('in the recorder', () {
    FieldRecorder recorderOf(double Function() now) =>
        FieldRecorder(now: now, controlAt: (_, _) => null);

    void drawn(FieldRecorder r, int number, double finish) {
      t = finish - 5;
      r.pacing.frameEnded(number, wantsMore: true);
      r.takeTimings([_picture(number, finish)]);
    }

    test('each change of screen counts its own pictures, and the screen all; '
        'one still moving when a report goes out stays', () {
      final recorder = recorderOf(() => t)..screen('talk');
      drawn(recorder, 0, 90);
      t = 100;
      recorder.moving(#home, 'crossfade');
      recorder.moving(#shell, 'dawn');
      drawn(recorder, 1, 150);
      t = 200;
      recorder.moving(#home, null);
      drawn(recorder, 2, 300);
      recorder.clear(keepPending: true);
      expect(recorder.pacing.screens, isEmpty);
      drawn(recorder, 3, 390);
      t = 400;
      recorder.moving(#shell, null);
      drawn(recorder, 4, 500);
      expect(recorder.pacing.changes.keys, ['dawn']);
      expect(recorder.pacing.changes['dawn']!.pictures, 1);
      expect(recorder.pacing.screens['talk']!.pictures, 2);
    });

    test('two switchers moving at once: each settles only its own change', () {
      final recorder = recorderOf(() => t);
      drawn(recorder, 0, 90);
      t = 100;
      recorder.moving(#home, 'crossfade');
      recorder.moving(#shell, 'dawn');
      drawn(recorder, 1, 150);
      t = 200;
      recorder.moving(#home, null);
      drawn(recorder, 2, 300);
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

    testWidgets('a switcher\'s change counts its own opening picture, the '
        'slowest of it', (tester) async {
      t = 1000;
      final recorder = recorderOf(() => t)..install();
      Perf.recorder = recorder;
      addTearDown(() {
        Perf.recorder = const PerfOff();
        recorder.uninstall();
      });
      Future<void> frame(String stage, {required int before}) async {
        const raster = 5.0;
        final start = t;
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(360, 800)),
              child: SceneSwitcher<String>(
                stage: stage,
                changeBetween: (_, _) => PhaseChange.crossfade,
                child: _SlowToOpen(
                  key: ValueKey(stage),
                  onOpen: () => t += stage == 'vote' ? 130 : 2,
                ),
              ),
            ),
          ),
          duration: const Duration(milliseconds: 16),
        );
        // A test's frames all have one number.
        final number = tester.platformDispatcher.frameData.frameNumber - before;
        final page = t - start;
        t += raster;
        recorder.takeTimings([
          _picture(number, t, build: page, raster: raster),
        ]);
      }

      await frame('talk', before: 1);
      expect(recorder.pacing.screens, isEmpty);
      t = 5000;
      await frame('vote', before: 0);
      final change = recorder.pacing.changes['crossfade']!;
      expect(_counts(change), [1, 1, 1, 1, 1, 0]);
      expect(change.worst, closeTo(135, 0.01));
      expect(change.missed, 7);
      expect(recorder.pacing.screens['opening']!.pictures, 1);
      await tester.pumpAndSettle();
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
        stats
          ..add(i == 0 ? 60 : 16.66, build: 2, raster: i == 0 ? 40 : 4)
          ..fill(PaceStats.sixty, i == 0 ? 4 : 1);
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
      'due': 12,
      'missed': 3,
    });
    expect((pace['changes']! as Map).keys, ['vote_opens', 'vote_ends']);
  });
}
