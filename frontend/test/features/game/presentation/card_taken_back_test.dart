import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/shell_picks.dart';
import '../../../helpers/shell_setup.dart';

// Tap a card, take the tick back, let the time run out: nothing was done. Of
// two cards one taken back is half a pick, which the server plays as nothing
// too (backend/tests/onuw/test_pick_counts.py, INCOMPLETE).

const _turns = [
  (
    name: 'one card, taken back',
    night: 'me_choose_prompt_robber',
    talk: 'me_discussion_choose_robber_keeps',
    taps: ['Ana'],
  ),
  (
    name: "the Seer's two center cards, one taken back",
    night: 'me_choose_prompt_seer',
    talk: 'me_discussion_choose_seer_timed_out',
    taps: [NightCopy.left, NightCopy.middle],
  ),
  (
    name: "the Troublemaker's two players, one taken back",
    night: 'me_choose_prompt_troublemaker',
    talk: null,
    taps: ['Ana', 'Cleo'],
  ),
];

/// Where the tap stands as its card is taken back.
enum _Line { answered, stillOut, cut }

Future<ShellSetup> _night(
  WidgetTester tester,
  Map<String, dynamic> me,
  void Function(ShellSetup s) server,
) async {
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    clock: DateTime.parse(me['deadline'] as String),
    before: server,
  );
  await s.settle(tester);
  return s;
}

Future<void> _tap(WidgetTester tester, String caption) => pressLikeAFinger(
  tester,
  find.ancestor(of: find.text(caption), matching: find.byType(FaceDownCard)),
);

List<String?> _lifted(WidgetTester tester) => [
  for (final card in tester.widgetList<FaceDownCard>(find.byType(FaceDownCard)))
    if (card.selected) card.semanticLabel,
];

Finder _title(String words) =>
    find.descendant(of: find.byType(ClockBanner), matching: find.text(words));

final _counts = find.byWidgetPredicate(
  (widget) =>
      widget is Text &&
      {NightCopy.cardCounts, NightCopy.cardsCount}.contains(widget.data),
);

/// [time] passes; in no frame is a card said to count.
Future<void> _neverCounts(WidgetTester tester, Duration time) async {
  for (var t = Duration.zero; t < time; t += fingerFrame) {
    await tester.pump(fingerFrame);
    expect(_counts, findsNothing);
  }
}

void main() {
  for (final turn in _turns) {
    for (final way in _Line.values) {
      testWidgets('${turn.name}, the tap ${way.name}: the server hears it '
          'last, nothing counts, and the time runs out on nothing done', (
        tester,
      ) async {
        final me = recordedMe(turn.night);
        final left = turn.taps.sublist(0, turn.taps.length - 1);
        final owed = [
          NightCopy.momentLeft,
          left.isEmpty ? NightCopy.momentNone : NightCopy.momentMore,
        ].join(' ');
        final s = await _night(tester, me, (s) => takesPicks(s, me));
        for (final card in left) {
          await _tap(tester, card);
          await s.settle(tester);
        }
        final held = way == _Line.answered
            ? null
            : s.http.hold(method: 'POST', path: picksPath(s));
        await _tap(tester, turn.taps.last);
        await tester.pump();
        s.http.stopHolding(method: 'POST', path: picksPath(s));
        final whole = Map.of(s.http.picks.last.data as Map);
        expect(whole['picks'], hasLength(turn.taps.length));

        await _tap(tester, turn.taps.last);
        await tester.pump();
        expect(
          (s.http.picks.last.data as Map)['picks'],
          hasLength(left.length),
          reason: 'taken back, it waits for nothing',
        );
        if (way == _Line.cut) held!.lose();
        await _neverCounts(tester, const Duration(seconds: 3));
        final last = Map.of(s.http.picks.last.data as Map);
        expect(last['picks'], hasLength(left.length));
        expect(last['asked'], greaterThan(whole['asked'] as int));
        expect(_title(owed), findsOneWidget);

        // Its answer after all, the line back, a minute more: nothing of the
        // card comes again.
        if (way == _Line.stillOut) held!.releaseAll();
        s.resume();
        final sent = s.http.picks.length;
        await _neverCounts(tester, const Duration(minutes: 1));
        expect(s.http.picks, hasLength(sent));
        expect(_lifted(tester), left);
        expect(_title(owed), findsOneWidget);
        await s.close(tester);

        // The page opened again, and then the end of the turn.
        final again = await _night(tester, me, (s) {
          takesPicks(s, me);
          serverHas(s, me, last['picks'] as List);
        });
        expect(_lifted(tester), left);
        expect(_title(owed), findsOneWidget);
        final talk = talkAfter(
          me,
          turn.talk == null
              ? withValues(recordedMe('me_discussion_choose_troublemaker'), {
                  'night_results': recordedMe(
                    'me_discussion_choose_robber_keeps',
                  )['night_results'],
                })
              : recordedMe(turn.talk!),
        );
        again
          ..answerPost('/night-results/seen/', 'game/night_results_seen')
          ..answerMe(talk)
          ..ws.addServerEvent(GameEvents.ownView(talk))
          ..ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
        for (var i = 0; i < 150; i++) {
          await tester.pump(fingerFrame);
          expect(_counts, findsNothing);
          expect(find.byType(HeldFace), findsNothing);
        }
        expect(find.byType(NightBoard), findsNothing);
        expect(find.byType(TalkScreen), findsOneWidget);
        expect(again.http.picks, isEmpty);
        await again.close(tester);
      });
    }
  }
}
