import 'dart:math' as math;

import '../../../helpers/finger.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/night_rail.dart';
import 'package:midnight_village/design_system/primitives/notice.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';
import 'package:midnight_village/features/game/presentation/shell/end_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/sample_sets.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/shell_setup.dart';
import '../../../helpers/truncated_text.dart';
import '../../../helpers/said.dart';

/// The label on the screen's one primary button.
String _button(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byType(PrimaryButton).last).label;

ButtonPhase _phase(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byType(PrimaryButton).last).phase;

/// This phone alone is ready at a table of five.
const _oneReady = '1 of 5 ready';

/// Who 04 says is still to go: the names on its tags.
List<String> _waitsOn(WidgetTester tester) => [
  for (final tag in tester.widgetList<NameTag>(find.byType(NameTag)))
    if (tag.state == TagState.pending) tag.name,
];

/// The first hold of My night acknowledges the night: that POST is
/// answered.
void _ack(ShellSetup s) => s.answerNightResultsSeen();

/// [player]'s card on the night board.
Finder _seat(String name) => find.text(name).last;

void main() {
  group('the shell shows exactly the screen the table screen names', () {
    final cases = <String, Type>{
      'me_look_stage': YourCardScreen,
      'me_look_ready': YourCardScreen,
      'me_choose_prompt_seer': NightBoard,
      'me_choose_prompt_doppelganger_look': NightBoard,
      'me_choose_chosen': NightBoard,
      'me_discussion_choose_seer': TalkScreen,
      'me_talk_ready': TalkScreen,
      'me_voting_unpicked': VoteScreen,
      'me_voting_locked': VoteScreen,
      'me_results': EndScreen,
    };
    for (final MapEntry(key: sample, value: type) in cases.entries) {
      testWidgets('$sample: ${meScreens[sample]!.number}', (tester) async {
        final s = await ShellSetup.pump(
          tester,
          recordedMe(sample),
          before: _ack,
        );
        await s.settle(tester);
        expect(find.byType(type), findsOneWidget);
        await s.close(tester);
      });
    }

    // Every recorded /me/: the screen stated for it, the real one (every
    // screen is built; there is no placeholder).
    const built = <AppScreen, Type>{
      AppScreen.yourCard: YourCardScreen,
      AppScreen.nightBoard: NightScreen,
      AppScreen.talk: TalkScreen,
      AppScreen.vote: VoteScreen,
      AppScreen.end: EndScreen,
    };
    for (final MapEntry(key: sample, value: screen) in meScreens.entries) {
      testWidgets('$sample: the real ${screen.number}', (tester) async {
        final s = await ShellSetup.pump(
          tester,
          recordedMe(sample),
          before: _ack,
        );
        await s.settle(tester);
        expect(find.byType(built[screen]!), findsOneWidget);
        await s.close(tester);
      });
    }

    testWidgets('a /me/ without its stage is a failed fetch: fetched again '
        'until a good answer, then its screen', (tester) async {
      final me = recordedMe('me_discussion_choose_seer');
      final path = '/onuw/games/${me['game_id']}/me/';
      final s = await ShellSetup.pump(
        tester,
        me,
        before: (s) {
          _ack(s);
          s.http.answer(
            'GET',
            path,
            Map.of(me)..remove('stage'),
            offContract: true,
          );
        },
      );
      await s.settle(tester);
      expect(find.byType(TalkScreen), findsNothing);
      final fetched = s.meFetches;
      await tester.pump(const Duration(minutes: 1));
      expect(
        s.meFetches,
        greaterThan(fetched),
        reason: 'healed: fetched again',
      );

      s.http.answer('GET', path, me);
      await tester.pump(const Duration(minutes: 1));
      await s.settle(tester);
      expect(find.byType(TalkScreen), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('the game is gone (404, its table closed): 01, which says so', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_discussion_choose_seer'),
        before: _ack,
      );
      await s.settle(tester);
      expect(find.byType(TalkScreen), findsOneWidget);
      s.refuseMe();
      s.answerTable(ContractSamples.map('http/lobby/my_table_none'));
      s.answerHome();
      s.resume();
      await s.settle(tester);
      expect(find.byType(JoinScreen), findsOneWidget);
      expect(find.text(BannerCopy.tableClosed), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('the table ahead of /me/ (the vote named, the talk\'s /me/ '
        'held): the vote waits on its ground, never with the talk\'s values', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_talk_ready'),
        before: _ack,
      );
      await s.settle(tester);
      expect(find.byType(TalkScreen), findsOneWidget);
      final vote = recordedMe('me_voting_unpicked');
      final held = s.http.hold(
        method: 'GET',
        path: '/onuw/games/${s.gameId}/me/',
      );
      s.answerMe(vote);
      s.resume();
      await s.settle(tester);
      await tester.pump(Motion.voteOpens);
      expect(s.screenOn(tester), AppScreen.vote);
      expect(find.byType(TalkScreen), findsNothing);
      expect(find.byType(VoteScreen), findsNothing);
      expect(find.byType(PrimaryButton), findsNothing, reason: 'nothing on it');
      held.releaseAll();
      await s.settle(tester);
      expect(find.byType(VoteScreen), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('at no table: 01 Join', (tester) async {
      // Answered from the start: the shell's first read of where the phone
      // sits leaves in the first frame.
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_look_stage'),
        before: (s) {
          s.answerTable(ContractSamples.map('http/lobby/my_table_none'));
          s.http
            ..answer('GET', '/stats/online/', serverOnlineStats())
            ..answer(
              'GET',
              '/onuw/me/recent-games/',
              ContractSamples.map('http/game/recent_games_none'),
            );
        },
      );
      s.resume();
      await s.settle(tester);
      expect(find.byType(JoinScreen), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('the night window opens: 04 gives way to the board, one fetch '
        'after the event, no navigation of its own', (tester) async {
      final s = await ShellSetup.pump(tester, recordedMe('me_look_ready'));
      await s.settle(tester);
      expect(find.byType(YourCardScreen), findsOneWidget);
      s.answerMe(recordedMe('me_choose_prompt_seer'));
      s.ws.addServerEvent(ContractSamples.map('ws/game/night_window_2'));
      await s.settle(tester);
      expect(find.byType(NightBoard), findsOneWidget);
      expect(find.byType(YourCardScreen), findsNothing);
      await s.close(tester);
    });

    testWidgets('a team meets as the night opens: its cards once the board '
        'is there, then the sign; a phone that comes back finds it turned', (
      tester,
    ) async {
      final pack = recordedMe('me_choose_prompt_werewolf_pack');
      final look = {
        ...recordedMe('me_look_ready'),
        for (final key in ['game_id', 'player_id', 'players', 'your_role'])
          key: pack[key],
      };
      var s = await ShellSetup.pump(tester, look);
      await s.settle(tester);
      expect(find.byType(YourCardScreen), findsOneWidget);
      s.answerMe(pack);
      s.resume();
      for (
        var i = 0;
        i < 20 && find.byType(NightBoard).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(find.byType(NightBoard), findsOneWidget);
      await tester.pump(Motion.settle);
      expect(find.byType(HeldFace), findsNothing, reason: 'still arriving');
      await tester.pump(Motion.carry);
      await tester.pump(Motion.reveal);
      expect(find.byType(HeldFace), findsOneWidget);
      expect(find.byType(RailFace), findsNothing);
      await tester.pump(NightBoard.meeting);
      await tester.pump();
      await tester.pump(Motion.reveal);
      expect(find.byType(HeldFace), findsNothing);
      expect(find.byType(RailFace), findsOneWidget);
      await s.close(tester);

      s = await ShellSetup.pump(tester, pack);
      for (
        var i = 0;
        i < 20 && find.byType(NightBoard).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(find.byType(RailFace), findsOneWidget, reason: 'no replay');
      expect(find.byType(HeldFace), findsNothing, reason: 'no replay');
      await s.close(tester);
    });

    testWidgets('with reduce motion the change of screen is instant', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_look_ready'),
        disableAnimations: true,
      );
      await s.settle(tester);
      s.answerMe(recordedMe('me_choose_prompt_seer'));
      s.resume();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(find.byType(YourCardScreen), findsNothing);
      expect(find.byType(NightBoard), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('keeps the screen awake while shown', (tester) async {
      final s = await ShellSetup.pump(tester, recordedMe('me_look_stage'));
      expect(s.wakelock.isEnabled, isTrue);
      await s.close(tester);
      expect(s.wakelock.isEnabled, isFalse);
    });

    testWidgets('the lantern out while the socket is down and the fetches fail '
        'too; a refused socket alone changes nothing', (tester) async {
      final me = recordedMe('me_choose_prompt_seer');
      final s = await ShellSetup.pump(tester, me);
      await s.settle(tester);
      s.socket(connected: false);
      await s.settle(tester);
      expect(said(BannerCopy.offline), findsNothing, reason: 'fetches work');

      s.failMe();
      s.resume();
      await s.settle(tester);
      expect(said(BannerCopy.offline), findsOneWidget);

      // Back: the next retry lands.
      s.answerMe(me);
      await s.settle(tester);
      expect(said(BannerCopy.offline), findsNothing);
      await s.close(tester);
    });
  });

  group('04 Your card', () {
    testWidgets('"Ready" is locked until the card has been turned, and open '
        'the moment it is; the hold shows the role text; a tag '
        'for every player, all still to go, under the count', (tester) async {
      final s = await ShellSetup.pump(tester, recordedMe('me_look_stage'));
      await s.settle(tester);
      expect(find.text(CardCopy.headline), findsOneWidget);
      expect(_button(tester), CardCopy.readyLocked);
      expect(_phase(tester), ButtonPhase.locked);
      expect(_waitsOn(tester), ['Ana', 'Ben', 'Cleo', 'Dev', 'Esme']);
      expect(find.text('0 of 5 ready'), findsOneWidget);
      // First game: the plain hold ring.
      expect(find.text(CommonCopy.hold), findsOneWidget);

      // A locked tap sends nothing.
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      expect(s.posts('/ready/'), 0);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(FaceDownCard).first),
      );
      await tester.pump(HoldToReveal.holdDelay);
      await tester.pump();
      expect(_phase(tester), ButtonPhase.ready, reason: 'seen: open at once');
      await tester.pump(HoldToReveal.flip);
      expect(find.text('Seer'), findsWidgets, reason: 'the held face');
      await gesture.up();
      await tester.pump();
      expect(_phase(tester), ButtonPhase.ready);
      await s.close(tester);
    });

    testWidgets('Ready shows "Ready ✓" on the tap and sends the stage', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_look_stage'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      expect(find.text(CommonCopy.hold), findsNothing, reason: 'learned');
      final replies = s.http.hold(
        method: 'POST',
        path: '/onuw/games/${s.gameId}/ready/',
      );
      s.answerPost('/ready/', 'game/ready_look');
      final gesture = await holdDown(tester, find.byType(FaceDownCard));
      await gesture.up();
      await tester.pump();
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      // Before any answer: a check and the count, one line.
      expect(_button(tester), _oneReady);
      expect(_phase(tester), ButtonPhase.done);
      expect(s.lastBody('/ready/'), {
        'stage': recordedMe('me_look_stage')['stage'],
        'ready': true,
        'asked': isA<int>(),
      });
      replies.releaseAll();
      await s.settle(tester);
      expect(_button(tester), _oneReady);
      // This phone's own Ready takes its tag away at once, the others' stay;
      // then the server's pending, read with this
      // phone's flag from one /me/ (the event, arriving before that is
      // confirmed, fetches it): still one, never two.
      expect(_waitsOn(tester), ['Ben', 'Cleo', 'Dev', 'Esme']);
      expect(find.text(_oneReady), findsOneWidget);
      s.answerMe(recordedMe('me_look_ready'));
      s.ws.addServerEvent(ContractSamples.map('ws/game/progress_look'));
      await s.settle(tester);
      expect(_waitsOn(tester), ['Ben', 'Cleo', 'Dev', 'Esme']);
      expect(find.text(_oneReady), findsOneWidget);
      expect(_button(tester), _oneReady);
      await s.close(tester);
    });

    testWidgets('a restart after Ready opens as ready', (tester) async {
      final s = await ShellSetup.pump(tester, recordedMe('me_look_ready'));
      await s.settle(tester);
      expect(_button(tester), _oneReady);
      expect(_phase(tester), ButtonPhase.done);
      expect(s.posts('/ready/'), 0);
      await s.close(tester);
    });

    testWidgets('a restart after seeing the card but before Ready: Ready is '
        'open without another hold (this device kept the stage)', (
      tester,
    ) async {
      final look = recordedMe('me_look_stage');
      var s = await ShellSetup.pump(tester, look);
      await s.settle(tester);
      final gesture = await holdDown(tester, find.byType(FaceDownCard));
      await gesture.up();
      await s.settle(tester);
      expect(_phase(tester), ButtonPhase.ready);
      await s.close(tester);

      s = await ShellSetup.pump(tester, look, sameDevice: true);
      await s.settle(tester);
      expect(_phase(tester), ButtonPhase.ready);
      await s.close(tester);

      // Another device (or another stage) still holds first.
      s = await ShellSetup.pump(tester, look);
      await s.settle(tester);
      expect(_phase(tester), ButtonPhase.locked);
      await s.close(tester);
    });

    testWidgets("another player's phone (a /debug perspective switch) does "
        "not carry this player's reveal", (tester) async {
      final look = recordedMe('me_look_stage');
      final s = await ShellSetup.pump(tester, look);
      await s.settle(tester);
      final gesture = await holdDown(tester, find.byType(FaceDownCard));
      await gesture.up();
      await s.settle(tester);
      expect(_phase(tester), ButtonPhase.ready);

      // The same look stage, as the next seat's phone has it.
      final next = recordedMe('me_look_stage');
      next['player_id'] = ((next['players'] as List)[1] as Map)['player_id'];
      s.answerMe(next);
      s.resume();
      await s.settle(tester);
      expect(_phase(tester), ButtonPhase.locked);
      await s.close(tester);
    });

    testWidgets('while held, the card turns over where it lies, as low as '
        'it needs to be read, and nothing moves', (tester) async {
      final s = await ShellSetup.pump(tester, recordedMe('me_look_stage'));
      await s.settle(tester);
      final frame = tester.getRect(find.byType(FaceDownCard));
      final button = tester.getRect(find.byType(PrimaryButton).last);
      final gesture = await holdDown(tester, find.byType(FaceDownCard));
      await tester.pump(HoldToReveal.flip);
      final face = tester.getRect(find.byType(HeldFace));
      expect(face.topLeft, frame.topLeft);
      expect(face.width, frame.width);
      expect(face.bottom, greaterThanOrEqualTo(frame.bottom));
      final readable = HeldFace.readable(tester.element(find.byType(HeldFace)));
      expect(face.height, greaterThanOrEqualTo(readable));
      expect(
        face.bottom,
        lessThanOrEqualTo(math.max(button.top, face.top + readable)),
        reason: 'over the button only as far as it takes to be read',
      );
      final phone = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(face.bottom, lessThanOrEqualTo(phone.height));
      expect(tester.getRect(find.byType(PrimaryButton).last), button);
      await gesture.up();
      // The turn back: its first frame, then the flip.
      await tester.pump();
      await tester.pump(HoldToReveal.flip);
      await tester.pump(HoldToReveal.flip);
      expect(find.byType(HeldFace), findsNothing);
      await s.close(tester);
    });

    testWidgets('a Ready that got no answer: "Not sent." and Try again, '
        'which sends the same again at once and reads /me/ beside it', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_look_stage'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.failPost('/ready/');
      final gesture = await holdDown(tester, find.byType(FaceDownCard));
      await gesture.up();
      await tester.pump();
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(said(BannerCopy.notSent), findsOneWidget);
      expect(_phase(tester), ButtonPhase.done, reason: 'still shown');

      final body = s.lastBody('/ready/');
      final replies = s.http.hold(
        method: 'POST',
        path: '/onuw/games/${s.gameId}/ready/',
      );
      await tester.pump(testHealTiming.maxRetry);
      s.answerPost('/ready/', 'game/ready_look');
      final (sent, fetched) = (s.posts('/ready/'), s.meFetches);
      await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
      await tester.pump();
      expect(s.posts('/ready/'), sent + 1);
      expect(s.lastBody('/ready/'), body);
      expect(said(BannerCopy.notSent), findsNothing);
      replies.releaseAll();
      await s.settle(tester);
      expect(s.meFetches, greaterThan(fetched));
      expect(s.posts('/ready/'), sent + 1);
      expect(said(BannerCopy.notSent), findsNothing);
      await s.close(tester);
    });
  });

  group('the night board', () {
    testWidgets('05 only while /me/ loads: the clock banner, no number', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_seer'),
        holdMe: true,
      );
      await s.settle(tester);
      expect(find.byType(NightWaitScreen), findsOneWidget);
      expect(find.text(CommonCopy.nightTitle), findsOneWidget);
      expect(
        tester.widget<ClockBanner>(find.byType(ClockBanner)).countdown,
        isNull,
      );
      s.meReplies!.releaseAll();
      await s.settle(tester);
      expect(find.byType(NightWaitScreen), findsNothing);
      expect(find.byType(NightBoard), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('fed from /me/: the seats, the prompt, and the seconds left '
        'by the server deadline', (tester) async {
      final me = recordedMe('me_choose_prompt_seer');
      final deadline = DateTime.parse(me['deadline'] as String);
      final s = await ShellSetup.pump(
        tester,
        me,
        clock: deadline.subtract(const Duration(seconds: 14)),
      );
      await s.settle(tester);
      final board = tester.widget<NightBoard>(find.byType(NightBoard));
      expect(board.selfId, me['player_id']);
      expect(board.seats, hasLength((me['players'] as List).length));
      expect(board.prompt.stage, me['stage']);
      expect(board.countdown?.secondsNow, 14);
      // The bar: the share of the window left, from the server's own
      // `stage_started_at` and deadline, as every clock banner's.
      final parsed = GameMe.fromJson(me);
      final length = parsed.deadline!
          .difference(parsed.stageStartedAt!)
          .inMilliseconds;
      expect(board.countdown?.shareNow, closeTo(14000 / length, 1e-9));
      expect(
        tester.widget<ClockBanner>(find.byType(ClockBanner)).countdown,
        board.countdown,
      );
      await s.close(tester);
    });

    for (final (left, shown) in [(9, '9 s'), (59, '59 s'), (600, '10:00')]) {
      testWidgets('the clock reads $shown with ${left}s left, whole, on a '
          '320 phone at text x1.3', (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final recorded = recordedMe('me_choose_prompt_seer');
        final deadline = DateTime.parse(recorded['deadline'] as String);
        final at = deadline.subtract(Duration(seconds: left));
        // A stage as long as the time left, seen as it opens.
        final me = {...recorded, 'stage_started_at': at.toIso8601String()};
        final s = await ShellSetup.pump(tester, me, clock: at, textScale: 1.3);
        await s.settle(tester);
        expect(find.text(shown), findsOneWidget);
        expect(truncatedText(tester), isEmpty);
        expect(tester.takeException(), isNull);
        await s.close(tester);
      });
    }

    testWidgets('Choose: "Chosen" at once, one choose with the stage, and '
        'its answer is the whole of it', (tester) async {
      final me = recordedMe('me_choose_prompt_seer');
      final s = await ShellSetup.pump(tester, me, learned: Cue.values.toSet());
      await s.settle(tester);
      s.answerPost('/action/', 'game/choose_submitted_seer');
      await pressLikeAFinger(tester, _seat('Cleo'));
      await tester.pump();
      expect(_button(tester), 'See Cleo');
      final fetched = s.meFetches;
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      expect(_button(tester), NightCopy.chosen);
      await s.settle(tester);
      expect(s.posts('/action/'), 1);
      final body = s.lastBody('/action/') as Map;
      expect(body['stage'], me['stage']);
      expect(body['action_type'], 'choose');
      expect(body['chosen'], 0);
      // The answer carries her look: no /me/ after it.
      expect(s.meFetches, fetched, reason: 'one request per choose');
      expect(_button(tester), NightCopy.chosen);
      expect(find.text(BannerCopy.tryAgain), findsNothing);
      await s.close(tester);
    });

    testWidgets('a 409 is not a failure: /me/ is fetched again, no Try again', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_seer'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.answerPost('/action/', 'game/choose_wrong_stage', status: 409);
      await pressLikeAFinger(tester, _seat('Cleo'));
      await tester.pump();
      final fetched = s.meFetches;
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(s.meFetches, greaterThan(fetched));
      expect(find.text(BannerCopy.tryAgain), findsNothing);
      expect(said(BannerCopy.notSent), findsNothing);
      await s.close(tester);
    });

    testWidgets('Try again only when no answer came; it sends the original '
        'choose once more', (tester) async {
      final me = recordedMe('me_choose_prompt_seer');
      final s = await ShellSetup.pump(tester, me, learned: Cue.values.toSet());
      await s.settle(tester);
      s.failPost('/action/');
      await pressLikeAFinger(tester, _seat('Cleo'));
      await tester.pump();
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(said(BannerCopy.notSent), findsOneWidget);
      expect(_button(tester), NightCopy.chosen);
      final first = s.lastBody('/action/');

      final replies = s.http.hold(
        method: 'POST',
        path: '/onuw/games/${s.gameId}/action/',
      );
      await tester.pump(testHealTiming.maxRetry);
      s.answerPost('/action/', 'game/choose_submitted_seer');
      final sent = s.posts('/action/');
      await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
      await tester.pump();
      expect(s.posts('/action/'), sent + 1);
      replies.releaseAll();
      await s.settle(tester);
      expect(s.posts('/action/'), sent + 1);
      expect(s.lastBody('/action/'), first);
      expect(said(BannerCopy.notSent), findsNothing);
      await s.close(tester);
    });

    testWidgets('a choose that landed by itself after "Not sent.": the notice '
        'goes, nobody tapping, and the result opens', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_seer'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.failPost('/action/');
      await pressLikeAFinger(tester, _seat('Cleo'));
      await tester.pump();
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(said(BannerCopy.notSent), findsOneWidget);

      s.answerPost('/action/', 'game/choose_submitted_seer');
      await tester.pump(testHealTiming.maxRetry * 2);
      await s.settle(tester);

      expect(said(BannerCopy.notSent), findsNothing);
      expect(find.text(BannerCopy.tryAgain), findsNothing);
      expect(_button(tester), NightCopy.chosen);
      expect(find.byType(HeldFace), findsOneWidget);
      await s.close(tester);
    });

    /// The board says what [LiveGame.tapOf] says of the choose.
    void agrees(WidgetTester tester, ShellSetup s, TapState at) {
      final game = ProviderScope.containerOf(
        tester.element(find.byType(NightScreen)),
      ).read(liveGameProvider(s.gameId)).requireValue;
      expect(game.tapOf(OutboxLane.choose), at);
      expect(
        _button(tester),
        at == TapState.none ? 'See Cleo' : NightCopy.chosen,
      );
      expect(
        said(BannerCopy.notSent),
        at == TapState.lost ? findsOneWidget : findsNothing,
      );
    }

    final ways = <String, Future<void> Function(WidgetTester, ShellSetup)>{
      'by itself': (_, _) async {},
      'the line back': (tester, s) async {
        s.socket(connected: false);
        await tester.pump();
        s.socket(connected: true);
        await tester.pump();
        await tester.pump();
      },
      '"Try again"': (tester, s) async {
        await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
        await tester.pump();
      },
      'the line back, then the "Try again" of the frame before':
          (tester, s) async {
            final press = tester.widget<Notice>(find.byType(Notice)).onAction!;
            s.socket(connected: false);
            await tester.pump();
            s.socket(connected: true);
            await tester.pump();
            press();
            await tester.pump();
          },
    };
    for (final MapEntry(key: way, value: again) in ways.entries) {
      for (final then in ['refused', 'lost again', 'taken']) {
        testWidgets('a lost choose goes again ($way) and is $then: the board '
            'agrees with the tap at each step', (tester) async {
          final s = await ShellSetup.pump(
            tester,
            recordedMe('me_choose_prompt_seer'),
            learned: Cue.values.toSet(),
          );
          await s.settle(tester);
          s.failPost('/action/');
          await pressLikeAFinger(tester, _seat('Cleo'));
          await tester.pump();
          await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
          await s.settle(tester);
          agrees(tester, s, TapState.lost);

          final path = '/onuw/games/${s.gameId}/action/';
          final copies = s.http.hold(method: 'POST', path: path);
          switch (then) {
            case 'refused':
              s.answerPost('/action/', 'game/choose_bad_request', status: 400);
            case 'taken':
              s.answerPost('/action/', 'game/choose_submitted_seer');
          }
          await tester.pump(testHealTiming.maxRetry * 2);
          agrees(tester, s, TapState.lost);
          await again(tester, s);
          agrees(
            tester,
            s,
            way == 'by itself' ? TapState.lost : TapState.sending,
          );

          copies.releaseAll();
          s.http.stopHolding(method: 'POST', path: path);
          await s.settle(tester);
          agrees(tester, s, switch (then) {
            'refused' => TapState.none,
            'taken' => TapState.landed,
            _ => TapState.lost,
          });
          expect(
            find.byType(HeldFace),
            then == 'taken' ? findsOneWidget : findsNothing,
          );
          if (then == 'refused') {
            s.answerPost('/action/', 'game/choose_submitted_seer');
            await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
            await s.settle(tester);
            agrees(tester, s, TapState.landed);
          }
          await s.close(tester);
        });
      }
    }

    testWidgets('a refused choose (400) arms the board again', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_seer'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.answerPost('/action/', 'game/choose_bad_request', status: 400);
      await pressLikeAFinger(tester, _seat('Cleo'));
      await tester.pump();
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await s.settle(tester);
      expect(_button(tester), 'See Cleo');
      expect(find.text(BannerCopy.tryAgain), findsNothing);
      await s.close(tester);
    });

    testWidgets('a restart mid-window after Choose lands on "Chosen"', (
      tester,
    ) async {
      final s = await ShellSetup.pump(tester, recordedMe('me_choose_chosen'));
      await s.settle(tester);
      expect(find.byType(NightBoard), findsOneWidget);
      expect(_button(tester), NightCopy.chosen);
      expect(s.posts('/action/'), 0);
      await s.close(tester);
    });

    testWidgets("the Doppelganger's look, then her follow-up on the same "
        'board: it arms again when /me/ brings the new turn', (tester) async {
      final look = recordedMe('me_choose_prompt_doppelganger_look');
      final s = await ShellSetup.pump(
        tester,
        look,
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      final board = tester.widget<NightBoard>(find.byType(NightBoard));
      final other = board.seats.firstWhere((p) => p.id != board.selfId);
      s.answerPost('/action/', 'game/choose_submitted_doppelganger_look');
      s.answerMe(recordedMe('me_choose_doppelganger_followup'));
      await pressLikeAFinger(tester, _seat(other.name));
      await tester.pump();
      await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
      await tester.pump();
      expect(_button(tester), NightCopy.chosen);
      await s.settle(tester);
      // Her follow-up turn: armed, nothing picked.
      expect(_button(tester), NightCopy.chooseNone);
      expect(tester.widget<NightBoard>(find.byType(NightBoard)).prompt.turn, 1);
      await s.close(tester);
    });
  });
}
