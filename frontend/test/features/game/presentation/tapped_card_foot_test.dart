// A press on its way to the last screen's button picks no card of the night
// board that came in its place: since a tapped card counts without Choose, a
// slip there would be played. On every phone and text size, at a small table
// and at ten with long names.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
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
Map<String, dynamic> _look() {
  final look = recordedMe('me_look_stage');
  return withValues(_night(), {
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

/// The phone of [size] and [text] goes from [from] to [to] by itself; where
/// its button was is pressed all over within the guard's time. Answers how
/// many cards lie there.
Future<int> _pressed(
  WidgetTester tester,
  Size size,
  double text, {
  required _Turn from,
  required _Turn to,
}) async {
  final phone = '${sizeLabel(size)}, text x$text';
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
  expect(there(), isTrue, reason: phone);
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

void main() {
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
