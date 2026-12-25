import 'package:dio/dio.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/extra_time.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/live_game_setup.dart' show httpDate;
import '../../../helpers/shell_setup.dart';

// The night's second turn at 0: the server lets those who still owe a choice
// finish it, and their boards say so in the title. The deadline stays where
// it was, so the clock stands at 0; the server alone ends the turn.

const _alone = 'A moment left.';
const _card = 'A moment left. Choose a card.';
const _cards = 'A moment left. Choose cards.';
const _two = 'A moment left. Choose 2 cards.';
const _more = 'A moment left. Choose 1 more.';

/// The shell on the phone of [sample], [left] before its turn's deadline, at
/// a table with [extra] seconds of extra time (0: none).
Future<ShellSetup> _night(
  WidgetTester tester,
  String sample, {
  Duration left = Duration.zero,
  int extra = 10,
}) async {
  final me = recordedMe(sample);
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    clock: DateTime.parse(me['deadline'] as String).subtract(left),
    before: (s) => answerExtraTime(s, withExtraTime(me, extra)),
  );
  await s.settle(tester);
  return s;
}

Finder _title(String words) =>
    find.descendant(of: find.byType(ClockBanner), matching: find.text(words));

void _noLine() => expect(
  find.descendant(
    of: find.byType(ClockBanner),
    matching: find.textContaining(_alone),
  ),
  findsNothing,
);

int? _seconds(WidgetTester tester) =>
    tester.widget<ClockBanner>(find.byType(ClockBanner)).countdown?.secondsNow;

Future<void> _pick(WidgetTester tester, String caption) async {
  await pressLikeAFinger(
    tester,
    find.ancestor(of: find.text(caption), matching: find.byType(FaceDownCard)),
  );
  await tester.pump();
}

List<String?> _lifted(WidgetTester tester) => [
  for (final card in tester.widgetList<FaceDownCard>(find.byType(FaceDownCard)))
    if (card.selected) card.semanticLabel,
];

PrimaryButton _button(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byType(PrimaryButton).last);

/// The phone sleeps [asleep] of the turn's last [left], its timers standing
/// still, and wakes; [dated]: the server's answers say its time. From then on
/// the title turns in the frame the number does, at the latest a second on.
Future<void> _sleepsAndWakes(
  WidgetTester tester, {
  required Duration left,
  required Duration asleep,
  required bool dated,
}) async {
  const step = Duration(milliseconds: 100);
  final me = recordedMe('me_choose_prompt_seer');
  final start = DateTime.parse(me['deadline'] as String).subtract(left);
  void answer(ShellSetup s, DateTime now) {
    final path = '/onuw/games/${s.gameId}/me/';
    s.http
        .when(method: 'GET', path: path)
        .thenReturn(
          Response<dynamic>(
            requestOptions: RequestOptions(path: path),
            statusCode: 200,
            data: withExtraTime(me),
            headers: Headers.fromMap({
              if (dated) 'date': [httpDate(now)],
            }),
          ),
        );
  }

  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    clock: start,
    healTiming: const HealTiming(),
    before: (s) => answer(s, start),
  );
  await s.settle(tester);
  _noLine();
  s.slept = asleep;
  answer(s, start.add(asleep));
  s.resume();
  var turned = Duration.zero;
  for (var awake = step; awake <= const Duration(seconds: 3); awake += step) {
    await tester.pump(step);
    s.slept += step;
    final line = _title(_cards).evaluate().isNotEmpty;
    expect(line, _title('0 s').evaluate().isNotEmpty, reason: '$awake awake');
    if (line && turned == Duration.zero) turned = awake;
  }
  expect(turned, isNot(Duration.zero), reason: 'the line never came');
  // A second at most, and the one an answer's whole-second time may add.
  expect(turned, lessThanOrEqualTo(const Duration(milliseconds: 2200)));
  await s.close(tester);
}

void main() {
  group('the second turn at 0, a choice still owed', () {
    for (final (role, line, asks) in [
      ('seer', _cards, NightCopy.chooseCards),
      ('robber', _card, NightCopy.chooseNone),
      ('troublemaker', _two, NightCopy.chooseTwo),
      ('drunk', _card, NightCopy.chooseNone),
      ('werewolf_lone', _card, NightCopy.chooseNone),
    ]) {
      testWidgets('$role: the title asks for what the button does', (
        tester,
      ) async {
        final s = await _night(tester, 'me_choose_prompt_$role');
        expect(_title(line), findsOneWidget);
        expect(_seconds(tester), 0);
        expect(_button(tester).label, asks);
        await s.close(tester);
      });
    }

    testWidgets('one of two tapped asks for one more; both tapped, the line '
        'stands alone over the button as it is', (tester) async {
      final s = await _night(tester, 'me_choose_prompt_troublemaker');
      await _pick(tester, 'Ana');
      expect(_title(_more), findsOneWidget);
      await _pick(tester, 'Ben');
      expect(_title(_alone), findsOneWidget);
      expect(_button(tester).label, 'Swap Ana, Ben');
      expect(_button(tester).onPressed, isNotNull);
      await s.close(tester);
    });

    testWidgets('"You", the way to skip, is a whole pick', (tester) async {
      final s = await _night(tester, 'me_choose_prompt_robber');
      await _pick(tester, NightCopy.you);
      expect(_title(_alone), findsOneWidget);
      expect(_button(tester).label, NightCopy.keep);
      await s.close(tester);
    });

    testWidgets('Choose still sends past 0, and the title is the turn\'s own '
        'again', (tester) async {
      final s = await _night(tester, 'me_choose_prompt_troublemaker');
      s.answerPost('/action/', 'game/choose_submitted_troublemaker');
      final sent = s.http.hold(
        method: 'POST',
        path: '/onuw/games/${s.gameId}/action/',
      );
      await _pick(tester, 'Ana');
      await _pick(tester, 'Ben');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      _noLine();
      // The server has it: from here on its `/me/` says so.
      final has = withExtraTime(recordedMe('me_choose_prompt_troublemaker'));
      has['action_prompt'] = {
        ...has['action_prompt'] as Map<String, dynamic>,
        'chosen': 1,
        'chooses_left': 0,
      };
      answerExtraTime(s, has);
      sent.releaseAll();
      await s.settle(tester);
      expect(s.posts('/action/'), 1);
      expect(_button(tester).label, NightCopy.chosen);
      _noLine();
      expect(_title(NightCopy.troublemakerTitle), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('a choose on its way is a choice made; one that got lost is '
        'still owed', (tester) async {
      final s = await _night(tester, 'me_choose_prompt_robber');
      await _pick(tester, 'Ana');
      expect(_title(_alone), findsOneWidget);
      s
        ..failPost('/action/')
        ..http.hold(method: 'POST', path: '/onuw/games/${s.gameId}/action/');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      NightBoard board() => tester.widget(find.byType(NightBoard));
      expect(board().choose, ChooseState.sending);
      _noLine();
      for (var i = 0; i < 60 && board().choose == ChooseState.sending; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(board().choose, ChooseState.lost);
      await tester.pump();
      // The line is back, or "Try again" is pressed, and it goes again: the
      // title stands still through it, as the button's words do.
      for (final again in [
        () async => s.resume(),
        () => pressLikeAFinger(tester, find.byType(PrimaryButton).last),
      ]) {
        await again();
        final seen = <ChooseState>{};
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(seconds: 1));
          seen.add(board().choose);
          expect(_title(_alone), findsOneWidget, reason: '${board().choose}');
          expect(_button(tester).tap.again, isTrue);
        }
        expect(seen, {ChooseState.sending, ChooseState.lost});
      }
      await s.close(tester);
    });

    testWidgets('the reads past 0 leave the taps and the line as they are, '
        'and the clock at 0', (tester) async {
      final s = await _night(tester, 'me_choose_prompt_troublemaker');
      await _pick(tester, 'Ana');
      final before = s.meFetches;
      final lifted = _lifted(tester);
      expect(lifted, hasLength(1));
      for (var i = 0; i < 4; i++) {
        await s.settle(tester);
        expect(_lifted(tester), lifted);
        expect(_title(_more), findsOneWidget);
        expect(_seconds(tester), 0);
      }
      expect(s.meFetches, greaterThan(before + 2), reason: 'it kept asking');
      await _pick(tester, 'Ben');
      expect(_button(tester).label, 'Swap Ana, Ben');
      await s.close(tester);
    });

    testWidgets('a screen reader hears the line once: one live node, its '
        'words unmoved by the reads that follow', (tester) async {
      final semantics = tester.ensureSemantics();
      final s = await _night(tester, 'me_choose_prompt_seer');
      SemanticsNode node() => tester.getSemantics(_title(_cards));
      final heard = node();
      expect(heard.flagsCollection.isLiveRegion, isTrue);
      expect(heard.flagsCollection.isHeader, isTrue);
      expect(heard.label, _cards);
      final before = s.meFetches;
      await s.settle(tester);
      expect(s.meFetches, greaterThan(before));
      expect(node().id, heard.id);
      expect(node().label, _cards);
      await s.close(tester);
      semantics.dispose();
    });
  });

  group('a phone that slept as the clock ran out', () {
    const left = Duration(milliseconds: 24400);
    for (final (until, asleep) in [
      ('past 0', const Duration(milliseconds: 27300)),
      ('to just before 0', const Duration(milliseconds: 24100)),
    ]) {
      for (final dated in [true, false]) {
        testWidgets('$until, ${dated ? 'with' : 'without'} the server\'s time: '
            'the line comes with the 0', (tester) async {
          await _sleepsAndWakes(
            tester,
            left: left,
            asleep: asleep,
            dated: dated,
          );
        });
      }
    }
  });

  group('nothing changes', () {
    for (final (who, sample, title) in [
      ('who has chosen', 'me_choose_chosen', null),
      ('who sleeps', 'me_choose_prompt_villager', CommonCopy.nightTitle),
      (
        'in the first turn',
        'me_choose_prompt_doppelganger_look',
        NightCopy.doppelgangerTitle,
      ),
      (
        'asleep in the first turn',
        'me_choose_prompt_window1_sleeper',
        NightCopy.nightFalls,
      ),
    ]) {
      testWidgets('at 0 for a phone $who', (tester) async {
        final s = await _night(tester, sample);
        expect(_seconds(tester), 0);
        _noLine();
        if (title != null) expect(_title(title), findsOneWidget);
        await s.close(tester);
      });
    }

    testWidgets('at 0 at a table with no extra time: the turn is over, and '
        'the taps work until the server says so', (tester) async {
      final s = await _night(tester, 'me_choose_prompt_troublemaker', extra: 0);
      expect(_seconds(tester), 0);
      for (final name in ['Ana', 'Ben']) {
        _noLine();
        await _pick(tester, name);
      }
      _noLine();
      expect(_title(NightCopy.troublemakerTitle), findsOneWidget);
      expect(_button(tester).onPressed, isNotNull);
      await s.close(tester);
    });

    testWidgets('while the clock still runs', (tester) async {
      final s = await _night(
        tester,
        'me_choose_prompt_seer',
        left: const Duration(seconds: 1),
      );
      expect(_seconds(tester), 1);
      _noLine();
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(
        tester
            .getSemantics(_title(NightCopy.seerTitle))
            .flagsCollection
            .isLiveRegion,
        isFalse,
      );
      await s.close(tester);
      semantics.dispose();
    });

    testWidgets('once the table has moved on', (tester) async {
      final s = await _night(tester, 'me_choose_prompt_robber');
      await _pick(tester, 'Ana');
      expect(_title(_alone), findsOneWidget);
      s
        ..answerPost('/action/', 'game/choose_submitted_robber')
        ..answerPost('/night-results/seen/', 'game/night_results_seen')
        ..http.hold(method: 'POST', path: '/onuw/games/${s.gameId}/action/');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      final talk = ContractSamples.map('http/game/me_discussion_choose_robber');
      s
        ..answerMe(talk)
        ..ws.addServerEvent(GameEvents.ownView(talk))
        ..ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
      await s.settle(tester);
      _noLine();
      await tester.pump(const Duration(seconds: 3));
      await s.settle(tester);
      expect(find.byType(NightBoard), findsNothing);
      expect(find.byType(TalkScreen), findsOneWidget);
      _noLine();
      await s.close(tester);
    });
  });
}
