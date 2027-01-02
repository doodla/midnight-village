import 'dart:io';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/board/board_host.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_pictures.dart';
import 'package:midnight_village/design_system/board/board_title.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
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
    this.offline = false,
    String? lost,
    int losses = 1,
    int? friends,
  }) : asked = HeardBundle(lost: lost, losses: losses),
       me = {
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

  CardBack? back;

  /// A result has come; null: as [me] says.
  bool? told;

  /// The night's `/me/` is still on its way; and it cannot be read.
  bool waiting;
  bool failing;

  bool offline;

  /// The board players have today, told the same.
  var today = false;

  /// The game the night is of; and the table on a screen with no board.
  var game = 'first';
  var away = false;
  var retries = 0;

  /// The pictures asked for, in order.
  final HeardBundle asked;

  /// What the clock shows.
  int seconds = 14;

  final keeps = <BoardKeep>[];
  var stills = 0;
  final sent = <List<NightPick>>[];

  /// The picks told to the server as they were tapped, and how far a choose is.
  final tapped = <List<NightPick>>[];
  ChooseState choose = ChooseState.none;
  Set<NightPick>? took;
  int extraSeconds = 0;
  bool held = false;
  late final container = ProviderContainer(
    overrides: learnedOverrides(Cue.values.toSet()),
  );

  late StateSetter _again;

  /// Something new is told ([me], [offline], ...): the night alone is handed it,
  /// as in the app.
  Future<void> tell(WidgetTester tester, VoidCallback what) async {
    _again(what);
    await tester.pump();
  }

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
            child: child!,
          ),
          // Inside the page, as in the app: a page hides what lies under it
          // from a screen reader.
          home: BoardHost(
            child: StatefulBuilder(
              builder: (_, again) {
                _again = again;
                return CardBackScope(
                  back: back,
                  child: away
                      ? const SizedBox()
                      : waiting
                      ? _wait()
                      : today
                      ? _today()
                      : _night(),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _wait() => BoldNight.waiting(
    game: game,
    countdown: null,
    failing: failing,
    offline: offline,
    onRetry: () => retries++,
  );

  Widget _today() {
    final prompt = ChoosePrompt.fromMe(me);
    final report = NightReport.fromMe(me);
    return NightBoard(
      seats: NightSeat.seatsOf(me),
      selfId: selfIn(me),
      prompt: prompt,
      face: report.you(prompt),
      told: told ?? report.toldOn(prompt),
      became: report.became,
      countdown: Countdown.held(seconds),
      took: took,
      extraSeconds: extraSeconds,
      held: held,
      choose: choose,
      onPick: (stage, picks) => tapped.add(picks),
      onChoose: _choose,
    );
  }

  Future<ChooseAnswer> _choose(String stage, List<NightPick> picks) async {
    sent.add(picks);
    return ChooseAnswer.taken;
  }

  Widget _night() {
    final prompt = ChoosePrompt.fromMe(me);
    final report = NightReport.fromMe(me);
    return BoldNight(
      game: game,
      seats: NightSeat.seatsOf(me),
      selfId: selfIn(me),
      prompt: prompt,
      face: report.you(prompt),
      told: told ?? report.toldOn(prompt),
      onRetry: () => retries++,
      became: report.became,
      countdown: Countdown.held(seconds),
      took: took,
      extraSeconds: extraSeconds,
      held: held,
      choose: choose,
      onPick: (stage, picks) => tapped.add(picks),
      onChoose: _choose,
      onKeep: keeps.add,
      hour: hour,
      onStill: () => stills++,
      offline: offline,
    );
  }

  /// The board's first frame, before any picture is in.
  Future<void> first(
    WidgetTester tester, {
    Size size = const Size(411, 915),
    double ratio = 1,
  }) async {
    tester.view.physicalSize = size * ratio;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    addTearDown(container.dispose);
    // One an earlier test left behind never comes back from its zone.
    PictureReader.underway.clear();
    await tester.pumpWidget(build());
  }

  /// The board up, every picture of it unpacked and drawn.
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(411, 915),
    double ratio = 1,
  }) async {
    await first(tester, size: size, ratio: ratio);
    await unpack(tester);
  }

  /// Draws a frame only once every picture asked for so far is read, until no
  /// frame asks for more: a slow machine never spreads them over more frames
  /// than a quick one.
  Future<void> readTogether(WidgetTester tester) async {
    bool reading() => PictureReader.underway.length > asked.waiting;
    for (var i = 0; reading(); i++) {
      if (i == _patience) fail('A picture is still on its way');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      if (!reading()) await tester.pump();
    }
  }

  /// Lets pictures be read for real: the test clock never waits for a file. It
  /// goes on until the board is up, or [away], and nothing is on its way.
  Future<void> unpack(WidgetTester tester, {bool away = false}) async {
    bool reading() => PictureReader.underway.length > asked.waiting;
    bool up() => away || find.byType(BoardTitle).evaluate().isNotEmpty;
    for (var i = 0; i < 12 || reading() || !up(); i++) {
      if (i == _patience) {
        fail(
          up() ? 'A picture is still on its way' : 'The board never came up',
        );
      }
      await _read(tester);
    }
  }

  /// Dusk to night, to the end of the lantern's swing: until the night says it
  /// stands still ([BoldNight.onStill]). A board that waits never says so.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (var i = 0; !waiting && stills == 0; i++) {
      if (i == _patience) fail('The night never stood still');
      await _read(tester);
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Until every picture asked for has landed, but for those held back
  /// ([HeardBundle.late]).
  Future<void> landed(WidgetTester tester) async {
    for (var i = 0; PictureReader.underway.length > asked.waiting; i++) {
      if (i == _patience) fail('A picture is still on its way');
      await _read(tester);
    }
  }

  static const _patience = 250;

  static Future<void> _read(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();
  }
}

/// The name of [friend] on their sign, on however many lines.
Finder findName(String friend) => find.byWidgetPredicate(
  (widget) =>
      widget is Text &&
      widget.data?.replaceAll('\n', ' ').replaceAll('\u200B', '') == friend,
  description: 'the sign of $friend',
);

/// Every file a widget asks for, in order.
class HeardBundle extends CachingAssetBundle {
  HeardBundle({this.lost, this.losses = 1});

  /// A picture whose path has this in it does not come the first [losses]
  /// times it is asked for.
  final String? lost;
  int losses;

  final paths = <String>[];

  /// Pictures whose path has this in it wait until [letCome].
  String? late;
  var waiting = 0;
  final _come = Completer<void>();
  void letCome() {
    late = null;
    waiting = 0;
    _come.complete();
  }

  /// How often the lost one was asked for.
  int get askedAgain =>
      paths.where((path) => lost != null && path.contains(lost!)).length;

  /// The board's own, by their file's name.
  Set<String> get board => {
    for (final path in paths)
      if (path.contains('/board/')) path.split('/').last,
  };

  /// The app's file that is read for [key].
  String file(String key) => key;

  @override
  Future<ByteData> load(String key) async {
    paths.add(key);
    if (lost != null && key.contains(lost!) && losses-- > 0) {
      throw FlutterError('lost: $key');
    }
    if (late != null && key.contains(late!)) {
      waiting++;
      await _come.future;
    }
    return rootBundle.load(file(key));
  }
}

/// The whole screen as pixels.
Future<ui.Image> screenshot(WidgetTester tester) async =>
    (await tester.runAsync(() => captureImage(tester.binding.rootElement!)))!;

/// Frames enough for pictures that have left to be let go of.
Future<void> away(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Every recorded turn of a night, by its file's name.
List<String> recordedTurns() => [
  for (final file in Directory('../contract_samples/http/game').listSync())
    if (file.uri.pathSegments.last case final name
        when name.startsWith('me_choose_'))
      name.replaceAll('.json', ''),
]..sort();
