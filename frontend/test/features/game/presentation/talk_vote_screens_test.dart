import 'dart:math' as math;

import '../../../helpers/finger.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_story_view.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/role_sheet_body.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/primitives/sheet_scaffold.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/live_game_setup.dart' show serverNow;
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';
import '../../../helpers/truncated_text.dart';
import '../../../helpers/said.dart';

// 08 Talk and 09 Vote through the real shell, on a phone of recorded game 7
// (Ana, the Seer and the host) unless a test says: every answer a recorded
// payload.

PrimaryButton _primary(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byType(PrimaryButton).last);

String _button(WidgetTester tester) => _primary(tester).label;

ButtonPhase _phase(WidgetTester tester) => _primary(tester).phase;

/// The bodies of every POST to [endpoint], in the order they went.
List<Object?> _bodies(ShellSetup s, String endpoint) => [
  for (final r in s.http.requests)
    if (r.method == 'POST' && r.path == '/onuw/games/${s.gameId}$endpoint')
      r.data,
];

/// When it was tapped, in every ready and vote (contract, section 9).
final _asked = isA<int>();

/// The same request goes again on "Try again" and lands: its copies so far
/// get no answer, then [answer] does.
Future<void> _tryAgainLands(
  WidgetTester tester,
  ShellSetup s,
  String endpoint,
  String answer,
) async {
  final replies = s.http.hold(
    method: 'POST',
    path: '/onuw/games/${s.gameId}$endpoint',
  );
  await tester.pump(testHealTiming.maxRetry);
  s.answerPost(endpoint, answer);
  final (sent, fetched) = (s.posts(endpoint), s.meFetches);
  await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
  await tester.pump();
  expect(s.posts(endpoint), sent + 1, reason: 'at once');
  replies.releaseAll();
  await s.settle(tester);
  expect(s.posts(endpoint), sent + 1);
  expect(s.meFetches, greaterThan(fetched), reason: 'read beside it');
  final bodies = _bodies(s, endpoint);
  expect(bodies, everyElement(equals(bodies.first)));
  expect(find.text(BannerCopy.tryAgain), findsNothing);
}

/// The vote's slip of [name].
VoteSlip _row(WidgetTester tester, String name) =>
    tester.widget<VoteSlip>(find.widgetWithText(VoteSlip, name));

DateTime _before(Map<String, dynamic> me, int seconds) => DateTime.parse(
  me['deadline'] as String,
).subtract(Duration(seconds: seconds));

const _everything = {...Cue.values};

/// The first hold of My night acknowledges the results: that POST is
/// answered from the start.
void _answerAck(ShellSetup s) =>
    s.answerPost('/night-results/seen/', 'game/night_results_seen');

/// Given to [name]: that slip lifted and sealed; every other slip as it
/// was, in full colour and still tappable.
void _expectGivenTo(WidgetTester tester, String name) {
  for (final row in tester.widgetList<VoteSlip>(find.byType(VoteSlip))) {
    final mine = row.name == name;
    expect(row.picked, mine, reason: row.name);
    expect(row.sealed, mine, reason: row.name);
    expect(row.dimmed, isFalse, reason: row.name);
    expect(row.onTap, isNotNull, reason: row.name);
  }
}

/// The foot at rest after a vote is given: a check and how many have voted,
/// no button.
void _expectAtRest(WidgetTester tester) {
  expect(_phase(tester), ButtonPhase.done);
  expect(_button(tester), matches(RegExp(r'^\d+ of \d+ voted$')));
}

/// Who 08's tags say is ready (rule 8).
List<String> _ready(WidgetTester tester) => [
  for (final tag in tester.widgetList<NameTag>(find.byType(NameTag)))
    if (tag.state == TagState.done) tag.name,
];

/// How many 08 says are ready: on its tags, and the same on the button.
int _done(WidgetTester tester) {
  final ready = _ready(tester).length;
  expect(find.text('$ready of 5 ready'), findsOneWidget);
  return ready;
}

/// Who 09's rows say is still to vote.
List<String?> _toVote(WidgetTester tester) => [
  for (final row in tester.widgetList<VoteSlip>(find.byType(VoteSlip)))
    if (row.state == TagState.pending) row.name,
];

void main() {
  group('08 Talk', () {
    testWidgets('fed from /me/: the seconds left by the deadline, the title '
        'spoken by the band, every player on a tag, the deck, who is '
        'ready on the tags and how many on the button; "Ready to vote" the one amber action '
        'and never locked', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final me = recordedMe('me_discussion_choose_seer');
      final s = await ShellSetup.pump(
        tester,
        me,
        clock: _before(me, 14),
        learned: _everything,
        before: _answerAck,
      );
      await s.settle(tester);
      expect(find.byType(TalkScreen), findsOneWidget);
      final band = tester.widget<ClockBanner>(find.byType(ClockBanner));
      expect(band.countdown?.secondsNow, 14);
      expect(band.title, TalkCopy.headline);
      expect(
        find.text(TalkCopy.headline),
        findsOneWidget,
        reason: 'drawn on the banner (the owner\'s option A)',
      );
      final parsed = GameMe.fromJson(me);
      final tags = tester.widgetList<NameTag>(find.byType(NameTag));
      expect(
        tags.map((t) => t.name),
        sheet.fiveSeats.map((s) => s.name),
        reason: 'every player, in seat order, you in your own seat',
      );
      expect(find.byType(DeckPile), findsNWidgets(parsed.deck.length));

      expect(_done(tester), 0);
      expect(_button(tester), TalkCopy.readyToVote);
      expect(_phase(tester), ButtonPhase.ready, reason: 'the one amber');

      s.ws.addServerEvent(ContractSamples.map('ws/game/progress_talk'));
      await s.settle(tester);
      expect(_done(tester), 1);
      await s.close(tester);
    });

    testWidgets('Ready, then not: each shows once the server has it; a tap '
        'while the first is on its way sends nothing', (tester) async {
      final me = recordedMe('me_discussion_choose_seer');
      final s = await ShellSetup.pump(
        tester,
        me,
        learned: _everything,
        before: _answerAck,
      );
      await s.settle(tester);
      final replies = s.http.hold(
        method: 'POST',
        path: '/onuw/games/${s.gameId}/ready/',
      );
      s.answerPost('/ready/', 'game/ready_talk');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      expect(_button(tester), TalkCopy.readyToVote, reason: 'no answer yet');
      expect(_phase(tester), ButtonPhase.ready);
      expect(_done(tester), 0, reason: 'not counted');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      expect(s.posts('/ready/'), 1, reason: 'held down');

      replies.release();
      await s.settle(tester);
      expect(_button(tester), TalkCopy.readyToVote, reason: 'the same words');
      expect(_phase(tester), ButtonPhase.on, reason: 'never locked');
      expect(_done(tester), 1, reason: 'counted');

      // The recorded one is another player's: the count is Ana's here.
      s.http.answer(
        'POST',
        '/onuw/games/${s.gameId}/ready/',
        withValues(ContractSamples.map('http/game/ready_talk_off'), {
          'progress': me['progress'],
        }),
      );
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      expect(_phase(tester), ButtonPhase.on, reason: 'still ready there');
      expect(_done(tester), 1);
      replies.releaseAll();
      await s.settle(tester);
      expect(_button(tester), TalkCopy.readyToVote);
      expect(_phase(tester), ButtonPhase.ready, reason: 'up again');
      expect(_done(tester), 0);
      expect(_bodies(s, '/ready/'), [
        {'ready': true, 'stage': me['stage'], 'asked': _asked},
        {'ready': false, 'stage': me['stage'], 'asked': _asked},
      ]);
      await s.close(tester);
    });

    testWidgets('the answer says what was stored and its count: the event '
        'after it is shown as it says, nothing read', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_discussion_choose_seer'),
        learned: _everything,
        before: _answerAck,
      );
      await s.settle(tester);
      s.answerPost('/ready/', 'game/ready_talk');
      final fetched = s.meFetches;
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(_done(tester), 1);
      // The table hears the same count: this phone's own tap, counted once.
      s.ws.addServerEvent(ContractSamples.map('ws/game/progress_talk'));
      await s.settle(tester);
      expect(s.meFetches, fetched, reason: 'the answer confirmed it');
      expect(_done(tester), 1, reason: 'not 2');
      expect(_phase(tester), ButtonPhase.on);
      await s.close(tester);
    });

    testWidgets('a count heard while the tap is out waits for its answer: '
        'the same count, nothing read; another, /me/ read', (tester) async {
      for (final same in [true, false]) {
        final s = await ShellSetup.pump(
          tester,
          recordedMe('me_discussion_choose_seer'),
          learned: _everything,
          before: _answerAck,
        );
        await s.settle(tester);
        s.answerPost('/ready/', 'game/ready_talk');
        s.answerMe(recordedMe('me_talk_ready'));
        final held = s.http.hold(
          method: 'POST',
          path: '/onuw/games/${s.gameId}/ready/',
        );
        final fetched = s.meFetches;
        await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
        await s.settle(tester);
        // Its own count (or someone else's) is heard before its answer.
        s.ws.addServerEvent(
          ContractSamples.map(
            same ? 'ws/game/progress_talk' : 'ws/game/progress_talk_open',
          ),
        );
        await s.settle(tester);
        expect(s.meFetches, fetched, reason: 'held for the answer');
        held.releaseAll();
        await s.settle(tester);
        expect(s.meFetches, same ? fetched : fetched + 1);
        expect(_done(tester), 1, reason: 'not 2');
        await s.close(tester);
      }
    });

    testWidgets('a restart mid-talk after Ready opens as ready and sends '
        'nothing', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_talk_ready'),
        before: _answerAck,
      );
      await s.settle(tester);
      expect(_phase(tester), ButtonPhase.on);
      expect(_done(tester), 1);
      expect(s.posts('/ready/'), 0);
      // Tapped again: taken back.
      s.answerPost('/ready/', 'game/ready_talk_off');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(_bodies(s, '/ready/').single, {
        'ready': false,
        'stage': recordedMe('me_talk_ready')['stage'],
        'asked': _asked,
      });
      await s.close(tester);
    });

    testWidgets('a 409 is not a failure: /me/ is fetched again, no Try again', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_discussion_choose_seer'),
        learned: _everything,
        before: _answerAck,
      );
      await s.settle(tester);
      s.answerPost('/ready/', 'game/ready_wrong_stage', status: 409);
      final fetched = s.meFetches;
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(s.meFetches, greaterThan(fetched));
      expect(said(BannerCopy.notSent), findsNothing);
      expect(find.text(BannerCopy.tryAgain), findsNothing);
      await s.close(tester);
    });

    testWidgets('Try again only when no answer came; it sends the '
        'original again and reads /me/', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_discussion_choose_seer'),
        learned: _everything,
        before: _answerAck,
      );
      await s.settle(tester);
      s.failPost('/ready/');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(find.text(BannerCopy.tryAgain), findsOneWidget);
      expect(_phase(tester), ButtonPhase.ready, reason: 'not ready there');

      await _tryAgainLands(tester, s, '/ready/', 'game/ready_talk');
      await s.close(tester);
    });

    testWidgets('a night that told something opens the talk with My night '
        'sealed, nothing sent; the first hold shows it and acknowledges; let '
        'go, it is gone; held again, the same night, no second ack (owner, 29 '
        'November 2026: "Hide it until I hold")', (tester) async {
      final me = recordedMe('me_discussion_choose_seer');
      final s = await ShellSetup.pump(
        tester,
        me,
        learned: const {Cue.hold, Cue.nightChoose},
        before: _answerAck,
      );
      await s.settle(tester);
      expect(find.byType(MyNightPanel), findsNothing);
      expect(find.byType(NightStoryView), findsNothing);
      expect(find.byType(DeckPile), findsWidgets);
      expect(find.byType(SealedNote), findsOneWidget);
      expect(s.posts('/night-results/seen/'), 0, reason: 'not seen yet');
      expect(find.text(CommonCopy.hold), findsNothing, reason: 'no words');

      s.answerPost('/ready/', 'game/ready_talk');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      await s.settle(tester);
      expect(_phase(tester), ButtonPhase.on, reason: 'ready, My night unheld');

      for (final time in ['first', 'again']) {
        final finger = await holdDown(tester, find.byType(SealedNote));
        expect(find.byType(NightStoryView), findsOneWidget, reason: time);
        expect(
          find.text("Cleo's card was the Werewolf.", findRichText: true),
          findsOneWidget,
        );
        expect(find.byType(DeckPile), findsNothing, reason: "the deck's place");
        expect(find.byType(SheetScaffold), findsNothing, reason: 'not a sheet');
        await finger.up();
        await tester.pump();
        expect(find.byType(NightStoryView), findsNothing, reason: 'let go');
        await s.settle(tester);
        expect(_bodies(s, '/night-results/seen/'), [
          {'seen': (me['night_results'] as List).length},
        ], reason: 'the first hold is the ack, once');
      }
      await s.close(tester);
    });

    testWidgets('My night shows in the same place wherever the note is held, '
        "from the board's top (the owner, 23 Nov 2026: \"it shows up in a "
        'different spot"; "the empty space up top")', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_talk_results_seen'),
        learned: _everything,
        before: _answerAck,
      );
      await s.settle(tester);
      final note = tester.getRect(find.byType(SealedNote));
      final board = tester.getRect(find.byType(SquareBoard));
      Rect? first;
      for (final at in [
        note.topLeft + const Offset(8, 8),
        note.center,
        note.bottomRight - const Offset(8, 8),
      ]) {
        final finger = await tester.startGesture(at);
        await tester.pump(HoldToReveal.holdDelay);
        await tester.pump(HoldToReveal.flip);
        final face = tester.getRect(find.byType(NightStoryView));
        expect(face.top - board.top, lessThan(Space.lg), reason: 'the top');
        expect(face, first ?? face, reason: 'where it was held: no matter');
        first ??= face;
        await finger.up();
        await tester.pump();
        expect(find.byType(NightStoryView), findsNothing, reason: 'let go');
      }
      await s.close(tester);
    });

    testWidgets('a restart after the ack opens sealed and sends nothing', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_talk_results_seen'),
        learned: _everything,
      );
      await s.settle(tester);
      expect(find.byType(NightStoryView), findsNothing);
      expect(find.byType(SealedNote), findsOneWidget);
      expect(s.posts('/night-results/seen/'), 0);
      await s.close(tester);
    });

    testWidgets('a night that told nothing ("You slept.") opens sealed; the '
        'first hold of My night acknowledges, once', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_discussion_choose_villager'),
        learned: _everything,
        before: _answerAck,
      );
      await s.settle(tester);
      expect(find.byType(NightStoryView), findsNothing);
      expect(find.byType(SealedNote), findsOneWidget);
      expect(s.posts('/night-results/seen/'), 0);
      var finger = await holdDown(tester, find.byType(SealedNote));
      expect(find.text(NightCopy.slept, findRichText: true), findsOneWidget);
      await finger.up();
      await s.settle(tester);
      expect(s.posts('/night-results/seen/'), 1);
      finger = await holdDown(tester, find.byType(SealedNote));
      await finger.up();
      await s.settle(tester);
      expect(s.posts('/night-results/seen/'), 1);
      await s.close(tester);
    });

    testWidgets('a held deck portrait opens its role', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_discussion_choose_seer'),
        learned: _everything,
        before: _answerAck,
      );
      await s.settle(tester);
      await tester.ensureVisible(find.byType(DeckPile).first);
      await tester.longPress(find.byType(DeckPile).first);
      await tester.pumpAndSettle();
      expect(find.byType(RoleSheetBody), findsOneWidget);
      await pressLikeAFinger(tester, find.text(RoleSheetCopy.close));
      await tester.pumpAndSettle();
      expect(find.byType(RoleSheetBody), findsNothing);
      await s.close(tester);
    });
  });

  group('09 Vote', () {
    testWidgets('as the vote opens: every other player, none picked; "Pick a '
        'name"; an hourglass on the row of each still to vote, how many voted on the '
        'plaque; the seconds by the deadline', (tester) async {
      final me = recordedMe('me_voting_unpicked');
      final s = await ShellSetup.pump(
        tester,
        me,
        clock: _before(me, 14),
        learned: _everything,
      );
      await s.settle(tester);
      expect(find.byType(VoteScreen), findsOneWidget);
      expect(find.text(VoteCopy.headline), findsOneWidget);
      final sky = tester.widget<ClockBanner>(find.byType(ClockBanner));
      expect(sky.countdown?.secondsNow, 14);
      final rows = tester.widgetList<VoteSlip>(find.byType(VoteSlip));
      // Every other player; this phone's own name is never listed.
      // No one is always the last row.
      expect(rows.map((r) => r.name), [
        'Ben',
        'Cleo',
        'Dev',
        'Esme',
        VoteCopy.noOne,
      ]);
      expect(rows.last.noOne, isTrue);
      expect(rows.any((r) => r.picked), isFalse, reason: 'nothing chosen');
      expect(_button(tester), VoteCopy.pickName);
      expect(_phase(tester), ButtonPhase.locked, reason: 'says what unlocks');
      expect(_toVote(tester), ['Ben', 'Cleo', 'Dev', 'Esme']);
      expect(find.text('0 of 5 voted'), findsOneWidget);

      s.ws.addServerEvent(
        withValues(ContractSamples.map('ws/game/progress_vote'), {
          'pending': [27, 29, 30, 31],
        }),
      );
      await s.settle(tester);
      expect(_toVote(tester), ['Cleo', 'Dev', 'Esme'], reason: 'Ben has');
      expect(find.text('1 of 5 voted'), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('who dies stands under the question and on No one for the '
        'whole of the first two votes, then no more', (tester) async {
      var learned = _everything.difference({Cue.voteLock, Cue.voteRule});
      for (final shown in [true, true, false]) {
        final s = await ShellSetup.pump(
          tester,
          recordedMe('me_voting_unpicked'),
          learned: learned,
        );
        await s.settle(tester);
        void expectLines() {
          for (final line in [VoteCopy.rule, VoteCopy.noOneRule]) {
            expect(
              find.textContaining(line.split('. ').last),
              shown ? findsOneWidget : findsNothing,
              reason: 'knows $learned',
            );
          }
        }

        expectLines();
        s.answerPost('/vote/', 'game/vote_repicked');
        await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
        await s.settle(tester);
        s.answerPost('/vote/', 'game/vote_locked');
        await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
        await s.settle(tester);
        _expectGivenTo(tester, sheet.cleo.name);
        expectLines();
        if (!shown) {
          final asked = [
            find.textContaining(VoteCopy.rule.split('. ').last),
            find.text(VoteCopy.noOneRule),
          ];
          for (final there in [true, false]) {
            await pressLikeAFinger(tester, find.text(VoteCopy.headline));
            await s.settle(tester);
            for (final line in asked) {
              expect(line, there ? findsOneWidget : findsNothing);
            }
          }
          expect(s.posts('/vote/'), 2, reason: 'asking gives no vote');
        }
        learned = {
          ...ProviderScope.containerOf(
            tester.element(find.byType(VoteScreen)),
          ).read(learnedCuesProvider),
        };
        await s.close(tester);
      }
      expect(learned, contains(Cue.voteRule));
    });

    testWidgets('a vote already given as the app opens is not a second one', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_voting_locked'),
        learned: _everything.difference({Cue.voteRule}),
      );
      await s.settle(tester);
      s.answerPost('/vote/', 'game/vote_locked');
      await pressLikeAFinger(tester, voteRow(sheet.ben.name));
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(
        ProviderScope.containerOf(
          tester.element(find.byType(VoteScreen)),
        ).read(learnedCuesProvider),
        isNot(contains(Cue.voteRule)),
      );
      await s.close(tester);
    });

    testWidgets(
      'pick, then vote: the pick shows on the tap, the vote once '
      'the server has it; the vote goes after the pick; the row is sealed, the others stay; the cue is learned',
      (tester) async {
        final me = recordedMe('me_voting_unpicked');
        final s = await ShellSetup.pump(
          tester,
          me,
          learned: _everything.difference({Cue.voteLock}),
        );
        await s.settle(tester);
        final replies = s.http.hold(
          method: 'POST',
          path: '/onuw/games/${s.gameId}/vote/',
        );
        // Ana settles on Cleo: the recorded pick that names her.
        s.answerPost('/vote/', 'game/vote_repicked');
        await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
        await tester.pump();
        expect(_row(tester, sheet.cleo.name).picked, isTrue);
        expect(_button(tester), 'Vote for Cleo');
        expect(_phase(tester), ButtonPhase.ready);

        s.answerPost('/vote/', 'game/vote_locked');
        await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 10));
        expect(_button(tester), 'Vote for Cleo');
        expect(_phase(tester), ButtonPhase.ready);
        expect(_row(tester, sheet.cleo.name).picked, isTrue);
        expect(_row(tester, sheet.cleo.name).sealed, isFalse);
        expect(s.posts('/vote/'), 1, reason: 'the vote waits for the pick');

        replies.release();
        await s.settle(tester);
        replies.releaseAll();
        await s.settle(tester);
        expect(_bodies(s, '/vote/'), [
          {
            'target_player_id': sheet.cleo.id,
            'lock': false,
            'stage': me['stage'],
            'asked': _asked,
          },
          {
            'target_player_id': sheet.cleo.id,
            'lock': true,
            'stage': me['stage'],
            'asked': _asked,
          },
        ]);
        _expectAtRest(tester);
        _expectGivenTo(tester, sheet.cleo.name);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(VoteScreen)),
        );
        expect(container.read(learnedCuesProvider), contains(Cue.voteLock));

        // A tap on another row after the vote only lifts it: nothing is sent
        // until "Change to".
        await pressLikeAFinger(tester, voteRow(sheet.ben.name));
        await s.settle(tester);
        expect(s.posts('/vote/'), 2);
        expect(_button(tester), 'Change to Ben');
        await s.close(tester);
      },
    );

    testWidgets('a server stamp half a second ahead: the clock is at 0 early, '
        'and a vote is still given', (tester) async {
      final me = recordedMe('me_voting_unpicked');
      final server = _before(me, 0).subtract(const Duration(milliseconds: 400));
      final ahead = serverNow(server.add(const Duration(milliseconds: 500)));
      final s = await ShellSetup.pump(
        tester,
        me,
        clock: server,
        learned: _everything,
        before: (s) => s.answerMe(me, now: ahead),
      );
      await s.settle(tester);
      final sky = tester.widget<ClockBanner>(find.byType(ClockBanner));
      expect(sky.countdown?.secondsNow, 0);

      // At 0 the phone reads `/me/` until the stage changes, so each answer
      // has the vote as the server holds it.
      s.http.answerEach(
        method: 'POST',
        path: '/onuw/games/${s.gameId}/vote/',
        answer: (request) {
          final lock = (request.data as Map)['lock'] as bool;
          s
            ..answerPost(
              '/vote/',
              lock ? 'game/vote_locked' : 'game/vote_repicked',
            )
            ..answerMe(
              recordedMe(lock ? 'me_voting_locked' : 'me_voting_picked'),
              now: ahead,
            );
        },
      );
      await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
      await s.settle(tester);
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(_bodies(s, '/vote/').last, {
        'target_player_id': sheet.cleo.id,
        'lock': true,
        'stage': me['stage'],
        'asked': _asked,
      });
      _expectGivenTo(tester, sheet.cleo.name);
      await s.close(tester);
    });

    testWidgets('a given vote changes: another row lifts, "Change to {name}" '
        'moves the seal; to no one and back', (tester) async {
      final me = recordedMe('me_voting_locked');
      final s = await ShellSetup.pump(tester, me, learned: _everything);
      await s.settle(tester);
      _expectGivenTo(tester, sheet.cleo.name);
      _expectAtRest(tester);

      // Tapping the given row changes nothing.
      await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
      await s.settle(tester);
      _expectAtRest(tester);

      await pressLikeAFinger(tester, voteRow(sheet.ben.name));
      await s.settle(tester);
      expect(_row(tester, sheet.ben.name).picked, isTrue);
      expect(_row(tester, sheet.cleo.name).sealed, isTrue, reason: 'still');
      expect(_button(tester), 'Change to Ben');
      expect(_phase(tester), ButtonPhase.ready);
      // Back on the given row: the change is let go, nothing sent.
      await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
      await s.settle(tester);
      _expectAtRest(tester);
      expect(s.posts('/vote/'), 0);

      await tester.ensureVisible(find.text(VoteCopy.noOne));
      await tester.pumpAndSettle();
      await pressLikeAFinger(tester, find.text(VoteCopy.noOne));
      await s.settle(tester);
      expect(_button(tester), 'Change to no one');
      s.answerPost('/vote/', 'game/vote_no_one');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      _expectGivenTo(tester, VoteCopy.noOne);
      _expectAtRest(tester);

      await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
      await s.settle(tester);
      expect(_button(tester), 'Change to Cleo');
      s.answerPost('/vote/', 'game/vote_moved');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      _expectGivenTo(tester, sheet.cleo.name);
      expect(_bodies(s, '/vote/'), [
        {
          'target_player_id': null,
          'lock': true,
          'stage': me['stage'],
          'asked': _asked,
        },
        {
          'target_player_id': sheet.cleo.id,
          'lock': true,
          'stage': me['stage'],
          'asked': _asked,
        },
      ]);
      await s.close(tester);
    });

    testWidgets('no one is picked and given as any row is', (tester) async {
      final me = recordedMe('me_voting_unpicked');
      final s = await ShellSetup.pump(tester, me, learned: _everything);
      await s.settle(tester);
      s.answerPost('/vote/', 'game/vote_picked_no_one');
      await tester.ensureVisible(find.text(VoteCopy.noOne));
      await tester.pumpAndSettle();
      await pressLikeAFinger(tester, find.text(VoteCopy.noOne));
      await s.settle(tester);
      expect(_row(tester, VoteCopy.noOne).picked, isTrue);
      expect(_button(tester), 'Vote for no one');
      s.answerPost('/vote/', 'game/vote_no_one');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      _expectGivenTo(tester, VoteCopy.noOne);
      expect(_bodies(s, '/vote/'), [
        {
          'target_player_id': null,
          'lock': false,
          'stage': me['stage'],
          'asked': _asked,
        },
        {
          'target_player_id': null,
          'lock': true,
          'stage': me['stage'],
          'asked': _asked,
        },
      ]);
      await s.close(tester);
    });

    testWidgets('a tap on another row moves the pick', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_voting_unpicked'),
        learned: _everything,
      );
      await s.settle(tester);
      // The recorded pick, then the recorded re-pick: whom each names.
      seat(String sample) => sheet.fiveSeats.firstWhere(
        (p) =>
            p.id ==
            ContractSamples.map('http/game/$sample')['target_player_id'],
      );
      final first = seat('vote_picked');
      final other = seat('vote_repicked');
      s.answerPost('/vote/', 'game/vote_picked');
      await pressLikeAFinger(tester, voteRow(first.name));
      await s.settle(tester);
      s.answerPost('/vote/', 'game/vote_repicked');
      await pressLikeAFinger(tester, voteRow(other.name));
      await s.settle(tester);
      expect(_row(tester, other.name).picked, isTrue);
      expect(_row(tester, first.name).picked, isFalse);
      expect(_button(tester), 'Vote for ${other.name}');
      await s.close(tester);
    });

    testWidgets('a restart reads its own vote from /me/: picked, given, or '
        'no one', (tester) async {
      var s = await ShellSetup.pump(tester, recordedMe('me_voting_picked'));
      await s.settle(tester);
      expect(_row(tester, sheet.cleo.name).picked, isTrue);
      expect(_button(tester), 'Vote for Cleo');
      await s.close(tester);

      s = await ShellSetup.pump(tester, recordedMe('me_voting_locked'));
      await s.settle(tester);
      _expectAtRest(tester);
      _expectGivenTo(tester, sheet.cleo.name);
      expect(s.posts('/vote/'), 0);
      await s.close(tester);

      s = await ShellSetup.pump(tester, recordedMe('me_voting_no_one'));
      await s.settle(tester);
      _expectGivenTo(tester, VoteCopy.noOne);
      _expectAtRest(tester);
      await s.close(tester);

      s = await ShellSetup.pump(tester, recordedMe('me_voting_no_one_picked'));
      await s.settle(tester);
      expect(_row(tester, VoteCopy.noOne).picked, isTrue);
      expect(_button(tester), 'Vote for no one');
      await s.close(tester);
    });

    testWidgets('a 409 (the vote was revealed) fetches /me/ again, no Try '
        'again', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_voting_unpicked'),
        learned: _everything,
      );
      await s.settle(tester);
      s.answerPost('/vote/', 'game/vote_after_reveal', status: 409);
      final fetched = s.meFetches;
      await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
      await s.settle(tester);
      expect(s.meFetches, greaterThan(fetched));
      expect(find.text(BannerCopy.tryAgain), findsNothing);
      await s.close(tester);
    });

    testWidgets('a lock that got no answer: "Try again" on the button, which '
        'sends the same lock once more', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_voting_picked'),
        learned: _everything,
      );
      await s.settle(tester);
      s.failPost('/vote/');
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(find.text(BannerCopy.tryAgain), findsOneWidget);
      expect(_phase(tester), ButtonPhase.ready, reason: 'not given');
      expect(_row(tester, sheet.cleo.name).sealed, isFalse);

      await _tryAgainLands(tester, s, '/vote/', 'game/vote_locked');
      await s.close(tester);
    });

    testWidgets('a refused pick (400) is dropped; nothing to try again', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_voting_unpicked'),
        learned: _everything,
      );
      await s.settle(tester);
      s.answerPost('/vote/', 'game/vote_invalid_target', status: 400);
      await pressLikeAFinger(tester, voteRow(sheet.cleo.name));
      await s.settle(tester);
      expect(_button(tester), VoteCopy.pickName);
      expect(find.text(BannerCopy.tryAgain), findsNothing);
      await s.close(tester);
    });
  });

  group('the talk on a small phone', () {
    // The playtest: the deck's last chips ran under the fade (the
    // Troublemaker read as not in play), and the held card's words fell
    // below the fold. Every chip and every word above the count, nothing
    // faded over them: game 7's deck at the gallery's phones, text x1 and
    // x1.3; a nine-role deck (ten at the table) at text x1. (Nine roles at
    // 320 x1.3, or a phone as short as 640, still scroll the deck.)
    Map<String, dynamic> five() => recordedMe('me_discussion_choose_seer');
    Map<String, dynamic> ten() => sheet.tableOf(
      recordedMe('me_discussion_choose_drunk'),
      add: 1,
      rename: sheet.longNames,
    );
    for (final (width, scale, label, me) in [
      for (final width in [320.0, 360.0, 390.0]) ...[
        (width, 1.0, 'five', five),
        (width, 1.3, 'five', five),
        (width, 1.0, 'ten, nine roles', ten),
      ],
    ]) {
      const height = 844.0;
      {
        final size = '${width.toInt()} x ${height.toInt()}, text x$scale';
        // Ten long names on the narrowest phone are more than the board
        // holds: it scrolls there, and its end comes into view whole. Held,
        // My night takes the deck's place, nothing faded; where it is more
        // than that room, the night scrolls too, nothing cut.
        final scrolls = width < 360 && label != 'five';
        Future<ShellSetup> pump(WidgetTester tester) async {
          tester.view.physicalSize = Size(width, height);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final s = await ShellSetup.pump(
            tester,
            me(),
            textScale: scale,
            learned: _everything,
            before: _answerAck,
          );
          await s.settle(tester);
          return s;
        }

        // A fade over the body's foot (the sun's own fade into the ground,
        // in the band, is the picture's).
        bool faded() {
          final fades = find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).gradient is LinearGradient &&
                (w.decoration as BoxDecoration).gradient!.colors.first.a == 0,
          );
          final inBand = find
              .descendant(of: find.byType(ClockBanner), matching: fades)
              .evaluate()
              .toSet();
          return fades.evaluate().any((e) => !inBand.contains(e));
        }

        testWidgets('$label, $size: held, the card\'s words are all above '
            'the note, on the board (scrolling where the board does)', (
          tester,
        ) async {
          final s = await pump(tester);
          final finger = await holdDown(tester, find.byType(SealedNote));
          final count = tester.getRect(find.byType(SealedNote)).top;
          final words = find.descendant(
            of: find.byType(NightStoryView),
            matching: find.byType(RichText),
          );
          expect(words, findsWidgets);
          // The night scrolls only where it is more than its room: then
          // nothing in it is cut; else every word is above the note.
          final nightScrolls = find
              .descendant(
                of: find.byType(NightStoryView),
                matching: find.byType(FadingScroll),
              )
              .evaluate()
              .isNotEmpty;
          if (nightScrolls) {
            expect(truncatedText(tester), isEmpty);
          } else {
            for (final element in words.evaluate()) {
              final rect = tester.getRect(
                find.byElementPredicate((e) => e == element),
              );
              expect(rect.bottom, lessThanOrEqualTo(count));
            }
            expect(faded(), isFalse, reason: 'held, the whole night shows');
          }
          await finger.up();
          await s.close(tester);
        });

        testWidgets('$label, $size: put away, every pile of the deck is '
            'whole above the tags and every tag whole between the deck '
            'and the note, none faded', (tester) async {
          final s = await pump(tester);
          final note = tester.getRect(find.byType(SealedNote));
          final button = tester.getRect(find.byType(PrimaryButton).last);
          final parsed = GameMe.fromJson(me());
          expect(find.byType(DeckPile), findsNWidgets(parsed.deck.length));
          expect(find.byType(NameTag), findsNWidgets(parsed.seats.length));
          var tagsTop = double.infinity;
          for (final element in find.byType(NameTag).evaluate()) {
            final rect = tester.getRect(
              find.byElementPredicate((e) => e == element),
            );
            expect(rect.bottom, lessThanOrEqualTo(note.top));
            tagsTop = math.min(tagsTop, rect.top);
          }
          expect(note.bottom, lessThanOrEqualTo(button.top));
          if (scrolls) {
            await tester.drag(find.byType(SquareBoard), const Offset(0, -3000));
            await tester.pumpAndSettle();
            final last = tester.getRect(find.byType(DeckPile).last);
            expect(last.bottom, lessThanOrEqualTo(tagsTop));
          } else {
            for (final element in find.byType(DeckPile).evaluate()) {
              final rect = tester.getRect(
                find.byElementPredicate((e) => e == element),
              );
              expect(rect.bottom, lessThanOrEqualTo(tagsTop));
            }
            expect(faded(), isFalse);
          }
          expect(truncatedText(tester), isEmpty);
          await s.close(tester);
        });
      }
    }
  });

  group('names are never cut', () {
    for (final (width, height) in [
      (320.0, 568.0),
      (360.0, 640.0),
      (390.0, 844.0),
    ]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final (label, me) in [
          (
            'talk at ten',
            () => sheet.tableOf(
              recordedMe('me_discussion_choose_drunk'),
              add: 1,
              rename: sheet.longNames,
            ),
          ),
          (
            'vote at ten',
            () => sheet.tableOf(
              recordedMe('me_voting_unpicked'),
              add: 5,
              rename: const {
                'Ana': 'Christopher',
                'Ben': 'Maximiliano',
                'Seat 33': 'Rosalind Fairweather',
                'Seat 34': 'Bartholomew',
              },
            ),
          ),
          (
            'vote at three',
            () => sheet.tableOf(
              recordedMe('me_voting_unpicked'),
              leave: {sheet.dev.name, sheet.esme.name},
            ),
          ),
        ]) {
          testWidgets('$label, ${width.toInt()} x ${height.toInt()}, text '
              'x$scale', (tester) async {
            tester.view.physicalSize = Size(width, height);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            final s = await ShellSetup.pump(
              tester,
              me(),
              textScale: scale,
              learned: _everything,
              before: _answerAck,
            );
            await s.settle(tester);
            expect(tester.takeException(), isNull);
            expect(truncatedText(tester), isEmpty);
            await s.close(tester);
          });
        }
      }
    }
  });
}
