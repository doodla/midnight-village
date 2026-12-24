import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_board.dart'
    show BoardKeep;
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../helpers/component_sheet.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/sheet/sheet_data.dart';

/// The painted board on a phone of a recorded game.
class BoldHarness {
  BoldHarness(this.me, {this.hour, this.still = false, this.textScale = 1});

  Map<String, dynamic> me;
  BoardHour? hour;

  /// Reduced motion.
  final bool still;
  final double textScale;
  final keeps = <BoardKeep>[];
  var stills = 0;
  final sent = <List<NightPick>>[];
  late final container = ProviderContainer(
    overrides: learnedOverrides(Cue.values.toSet()),
  );

  Widget build() {
    final prompt = ChoosePrompt.fromMe(me);
    final report = NightReport.fromMe(me);
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: skinTheme(skinsUnderTest.values.first),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: still,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: BoldNight(
          seats: NightSeat.seatsOf(me),
          selfId: selfIn(me),
          prompt: prompt,
          face: report.you(prompt),
          told: report.toldOn(prompt),
          became: report.became,
          countdown: Countdown.held(14),
          onChoose: (stage, picks) async {
            sent.add(picks);
            return ChooseAnswer.taken;
          },
          onKeep: keeps.add,
          hour: hour,
          onStill: () => stills++,
        ),
      ),
    );
  }

  /// The board up, every picture of it unpacked and drawn.
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(411, 915),
    double ratio = 1,
  }) async {
    tester.view.physicalSize = size * ratio;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    addTearDown(container.dispose);
    await tester.pumpWidget(build());
    await unpack(tester);
  }

  /// Lets pictures be read for real: the test clock never waits for a file.
  Future<void> unpack(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
  }

  /// Dusk to night, to the end of the lantern's swing.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

/// The whole screen as pixels.
Future<ui.Image> screenshot(WidgetTester tester) async =>
    (await tester.runAsync(() => captureImage(tester.binding.rootElement!)))!;
