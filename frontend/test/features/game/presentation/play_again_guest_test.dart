import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/paper_lantern.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_night.dart';
import 'package:midnight_village/features/game/presentation/shell/table_changes.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/shell_setup.dart';

// A guest's phone from the end board as the host plays again (#264), frame by
// frame at 60 a second: the board gives way to 02 drawn from the lobby the
// board held, with no read after the event; a deal straight after it lands on
// 04's own frame (village and headline) and the card, its `/me/` asked from
// the lobby's `game_started` alone. No frame is a bare night ground.

const _frame = Duration(milliseconds: 16);

/// The recorded [sample] (`ws/lobby/...` or `http/lobby/...`), as the table of
/// [s]'s game: its code, and its players' ids those of the game's players of
/// the same name (the host's too).
Map<String, dynamic> _tableOf(ShellSetup s, String sample) {
  final event = ContractSamples.map(sample);
  final body = (event['data'] ?? event) as Map<String, dynamic>;
  final ids = {
    for (final p in (s.me['players'] as List).cast<Map>())
      p['display_name']: p['player_id'],
  };
  final was = <int, int>{};
  for (final player in (body['players'] as List).cast<Map>()) {
    final user = player['user'] as Map;
    final id = ids[user['display_name']] as int;
    was[user['id'] as int] = id;
    user['id'] = id;
  }
  final host = body['host'] as Map;
  host['id'] = was[host['id']];
  body['original_host_id'] = was[body['original_host_id']];
  body['code'] = s.me['lobby_code'];
  return event;
}

/// What one frame draws must be a screen's own frame: the end board (or its
/// wait), 02 itself, or 04 (its wait or the card) with its village and its
/// headline. Never the shell's bare `GameWait`, never 02's wait.
void _framed(WidgetTester tester, int frame) {
  final why = 'frame $frame';
  expect(find.byType(GameWait), findsNothing, reason: why);
  if (find.byType(AtTableScreen).evaluate().isNotEmpty) {
    expect(find.byType(AtTableView), findsOneWidget, reason: '$why: 02 drawn');
  }
  final card =
      find.byType(CardWait).evaluate().isNotEmpty ||
      find.byType(YourCardScreen).evaluate().isNotEmpty;
  if (card) {
    expect(find.text(CardCopy.headline), findsWidgets, reason: why);
    expect(
      find.byWidgetPredicate(
        (w) => w is ScreenFrame && w.topScene == LayeredSceneId.nightVillage,
      ),
      findsWidgets,
      reason: '$why: 04 over its village',
    );
  }
  final shown = [
    EndBoardView,
    EndWaiting,
    AtTableView,
    CardWait,
    YourCardScreen,
  ].any((type) => find.byType(type).evaluate().isNotEmpty);
  expect(shown, isTrue, reason: '$why: a screen\'s own frame: ${_drawn()}');
}

/// The screens and waits drawn, by name (for a failure's reason).
Set<String> _drawn() => {
  for (final e in find.byWidgetPredicate((w) {
    final name = w.runtimeType.toString();
    return name.endsWith('Wait') ||
        name.endsWith('Waiting') ||
        name.endsWith('Screen') ||
        name.endsWith('View');
  }).evaluate())
    e.widget.runtimeType.toString(),
};

/// Frames until [done] (at most [most]), each one checked; how many it took.
/// With no [done], [most] frames.
Future<int> _frames(
  WidgetTester tester,
  bool Function()? done, {
  int most = 120,
}) async {
  for (var i = 1; i <= most; i++) {
    await tester.pump(_frame);
    _framed(tester, i);
    if (done?.call() ?? false) return i;
  }
  if (done == null) return most;
  fail('not there in $most frames');
}

/// A guest (Ben) at the settled end board of the recorded six-seat game,
/// the table's lobby held by the board.
Future<ShellSetup> _guestAtEnd(WidgetTester tester) async {
  final s = await ShellSetup.pump(
    tester,
    resultsMeFor(recordedResults('results'), viewer: 'Ben', host: 'Ana'),
    learned: Cue.values.toSet(),
    before: (s) {
      s.answerResults(recordedResults('results'));
      final lobby = _tableOf(s, 'http/lobby/detail_in_game');
      s.http.answer('GET', '/lobbies/${lobby['code']}/', lobby);
    },
  );
  await s.settle(tester);
  expect(find.byType(EndBoardView), findsOneWidget);
  expect(
    s.http.requests.map((r) => '${r.method} ${r.path}'),
    contains('GET /lobbies/${s.me['lobby_code']}/'),
    reason: 'the board holds the lobby',
  );
  return s;
}

/// The host plays again: the lobby's `lobby_update` and the game's
/// `play_again`, as the server sends them in one go.
void _playAgain(ShellSetup s) {
  s.lobbyWs.addServerEvent(_tableOf(s, 'ws/lobby/lobby_update'));
  s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
}

/// The host deals: `game_started` for the next game, recorded at its look
/// stage ([next]).
Map<String, dynamic> _deal(ShellSetup s) {
  final started = ContractSamples.map('ws/lobby/game_started');
  final next = recordedMe('me_look_stage')
    ..['game_id'] = started['game_id']
    ..['player_id'] = s.me['player_id']
    ..['lobby_code'] = s.me['lobby_code'];
  s.http.answer('GET', '/onuw/games/${next['game_id']}/me/', next);
  s.lobbyWs.addServerEvent(started);
  return next;
}

List<String> _since(ShellSetup s, int from) => [
  for (final r in s.http.requests.skip(from)) '${r.method} ${r.path}',
];

void main() {
  for (final (gap, sent) in [
    (120, [true]),
    (280, [true]),
    (800, [true, false]),
    (7000, [true, false]),
  ]) {
    testWidgets('Play again pressed twice, $gap ms apart, sends $sent', (
      tester,
    ) async {
      final s = await _guestAtEnd(tester);
      final path = '/lobbies/${s.me['lobby_code']}/again/';
      s.http.answerEach(
        method: 'POST',
        path: path,
        answer: (r) => s.http.answer('POST', path, {
          ...ContractSamples.map('http/lobby/again'),
          'again': (r.data as Map)['again'],
        }),
      );
      var now = 300000;
      Future<void> wait(int ms) async {
        for (var i = 0; i < ms; i += 20) {
          await tester.pump(const Duration(milliseconds: 20));
          now += 20;
        }
      }

      final pressed = find.byWidgetPredicate(
        (w) => w is PrimaryButton && w.phase == ButtonPhase.on,
      );
      await wait(3000);
      final at = tester.getCenter(find.text(EndCopy.playAgain).last);
      Future<void> tap() async {
        final finger = await tester.createGesture();
        await finger.down(at, timeStamp: Duration(milliseconds: now));
        await wait(60);
        await finger.up(timeStamp: Duration(milliseconds: now));
      }

      await tap();
      await wait(gap - 60);
      expect(pressed, findsOneWidget);
      await tap();
      await wait(1500);
      expect([
        for (final r in s.http.requests)
          if (r.path == path) (r.data as Map)['again'],
      ], sent);
      expect(pressed, sent.last ? findsOneWidget : findsNothing);
      await s.close(tester);
    });
  }

  testWidgets('play again: the guest\'s board gives way to 02 drawn from the '
      'lobby it held, in the next frame, with no read after the event', (
    tester,
  ) async {
    final s = await _guestAtEnd(tester);
    final from = s.http.requests.length;
    s.answerTable(
      serverMyTable(
        code: s.me['lobby_code'] as String,
        isHost: false,
        gameId: s.gameId,
        phase: 'results',
      ),
    );
    final reader = tester.ensureSemantics();
    await tester.pump();
    final board = find.semantics.byLabel(EndCopy.playAgain.text);
    expect(board, findsOneWidget);
    _playAgain(s);
    final there = await _frames(
      tester,
      () =>
          s.screenOn(tester) == AppScreen.table &&
          find.byType(AtTableView).hitTestable().evaluate().isNotEmpty,
    );
    expect(there, 1, reason: 'the table takes a touch in the next frame');
    expect(board, findsNothing, reason: 'read out no more from that frame');
    final gone = await _frames(
      tester,
      () => find.byType(EndBoardView).evaluate().isEmpty,
    );
    final length = TableChanges.playAgain.length;
    expect(
      gone,
      (length.inMicroseconds / _frame.inMicroseconds).ceil(),
      reason: 'the old board goes with the change, no read',
    );
    expect(length, lessThanOrEqualTo(const Duration(milliseconds: 800)));
    expect(find.byType(AtTableView), findsOneWidget);
    expect(
      _since(s, from),
      isNot(contains('GET /lobbies/${s.me['lobby_code']}/')),
    );
    reader.dispose();
    await s.close(tester);
  });

  testWidgets('the host deals straight after play again: 04\'s frame, the '
      'lanterns past 300 ms, then the card; its /me/ asked from the deal '
      'alone, no table read before it', (tester) async {
    final s = await _guestAtEnd(tester);
    final from = s.http.requests.length;
    _playAgain(s);
    final next = _deal(s);
    final me = '/onuw/games/${next['game_id']}/me/';
    final held = s.http.hold(method: 'GET', path: me);
    final toWait = await _frames(
      tester,
      () => find.byType(CardWait).evaluate().isNotEmpty,
    );
    expect(_since(s, from).first, 'GET $me', reason: 'asked first');
    expect(_since(s, from), isNot(contains('GET /me/table/')));
    // Past 300 ms, the lanterns, in 04's frame.
    await _frames(tester, null, most: 20);
    expect(
      find.descendant(
        of: find.byType(CardWait),
        matching: find.byType(PaperLantern),
      ),
      findsWidgets,
    );
    held.releaseAll();
    final toCard = await _frames(
      tester,
      () => find.byType(YourCardScreen).evaluate().isNotEmpty,
    );
    final waitGone = await _frames(
      tester,
      () => find.byType(CardWait).evaluate().isEmpty,
    );
    expect(toWait, 1, reason: '04\'s frame in the first frame of the deal');
    expect(toCard, lessThanOrEqualTo(2), reason: 'the card as its data lands');
    expect(
      waitGone * _frame.inMilliseconds,
      lessThanOrEqualTo(TableChanges.cardLands.length.inMilliseconds + 32),
      reason: 'the card stands on the frame (TableChanges.cardLands)',
    );
    await s.close(tester);
  });

  testWidgets('the deal heard before play again (two sockets cross): the '
      'phone stays in the new game, never back at 02', (tester) async {
    final s = await _guestAtEnd(tester);
    final next = _deal(s);
    await tester.pump();
    _playAgain(s);
    await _frames(
      tester,
      () =>
          find.byType(YourCardScreen).evaluate().isNotEmpty &&
          find.byType(CardWait).evaluate().isEmpty,
    );
    await _frames(tester, null, most: 30);
    expect(s.screenOn(tester), AppScreen.yourCard);
    expect(find.byType(AtTableScreen), findsNothing);
    expect(next['game_id'], isNot(s.gameId));
    await s.close(tester);
  });

  testWidgets('in What happened as the host plays again: the board stays, '
      'the banner says a new game has started; the deal coming first takes '
      'the phone into the new game, never back at 02', (tester) async {
    final s = await _guestAtEnd(tester);
    final night = tester
        .widget<EndNightScope>(find.byType(EndNightScope))
        .notifier!;
    night.open();
    await tester.pump();
    _playAgain(s);
    await _frames(tester, null, most: 30);
    expect(s.screenOn(tester), AppScreen.end);
    expect(night.line, StoryCopy.newGame.fillIn(['Ana']));
    expect(find.byType(AtTableScreen), findsNothing);
    _deal(s);
    await _frames(
      tester,
      () =>
          find.byType(YourCardScreen).evaluate().isNotEmpty &&
          find.byType(CardWait).evaluate().isEmpty &&
          find.byType(EndBoardView).evaluate().isEmpty,
    );
    await _frames(tester, null, most: 30);
    expect(s.screenOn(tester), AppScreen.yourCard);
    expect(find.byType(AtTableScreen), findsNothing);
    await s.close(tester);
  });

  testWidgets('the deal\'s /me/ failing: the lantern out and "Try again" in '
      '04\'s frame', (tester) async {
    final s = await _guestAtEnd(tester);
    _playAgain(s);
    final next = _deal(s);
    s.http.answer(
      'GET',
      '/onuw/games/${next['game_id']}/me/',
      'Server Error',
      status: 503,
    );
    await _frames(
      tester,
      () => find
          .descendant(
            of: find.byType(CardWait),
            matching: find.text(BannerCopy.tryAgain),
          )
          .evaluate()
          .isNotEmpty,
    );
    expect(find.text(CardCopy.headline), findsWidgets);
    await s.close(tester);
  });
}
