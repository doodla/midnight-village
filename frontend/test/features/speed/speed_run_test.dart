import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/perf/field_pacing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';
import 'package:midnight_village/features/speed/recorded_table.dart';
import 'package:midnight_village/features/speed/recording.dart';
import 'package:midnight_village/features/speed/speed_pages.dart';
import 'package:midnight_village/features/speed/speed_run.dart';
import 'package:midnight_village/features/speed/speed_scope.dart';
import 'package:midnight_village/features/speed/speed_script.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/contract/contract_shape.dart';
import '../../helpers/fake_wakelock_service.dart';
import '../../helpers/finger.dart';

/// `/speed` plays the real app over a recorded game: both rounds to their
/// end, with no request for a server and nothing of the phone's own changed.

String _text() => File(Recording.asset).readAsStringSync();

/// A network that only writes down who asked for it.
class _NoNetwork extends HttpOverrides {
  final asked = <String>[];

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    asked.add('${StackTrace.current}');
    throw const SocketException('no network in a speed run');
  }
}

/// The number of the frame being pumped: in a test the engine gives every frame
/// the same one.
var _frame = 0;

class _Numbered extends FieldPacing {
  _Numbered({
    required super.now,
    required super.screenAt,
    required super.movesAt,
    super.intervals,
  });

  @override
  void frameEnded(int number, {required bool wantsMore}) =>
      super.frameEnded(_frame, wantsMore: wantsMore);
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() over) async {
  for (var i = 0; i < 20000 && !over(); i++) {
    _frame++;
    await tester.pump(const Duration(milliseconds: 16));
    final at = tester.binding.clock.now().microsecondsSinceEpoch;
    tester.binding.platformDispatcher.onReportTimings?.call([
      FrameTiming(
        vsyncStart: at,
        buildStart: at,
        buildFinish: at + 2000,
        rasterStart: at + 2000,
        rasterFinish: at + 9000,
        rasterFinishWallTime: at + 9000,
        frameNumber: _frame,
      ),
    ]);
  }
}

void _asAPhone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(1080, 2400)
    ..devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
}

SpeedRun _run(
  WidgetTester tester, {
  Future<Recording> Function()? load,
  FakeWakelockService? wakelock,
}) {
  final run = SpeedRun(
    load: load ?? () async => Recording.parse(_text()),
    picturesReady: Future.value(),
    wakelock: wakelock ?? FakeWakelockService(),
    now: () => tester.binding.clock.now().microsecondsSinceEpoch / 1000,
    pacing: _Numbered.new,
  );
  addTearDown(run.dispose);
  return run;
}

void main() {
  tearDown(() {
    forgetRestoredLocalSteps();
    forgetRestoredLearned();
  });

  testWidgets('both rounds play to the dawn, asking no server for anything', (
    tester,
  ) async {
    _asAPhone(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 1.15;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final network = _NoNetwork();
    HttpOverrides.global = network;
    addTearDown(() => HttpOverrides.global = null);
    final recording = Recording.parse(_text());
    await storeInMemory();
    final wakelock = FakeWakelockService();
    final run = _run(tester, wakelock: wakelock);
    final keptAsARoundBegins = <Set<String>>[];
    run.addListener(() async {
      if (run.value is! SpeedPlaying) return;
      final kept = await SharedPreferences.getInstance();
      keptAsARoundBegins.add(kept.getKeys().toSet());
    });

    await tester.pumpWidget(SpeedApp(run: run));
    final over = run.start();
    await _pumpUntil(
      tester,
      () => run.value is SpeedDone || run.value is SpeedBroken,
    );
    await over;
    if (run.value case SpeedBroken(:final halt)) fail('$halt');

    final result = (run.value as SpeedDone).result;
    expect(result.rounds, hasLength(2));
    for (final (index, round) in result.rounds.indexed) {
      expect(round.missed, isEmpty);
      for (final moment in Moment.values) {
        expect(
          round.moments[moment]!.pictures,
          greaterThan(0),
          reason: '${moment.name}, round ${index + 1}',
        );
      }
    }
    expect(result.smooth, isNotNull);
    expect(result.reducedMotion, isFalse);
    expect(result.textScale, closeTo(1.15, 0.001));
    expect(keptAsARoundBegins, [isEmpty, isEmpty]);
    expect((await SharedPreferences.getInstance()).getKeys(), isNotEmpty);
    expect(network.asked, isEmpty);
    expect(wakelock.isEnabled, isFalse);

    final told = jsonEncode(result.toJson());
    expect(told, isNot(contains(recording.playerName)));
    for (final value in (await const FlutterSecureStorage().readAll()).values) {
      if (value.length > 2) expect(told, isNot(contains(value)));
    }

    await tester.pump();
    expect(find.byType(SpeedResultPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a phone with its animations off gets no score', (tester) async {
    _asAPhone(tester);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await storeInMemory();
    final run = _run(tester);
    await tester.pumpWidget(SpeedApp(run: run));
    final over = run.start();
    await _pumpUntil(
      tester,
      () => run.value is SpeedDone || run.value is SpeedBroken,
    );
    await over;
    await tester.pump();

    expect(find.text(SpeedCopy.animationsOff), findsOneWidget);
    expect((run.value as SpeedDone).result.smooth, isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  for (final (finger, words) in [
    ('no finger on the screen', SpeedCopy.stuck),
    ('a finger on the screen', SpeedCopy.touched),
  ]) {
    testWidgets(
      'a run that gets stuck with $finger says so, and in which moment',
      (tester) async {
        _asAPhone(tester);
        await storeInMemory();
        final run = _run(tester);
        await tester.pumpWidget(SpeedApp(run: run));
        final over = run.start();
        await _pumpUntil(
          tester,
          () => switch (run.value) {
            SpeedPlaying(:final table) => table.step == 'look',
            _ => false,
          },
        );
        if (words == SpeedCopy.touched) {
          final touch = await tester.startGesture(const Offset(5, 5));
          await tester.pump();
          await touch.up();
        }
        await tester.pumpWidget(const SizedBox());
        await _pumpUntil(tester, () => run.value is SpeedBroken);
        await over;

        await tester.pumpWidget(SpeedApp(run: run));
        expect(find.text(words), findsOneWidget);
        expect(
          find.text(SpeedCopy.stoppedAt.fill({'moment': SpeedCopy.deal})),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('a recording that does not load is said, and asked for again', (
    tester,
  ) async {
    _asAPhone(tester);
    await storeInMemory();
    var asked = 0;
    final run = _run(
      tester,
      load: () async {
        asked++;
        throw StateError('no such file');
      },
    );

    await run.open();
    await tester.pumpWidget(SpeedApp(run: run));
    expect(find.text(SpeedCopy.notLoaded), findsOneWidget);
    await pressLikeAFinger(tester, find.text(SpeedCopy.start));
    await tester.pump(const Duration(seconds: 1));

    expect(asked, 2);
    expect(find.text(SpeedCopy.notLoaded), findsOneWidget);
  });

  test('what was not recorded fails on the phone and is named', () async {
    final table = RecordedTable(Recording.parse(_text()));
    final dio = Dio(BaseOptions(baseUrl: '${RecordedTable.origin}/api'))
      ..httpClientAdapter = table;
    await expectLater(dio.get<void>('/other/'), throwsA(isA<DioException>()));
    expect(table.missed, ['GET /other/']);
  });

  test('every recorded body still has the shape the server sends', () {
    final off = <String>[];
    void check(String step, void Function() shape) {
      try {
        shape();
      } on OffContractPayload catch (e) {
        off.add('$step: $e');
      }
    }

    for (final step in (jsonDecode(_text()) as Map)['steps'] as List) {
      final {'name': String name, 'reads': Map<String, dynamic> reads} =
          step as Map<String, dynamic>;
      for (final MapEntry(key: path, value: body) in reads.entries) {
        // The host's own lengths are sent back among the settings; the samples
        // have that on the PATCH that sets them alone.
        if (body case {
          'settings': final Map<String, dynamic> settings,
          'lengths': final Map<String, dynamic> lengths,
        }) {
          lengths.keys.forEach(settings.remove);
        }
        check(name, () => checkHttpBody('GET', path, 200, body));
      }
      for (final socket in ['lobby', 'game']) {
        for (final said in step[socket] as List? ?? const []) {
          check(name, () => checkSocketEvent(said));
        }
      }
    }
    expect(off, isEmpty);
  });
}
