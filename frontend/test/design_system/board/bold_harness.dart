import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/board/board_host.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_board.dart'
    show BoardKeep;
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/skin/card_back.dart';
import 'package:midnight_village/design_system/skin/card_back_scope.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../helpers/component_sheet.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/sheet/sheet_data.dart';

/// The painted board on a phone of a recorded game.
class BoldHarness {
  BoldHarness(
    Map<String, dynamic> me, {
    this.hour,
    this.still = false,
    this.textScale = 1,
    this.inset = 0,
    this.back,
    this.told,
    this.waiting = false,
    this.failing = false,
    int? friends,
  }) : me = {
         ...me,
         if (friends != null)
           'players': (me['players'] as List).take(friends).toList(),
       };

  Map<String, dynamic> me;
  BoardHour? hour;

  /// Reduced motion.
  final bool still;
  final double textScale;

  /// What the phone keeps at the top of the screen (a notch).
  final double inset;

  /// The game's card back.
  CardBack? back;

  /// A result has come; null: as [me] says.
  bool? told;

  /// The night's `/me/` is still on its way; and it cannot be read.
  bool waiting;
  bool failing;
  var retries = 0;

  /// The pictures asked for, in order.
  final asked = HeardBundle();
  final keeps = <BoardKeep>[];
  var stills = 0;
  final sent = <List<NightPick>>[];
  late final container = ProviderContainer(
    overrides: learnedOverrides(Cue.values.toSet()),
  );

  Widget build() {
    return UncontrolledProviderScope(
      container: container,
      child: DefaultAssetBundle(
        bundle: asked,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: skinTheme(skinsUnderTest.values.first),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: still,
              padding: EdgeInsets.only(top: inset),
              textScaler: TextScaler.linear(textScale),
            ),
            child: BoardHost(child: child!),
          ),
          home: CardBackScope(back: back, child: waiting ? _wait() : _night()),
        ),
      ),
    );
  }

  Widget _wait() => BoldNight.waiting(
    countdown: null,
    failing: failing,
    onRetry: () => retries++,
  );

  Widget _night() {
    final prompt = ChoosePrompt.fromMe(me);
    final report = NightReport.fromMe(me);
    return BoldNight(
      seats: NightSeat.seatsOf(me),
      selfId: selfIn(me),
      prompt: prompt,
      face: report.you(prompt),
      told: told ?? report.toldOn(prompt),
      became: report.became,
      countdown: Countdown.held(14),
      onChoose: (stage, picks) async {
        sent.add(picks);
        return ChooseAnswer.taken;
      },
      onKeep: keeps.add,
      hour: hour,
      onStill: () => stills++,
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

  /// Lets pictures be read for real: the test clock never waits for a file. On
  /// a busy machine one takes longer, so it goes on while any is on its way.
  Future<void> unpack(WidgetTester tester) async {
    bool reading() => tester.binding.imageCache.pendingImageCount > 0;
    for (var i = 0; i < 12 || (i < 200 && reading()); i++) {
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

/// Every file a widget asks for, in order.
class HeardBundle extends CachingAssetBundle {
  final paths = <String>[];

  /// The board's own, by their file's name.
  Set<String> get board => {
    for (final path in paths)
      if (path.contains('/board/')) path.split('/').last,
  };

  @override
  Future<ByteData> load(String key) {
    paths.add(key);
    return rootBundle.load(key);
  }
}

/// The whole screen as pixels.
Future<ui.Image> screenshot(WidgetTester tester) async =>
    (await tester.runAsync(() => captureImage(tester.binding.rootElement!)))!;
