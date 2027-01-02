import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/perf/field_pacing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/torn_paper.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';
import 'package:midnight_village/features/speed/speed_pages.dart';
import 'package:midnight_village/features/speed/speed_result.dart';
import 'package:midnight_village/features/speed/speed_run.dart';
import 'package:midnight_village/features/speed/speed_scope.dart';
import 'package:midnight_village/features/speed/speed_script.dart';
import 'package:midnight_village/features/speed/speed_trial.dart';

import '../../helpers/pump_skinned.dart';
import 'speed_pump.dart';

/// `/speed?trial=1`: four short games with the page loaded again before each,
/// and the changes it tries reach no other page.

class _Page extends TrialPage {
  _Page({this.keeps = true});

  final bool keeps;
  final tab = <String, String>{}, phone = <String, String>{};
  var loads = 0;

  @override
  String? kept(String name, {bool phone = false}) =>
      (phone ? this.phone : tab)[name];

  @override
  void keep(String name, String? text, {bool phone = false}) {
    if (!keeps) return;
    final into = phone ? this.phone : tab;
    text == null ? into.remove(name) : into[name] = text;
  }

  @override
  void loadAgain() => loads++;
}

void _played(SpeedTrial trial) => trial.played(
  SpeedRound(
    moments: {for (final moment in Moment.firstFour) moment: PaceStats()},
    restless: const {},
    picturesReady: 1,
    missed: const [],
    touched: const [false],
  ),
  period: 1000 / 60,
  pieces: const [3, 1.26],
  visit: const {},
  reducedMotion: false,
  textScale: 1,
);

List<Object?> _whole(_Page page) {
  SpeedTrial(page: page).begin();
  for (var i = 0; i < SpeedTrial.count; i++) {
    final trial = SpeedTrial(page: page);
    expect((trial.due, trial.place), (true, i + 1));
    trial.play();
    _played(trial);
  }
  final done = SpeedTrial(page: page);
  expect((done.over, done.due, done.brokenOff), (true, false, false));
  final games = done.toJson()['games']! as List;
  expect([for (final game in games) (game as Map)['place']], [1, 2, 3, 4]);
  return [for (final game in games) (game as Map)['kind']];
}

List<BoxShadow> _shadows(WidgetTester tester) => [
  for (final box in tester.widgetList<DecoratedBox>(find.byType(DecoratedBox)))
    ...switch (box.decoration) {
      BoxDecoration(:final boxShadow?) => boxShadow,
      TornPaper(:final shadows) => shadows ?? const [],
      _ => const <BoxShadow>[],
    },
];

void main() {
  tearDown(() {
    steppedBoardShadows = false;
    forgetRestoredLocalSteps();
    forgetRestoredLearned();
  });

  test('the next trial is the other way round', () {
    final page = _Page();
    expect(_whole(page), ['today', 'new', 'new', 'today']);
    expect(page.loads, 4);
    expect(_whole(page), ['new', 'today', 'today', 'new']);
    expect(_whole(page), ['today', 'new', 'new', 'today']);
  });

  test('a page opened again in the middle of a game says so, once', () {
    final page = _Page();
    SpeedTrial(page: page).begin();
    SpeedTrial(page: page).play();

    expect(SpeedTrial(page: page).brokenOff, isTrue);
    final next = SpeedTrial(page: page);
    expect((next.brokenOff, next.due, next.on), (false, false, false));
  });

  test('games of two versions of the app are never one trial', () {
    final page = _Page();
    SpeedTrial(page: page).begin();
    page.tab.updateAll(
      (_, text) => jsonEncode({...jsonDecode(text) as Map, 'commit': 'other'}),
    );
    expect(SpeedTrial(page: page).brokenOff, isTrue);
  });

  testWidgets('a browser that keeps nothing is told at Start', (tester) async {
    asAPhone(tester);
    await storeInMemory();
    final page = _Page(keeps: false);
    final run = speedRun(tester, trial: SpeedTrial(page: page));
    await tester.pumpWidget(SpeedApp(run: run));
    await run.start();
    await tester.pump();

    expect(find.text(SpeedCopy.noKeeping), findsOneWidget);
    expect(find.text(SpeedCopy.start), findsOneWidget);
    expect(page.loads, 0);
  });

  testWidgets('one Start plays four games over the page loads, the new ones '
      'with both changes, and gives one result, on the smallest phone', (
    tester,
  ) async {
    asAPhone(tester, const Size(320, 568));
    await storeInMemory();
    final page = _Page();
    await speedRun(tester, trial: SpeedTrial(page: page)).start();

    late SpeedRun run;
    final stepped = <bool>[];
    for (var i = 0; i < SpeedTrial.count; i++) {
      // A page that is loaded again knows nothing of the last.
      steppedBoardShadows = false;
      run = speedRun(tester, trial: SpeedTrial(page: page));
      await tester.pumpWidget(SpeedApp(key: ValueKey(i), run: run));
      expect(
        find.text(SpeedCopy.game.fill({'n': i + 1, 'all': 4})),
        findsOneWidget,
      );
      expect(find.text(SpeedCopy.start), findsNothing);
      var over = false;
      unawaited(run.start().whenComplete(() => over = true));
      await pumpSpeedUntil(tester, () => over);
      if (run.value case SpeedBroken(:final halt)) fail('$halt');
      stepped.add(steppedBoardShadows);
    }
    await tester.pump();

    expect(stepped, [false, true, true, false]);
    expect(page.loads, 4);
    final trial = run.trial!;
    for (final game in trial.games) {
      expect(game.pieces, hasLength(game.changed ? 32 : 0));
      expect(
        (game.json['moments']! as Map).keys,
        Moment.firstFour.map((moment) => moment.name),
      );
      for (final moment in Moment.firstFour) {
        expect(game.of(moment, 'pictures'), greaterThan(0));
      }
    }
    final told = trial.toJson();
    expect(told['trial'], SpeedTrial.version);
    expect(
      find.text('Test ${SpeedResult.version}, trial ${SpeedTrial.version}.'),
      findsOneWidget,
    );
    expect(told['v'], SpeedResult.version);
    expect(find.text(SpeedCopy.copyResult), findsOneWidget);
    expect(find.text('1 today'), findsOneWidget);
    expect(find.text('2 new'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  for (final stepped in [false, true]) {
    testWidgets(
      stepped
          ? 'the trial casts the board\'s shadows in steps, upward'
          : 'without the trial the board casts the shadows it always had',
      (tester) async {
        steppedBoardShadows = stepped;
        const size = Size(92, 109);
        await pumpSkinned(
          tester,
          DressScope(
            dress: Dress.paper,
            child: Column(
              children: [
                const SizedBox(
                  width: 200,
                  height: 70,
                  child: BoardFoot(height: 70),
                ),
                SizedBox.fromSize(
                  size: size,
                  child: BoardCard(
                    name: 'Ana',
                    role: RoleId.werewolf,
                    strip: 'Werewolf',
                    paper: BoardPaper.loser,
                    size: size,
                    portraitWidth: 84,
                    rect: Offset.zero & size,
                  ),
                ),
              ],
            ),
          ),
        );
        final up = _shadows(tester).where((shadow) => shadow.offset.dy < 0);
        if (stepped) {
          expect(up, hasLength(12));
          expect(up.map((shadow) => shadow.blurRadius), everyElement(0));
        } else {
          expect(
            [for (final s in up) (s.blurRadius, s.offset)],
            [(10.0, const Offset(0, -3)), (2.0, const Offset(0, -1))],
          );
        }
      },
    );
  }
}
