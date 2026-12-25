import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/presentation/end/try_slip.dart';
import 'package:midnight_village/features/game/presentation/end/try_wolves.dart';

import '../test/helpers/end_board_pump.dart';
import '../test/helpers/outcome_samples.dart';
import '../test/helpers/try_case.dart';

// The trial's two endings on the end board, at two phones, at their moments.

const _dir = String.fromEnvironment('TRY_DIR', defaultValue: 'build/try');
const _phones = [Size(360, 640), Size(411, 915)];
const _ratio = 2.0;

Map<String, dynamic> _nobodyDied() => tryCase(
  end: const {
    'Ana': 'Villager',
    'Ben': 'Drunk',
    'Cleo': 'Seer',
    'Dev': 'Hunter',
    'Esme': 'Robber',
  },
  center: const ['Troublemaker', 'Villager', 'Werewolf'],
  teams: const ['village'],
  winners: const ['Ana', 'Ben', 'Cleo', 'Dev', 'Esme'],
);

Map<String, Map<String, dynamic> Function()> get _wolves => {
  'a-hanged': () => recordedResults('results_minion_no_werewolves'),
  'a-nobody-died': _nobodyDied,
};

Map<String, Map<String, dynamic> Function()> get _slips => {
  'b-six': () => recordedResults('results_werewolves_win'),
  'b-eight': () => widened(recordedResults('results_werewolves_win'), add: 2),
  'b-ten': () => widened(recordedResults('results_werewolves_win'), add: 4),
  'b-ten-long': () => widened(
    recordedResults('results_werewolves_win'),
    add: 4,
    rename: const {'Ana': 'Rosalind Fairweather', 'Fin': 'Maximiliano'},
  ),
};

Future<void> _load(WidgetTester tester) async {
  final images = [
    for (final e in find.byType(Image).evaluate())
      ((e.widget as Image).image, e),
  ];
  await tester.runAsync(
    () => Future.wait([for (final (p, c) in images) precacheImage(p, c)]),
  );
  await tester.pump();
}

Future<void> _save(WidgetTester tester, String name) async {
  await _load(tester);
  debugDisableShadows = false;
  tester.binding.rootElement!.renderObject!.markNeedsPaint();
  await tester.pump();
  final png = await tester.runAsync(() async {
    final image = await captureImage(tester.binding.rootElement!);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes!.buffer.asUint8List();
  });
  debugDisableShadows = true;
  File('$_dir/$name.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!);
}

void main() {
  tearDown(() {
    TryWolves.on = false;
    TrySlip.when = '';
  });

  for (final phone in _phones) {
    final at = '${phone.width.round()}x${phone.height.round()}';
    void size(WidgetTester tester) {
      tester.view.physicalSize = phone * _ratio;
      tester.view.devicePixelRatio = _ratio;
      addTearDown(tester.view.reset);
      WidgetsApp.debugAllowBannerOverride = false;
      addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);
    }

    for (final MapEntry(key: name, value: body) in _wolves.entries) {
      testWidgets('$name $at', (tester) async {
        size(tester);
        TryWolves.on = true;
        await pumpEndBoardOn(tester, body());
        await _load(tester);
        await tester.pumpWidget(const SizedBox());
        await pumpEndBoardOn(tester, body(), reveal: true);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tapAt(Offset(phone.width / 2, phone.height / 2));
        await tester.pump();
        await tester.pump();
        await _save(tester, '$name-$at-1-still');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 240));
        await _save(tester, '$name-$at-2-rising');
        await tester.pump(const Duration(milliseconds: 320));
        await _save(tester, '$name-$at-3-up');
        await tester.pump(const Duration(milliseconds: 600));
        await _save(tester, '$name-$at-4-eye');
        await tester.pump(const Duration(seconds: 3));
        await tester.pump();
        await _save(tester, '$name-$at-5-after');
      });
    }

    for (final MapEntry(key: name, value: body) in _slips.entries) {
      testWidgets('$name $at', (tester) async {
        size(tester);
        TrySlip.when = 'tap';
        await pumpEndBoardOn(tester, body());
        await _load(tester);
        await tester.tapAt(Offset(phone.width / 2, phone.height / 2));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        await _save(tester, '$name-$at-1-flying');
        await tester.pump(const Duration(milliseconds: 500));
        await _save(tester, '$name-$at-2-there');
      });
    }
  }
}
