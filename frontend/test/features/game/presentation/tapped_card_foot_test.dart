// A press on its way to the last screen's button picks no card of the night
// board that came in its place: since a tapped card counts without Choose, a
// slip there would be played. On every phone and text size, at a small table
// and at ten with long names.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/contract/server_json.dart' show withValues;
import '../../../helpers/finger.dart';
import '../../../helpers/screen_sweep.dart';
import '../../../helpers/sheet/sheet_data.dart' show tenLong;
import '../../../helpers/shell_picks.dart';
import '../../../helpers/shell_setup.dart';

const _ms = Duration(milliseconds: 1);

/// Every size a name or a card is set at on the board, the largest included.
const _texts = [...sweepScales, 2.0];

typedef _Turn = Map<String, dynamic> Function();

Map<String, dynamic> _night() => recordedMe('me_choose_prompt_seer');

/// The look of the same Seer, the card seen: Ready is open.
Map<String, dynamic> _look({Map<String, dynamic>? of}) {
  final look = recordedMe('me_look_stage');
  return withValues(of ?? _night(), {
    for (final key in [
      'stage',
      'ready',
      'action_prompt',
      'current_wave',
      'progress',
      'night_results',
    ])
      key: look[key],
  });
}

/// The night's first turn for the same phone, asleep in it.
Map<String, dynamic> _firstTurn() {
  final sleeper = recordedMe('me_choose_prompt_window1_sleeper');
  return withValues(_night(), {
    for (final key in ['stage', 'action_prompt', 'current_wave', 'progress'])
      key: sleeper[key],
  });
}

Finder get _cards => find.descendant(
  of: find.byType(NightBoard),
  matching: find.byType(FaceDownCard),
);

/// The cards that can be chosen and lie, a little of them, where [button] was.
List<Rect> _under(WidgetTester tester, Rect button) => [
  for (final card in tester.widgetList<FaceDownCard>(_cards))
    if (card.onTap != null)
      if (tester.getRect(find.byWidget(card)) case final at
          when at.overlaps(button))
        at.intersect(button),
];

/// Whether a finger [at] lands on a card: a big table's cards go on under the
/// board's own button.
bool _reaches(WidgetTester tester, Offset at) {
  final hit = {
    for (final entry in tester.hitTestOnBinding(at).path) entry.target,
  };
  return tester.renderObjectList(_cards).any((card) => hit.contains(card));
}

/// The phone of [size] and [text] goes from [from] to [to] by itself: its
/// first frame there, and where the button before was.
Future<(ShellSetup, Rect)> _opened(
  WidgetTester tester,
  Size size,
  double text, {
  required _Turn from,
  required _Turn to,
}) async {
  sweepPhone(tester, size);
  final me = from();
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    textScale: text,
    before: (s) {
      SharedPreferences.setMockInitialValues({
        '${YourCardScreen.lookedPrefix}${me['player_id']}.${me['stage']}': '1',
      });
      takesPicks(s, to());
      s.answerMe(from());
    },
  );
  await s.settle(tester);
  final button = tester.getRect(find.byType(PrimaryButton).last);
  final stage = to()['stage'];
  s
    ..answerMe(to())
    ..resume();
  bool there() =>
      s.screenOn(tester) == AppScreen.nightBoard &&
      find
          .byWidgetPredicate((w) => w is NightBoard && w.prompt.stage == stage)
          .evaluate()
          .isNotEmpty;
  for (var i = 0; i < 100 && !there(); i++) {
    await tester.pump(_ms * 5);
  }
  expect(there(), isTrue, reason: '${sizeLabel(size)}, text x$text');
  return (s, button);
}

/// Where the button was is pressed all over within the guard's time. Answers
/// how many cards lie there.
Future<int> _pressed(
  WidgetTester tester,
  Size size,
  double text, {
  required _Turn from,
  required _Turn to,
}) async {
  final phone = '${sizeLabel(size)}, text x$text';
  final (s, button) = await _opened(tester, size, text, from: from, to: to);
  final spots = [
    button.center,
    ..._under(tester, button).take(2).map((card) => card.center),
    button.centerLeft + const Offset(12, 0),
  ];
  // Four presses of six frames each: the last lands well within its time.
  for (final at in spots) {
    await pressAtLikeAFinger(tester, at);
  }
  await s.settle(tester);
  expect(s.http.picks, isEmpty, reason: phone);
  expect(
    tester.widgetList<FaceDownCard>(_cards).where((card) => card.selected),
    isEmpty,
    reason: phone,
  );
  final under = [
    for (final card in _under(tester, button))
      if (_reaches(tester, card.center)) card,
  ];
  if (under.isNotEmpty) {
    // Its time over, the same place is the card's.
    await pressAtLikeAFinger(tester, under.first.center);
    await s.settle(tester);
    expect(s.http.picks, hasLength(1), reason: phone);
  }
  await s.close(tester);
  return under.length;
}

bool _ticked(WidgetTester tester) =>
    tester.widgetList<FaceDownCard>(_cards).any((card) => card.selected);

/// The middle of every card a tap ticks on the board at rest, but for those
/// where [button] was.
Future<List<Offset>> _free(WidgetTester tester, Rect button) async {
  final free = <Offset>[];
  for (final at in [
    for (final card in _cards.evaluate())
      tester.getCenter(find.byElementPredicate((e) => e == card)),
    tester.getCenter(find.byKey(OwnNightCard.boardKey)),
  ]) {
    if (button.inflate(Space.md).contains(at) || !_reaches(tester, at)) {
      continue;
    }
    await pressAtLikeAFinger(tester, at);
    if (!_ticked(tester)) continue;
    free.add(at);
    await pressAtLikeAFinger(tester, at);
    expect(_ticked(tester), isFalse, reason: 'taken back');
  }
  return free;
}

void main() {
  for (final size in const [Size(411, 760), Size(360, 640), Size(320, 568)]) {
    for (final role in ['seer', 'robber']) {
      testWidgets('ten at the table, ${sizeLabel(size)}, the $role: 50 ms into '
          'the night every card that is not where Ready was takes its tap', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        Map<String, dynamic> night() =>
            tenLong(recordedMe('me_choose_prompt_$role'));
        Map<String, dynamic> look() => tenLong(_look(of: night()));
        Future<(ShellSetup, Rect)> opens() =>
            _opened(tester, size, 1, from: look, to: night);
        final (first, button) = await opens();
        await first.settle(tester);
        final cards = await _free(tester, button);
        final own = tester.getCenter(find.byKey(OwnNightCard.boardKey)).dy;
        await first.close(tester);
        expect(cards.length, greaterThan(5));
        expect(
          cards.where((at) => (at.dy - own).abs() < Space.xl),
          isNotEmpty,
          reason: 'a card in the lower row, where the names were',
        );
        for (final at in cards) {
          final (s, _) = await opens();
          await tester.pump(_ms * 50);
          await pressAtLikeAFinger(tester, at);
          expect(
            _ticked(tester),
            isTrue,
            reason: 'a tap at $at, the button at $button',
          );
          await s.close(tester);
        }
      });
    }
  }

  for (final (name, table) in <(String, _Turn Function(_Turn))>[
    ('five at the table', (turn) => turn),
    (
      'ten with long names',
      (turn) =>
          () => tenLong(turn()),
    ),
  ]) {
    testWidgets('$name: a press where Ready was picks nothing as the night '
        'begins', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var cards = 0;
      for (final size in sweepSizes) {
        for (final text in _texts) {
          cards += await _pressed(
            tester,
            size,
            text,
            from: table(_look),
            to: table(_night),
          );
        }
      }
      expect(cards, isPositive, reason: 'a card lies there on some phone');
    });

    testWidgets("$name: nor does one where the turn before's button was", (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final size in sweepSizes) {
        for (final text in _texts) {
          await _pressed(
            tester,
            size,
            text,
            from: table(_firstTurn),
            to: table(_night),
          );
        }
      }
    });
  }
}
