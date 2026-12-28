// Opt in from frontend with:
// flutter test --no-pub --dart-define=ENV=dev test_screens/catalogue_probe.dart
// Add --dart-define=PROBE_OUT=build/before.json for a comparison run.
// Counts Flutter work on simulated time, not elapsed or device frame times.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/deck_screen.dart';
import 'package:midnight_village/features/lobby/presentation/door_screen.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';

import '../test/helpers/still_screen.dart' show restWindow;
import 'screen_catalogue.dart';

const _output = String.fromEnvironment(
  'PROBE_OUT',
  defaultValue: 'build/catalogue-probe.json',
);
const _size = Size(390, 844);

/// Count calls and distinct elements separately. A name rebuilt on all eight
/// sampled ticks is one element, eight builds.
Future<Map<String, int>> _sample(
  WidgetTester tester,
  Duration step,
  int ticks,
) async {
  final elements = <Element>{};
  var frames = 0, builds = 0, paints = 0, peak = 0;
  final build = debugOnRebuildDirtyWidget;
  final paint = debugOnProfilePaint;
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    build?.call(element, builtOnce);
    elements.add(element);
    builds++;
  };
  debugOnProfilePaint = (object) {
    paint?.call(object);
    paints++;
  };
  try {
    for (var i = 0; i < ticks; i++) {
      await tester.binding.delayed(step);
      if (!tester.binding.hasScheduledFrame) continue;
      final start = builds;
      frames++;
      await tester.pump();
      if (builds - start > peak) peak = builds - start;
    }
  } finally {
    debugOnRebuildDirtyWidget = build;
    debugOnProfilePaint = paint;
  }
  return {
    'frames': frames,
    'builds': builds,
    'elements': elements.length,
    'peakBuilds': peak,
    'paints': paints,
  };
}

void main() {
  final entries = screenCatalogue
      .where((e) => e.build != null && !e.id.startsWith('c-'))
      .toList();
  final rows = <String, Map<String, Map<String, int>>>{};
  for (final entry in entries) {
    testWidgets(entry.id, (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = _size;
      addTearDown(tester.view.reset);
      if (entry.textScale != 1) {
        tester.platformDispatcher.textScaleFactorTestValue = entry.textScale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      await entry.build!(tester);
      final opening = await _sample(
        tester,
        const Duration(milliseconds: 16),
        8,
      );
      // Compare the same parent refresh under both builds, even when
      // the fixture arrives settled. No matching root means no sample.
      final roots = find
          .byWidgetPredicate(
            (w) =>
                w is TableShell ||
                w is EndBoardView ||
                w is DoorScreen ||
                w is JoinScreen ||
                w is AtTableScreen ||
                w is DeckScreen ||
                w is ScreenFrame,
          )
          .evaluate();
      Map<String, int>? refresh;
      if (roots.isNotEmpty) {
        roots.first.markNeedsBuild();
        refresh = await _sample(tester, Duration.zero, 1);
      }
      // Allow the longest transitions to finish. An unattended game can
      // still receive events, time out or show an ambient animation.
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      const step = Duration(milliseconds: 100);
      final idle = await _sample(
        tester,
        step,
        restWindow.inMilliseconds ~/ 100,
      );
      rows[entry.id] = {'opening': opening, 'refresh': ?refresh, 'idle': idle};
    });
  }
  tearDownAll(() {
    final top = <String, Map<String, int>>{};
    for (final phase in ['opening', 'refresh', 'idle']) {
      for (final metric in ['elements', 'peakBuilds', 'paints']) {
        int value(String id) => rows[id]![phase]![metric]!;
        final ids =
            rows.keys.where((id) => rows[id]!.containsKey(phase)).toList()
              ..sort((a, b) => value(b).compareTo(value(a)));
        top['$phase.$metric'] = {
          for (final id in ids.take(10))
            if (value(id) > 0) id: value(id),
        };
      }
    }
    final missing = entries
        .map((e) => e.id)
        .where((id) => !rows.containsKey(id))
        .toList();
    File(_output)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'states': rows.length,
          'missing': missing,
          'top': top,
          'rows': rows,
        }),
      );
    debugPrint('${rows.length}/${entries.length} states in $_output');
    for (final e in top.entries) {
      debugPrint('${e.key} ${e.value}');
    }
  });
}
