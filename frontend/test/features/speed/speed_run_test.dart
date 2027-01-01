import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';
import 'package:midnight_village/features/speed/recorded_table.dart';
import 'package:midnight_village/features/speed/recording.dart';
import 'package:midnight_village/features/speed/speed_pages.dart';
import 'package:midnight_village/features/speed/speed_run.dart';
import 'package:midnight_village/features/speed/speed_scope.dart';
import 'package:midnight_village/features/speed/speed_script.dart';

import '../../helpers/contract/contract_shape.dart';
import '../../helpers/fake_wakelock_service.dart';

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

Future<void> _pumpUntilOver(WidgetTester tester, SpeedRun run) async {
  var frame = 0;
  for (var i = 0; i < 20000 && run.value is! SpeedDone; i++) {
    if (run.value case SpeedBroken(:final halt)) fail('$halt');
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
        frameNumber: ++frame,
      ),
    ]);
  }
}

void main() {
  tearDown(forgetRestoredLocalSteps);

  testWidgets('both rounds play to the dawn, asking no server for anything', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final network = _NoNetwork();
    HttpOverrides.global = network;
    addTearDown(() => HttpOverrides.global = null);
    final recording = Recording.parse(_text());
    await storeInMemory(recording);
    final wakelock = FakeWakelockService();
    final run = SpeedRun(
      recording: recording,
      picturesReady: Future.value(),
      wakelock: wakelock,
      now: () => tester.binding.clock.now().microsecondsSinceEpoch / 1000,
    );
    addTearDown(run.dispose);

    await tester.pumpWidget(SpeedApp(run: run));
    final over = run.start();
    await _pumpUntilOver(tester, run);
    await over;

    final result = (run.value as SpeedDone).result;
    expect(result.rounds, hasLength(2));
    for (final round in result.rounds) {
      expect(round.missed, isEmpty);
      expect(round.moments.keys, Moment.values);
    }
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
