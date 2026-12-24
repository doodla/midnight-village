import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/death_mark.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';
import 'package:midnight_village/features/game/presentation/end/end_night.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal.dart';
import 'package:midnight_village/features/game/presentation/shell/end_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart'
    show EndWaiting;

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/shell_setup.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/said.dart';

// The results phase through the real shell: the end board in place of 10 and
// 11. A phone that opens at the results gets the settled board; one that was
// at the vote watches the reveal, once (the latch: a refetch, a turned phone,
// What happened, a failed request or a second board of the same result never
// replays it). Every action of 11 is here, with a real press, and the table
// moving on (play again, the host leaving, a new game) never strands a board.

const _ms = Duration(milliseconds: 16);

/// The shell opened at the end of [results] on [viewer]'s phone: a late
/// arrival, so the board is settled.
Future<ShellSetup> _late(
  WidgetTester tester,
  Map<String, dynamic> results, {
  String viewer = 'Ben',
  Set<Cue> learned = const {...Cue.values},
  void Function(ShellSetup s)? before,
}) async {
  final s = await ShellSetup.pump(
    tester,
    resultsMeFor(results, viewer: viewer, host: 'Ana'),
    learned: learned,
    before: (s) {
      s.answerResults(results);
      before?.call(s);
    },
  );
  await s.settle(tester);
  return s;
}

/// The shell at the vote; then voting ends and [viewer]'s phone goes on to
/// the end board through the dusk, its reveal just begun as the dusk ends.
Future<ShellSetup> _fromVote(
  WidgetTester tester,
  Map<String, dynamic> results, {
  String viewer = 'Ben',
}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_voting_locked'),
    learned: Cue.values.toSet(),
    before: (s) => s.answerResults(results),
  );
  await s.settle(tester);
  expect(find.byType(VoteScreen), findsOneWidget);
  s.answerMe(resultsMeFor(results, viewer: viewer, host: 'Ana'));
  s.resume();
  for (var i = 0; i < 60 && _driver(tester) == null; i++) {
    await tester.pump(_ms);
  }
  await tester.pump(Motion.voteEnds + _ms * 2);
  await tester.pump();
  return s;
}

/// The reveal's clock while it plays; null once the board is settled.
EndRevealDriver? _driver(WidgetTester tester) {
  final scope = find.byType(EndRevealScope);
  if (scope.evaluate().isEmpty) return null;
  return tester.widget<EndRevealScope>(scope.first).driver;
}

/// A finger's press: down, frames drawn with the finger on the glass, up.
/// [asItLifts] sets what the server says from the lift on: the board reads
/// its table while the finger is down, as on a phone, so an answer that
/// moves the table on is given when the tap lands, not before it (given
/// before, the board is gone from under the finger, which is right, and the
/// tap with it).
Future<void> _press(
  WidgetTester tester,
  Finder target, {
  void Function()? asItLifts,
}) => pressLikeAFinger(tester, target.first, beforeLift: asItLifts);

EndNight _night(WidgetTester tester) =>
    tester.widget<EndNightScope>(find.byType(EndNightScope)).notifier!;

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(EndScreen)));

String _code(ShellSetup s) => s.me['lobby_code'] as String;

/// `/me/table/` after play again: the table waits for its next deal; 02 reads
/// the lobby (a recorded table, waiting).
Map<String, dynamic> _waiting(ShellSetup s, {required bool host}) {
  s.answerLobby(_code(s));
  return serverMyTable(
    code: _code(s),
    isHost: host,
    gameId: s.gameId,
    phase: 'results',
  );
}

/// Frames only, no time passing (the table's slow poll never comes due),
/// until the phone is at [screen].
Future<void> _until(WidgetTester tester, ShellSetup s, AppScreen screen) async {
  for (var i = 0; i < 200 && s.screenOn(tester) != screen; i++) {
    await tester.pump(Duration.zero);
  }
}

/// Whether a stamp says [word]: a guest's Play again once marked, or a
/// card's "Left the game".
bool _tagged(WidgetTester tester, String word) => tester
    .widgetList<InkStamp>(find.byType(InkStamp))
    .any((t) => t.label == word);

/// The guest's Play again, once marked: the Go again stamp on the foot.
Finder _marked() => find.descendant(
  of: find.byType(EndFootBand),
  matching: find.byWidgetPredicate(
    (w) => w is InkStamp && w.label == EndCopy.againTag,
  ),
);

BoardCard _card(WidgetTester tester, String name) => tester
    .widgetList<BoardCard>(find.byType(BoardCard))
    .firstWhere((c) => c.name == name);

/// The last mark this phone sent.
Object? _sent(ShellSetup s) =>
    s.http.requests.lastWhere((r) => r.path.endsWith('/again/')).data;

int _count(ShellSetup s, String path) =>
    s.http.requests.where((r) => r.path == path).length;

void main() {
  group('the results phase is the end board', () {
    testWidgets('a phone that opens at the results: the settled board, no '
        'count and no "See who won"', (tester) async {
      final s = await _late(tester, recordedResults('results'));
      expect(s.screenOn(tester), AppScreen.end);
      expect(find.byType(EndBoardView), findsOneWidget);
      expect(
        tester.widget<EndBoardView>(find.byType(EndBoardView)).reveal,
        false,
      );
      expect(_driver(tester), isNull);
      await s.close(tester);
    });

    testWidgets('the results failing to load: the wait, its lantern out; '
        'fetched again until they come, then the board', (tester) async {
      final results = recordedResults('results');
      final s = await _late(tester, results, before: (s) => s.failResults());
      expect(find.byType(EndWaiting), findsOneWidget);
      expect(said(BannerCopy.offline), findsOneWidget);
      s.answerResults(results);
      await s.settle(tester);
      expect(find.byType(EndBoardView), findsOneWidget);
      expect(said(BannerCopy.offline), findsNothing);
      await s.close(tester);
    });

    testWidgets('from the vote: the reveal plays, then the board settles by '
        'itself and the latch will not play it again', (tester) async {
      final s = await _fromVote(tester, recordedResults('results'));
      expect(s.screenOn(tester), AppScreen.end);
      final driver = _driver(tester);
      expect(driver, isNotNull, reason: 'the reveal plays');
      await tester.pump(driver!.reveal!.total + Motion.settle);
      await tester.pump();
      expect(_driver(tester), isNull);
      // A board of this result built again (a remount) asks the latch.
      expect(
        _container(tester).read(endRevealLatchProvider).take(s.gameId),
        isFalse,
      );
      await s.close(tester);
    });
  });

  group('the reveal plays once per result on this phone', () {
    test('the latch: once per game, and only for a phone in the game', () {
      final latch = EndRevealLatch()..inPlay('a');
      expect(latch.take('b'), isFalse, reason: 'opened late');
      expect(latch.take('b'), isFalse);
      expect(latch.take('a'), isTrue);
      expect(latch.take('a'), isFalse, reason: 'a remount');
      latch.inPlay('c');
      expect(latch.take('c'), isTrue, reason: 'the next game at the table');
    });

    testWidgets('the same results fetched again mid-reveal (a reconnect): '
        'the same board, its clock going on, never back to the start', (
      tester,
    ) async {
      final s = await _fromVote(tester, recordedResults('results'));
      await tester.pump(const Duration(milliseconds: 300));
      final state = tester.state(find.byType(EndBoardView));
      final at = _driver(tester)!.now;
      s.socket(connected: false);
      s.socket(connected: true);
      s.resume();
      for (var i = 0; i < 6; i++) {
        await tester.pump(_ms);
      }
      expect(tester.state(find.byType(EndBoardView)), same(state));
      final driver = _driver(tester);
      if (driver != null) expect(driver.now, greaterThan(at));
      await s.close(tester);
    });

    testWidgets('a turned phone mid-reveal settles it; turned back, nothing '
        'replays', (tester) async {
      final s = await _fromVote(tester, recordedResults('results'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(_driver(tester), isNotNull);
      final size = tester.view.physicalSize;
      tester.view.physicalSize = Size(size.height, size.width);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pump();
      await tester.pump();
      expect(_driver(tester), isNull);
      tester.view.physicalSize = size;
      await s.settle(tester);
      expect(_driver(tester), isNull);
      await s.close(tester);
    });

    testWidgets('What happened mid-reveal, and back to the result: the '
        'settled board, no replay; a failed Play again stays settled too', (
      tester,
    ) async {
      final s = await _fromVote(
        tester,
        recordedResults('results'),
        viewer: 'Ana',
      );
      await tester.pump(Motion.settle);
      expect(_driver(tester), isNotNull, reason: 'the board whole, mid-reveal');
      await _press(tester, find.bySemanticsLabel(EndCopy.whatHappened));
      await s.settle(tester);
      expect(_driver(tester), isNull);
      await _press(tester, find.bySemanticsLabel(EndCopy.backToResult));
      await s.settle(tester);
      expect(_driver(tester), isNull);
      s.http.answer(
        'POST',
        '/lobbies/${_code(s)}/play-again/',
        'Server Error',
        status: 503,
      );
      await _press(tester, find.text(EndCopy.playAgain));
      await s.settle(tester);
      expect(said(BannerCopy.notSent), findsOneWidget);
      expect(s.screenOn(tester), AppScreen.end);
      expect(_driver(tester), isNull);
      await s.close(tester);
    });
  });

  group('the table moves on: no stuck board, no stale board', () {
    testWidgets('play again from the host while the reveal plays: this '
        'phone goes to 02', (tester) async {
      final s = await _fromVote(tester, recordedResults('results'));
      await tester.pump(const Duration(milliseconds: 300));
      s.answerTable(_waiting(s, host: false));
      s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      expect(find.byType(EndBoardView), findsNothing);
      await s.close(tester);
    });

    testWidgets('play again while What happened plays: the guest stays in '
        'it, the banner says a new game has started until the next step, and '
        'stepping back goes to 02', (tester) async {
      final handle = tester.ensureSemantics();
      final s = await _late(tester, recordedResults('results'));
      await _press(tester, find.bySemanticsLabel(EndCopy.whatHappened));
      await tester.pump(const Duration(milliseconds: 100));
      s.answerTable(_waiting(s, host: false));
      s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
      await s.settle(tester);
      final line = StoryCopy.newGame.fillIn(['Ana']);
      expect(s.screenOn(tester), AppScreen.end);
      expect(find.bySemanticsLabel(line), findsOneWidget);
      final night = _night(tester);
      night.next();
      await s.settle(tester);
      expect(night.step, 1);
      expect(find.bySemanticsLabel(line), findsNothing);
      expect(s.screenOn(tester), AppScreen.end);
      await _press(tester, find.bySemanticsLabel(EndCopy.backToResult));
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      expect(find.byType(EndBoardView), findsNothing);
      handle.dispose();
      await s.close(tester);
    });

    testWidgets('play again while What happened plays: at its last step the '
        'next tap goes to 02', (tester) async {
      final s = await _late(tester, recordedResults('results'));
      await _press(tester, find.bySemanticsLabel(EndCopy.whatHappened));
      s.answerTable(_waiting(s, host: false));
      s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
      await s.settle(tester);
      final night = _night(tester);
      final steps = night.story!.steps.length;
      for (var i = 0; i < steps; i++) {
        night.next();
        await s.settle(tester);
        expect(s.screenOn(tester), AppScreen.end, reason: 'step ${i + 1}');
      }
      night.next();
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      await s.close(tester);
    });

    testWidgets('the host\'s own Play again with What happened open: 02', (
      tester,
    ) async {
      final s = await _late(tester, recordedResults('results'), viewer: 'Ana');
      await _press(tester, find.bySemanticsLabel(EndCopy.whatHappened));
      await s.settle(tester);
      s.http.answer(
        'POST',
        '/lobbies/${_code(s)}/play-again/',
        s.playedAgain(),
      );
      await _press(
        tester,
        find.text(EndCopy.playAgain),
        asItLifts: () => s.answerTable(_waiting(s, host: true)),
      );
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      await s.close(tester);
    });

    testWidgets('the host leaves mid-reveal and the role moves to this '
        'phone: the host\'s "Play again" at once, the same board, settled in '
        'its time', (tester) async {
      final s = await _fromVote(tester, recordedResults('results'));
      await tester.pump(const Duration(milliseconds: 300));
      final state = tester.state(find.byType(EndBoardView));
      expect(
        find.text('Ana starts the next game.'),
        findsOneWidget,
        reason: 'a guest',
      );
      final me = resultsMeFor(
        recordedResults('results'),
        viewer: 'Ben',
        host: 'Ana',
      );
      s.ws.addServerEvent(
        GameEvents.hostChanged(
          hostId: me['player_id'] as int,
          hostName: 'Ben',
          originalHostId: me['host_id'] as int,
        ),
      );
      await s.settle(tester);
      expect(find.byType(PrimaryButton), findsOneWidget);
      expect(find.textContaining('starts the next game'), findsNothing);
      expect(tester.state(find.byType(EndBoardView)), same(state));
      await tester.pump(const Duration(seconds: 4));
      expect(_driver(tester), isNull, reason: 'never stuck mid-reveal');
      await s.close(tester);
    });

    testWidgets('the next game is dealt at the table: the old board is gone, '
        'and the new game will have its own reveal', (tester) async {
      final s = await _late(tester, recordedResults('results'));
      final next = recordedMe('me_choose_prompt_drunk');
      final nextId = next['game_id'] as String;
      expect(nextId, isNot(s.gameId));
      final latch = _container(tester).read(endRevealLatchProvider);
      s.http.answer('GET', '/onuw/games/$nextId/me/', next);
      s.answerTable(
        serverMyTable(
          code: next['lobby_code'] as String,
          status: 'in_game',
          isHost: false,
          gameId: nextId,
          phase: 'night',
        ),
      );
      s.resume();
      await s.settle(tester);
      expect(find.byType(EndBoardView), findsNothing);
      expect(s.screenOn(tester), AppScreen.nightBoard);
      expect(latch.take(nextId), isTrue);
      await s.close(tester);
    });
  });

  group('every action of 11, on the board, with a real press', () {
    testWidgets('the host plays again: one request, and 02', (tester) async {
      final s = await _late(tester, recordedResults('results'), viewer: 'Ana');
      s.http.answer(
        'POST',
        '/lobbies/${_code(s)}/play-again/',
        s.playedAgain(),
      );
      var from = 0;
      await _press(
        tester,
        find.text(EndCopy.playAgain),
        asItLifts: () {
          s.answerTable(_waiting(s, host: true));
          from = s.http.requests.length;
        },
      );
      await _until(tester, s, AppScreen.table);
      expect(s.screenOn(tester), AppScreen.table);
      expect(
        [for (final r in s.http.requests.skip(from)) '${r.method} ${r.path}'],
        ['POST /lobbies/${_code(s)}/play-again/'],
      );
      await s.close(tester);
    });

    testWidgets('the host\'s foot: Leave and the amber Play again, no Edit '
        'deck; Leave ends the night for this phone: 01', (tester) async {
      final s = await _late(tester, recordedResults('results'), viewer: 'Ana');
      expect(find.byType(PrimaryButton), findsOneWidget);
      expect(find.text(EndCopy.playAgain), findsOneWidget);
      expect(find.text('Edit deck'), findsNothing);
      s.http.answer(
        'POST',
        '/lobbies/${_code(s)}/leave/',
        ContractSamples.load('http/lobby/left'),
      );
      s
        ..answerTable(ContractSamples.map('http/lobby/my_table_none'))
        ..answerHome();
      await _press(tester, find.text(EndCopy.leave));
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.join);
      await s.close(tester);
    });

    testWidgets('play again with no answer: "Not sent." and Try again on '
        'the foot; the board stays until it lands', (tester) async {
      final s = await _late(tester, recordedResults('results'), viewer: 'Ana');
      final path = '/lobbies/${_code(s)}/play-again/';
      s.http.answer('POST', path, 'Server Error', status: 503);
      await _press(tester, find.text(EndCopy.playAgain));
      await s.settle(tester);
      expect(said(BannerCopy.notSent), findsOneWidget);
      expect(find.byType(EndBoardView), findsOneWidget);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton).last).busy,
        isFalse,
      );
      s.http.answer('POST', path, s.playedAgain());
      s.answerTable(_waiting(s, host: true));
      await _press(tester, find.text(BannerCopy.tryAgain));
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      await s.close(tester);
    });

    for (final (what, endpoint, sample, viewer, tap) in [
      (
        'play again',
        'play-again',
        'play_again_not_found',
        'Ana',
        EndCopy.playAgain,
      ),
      ('leave', 'leave', 'leave_not_found', 'Ben', EndCopy.leave),
    ]) {
      testWidgets('the table closed: $what answered 404 is 01 with "This '
          'table has closed.", never "Not sent."', (tester) async {
        final s = await _late(
          tester,
          recordedResults('results'),
          viewer: viewer,
        );
        s.http.answer(
          'POST',
          '/lobbies/${_code(s)}/$endpoint/',
          ContractSamples.load('http/lobby/$sample'),
          status: 404,
        );
        await _press(
          tester,
          find.text(tap),
          asItLifts: () => s
            ..answerTable(ContractSamples.map('http/lobby/my_table_none'))
            ..answerHome(),
        );
        await s.settle(tester);
        expect(s.screenOn(tester), AppScreen.join);
        expect(find.text(BannerCopy.tableClosed), findsOneWidget);
        expect(said(BannerCopy.notSent), findsNothing);
        await s.close(tester);
      });
    }

    testWidgets(
      'a guest: who starts the next game, "Leave" and the amber "Play '
      'again"; Leave goes to 01',
      (tester) async {
        final s = await _late(tester, recordedResults('results'));
        expect(find.text('Ana starts the next game.'), findsOneWidget);
        expect(
          find.widgetWithText(PrimaryButton, EndCopy.playAgain),
          findsOneWidget,
        );
        s.http.answer(
          'POST',
          '/lobbies/${_code(s)}/leave/',
          ContractSamples.load('http/lobby/left'),
        );
        s
          ..answerTable(ContractSamples.map('http/lobby/my_table_none'))
          ..answerHome();
        await _press(tester, find.text(EndCopy.leave));
        await s.settle(tester);
        expect(s.screenOn(tester), AppScreen.join);
        await s.close(tester);
      },
    );

    testWidgets('What happened: the night on the board, "Go on" at every '
        'step, learned on this device by the story\'s end', (tester) async {
      final s = await _late(
        tester,
        recordedResults('results'),
        learned: const {},
      );
      await _press(tester, find.bySemanticsLabel(EndCopy.whatHappened));
      await s.settle(tester);
      expect(find.text(StoryCopy.dealt), findsOneWidget);
      expect(find.text(StoryCopy.goOn), findsOneWidget);
      final learned = _container(tester).read(learnedCuesProvider.notifier);
      final night = tester
          .widget<EndNightScope>(find.byType(EndNightScope))
          .notifier!;
      for (final _ in night.story!.steps) {
        await pressAtLikeAFinger(tester, const Offset(180, 300));
        await s.settle(tester);
        expect(find.text(StoryCopy.goOn), findsOneWidget);
        expect(learned.state, isNot(contains(Cue.endStory)));
      }
      await pressAtLikeAFinger(tester, const Offset(180, 300));
      await s.settle(tester);
      expect(learned.state, contains(Cue.endStory));
      expect(find.bySemanticsLabel(EndCopy.whatHappened), findsOneWidget);
      await _press(tester, find.bySemanticsLabel(EndCopy.whatHappened));
      await s.settle(tester);
      expect(find.text(StoryCopy.goOn), findsNothing);
      await _press(tester, find.bySemanticsLabel(EndCopy.backToResult));
      await s.settle(tester);
      expect(find.bySemanticsLabel(EndCopy.whatHappened), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('a screen reader reaches What happened and Leave', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final s = await _late(tester, recordedResults('results'));
      tester.semantics.tap(find.semantics.byLabel(EndCopy.whatHappened));
      await s.settle(tester);
      expect(find.bySemanticsLabel(EndCopy.backToResult), findsOneWidget);
      s.http.answer(
        'POST',
        '/lobbies/${_code(s)}/leave/',
        ContractSamples.load('http/lobby/left'),
      );
      s
        ..answerTable(ContractSamples.map('http/lobby/my_table_none'))
        ..answerHome();
      tester.semantics.tap(find.semantics.byLabel(EndCopy.leave));
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.join);
      await s.close(tester);
      semantics.dispose();
    });
  });

  group('the marks: Play again on a guest\'s phone, and who left', () {
    testWidgets('a guest\'s Play again marks them on the tap, one request '
        'each; tapped again it clears', (tester) async {
      final s = await _late(tester, recordedResults('results'), viewer: 'Cleo');
      final path = '/lobbies/${_code(s)}/again/';
      s.http.answer('POST', path, ContractSamples.load('http/lobby/again'));
      final held = s.http.hold(method: 'POST', path: path);
      await _press(tester, find.text(EndCopy.playAgain));
      await tester.pump();
      expect(_marked(), findsOneWidget, reason: 'on the tap');
      expect(_card(tester, 'Cleo').semantics, contains(EndCopy.againWord));
      expect(held.length, 1);
      expect(_sent(s), {'again': true});
      held.releaseAll();
      s.http.stopHolding(method: 'POST', path: path);
      await s.settle(tester);
      expect(_marked(), findsOneWidget);
      s.http.answer(
        'POST',
        path,
        ContractSamples.load('http/lobby/again_cleared'),
      );
      await _press(tester, _marked());
      await s.settle(tester);
      expect(_marked(), findsNothing);
      expect(_sent(s), {'again': false});
      expect(_card(tester, 'Cleo').semantics, isNot(contains('again')));
      expect(find.byType(EndBoardView), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('a mark with no answer goes back, says "Not sent." and Try '
        'again sends it', (tester) async {
      final s = await _late(tester, recordedResults('results'), viewer: 'Cleo');
      final path = '/lobbies/${_code(s)}/again/';
      s.http.answer('POST', path, 'Server Error', status: 503);
      await _press(tester, find.text(EndCopy.playAgain));
      await s.settle(tester);
      expect(said(BannerCopy.notSent), findsOneWidget);
      expect(_marked(), findsNothing);
      s.http.answer('POST', path, ContractSamples.load('http/lobby/again'));
      await _press(tester, find.text(BannerCopy.tryAgain));
      await s.settle(tester);
      expect(said(BannerCopy.notSent), findsNothing);
      expect(_marked(), findsOneWidget);
      expect(_sent(s), {'again': true});
      await s.close(tester);
    });

    testWidgets('a refused mark says nothing new and asks where the phone '
        'sits', (tester) async {
      final s = await _late(tester, recordedResults('results'), viewer: 'Cleo');
      s.http.answer(
        'POST',
        '/lobbies/${_code(s)}/again/',
        ContractSamples.load('http/lobby/again_wrong_stage'),
        status: 409,
      );
      final before = _count(s, '/me/table/');
      await _press(tester, find.text(EndCopy.playAgain));
      await s.settle(tester);
      expect(_marked(), findsNothing);
      expect(said(BannerCopy.notSent), findsNothing);
      expect(_count(s, '/me/table/'), greaterThan(before));
      await s.close(tester);
    });

    testWidgets('marks and leaves from the socket show on every phone, the '
        'host\'s too; the board is not laid again', (tester) async {
      final s = await _late(tester, recordedResults('results'), viewer: 'Ana');
      final state = tester.state(find.byType(EndBoardView));
      s.ws.addServerEvent(GameEvents.againMark(playerId: 3, again: true));
      await tester.pump();
      expect(_card(tester, 'Cleo').semantics, contains(EndCopy.againWord));
      s.ws.addServerEvent(GameEvents.leftTable(playerId: 6));
      await tester.pump();
      expect(_tagged(tester, EndCopy.leftTag), isTrue);
      expect(_card(tester, 'Fin').semantics, contains(EndCopy.leftWord));
      s.ws.addServerEvent(GameEvents.againMark(playerId: 3, again: false));
      await tester.pump();
      expect(_card(tester, 'Cleo').semantics, isNot(contains('again')));
      expect(tester.state(find.byType(EndBoardView)), same(state));
      expect(find.byType(PrimaryButton), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('reopened at the end: the marks and the gone as the results '
        'say; a socket back reads them again', (tester) async {
      final s = await _late(tester, recordedResults('results_left'));
      expect(_card(tester, 'Dev').semantics, contains(EndCopy.againWord));
      expect(_tagged(tester, EndCopy.leftTag), isTrue);
      s.answerResults(recordedResults('results'));
      s.socket(connected: false);
      s.socket(connected: true);
      await s.settle(tester);
      expect(_card(tester, 'Dev').semantics, isNot(contains('again')));
      expect(_tagged(tester, EndCopy.leftTag), isFalse);
      await s.close(tester);
    });

    testWidgets('the host\'s Play again never waits on the marks', (
      tester,
    ) async {
      final s = await _late(tester, recordedResults('results'), viewer: 'Ana');
      expect(find.byType(PrimaryButton), findsOneWidget);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNotNull,
      );
      await s.close(tester);
    });
  });

  testWidgets('nothing on the board vibrates for a late arrival', (
    tester,
  ) async {
    final buzzes = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          buzzes.add(call.arguments as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final s = await _late(tester, recordedResults('results'));
    await tester.pump(const Duration(seconds: 3));
    expect(buzzes, isEmpty);
    await s.close(tester);
  });
}
