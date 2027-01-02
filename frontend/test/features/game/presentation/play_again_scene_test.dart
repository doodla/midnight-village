import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/design_system/village/friend_house.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal_moment.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/deck_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart' show serverMyTable;
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/shell_setup.dart';

// Play again: the end board to the table (`TableChanges.playAgain`). The
// friends come home over the hill, and nobody waits for it.

const _ms = Duration(milliseconds: 1);

typedef _Players = List<Map<String, dynamic>>;

/// [viewer]'s settled end board (Ana hosts), or [settled] false: just begun.
Future<ShellSetup> _atEnd(
  WidgetTester tester, {
  String viewer = 'Ana',
  bool settled = true,
  bool still = false,
  Size size = const Size(390, 844),
  _Players Function(_Players all)? lobby,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final results = recordedResults('results');
  final s = await ShellSetup.pump(
    tester,
    resultsMeFor(results, viewer: viewer, host: 'Ana'),
    learned: Cue.values.toSet(),
    disableAnimations: still,
    before: (s) {
      s.answerResults(results);
      if (lobby != null) _answerAgain(s, lobby);
    },
  );
  await s.settle(tester);
  if (settled) await tester.pump(const Duration(seconds: 14));
  _answerAgain(s, lobby ?? (all) => all);
  return s;
}

/// The table after the game, its players as [who] has them.
void _answerAgain(ShellSetup s, _Players Function(_Players all) who) {
  final code = s.me['lobby_code'] as String;
  final again = s.playedAgain();
  again['players'] = who((again['players'] as List).cast());
  s.http
    ..answer('POST', '/lobbies/$code/play-again/', again)
    ..answer('GET', '/lobbies/$code/', {...again, 'code': code});
}

void _tableWaits(ShellSetup s, {required bool host}) => s.answerTable(
  serverMyTable(
    code: s.me['lobby_code'] as String,
    isHost: host,
    gameId: s.gameId,
    phase: 'results',
  ),
);

/// To the frame that starts the change.
Future<void> _begun(WidgetTester tester) async {
  for (
    var i = 0;
    i < 60 && find.byType(AtTableScreen).evaluate().isEmpty;
    i++
  ) {
    await tester.pump(_ms * 5);
  }
  expect(find.byType(AtTableScreen), findsOneWidget);
  await tester.pump();
}

Future<void> _hostPlaysAgain(WidgetTester tester, ShellSetup s) async {
  await pressLikeAFinger(
    tester,
    find.text(EndCopy.playAgain).first,
    beforeLift: () => _tableWaits(s, host: true),
  );
  await _begun(tester);
}

int _starts(ShellSetup s) => s.http.requests
    .where((r) => r.method == 'POST' && r.path.endsWith('/start/'))
    .length;

SkyStage _sky(WidgetTester tester) =>
    tester.widget<SkyStage>(find.byType(SkyStage));

void main() {
  testWidgets('the friends of the last game light their windows on the hill, '
      'and the table is there in its time', (tester) async {
    final s = await _atEnd(tester);
    await _hostPlaysAgain(tester, s);
    expect(_sky(tester).turn, SkyTurn.evening);
    expect(_sky(tester).homes, List.filled(6, HouseLight.lit));
    expect(find.text(s.me['lobby_code'] as String), findsOneWidget);
    await tester.pump(Motion.playAgain + _ms);
    await tester.pump();
    expect(find.byType(SkyStage), findsNothing);
    expect(find.byType(EndBoardView), findsNothing);
    await s.close(tester);
  });

  for (final (name, find_, at, done) in [
    for (final at in [0, 100, 300, 450])
      (
        TableCopy.editDeck,
        () => find.text(TableCopy.editDeck),
        at,
        (ShellSetup s) => find.byType(DeckScreen).evaluate().isNotEmpty,
      ),
    // The foot's first 0.3 s are the second half of a double tap's.
    for (final at in [350, 450])
      (
        CommonCopy.leave,
        () => find.descendant(
          of: find.byType(AtTableScreen),
          matching: find.text(CommonCopy.leave),
        ),
        at,
        (ShellSetup s) => find.text(TableCopy.stay).evaluate().isNotEmpty,
      ),
    for (final at in [350, 450])
      (
        TableCopy.start,
        () => find.text(TableCopy.start),
        at,
        (ShellSetup s) => _starts(s) == 1,
      ),
  ]) {
    testWidgets('a touch on $name $at ms in ends the change and is its press', (
      tester,
    ) async {
      final s = await _atEnd(tester);
      final code = s.me['lobby_code'] as String;
      s.http.hold(method: 'POST', path: '/onuw/lobbies/$code/start/');
      s.http.answer(
        'POST',
        '/onuw/lobbies/$code/start/',
        ContractSamples.map('http/game/started_with_look'),
        status: 201,
      );
      await _hostPlaysAgain(tester, s);
      await tester.pump(_ms * at);
      await pressAtLikeAFinger(tester, tester.getCenter(find_().first));
      await tester.pump(_ms * 20);
      expect(done(s), isTrue);
      expect(
        find.byWidgetPredicate(
          (w) => w is SkyStage && w.turn == SkyTurn.evening,
        ),
        findsNothing,
        reason: 'it ended',
      );
      await s.close(tester);
    });
  }

  // What the server tells the table while it plays, and who sits there then.
  for (final what in ['leaves', 'sits down', 'drops']) {
    testWidgets('a friend $what while it plays: the table has it right as it '
        'ends, and it plays on', (tester) async {
      final s = await _atEnd(tester);
      await _hostPlaysAgain(tester, s);
      await tester.pump(_ms * 100);
      final code = s.me['lobby_code'] as String;
      final now = {...s.playedAgain(), 'code': code};
      final players = (now['players'] as List).cast<Map<String, dynamic>>();
      final others = players.sublist(0, players.length - 1);
      final last = players.last;
      final name = (last['user'] as Map)['display_name'] as String;
      final then = {
        ...now,
        'rev': (now['rev'] as int) + 1,
        'players': switch (what) {
          'leaves' => others,
          'drops' => [
            ...others,
            {...last, 'connected': false},
          ],
          _ => [
            ...players,
            {
              ...last,
              'user': {'id': 990, 'display_name': 'Gus'},
              'token': 'bell',
            },
          ],
        },
      };
      s.http.answer('GET', '/lobbies/$code/', then);
      s.lobbyWs.addServerEvent(
        jsonEncode({'type': 'lobby_update', 'data': then}),
      );
      await tester.pump(_ms * 100);
      expect(_sky(tester).turn, SkyTurn.evening);
      await tester.pump(Motion.playAgain);
      await s.settle(tester);
      final rows = {
        for (final row in tester.widgetList<PlayerRow>(find.byType(PlayerRow)))
          row.name: row.away,
      };
      expect(rows.length, switch (what) {
        'leaves' => 5,
        'drops' => 6,
        _ => 7,
      });
      expect(rows[name], what == 'leaves' ? null : what == 'drops');
      expect(rows.containsKey('Gus'), what == 'sits down');
      await s.close(tester);
    });
  }

  testWidgets('a guest is taken home with the host, in the middle of the '
      'reveal too', (tester) async {
    final s = await _atEnd(tester, viewer: 'Ben', settled: false);
    await tester.pump(_ms * 300);
    _tableWaits(s, host: false);
    s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
    await _begun(tester);
    expect(_sky(tester).turn, SkyTurn.evening);
    await tester.pump(Motion.playAgain + _ms);
    await tester.pump();
    expect(find.byType(EndBoardView), findsNothing);
    await s.close(tester);
  });

  // The host's phone has not read the lobby at the end board, a guest's has.
  for (final viewer in ['Ana', 'Ben']) {
    for (final what in ['is there', 'has dropped', 'has left']) {
      testWidgets('$viewer sees the hill every phone sees when a friend $what '
          'at the end board', (tester) async {
        final s = await _atEnd(
          tester,
          viewer: viewer,
          lobby: (all) => [
            ...all.take(all.length - 1),
            if (what != 'has left')
              {...all.last, 'connected': what == 'is there'},
          ],
        );
        if (viewer == 'Ana') {
          await _hostPlaysAgain(tester, s);
        } else {
          _tableWaits(s, host: false);
          s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
          await _begun(tester);
        }
        expect(_sky(tester).homes, List.filled(6, HouseLight.lit));
        await s.close(tester);
      });
    }
  }

  testWidgets('the table stands up, bottom first, as its ground comes in over '
      'the hill, and both are whole at the end', (tester) async {
    final s = await _atEnd(tester);
    await _hostPlaysAgain(tester, s);
    final scope = tester
        .widgetList<ChangeScope>(
          find.ancestor(
            of: find.byType(AtTableScreen),
            matching: find.byType(ChangeScope),
          ),
        )
        .first;
    final parts = scope.change!.runs(['top', 'foot'], leaving: false);
    expect(parts.map((run) => run?.beat.move), everyElement(PartMove.fold));
    expect(parts.last!.at(1), 1);
    double shown(int part) => parts[part]!.at(scope.clock.value);
    expect((scope.ground!.value, shown(0), shown(1)), (0, 0, 0));
    await tester.pump(Motion.homeStand + Motion.cardStand ~/ 2);
    expect(scope.ground!.value, inExclusiveRange(0, 1));
    expect(shown(0), inExclusiveRange(0, shown(1)));
    await tester.pump(Motion.playAgain - Motion.homeStand - _ms * 130);
    expect(scope.ground!.value, greaterThan(0.99));
    expect(shown(0), greaterThan(0.9));
    await s.close(tester);
  });

  /// The end board's own screen in the change.
  Iterable<(Object, Rect, double)> leaving(WidgetTester tester) =>
      tester.allRenderObjects.whereType<RenderPartedScreen>().first.drawnParts;

  for (final viewer in ['Ana', 'Ben']) {
    testWidgets('$viewer\'s Play again keeps its words on its paper as it '
        'folds', (tester) async {
      final s = await _atEnd(tester, viewer: viewer);
      if (viewer == 'Ana') {
        await _hostPlaysAgain(tester, s);
      } else {
        _tableWaits(s, host: false);
        s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
        await _begun(tester);
      }
      await tester.pump(_ms * 100);
      final names = [for (final (name, _, _) in leaving(tester)) name];
      expect(names, contains(ScreenPart.foot));
      expect(names, isNot(contains(ScreenPart.words)));
      await tester.pump(Motion.fold - _ms * 90);
      expect(leaving(tester), isEmpty, reason: 'down as one');
      await s.close(tester);
    });
  }

  testWidgets('the reveal stands still on a board that is leaving', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final results = recordedResults('results');
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_voting_locked'),
      learned: Cue.values.toSet(),
      before: (s) => s.answerResults(results),
    );
    await s.settle(tester);
    s.answerMe(resultsMeFor(results, viewer: 'Ben', host: 'Ana'));
    s.resume();
    // Into the reveal, which starts once the vote's end is over.
    final inReveal = Motion.voteEnds + _ms * 1600;
    for (var t = Duration.zero; t < inReveal; t += _ms * 50) {
      await tester.pump(_ms * 50);
    }
    _answerAgain(s, (all) => all);
    _tableWaits(s, host: false);
    s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
    await _begun(tester);
    double at() => tester
        .widget<RevealDim>(find.byType(RevealDim, skipOffstage: false).first)
        .driver
        .clock
        .value;
    final then = at();
    expect(then, inExclusiveRange(0, 1));
    await tester.pump(_ms * 200);
    expect(at(), then);
    await s.close(tester);
  });

  testWidgets('the end board\'s sunset goes with its ground', (tester) async {
    final s = await _atEnd(tester);
    double sunset() => tester
        .element(find.byType(EndDawnSky))
        .findAncestorWidgetOfExactType<FadeTransition>()!
        .opacity
        .value;
    await _hostPlaysAgain(tester, s);
    await tester.pump(Motion.groundFade ~/ 2);
    expect(sunset(), inExclusiveRange(0.05, 0.95));
    await tester.pump(Motion.groundFade ~/ 2);
    expect(sunset(), closeTo(0, 0.001));
    await s.close(tester);
  });

  testWidgets('with reduce motion it is a cut', (tester) async {
    final s = await _atEnd(tester, still: true);
    await _hostPlaysAgain(tester, s);
    expect(find.byType(SkyStage), findsNothing);
    expect(find.byType(EndBoardView), findsNothing);
    await s.close(tester);
  });

  // A finger already down on the board's own Leave is that board's press, not
  // the table's: it is not asked about here.
  for (final (name, early) in [
    (CommonCopy.leave, false),
    (EndCopy.playAgain, false),
    (EndCopy.playAgain, true),
  ]) {
    testWidgets('a guest whose finger comes to $name just after the host '
        'plays again${early ? ', or was on it,' : ''} presses nothing at the '
        'table', (tester) async {
      final s = await _atEnd(tester, viewer: 'Ben');
      final at = tester.getCenter(find.text(name).last);
      final finger = early ? await tester.startGesture(at) : null;
      _tableWaits(s, host: false);
      s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
      await _begun(tester);
      final sent = s.http.requests.where((r) => r.method != 'GET').length;
      await finger?.up();
      await tester.pump(_ms * 100);
      await pressAtLikeAFinger(tester, at);
      await tester.pump(_ms * 20);
      expect(s.http.requests.where((r) => r.method != 'GET').length, sent);
      expect(find.text(TableCopy.stay), findsNothing);
      await s.close(tester);
    });
  }
}
