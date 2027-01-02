import 'dart:ui' show FrameTiming;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/widgets.dart' show RichText, Size, TextStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/perf/field_pacing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/features/speed/speed_pages.dart';
import 'package:midnight_village/features/speed/speed_result.dart';
import 'package:midnight_village/features/speed/speed_run.dart';
import 'package:midnight_village/features/speed/speed_scope.dart';
import 'package:midnight_village/features/speed/speed_script.dart';

import '../../helpers/fake_wakelock_service.dart';

const _own = 1000 / 120;

/// Pictures this many ms after one another, on a screen of 120 a second.
PaceStats _stats(List<double> gaps) {
  final stats = PaceStats();
  for (final gap in gaps) {
    stats.add(gap, build: 2, raster: gap - 5);
    for (final length in [PaceStats.sixty, _own]) {
      stats.fill(length, (gap / length).round());
    }
  }
  return stats;
}

/// An animation of 200 pictures, one every [gap] ms, as the run counts it.
PaceStats _steady(double gap) {
  var now = 0.0;
  final pacing = FieldPacing(
    now: () => now,
    screenAt: (_) => 'nightfall',
    movesAt: (_) => const [],
    intervals: const [_own, PaceStats.sixty],
  );
  for (var i = 1; i <= 200; i++) {
    final shown = (i * gap * 1000).round();
    now = shown / 1000 - 5;
    pacing
      ..frameEnded(i, wantsMore: true)
      ..timings([
        FrameTiming(
          frameNumber: i,
          vsyncStart: shown - 8000,
          buildStart: shown - 8000,
          buildFinish: shown - 5000,
          rasterStart: shown - 5000,
          rasterFinish: shown,
          rasterFinishWallTime: shown,
        ),
      ]);
  }
  return pacing.screens['nightfall']!;
}

SpeedRound _round(
  Map<Moment, PaceStats> moments, {
  List<bool> touched = const [false, false],
}) => SpeedRound(
  touched: touched,
  moments: moments,
  restless: const {},
  picturesReady: 12,
  missed: const [],
);

SpeedResult _result(
  List<SpeedRound> rounds, {
  bool reducedMotion = false,
  Map<String, Object?> visit = const {'code_kept': true},
}) => SpeedResult(
  rounds: rounds,
  period: _own,
  run: 1,
  visit: visit,
  reducedMotion: reducedMotion,
  textScale: 1.3,
  phone: const {
    'agent': 'Mozilla/5.0 (Linux; Android 10; K) Chrome/140.0.0.0 Mobile',
  },
);

void main() {
  test('a screen of 120 a second is counted at its own rate and at 60', () {
    final stats = _stats([for (var i = 0; i < 20; i++) 16.7]);

    expect(SpeedResult.percent([stats], PaceStats.sixty), 100);
    expect(SpeedResult.percent([stats], _own), 50);
  });

  for (final (gap, share) in [(16.7, 100), (22.0, 75), (33.3, 50)]) {
    test('a steady picture every $gap ms is smooth $share of 100', () {
      final result = _result([
        _round({Moment.nightfall: _steady(gap)}),
      ]);

      expect(result.smooth, closeTo(share, 2));
    });
  }

  test('a moment in which nothing moved has no share', () {
    expect(SpeedResult.percent([PaceStats()], PaceStats.sixty), isNull);
  });

  test('an evenly slow moment is worse than one with a single long pause', () {
    final paused = _stats([for (var i = 0; i < 100; i++) 16.7, 300]);
    final slow = _stats([for (var i = 0; i < 40; i++) 33.4]);
    final rounds = [
      _round({Moment.deal: paused, Moment.card: slow, Moment.dawn: paused}),
      _round({Moment.nightfall: paused}),
    ];

    for (final order in [rounds, rounds.reversed.toList()]) {
      final worst = _result(order).worst!;
      expect(worst.moment, Moment.card);
      expect(SpeedResult.share(worst.stats), 50);
    }
    expect(SpeedResult.share(paused), greaterThan(80));
  });

  test('of two moments equally smooth, the longer pause is worse', () {
    final even = _stats([50, 50, 50, 50]);
    final paused = _stats([150, 16.7, 16.7, 16.7]);
    expect(SpeedResult.share(even), SpeedResult.share(paused));

    for (final moments in [
      {Moment.deal: even, Moment.dawn: paused},
      {Moment.deal: paused, Moment.dawn: even},
    ]) {
      expect(_result([_round(moments)]).worst!.stats, same(paused));
    }
  });

  test(
    'a moment in which nothing moved is not the worst, and ends the score',
    () {
      final result = _result([
        _round({
          Moment.deal: PaceStats(),
          Moment.card: _stats([33.4]),
        }),
      ]);

      expect(result.worst!.moment, Moment.card);
      expect(result.smooth, isNull);
      expect(result.toJson(), containsPair('smooth', null));
    },
  );

  test('the headline counts both rounds and names the worst moment', () {
    final result = _result([
      _round({
        Moment.deal: _stats([200]),
        Moment.card: _stats([16.7]),
      }),
      _round({
        Moment.deal: _stats([16.7]),
      }),
    ]);

    expect(result.worst!.moment, Moment.deal);
    expect(result.smooth, 100 * 3 ~/ 14);
    expect(result.firstFour, result.smooth);
    expect(SpeedResult.seconds(200), '0.2');
    expect(result.gameKept, isTrue);
    expect(
      result.toJson(),
      allOf(
        containsPair('browser', 'Chrome/140.0.0.0'),
        containsPair('android', true),
        containsPair('screen_hz', 120),
        containsPair('reduced_motion', false),
        containsPair('text_scale', 1.3),
      ),
    );
  });

  test('the first four have a score of their own, as before the rest', () {
    final fast = _stats([16.7]);
    final slow = _stats([33.4]);
    SpeedResult of(PaceStats rest) => _result([
      _round({
        for (final moment in Moment.values)
          moment: Moment.firstFour.contains(moment) ? fast : rest,
      }),
    ]);

    expect(of(slow).firstFour, 100);
    expect(of(slow).smooth, lessThan(70));
    expect(of(PaceStats()).firstFour, 100);
    expect(of(PaceStats()).smooth, isNull);
    expect(of(slow).toJson(), containsPair('first_four', 100));
  });

  test('every moment in the JSON has a number for each column', () {
    final json = _result([
      _round({
        Moment.deal: _stats([16.7]),
      }),
    ]).toJson();
    final round = (json['rounds']! as List).single as Map;

    expect(
      (round['moments'] as Map)['deal'],
      hasLength((json['columns']! as List).length),
    );
  });

  group('the result page', () {
    final steady = _stats([16.7, 16.7]);
    SpeedRound round({PaceStats? nightfall}) => _round({
      for (final moment in Moment.values) moment: steady,
      Moment.nightfall: ?nightfall,
    });
    Future<void> show(
      WidgetTester tester,
      SpeedResult result, {
      Size size = const Size(1080 / 2.625, 2400 / 2.625),
    }) async {
      tester.view
        ..physicalSize = size * 2.625
        ..devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      await storeInMemory();
      final run = SpeedRun(
        letters: const TextStyle(),
        load: () => throw StateError('not asked for'),
        picturesReady: Future.value(),
        wakelock: FakeWakelockService(),
      )..value = SpeedDone(result);
      addTearDown(run.dispose);
      await tester.pumpWidget(SpeedApp(run: run));
    }

    testWidgets('shows a score when every moment was measured', (tester) async {
      await show(tester, _result([round(), round()]));

      expect(find.text('Smooth 100 of 100.'), findsOneWidget);
      expect(find.text(SpeedCopy.notMeasured), findsNothing);
      expect(find.text(SpeedCopy.touched), findsNothing);
    });

    testWidgets('shows the version the copied result has', (tester) async {
      final result = _result([round(), round()]);
      await show(tester, result);

      expect(find.text('Test ${result.toJson()['v']}.'), findsOneWidget);
    });

    testWidgets('says that the screen was touched', (tester) async {
      await show(
        tester,
        _result([
          round(),
          _round(round().moments, touched: const [false, true]),
        ]),
      );

      expect(find.text('Smooth 100 of 100.'), findsOneWidget);
      expect(find.text(SpeedCopy.touched), findsOneWidget);
    });

    testWidgets('shows no score when animations are off', (tester) async {
      final result = _result([
        round(nightfall: PaceStats()),
        round(nightfall: PaceStats()),
      ], reducedMotion: true);
      await show(tester, result);

      expect(find.text(SpeedCopy.animationsOff), findsOneWidget);
      expect(find.textContaining('of 100'), findsNothing);
      expect(find.textContaining('Worst'), findsNothing);
      expect(
        result.toJson(),
        allOf(
          containsPair('smooth', null),
          containsPair('first_four', null),
          containsPair('worst', null),
          containsPair('reduced_motion', true),
        ),
      );
    });

    testWidgets('says which moment has no pictures in place of a score', (
      tester,
    ) async {
      await show(tester, _result([round(nightfall: PaceStats()), round()]));

      expect(find.text(SpeedCopy.notEvery), findsOneWidget);
      expect(find.text(SpeedCopy.notMeasured), findsOneWidget);
      expect(find.textContaining('Smooth'), findsNothing);
      expect(find.textContaining('First four:'), findsNothing);
    });

    testWidgets('no word is broken on a small phone with large text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await show(
        tester,
        _result([round(nightfall: PaceStats()), round()]),
        size: const Size(360, 640),
      );

      expect(tester.takeException(), isNull);
      for (final text in tester.renderObjectList<RenderParagraph>(
        find.byType(RichText),
      )) {
        expect(
          text.size.width,
          greaterThanOrEqualTo(text.getMinIntrinsicWidth(double.infinity)),
          reason: text.text.toPlainText(),
        );
      }
    });

    for (final (kept, words) in [
      (true, SpeedCopy.gameKept),
      (false, SpeedCopy.gameNew),
      (null, SpeedCopy.firstRun),
    ]) {
      testWidgets('a phone whose code_kept is $kept reads "$words"', (
        tester,
      ) async {
        await show(
          tester,
          _result([round(), round()], visit: {'code_kept': kept}),
        );

        expect(find.textContaining('$words\n'), findsOneWidget);
      });
    }
  });
}
