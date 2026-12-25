import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart' show withValues;
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/sheet/became_samples.dart';
import '../../../helpers/shell_picks.dart';
import '../../../helpers/shell_setup.dart';

// The night ends over a card tapped and never confirmed: its player hears
// what it did as after Choose, and always what the server did, never what the
// phone had hoped.

Finder get _letter => find.descendant(
  of: find.byType(CustomSingleChildLayout),
  matching: find.byType(HeldFace),
);

Finder _title(String words) =>
    find.descendant(of: find.byType(ClockBanner), matching: find.text(words));

Finder get _counts => find.byWidgetPredicate(
  (w) =>
      w is Text &&
      (w.data == NightCopy.cardCounts || w.data == NightCopy.cardsCount),
);

/// A role's night and talk, what its player taps, and the answer recorded for
/// its Choose (none for the Drunk or a lone Werewolf: a stand-in, held).
const _roles = [
  (
    name: 'the Seer',
    night: 'me_choose_prompt_seer',
    talk: 'me_discussion_choose_seer',
    answer: 'choose_submitted_seer',
    picks: ['Cleo'],
  ),
  (
    name: 'the Robber',
    night: 'me_choose_prompt_robber',
    talk: 'me_discussion_choose_robber',
    answer: 'choose_submitted_robber',
    picks: ['Ana'],
  ),
  (
    name: 'the Troublemaker',
    night: 'me_choose_prompt_troublemaker',
    talk: 'me_discussion_choose_troublemaker',
    answer: 'choose_submitted_troublemaker',
    picks: ['Ana', 'Ben'],
  ),
  (
    name: 'the Drunk',
    night: 'me_choose_prompt_drunk',
    talk: 'me_discussion_choose_drunk',
    answer: null,
    picks: [NightCopy.middle],
  ),
  (
    name: 'a lone Werewolf',
    night: 'me_choose_prompt_werewolf_lone',
    talk: 'me_discussion_choose_werewolf_lone',
    answer: null,
    picks: [NightCopy.left],
  ),
];

/// [me]'s phone, its clock [left] before the turn's end.
Future<ShellSetup> _night(
  WidgetTester tester,
  Map<String, dynamic> me, {
  Duration left = Duration.zero,
  int extra = 10,
}) async {
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    clock: DateTime.parse(me['deadline'] as String).subtract(left),
    before: (s) => takesPicks(s, me, extra: extra),
  );
  await s.settle(tester);
  s.answerPost('/night-results/seen/', 'game/night_results_seen');
  return s;
}

Future<void> _tap(WidgetTester tester, String card) async {
  await pressLikeAFinger(tester, find.text(card).last);
  await tester.pump();
}

void _dawn(ShellSetup s, Map<String, dynamic> talk) {
  final me = talkAfter(s.me, talk);
  s
    ..answerMe(me)
    ..ws.addServerEvent(GameEvents.ownView(me))
    ..ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
}

/// Every tap from now on reaches the server after the night has gone on: the
/// recorded refusal, off contract as [picksPath] is the mock's own name.
void _tooLate(ShellSetup s) => s.http
  ..answerEach(method: 'POST', path: picksPath(s), answer: (_) {})
  ..answer(
    'POST',
    picksPath(s),
    ContractSamples.load('http/game/choose_wrong_stage'),
    status: 409,
    offContract: true,
  );

/// The words of the card over the talk, and how long it stays untouched.
Future<(List<String>, int)> _heard(WidgetTester tester) async {
  for (var i = 0; i < 40 && _letter.evaluate().isEmpty; i++) {
    await tester.pump(fingerFrame);
  }
  expect(_letter, findsOneWidget, reason: 'it opens by itself');
  final words = [
    for (final text in tester.widgetList<RichText>(
      find.descendant(of: _letter, matching: find.byType(RichText)),
    ))
      text.text.toPlainText(),
  ];
  var seconds = 0;
  for (; seconds < 60 && _letter.evaluate().isNotEmpty; seconds++) {
    await tester.pump(const Duration(seconds: 1));
  }
  expect(find.byType(NightBoard), findsNothing);
  expect(find.byType(TalkScreen), findsOneWidget);
  return (words, seconds);
}

/// The morning of [talk] from a phone that saw no result: nothing opens, and
/// in no frame is a card said to count.
Future<void> _nothingCounted(
  WidgetTester tester,
  ShellSetup s,
  Map<String, dynamic> talk,
) async {
  _dawn(s, talk);
  for (var i = 0; i < 150; i++) {
    await tester.pump(fingerFrame);
    expect(_counts, findsNothing);
    expect(find.byType(HeldFace), findsNothing);
  }
  expect(find.byType(NightBoard), findsNothing);
  expect(find.byType(TalkScreen), findsOneWidget);
}

/// [me] with what the recorded talk [told] was told of its night.
Map<String, dynamic> _talk(String me, String told) => withValues(
  recordedMe(me),
  {'night_results': recordedMe(told)['night_results']},
);

void main() {
  for (final role in _roles) {
    testWidgets('${role.name}: tapped or confirmed, the same card opens with '
        'the same words, for as long', (tester) async {
      Future<(List<String>, int)> morning({required bool confirmed}) async {
        final s = await _night(tester, recordedMe(role.night));
        for (final pick in role.picks) {
          await _tap(tester, pick);
        }
        if (confirmed) {
          s.answerPost(
            '/action/',
            'game/${role.answer ?? 'choose_submitted_villager'}',
          );
          s.http.hold(method: 'POST', path: '/onuw/games/${s.gameId}/action/');
          await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
        }
        await s.settle(tester);
        expect(s.posts('/action/'), confirmed ? 1 : 0);
        _dawn(s, recordedMe(role.talk));
        final heard = await _heard(tester);
        await s.close(tester);
        return heard;
      }

      final (words, seconds) = await morning(confirmed: true);
      expect(words, isNotEmpty);
      expect(seconds, lessThan(60), reason: 'it goes by itself');
      final (tapped, stayed) = await morning(confirmed: false);
      expect(tapped, words);
      expect(stayed, closeTo(seconds, 1));
    });
  }

  for (final left in [1700, 1100]) {
    testWidgets("the Seer's second center card, tapped $left ms before the "
        'end, is on its way in that frame and on her card in the morning', (
      tester,
    ) async {
      final s = await _night(
        tester,
        recordedMe('me_choose_prompt_seer'),
        left: const Duration(seconds: 4),
      );
      await _tap(tester, NightCopy.left);
      s.waited += Duration(milliseconds: 4000 - left);
      await _tap(tester, NightCopy.right);
      expect((s.http.picks.last.data as Map)['picks'], [
        {'center_index': 0},
        {'center_index': 2},
      ]);
      await s.settle(tester);
      expect(_counts, findsNothing, reason: 'the clock still runs');
      s.waited += Duration(milliseconds: left);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(_title(NightCopy.cardsCount), findsOneWidget);
      _dawn(
        s,
        _talk('me_discussion_choose_seer', 'me_discussion_choose_seer_center'),
      );
      final (words, _) = await _heard(tester);
      final said = words.join(' ');
      expect(said, contains(NightCopy.left));
      expect(said, contains(NightCopy.right));
      await s.close(tester);
    });
  }

  for (final (name, night, talk, told, picks) in [
    (
      'the Seer',
      'me_choose_prompt_seer',
      'me_discussion_choose_seer',
      'me_discussion_choose_seer_timed_out',
      ['Cleo'],
    ),
    (
      'the Troublemaker',
      'me_choose_prompt_troublemaker',
      'me_discussion_choose_troublemaker',
      'me_discussion_choose_robber_keeps',
      ['Ana', 'Ben'],
    ),
  ]) {
    testWidgets('$name, a tap that reaches the server too late: refused in '
        'silence, never said to count, and no card opens', (tester) async {
      final s = await _night(tester, recordedMe(night));
      _tooLate(s);
      for (final pick in picks) {
        await _tap(tester, pick);
      }
      for (var i = 0; i < 40; i++) {
        await tester.pump(fingerFrame);
        expect(_counts, findsNothing);
        expect(find.textContaining('Not sent'), findsNothing);
      }
      expect(s.http.picks, isNotEmpty);
      await _nothingCounted(tester, s, _talk(talk, told));
      await s.close(tester);
    });
  }

  testWidgets('a Drunk taps Middle, presses nothing and the time runs out: the '
      'pick was sent, and the card says Middle, never Right', (tester) async {
    final me = recordedMe('me_choose_prompt_drunk');
    final s = await _night(tester, me, left: const Duration(seconds: 6));
    await _tap(tester, NightCopy.middle);
    await s.settle(tester);
    expect((s.http.picks.single.data as Map)['picks'], [
      {'center_index': 1},
    ]);
    s.waited += const Duration(seconds: 6);
    await s.settle(tester);
    expect(_title(NightCopy.cardCounts), findsOneWidget);
    expect(s.posts('/action/'), 0);
    _dawn(s, recordedMe('me_discussion_choose_drunk'));
    final said = (await _heard(tester)).$1.join(' ').toLowerCase();
    expect(said, contains('you took'));
    expect(said, contains(NightCopy.middle.toLowerCase()));
    expect(said, isNot(contains(NightCopy.right.toLowerCase())));
    await s.close(tester);
  });

  testWidgets("a Drunk's tap that came too late: the card says which one the "
      'server took', (tester) async {
    final s = await _night(tester, recordedMe('me_choose_prompt_drunk'));
    _tooLate(s);
    await _tap(tester, NightCopy.left);
    await s.settle(tester);
    expect(_counts, findsNothing);
    _dawn(s, recordedMe('me_discussion_choose_drunk'));
    final (words, _) = await _heard(tester);
    expect(words.join(' ').toLowerCase(), contains('middle'));
    expect(words.join(' ').toLowerCase(), isNot(contains('left')));
    await s.close(tester);
  });

  testWidgets("the Doppelganger's first question, tapped and never confirmed: "
      'the role she is now opens, and stays until her touch', (tester) async {
    final s = await _night(
      tester,
      recordedMe('me_choose_prompt_doppelganger_look'),
    );
    await _tap(tester, copiedName(RoleId.villager));
    await s.settle(tester);
    final me = herWindowTwo(RoleId.villager, HerTurn.acted);
    s
      ..answerMe(me)
      ..ws.addServerEvent(
        ContractSamples.map('ws/game/night_window_2_doppelganger'),
      )
      ..ws.addServerEvent(GameEvents.ownView(me));
    await s.settle(tester);
    expect(find.byType(HeldFace), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(HeldFace), findsOneWidget);
    await pressAtLikeAFinger(tester, const Offset(10, 300));
    await s.settle(tester);
    expect(find.byType(HeldFace), findsNothing);
    expect(s.posts('/action/'), 0);
    await s.close(tester);
  });

  testWidgets('her second question, tapped and never confirmed: the two '
      'center cards open, as after Choose', (tester) async {
    final s = await _night(
      tester,
      recordedMe('me_choose_doppelganger_followup'),
    );
    await _tap(tester, NightCopy.left);
    await _tap(tester, NightCopy.middle);
    await s.settle(tester);
    expect((s.http.picks.last.data as Map)['chosen'], 1);
    final me = recordedMe('me_window_2_doppelganger_acted');
    s
      ..answerMe(me)
      ..ws.addServerEvent(
        ContractSamples.map('ws/game/night_window_2_doppelganger'),
      )
      ..ws.addServerEvent(GameEvents.ownView(me));
    await s.settle(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(HeldFace), findsOneWidget);
    await pressAtLikeAFinger(tester, const Offset(10, 300));
    await s.settle(tester);
    expect(find.byType(HeldFace), findsNothing);
    await s.close(tester);
  });

  group('no single tap both picks and opens a face', () {
    bool picked(WidgetTester tester) => tester
        .widgetList<FaceDownCard>(find.byType(FaceDownCard))
        .any((card) => card.selected);

    for (final ms in [60, 130, 200, 290, 400]) {
      testWidgets('"You" pressed for $ms ms', (tester) async {
        final s = await _night(tester, recordedMe('me_choose_prompt_robber'));
        final finger = await tester.startGesture(
          tester.getCenter(find.text(NightCopy.you).last),
        );
        var opened = false;
        for (var t = 0; t < ms; t += 10) {
          await tester.pump(const Duration(milliseconds: 10));
          opened |= find.byType(HeldFace).evaluate().isNotEmpty;
        }
        await finger.up(timeStamp: Duration(milliseconds: ms));
        for (var i = 0; i < 60; i++) {
          await tester.pump(fingerFrame);
          opened |= find.byType(HeldFace).evaluate().isNotEmpty;
        }
        expect(opened && picked(tester), isFalse);
        expect(opened || picked(tester), isTrue, reason: 'it does one');
        expect(find.byType(HeldFace), findsNothing, reason: 'none is left up');
        expect(s.http.picks, hasLength(picked(tester) ? 1 : 0));
        await s.close(tester);
      });
    }

    testWidgets('a finger on a card as the result opens over it: nothing is '
        'picked, and the result stays', (tester) async {
      final s = await _night(
        tester,
        recordedMe('me_choose_prompt_doppelganger_look'),
      );
      final name = copiedName(RoleId.villager);
      await _tap(tester, name);
      await s.settle(tester);
      final sent = s.http.picks.length;
      final finger = await tester.startGesture(
        tester.getCenter(find.text(name).last),
      );
      await tester.pump(fingerFrame);
      s
        ..answerMe(lookAnswered(RoleId.villager))
        ..ws.addServerEvent(GameEvents.ownView(lookAnswered(RoleId.villager)));
      for (var i = 0; i < 5; i++) {
        await tester.pump(fingerFrame);
      }
      expect(find.byType(HeldFace), findsOneWidget);
      await finger.up();
      await s.settle(tester);
      expect(find.byType(HeldFace), findsOneWidget);
      expect(s.http.picks, hasLength(sent));
      await s.close(tester);
    });
  });

  testWidgets('a table with no extra time: nothing is said at 0, and the '
      'tapped card is played all the same', (tester) async {
    final s = await _night(
      tester,
      recordedMe('me_choose_prompt_robber'),
      extra: 0,
    );
    await _tap(tester, 'Ana');
    await s.settle(tester);
    expect(_counts, findsNothing);
    _dawn(s, recordedMe('me_discussion_choose_robber'));
    await _heard(tester);
    await s.close(tester);
  });
}
