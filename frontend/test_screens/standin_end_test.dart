// The stand-in board through its end (`BOARD_STANDIN`): the ten cards made
// ahead, the one fade, the turn. Runs with `--dart-define=BOARD_STANDIN=true`;
// `STANDIN_OUT` names a folder for pictures.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/standin/standin_art.dart';
import 'package:midnight_village/design_system/standin/standin_end.dart';
import 'package:midnight_village/design_system/standin/standin_layout.dart';
import 'package:midnight_village/design_system/standin/standin_rope.dart';
import 'package:midnight_village/design_system/standin/standin_sign.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/standin/standin_board.dart';
import 'package:midnight_village/features/game/presentation/shell/standin/standin_demo.dart';

import '../test/helpers/finger.dart';
import '../test/helpers/pump_skinned.dart';
import '../test/helpers/shell_setup.dart';
import 'standin_shots.dart';

const _frame = Duration(milliseconds: 16);

Map<String, dynamic> _sample() =>
    jsonDecode(File(StandinArt.sample).readAsStringSync())
        as Map<String, dynamic>;

StandinCardsState _cards(WidgetTester tester) =>
    tester.state(find.byType(StandinCards));

/// One frame, and real time for a card's picture to be read back.
Future<void> _step(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 4)),
  );
  await tester.pump(_frame);
}

Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 400 && !done(); i++) {
    await _step(tester);
  }
  expect(done(), isTrue);
}

Future<void> _demo(WidgetTester tester, StandinMoment moment) async {
  await pumpSkinned(tester, StandinDemo(moment: moment));
  await _until(tester, () => find.byType(StandinSign).evaluate().length == 9);
  await loadStandin(tester);
}

Future<void> _onward(WidgetTester tester) async {
  await pressLikeAFinger(tester, find.byKey(const ValueKey('onward')));
  await tester.pump();
}

int _fading(WidgetTester tester) =>
    tester.state<StandinLightState>(find.byType(StandinLight)).next == null
    ? 0
    : 1;

void main() {
  if (!boardStandin) {
    test('today\'s screens: nothing of the stand-in is on', () {
      expect(boardStandin, isFalse);
    });
    return;
  }

  for (final (tag, size) in [
    ('411x915', const Size(411, 915)),
    ('360x560', const Size(360, 560)),
  ]) {
    testWidgets('night to end on one board, $tag', (tester) async {
      standinPhone(tester, size, 2);
      await _demo(tester, StandinMoment.night);
      await saveStandin(tester, 'one-night-10-$tag');
      final board = tester.state(find.byType(StandinBoard));
      final signs = tester.stateList(find.byType(StandinSign)).toList();
      final places = [
        for (final e in find.byType(StandinSign).evaluate())
          tester.getRect(find.byWidget(e.widget)),
      ];
      void still() {
        expect(tester.state(find.byType(StandinBoard)), same(board));
        expect(tester.stateList(find.byType(StandinSign)).toList(), signs);
        expect([
          for (final e in find.byType(StandinSign).evaluate())
            tester.getRect(find.byWidget(e.widget)),
        ], places);
      }

      await _onward(tester);
      expect(_fading(tester), 1);
      await _until(tester, () => _fading(tester) == 0);
      still();
      await saveStandin(tester, 'one-talk-10-$tag');
      await _onward(tester);
      await _until(tester, () => _cards(tester).backs.length == 10);
      expect(_fading(tester), 0);
      expect(_cards(tester).fronts, isEmpty, reason: 'no result is here yet');
      still();
      await _onward(tester);
      await tester.pump(const Duration(seconds: 1));
      await _step(tester);
      expect(find.byType(StandinRope), findsOneWidget);
      expect(_cards(tester).fronts, isEmpty, reason: 'given, still no result');
      await saveStandin(tester, 'one-given-10-$tag');

      await _onward(tester);
      await _until(tester, () => _fading(tester) == 1);
      expect(_cards(tester).fronts, hasLength(10));
      expect(_cards(tester).turn.isAnimating, isFalse);
      expect(find.byType(StandinRope), findsOneWidget);
      await tester.pump(Motion.carry ~/ 2);
      await saveStandin(tester, 'end-light-10-$tag');
      await _until(tester, () => _fading(tester) == 0);
      still();

      final cards = _cards(tester);
      await _until(tester, () => cards.turn.isAnimating);
      for (final (name, wait) in [
        ('hanged', const Duration(milliseconds: 120)),
        ('hanged-shown', const Duration(milliseconds: 200)),
        ('others', const Duration(milliseconds: 260)),
      ]) {
        await tester.pump(wait);
        await saveStandin(tester, 'end-turn-$name-10-$tag');
      }
      await _until(tester, () => cards.turn.isCompleted);
      await saveStandin(tester, 'end-10-$tag');
      await tester.pump(const Duration(seconds: 2));
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'no loop');
      expect(tester.takeException(), isNull);
      still();
    });
  }

  test('no card of the end covers another, at every size and table', () {
    final seats = GameMe.fromJson(
      _sample()['vote'] as Map<String, dynamic>,
    ).seats;
    for (final size in const [
      Size(360, 560),
      Size(360, 640),
      Size(375, 667),
      Size(390, 844),
      Size(411, 915),
    ]) {
      for (var friends = 2; friends <= 9; friends++) {
        final layout = StandinLayout(
          size,
          2,
          others: seats.take(friends).toList(),
          piles: const [],
        );
        final cards = layout.endCards(layout.signsWith(18));
        expect(cards, hasLength(friends + 1));
        for (final (i, card) in cards.indexed) {
          expect(card.left, greaterThanOrEqualTo(0));
          expect(card.right, lessThanOrEqualTo(size.width));
          for (final other in cards.skip(i + 1)) {
            expect(card.overlaps(other), isFalse, reason: '$size, $friends');
          }
        }
      }
    }
  });

  testWidgets('a turning frame paints one thing, lays out no text, draws one '
      'picture a card', (tester) async {
    standinPhone(tester, const Size(411, 915), 2);
    await _demo(tester, StandinMoment.given);
    await _until(tester, () => _cards(tester).backs.length == 10);
    standinSay('given draws', standinDrawn(tester));
    await _onward(tester);
    await _until(tester, () => _fading(tester) == 1);
    final fade = <int>[];
    debugOnProfilePaint = (_) => fade.last++;
    while (_fading(tester) == 1) {
      fade.add(0);
      await tester.pump(_frame);
    }
    debugOnProfilePaint = null;
    standinSay('render objects painted in each frame of the fade', fade);
    expect(fade.last, lessThan(12), reason: 'only the rope goes');
    final cards = _cards(tester);
    await _until(tester, () => cards.turn.isAnimating);
    final painted = <int>[];
    final built = <int>[];
    debugOnProfilePaint = (_) => painted.last++;
    debugOnRebuildDirtyWidget = (_, _) => built.last++;
    while (cards.turn.isAnimating) {
      painted.add(0);
      built.add(0);
      await tester.pump(_frame);
    }
    debugOnProfilePaint = null;
    debugOnRebuildDirtyWidget = null;
    standinSay('painted in each turning frame', painted);
    standinSay('built in each turning frame', built);
    expect(painted.every((n) => n <= 1), isTrue);
    expect(built.every((n) => n == 0), isTrue);
    final canvas = TestRecordingCanvas();
    tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(StandinCards),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter!
        .paint(canvas, const Size(411, 915));
    expect([
      for (final call in canvas.invocations) call.invocation.memberName,
    ], List.filled(10, #drawImageRect));
    final drawn = standinDrawn(tester);
    standinSay('end draws', drawn);
    expect(drawn['saveLayer'], isNull);
  });

  testWidgets('a second passing paints the digits alone', (tester) async {
    standinPhone(tester, const Size(411, 915), 2);
    final setup = await ShellSetup.pump(
      tester,
      _sample()['talk'] as Map<String, dynamic>,
      before: (s) => s.answerNightResultsSeen(),
    );
    await setup.settle(tester);
    await loadStandin(tester);
    expect(find.byType(ClockNumber), findsOneWidget);
    final digits = tester.renderObject(find.byType(ClockNumber));
    final others = <RenderObject>{};
    var painted = 0;
    debugOnProfilePaint = (o) {
      painted++;
      for (RenderObject? up = o; ; up = up.parent) {
        if (up == null) {
          others.add(o);
          break;
        }
        if (identical(up, digits)) break;
      }
    };
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    debugOnProfilePaint = null;
    standinSay('render objects painted in four seconds', painted);
    expect(painted, greaterThan(0));
    expect(others.where((o) => o is! RenderRepaintBoundary), isEmpty);
  });

  testWidgets('the live game: the vote to the end is the same board', (
    tester,
  ) async {
    standinPhone(tester, const Size(411, 915), 2);
    final sample = _sample();
    final setup = await ShellSetup.pump(
      tester,
      sample['vote'] as Map<String, dynamic>,
    );
    await setup.settle(tester);
    await loadStandin(tester);
    final board = tester.state(find.byType(StandinBoard));
    final signs = tester.stateList(find.byType(StandinSign)).toList();
    await _until(tester, () => _cards(tester).backs.length == 10);
    expect(_cards(tester).fronts, isEmpty);
    setup
      ..answerMe(sample['end'] as Map<String, dynamic>)
      ..answerResults(sample['results'] as Map<String, dynamic>)
      ..resume();
    await _until(tester, () => _cards(tester).turn.isCompleted);
    expect(setup.screenOn(tester), AppScreen.end);
    expect(tester.state(find.byType(StandinBoard)), same(board));
    expect(tester.stateList(find.byType(StandinSign)).toList(), signs);
    expect(
      tester.widget<PrimaryButton>(find.byType(PrimaryButton).last).label,
      EndCopy.playAgain,
    );
    await saveStandin(tester, 'live-end-10-411x915');
  });
}
