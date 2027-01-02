import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/contract/server_json.dart' show withValues;
import '../../../helpers/finger.dart';
import '../../../helpers/shell_picks.dart';
import '../../../helpers/shell_setup.dart';

// A turn opens under a finger that may be doing something else. One that was
// down on the last screen ticks nothing; every one that lands after it is heard at once.

const _ms = Duration(milliseconds: 1);

Map<String, dynamic> get _turn => recordedMe('me_choose_prompt_robber');

Map<String, dynamic> _before(String sample, {List<String> also = const []}) {
  final me = recordedMe(sample);
  return withValues(_turn, {
    for (final key in [
      'stage',
      'action_prompt',
      'current_wave',
      'progress',
      ...also,
    ])
      key: me[key],
  });
}

/// What the Robber's phone shows as the turn opens.
enum _From {
  yourCard('from "Your card"'),
  firstTurn('at the second turn');

  const _From(this.words);

  final String words;

  Map<String, dynamic> get me => switch (this) {
    yourCard => _before('me_look_stage', also: ['ready', 'night_results']),
    firstTurn => _before('me_choose_prompt_window1_sleeper'),
  };
}

Future<ShellSetup> _on(WidgetTester tester, _From from) async {
  final me = from.me;
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    before: (s) {
      SharedPreferences.setMockInitialValues({
        '${YourCardScreen.lookedPrefix}${me['player_id']}.${me['stage']}': '1',
      });
      takesPicks(s, _turn);
      s.answerMe(me);
    },
  );
  await s.settle(tester);
  return s;
}

bool get _there => find
    .byWidgetPredicate(
      (w) => w is NightBoard && w.prompt.stage == _turn['stage'],
    )
    .evaluate()
    .isNotEmpty;

/// The turn opens; returns in the first frame that has shown it.
Future<void> _opens(WidgetTester tester, ShellSetup s) async {
  s
    ..answerMe(_turn)
    ..resume();
  for (var i = 0; i < 400 && !_there; i++) {
    await tester.pump(_ms * 5);
  }
  expect(_there, isTrue);
  // In motion the first frame still shows the last screen alone.
  await tester.pump(_ms);
}

Finder _card(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(FaceDownCard));
final _own = find.byKey(OwnNightCard.boardKey);

List<String?> _lifted(WidgetTester tester) => [
  for (final card in tester.widgetList<FaceDownCard>(find.byType(FaceDownCard)))
    if (card.selected) card.semanticLabel,
];

List<Object?> _sent(ShellSetup s) => [
  for (final post in s.http.picks) (post.data as Map)['picks'],
];

void _nothing(WidgetTester tester, ShellSetup s, String when) {
  expect(_lifted(tester), isEmpty, reason: when);
  expect(_sent(s), isEmpty, reason: when);
}

/// A finger at [at] for [time], a frame at a time.
Future<void> _press(WidgetTester tester, Offset at, Duration time) async {
  final finger = await tester.createGesture();
  Duration now() =>
      Duration(microseconds: tester.binding.clock.now().microsecondsSinceEpoch);
  await finger.down(at, timeStamp: now());
  await _frames(tester, time);
  await finger.up(timeStamp: now());
  await tester.pump();
}

Future<void> _frames(WidgetTester tester, Duration time) async {
  for (var t = Duration.zero; t < time; t += fingerFrame) {
    tester.binding.scheduleFrame();
    await tester.pump(fingerFrame);
  }
}

const _tap = Duration(milliseconds: 80);
const _long = Duration(milliseconds: 400);

void main() {
  for (final rests in const [Duration.zero, _tap, _long]) {
    testWidgets(
      'a finger down on "Your card" as the night opens, lifted ${rests.inMilliseconds} '
      'ms into it, ticks nothing',
      (tester) async {
        final s = await _on(tester, _From.yourCard);
        final at = tester.getCenter(find.byType(FaceDownCard).first);
        final finger = await tester.startGesture(at);
        await tester.pump(fingerFrame);
        await _opens(tester, s);
        await _frames(tester, rests);
        await finger.up();
        await s.settle(tester);
        _nothing(tester, s, 'down before the turn');
        await s.close(tester);
      },
    );
  }

  for (final from in _From.values) {
    group('a turn that opens ${from.words}:', () {
      for (final time in const [_tap, _long]) {
        testWidgets('a tap that lands 50 ms into it ticks its card and is '
            'sent (${time.inMilliseconds} ms down)', (tester) async {
          final s = await _on(tester, from);
          await _opens(tester, s);
          await tester.pump(_ms * 50);
          await _press(tester, tester.getCenter(_card('Ana')), time);
          await s.settle(tester);
          expect(_lifted(tester), ['Ana']);
          expect(_sent(s), hasLength(1));
          await s.close(tester);
        });
      }

      testWidgets('a hold on the own card shows it at once and '
          'ticks nothing', (tester) async {
        final s = await _on(tester, from);
        await _opens(tester, s);
        final finger = await holdDown(tester, _own);
        expect(find.byType(HeldFace), findsOneWidget);
        await finger.up();
        await s.settle(tester);
        _nothing(tester, s, 'after a hold');
        await s.close(tester);
      });

      testWidgets('a screen reader ticks a card at once, and Choose takes '
          'it at once', (tester) async {
        final handle = tester.ensureSemantics();
        final s = await _on(tester, from);
        s.answerPost('/action/', 'game/choose_submitted_robber');
        await _opens(tester, s);
        final card = tester.getSemantics(_card('Ana'));
        card.owner!.performAction(card.id, SemanticsAction.tap);
        await tester.pump();
        expect(_lifted(tester), ['Ana']);
        if (from == _From.yourCard) await tester.pump(Motion.footWakes);
        await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
        await s.settle(tester);
        expect(s.posts('/action/'), 1);
        await s.close(tester);
        handle.dispose();
      });
    });
  }

  testWidgets('a hold on the own card goes on over the opening of a turn '
      'and ticks nothing', (tester) async {
    final s = await _on(tester, _From.firstTurn);
    final finger = await holdDown(tester, _own);
    expect(find.byType(HeldFace), findsOneWidget);
    await _opens(tester, s);
    await _frames(tester, _long);
    expect(find.byType(HeldFace), findsOneWidget);
    await finger.up();
    await s.settle(tester);
    expect(find.byType(HeldFace), findsNothing);
    _nothing(tester, s, 'held');
    await s.close(tester);
  });

  testWidgets('a hold begun as the turn opens is not cut short by it', (
    tester,
  ) async {
    final s = await _on(tester, _From.firstTurn);
    final finger = await tester.startGesture(tester.getCenter(_own));
    await _opens(tester, s);
    await _frames(tester, HoldToReveal.holdDelay + HoldToReveal.flip);
    expect(find.byType(HeldFace), findsOneWidget);
    await finger.up();
    await s.close(tester);
  });

  testWidgets("the Doppelganger's next turn on the same board takes her tap "
      'at once: it follows from her own Choose', (tester) async {
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_doppelganger_look'),
      learned: Cue.values.toSet(),
    );
    await s.settle(tester);
    s
      ..answerPost('/action/', 'game/choose_submitted_doppelganger_look')
      ..answerMe(recordedMe('me_choose_doppelganger_followup'));
    NightBoard board() => tester.widget(find.byType(NightBoard));
    final seat = board().seats.firstWhere((p) => p.id != board().selfId);
    await pressLikeAFinger(tester, _card(seat.name));
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    for (var i = 0; i < 400 && board().prompt.turn == 0; i++) {
      await tester.pump(_ms * 5);
    }
    expect(board().prompt.turn, 1);
    await tester.pump(fingerFrame);
    if (find.byType(HeldFace).evaluate().isNotEmpty) {
      await _press(tester, tester.getCenter(_card(seat.name)), fingerFrame);
    }
    await _press(tester, tester.getCenter(_card(NightCopy.left)), fingerFrame);
    expect(_lifted(tester), [NightCopy.left]);
    await s.close(tester);
  });
}
