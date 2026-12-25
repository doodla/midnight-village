// Exploration, not for main: every swept state at a whole field of sizes.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'reading_floor.dart';
import '../test/helpers/amber_rule.dart';
import '../test/helpers/cut_title_rules.dart';
import '../test/helpers/fit_checks.dart';
import '../test/helpers/night_board_rules.dart';
import '../test/helpers/screen_sweep.dart';
import '../test/helpers/stage_clock.dart';
import '../test/screen_cases/sweep_run.dart';

const _step = int.fromEnvironment('EVERY', defaultValue: 1);
const _from = int.fromEnvironment('FROM');
const _out = String.fromEnvironment('OUT');
const _widths = [320, 360, 393, 480, 768];
const _heights = [
  454,
  480,
  510,
  553,
  580,
  610,
  640,
  664,
  700,
  740,
  784,
  844,
  915,
  1024,
  1180,
  1366,
];
const _scales = [1.0, 2.0, 3.0];

void main() {
  final entries = sweptEntries()
      .where((e) => RegExp('^(08|09|12)').hasMatch(e.id))
      .toList();
  final sink = File(_out).openSync(mode: FileMode.write);
  tearDownAll(sink.closeSync);
  for (var i = _from; i < entries.length; i += _step) {
    final entry = entries[i];
    testWidgets(entry.id, (tester) async {
      final clock = Stopwatch()..start();
      final errors = <String>[];
      final report = FlutterError.onError;
      FlutterError.onError = (d) =>
          errors.add(d.exceptionAsString().split('\n').first);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final semantics = tester.ensureSemantics();
      final plan = SweepPlan(
        main: entry.sweep.main,
        mustSee: entry.sweep.mustSee,
        apart: entry.sweep.apart,
        rules: [
          ...entry.sweep.rules,
          stageClockProblems,
          nightBoardProblems,
          cutTitleProblems,
          brokenWordProblems,
          amberProblems,
          (t, _) => readingFloorBreaches(t),
        ],
      );
      final bad = <Object>[];
      var n = 0;
      try {
        await entry.build!(tester);
        for (var f = 0; f < (entry.frames ?? 10); f++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        errors.clear();
        for (final scale in _scales) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          for (final w in _widths) {
            for (final h in _heights) {
              final shape = h / w;
              if (shape > 2.4 || shape < 0.55 || (w < 600 && shape < 1.05)) {
                continue;
              }
              final size = Size(w.toDouble(), h.toDouble());
              tester.view.physicalSize = size;
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 100));
              n++;
              List<String> found;
              try {
                found = [...errors, ...checkDrawn(tester, plan, size)];
              } catch (e) {
                found = ['check threw: ${'$e'.split('\n').first}'];
              }
              errors.clear();
              if (found.isNotEmpty) {
                bad.add([w, h, scale, found.toSet().take(8).toList()]);
              }
            }
          }
        }
      } finally {
        semantics.dispose();
        FlutterError.onError = report;
      }
      sink.writeStringSync(
        '${jsonEncode({'id': entry.id, 'n': n, 'ms': clock.elapsedMilliseconds, 'bad': bad})}\n',
      );
    }, timeout: const Timeout(Duration(minutes: 20)));
  }
}
