import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/shell/table_changes.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/live_controls.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/said.dart';
import '../../../helpers/shell_setup.dart';

// The end board's Leave once the player was told it is "Not sent.": any tap
// of theirs but Leave and reading What happened ends it, and 02 shows it when
// the table moves on under it. 02's and 03's: `table_taps_stay_test.dart`.

/// Backoff out of the way: only a sign that the line is back sends again.
const _signsOnly = HealTiming(
  firstRetry: Duration(hours: 1),
  maxRetry: Duration(hours: 1),
);
const _second = Duration(seconds: 1);
const _moment = Duration(milliseconds: 50);

final _story = {
  EndCopy.whatHappened,
  EndCopy.backToResult,
}.map((w) => '$w').toSet();

String _code(ShellSetup s) => s.me['lobby_code'] as String;
String _leave(ShellSetup s) => '/lobbies/${_code(s)}/leave/';

int _leaves(ShellSetup s) => s.http.requests
    .where((r) => r.method == 'POST' && r.path == _leave(s))
    .length;

Future<void> _wait(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds; i++) {
    await tester.pump(_second);
  }
}

/// [viewer]'s settled end board (Ana hosts), its Leave told lost; with
/// [again] a sign of the line has made it busy since.
Future<ShellSetup> _toldLost(
  WidgetTester tester,
  String viewer, {
  bool again = false,
}) async {
  final results = recordedResults('results');
  final s = await ShellSetup.pump(
    tester,
    resultsMeFor(results, viewer: viewer, host: 'Ana'),
    learned: Cue.values.toSet(),
    healTiming: _signsOnly,
    timesOut: true,
    before: (s) => s.answerResults(results),
  );
  await s.settle(tester);
  s.socket(connected: true);
  await tester.pump();
  s.http
    ..answer('POST', '/lobbies/${_code(s)}/play-again/', s.playedAgain())
    ..answer('POST', '/lobbies/${_code(s)}/again/', {
      'again': true,
    }, offContract: true)
    ..answer('POST', _leave(s), ContractSamples.map('http/lobby/left'))
    ..hold(method: 'POST', path: _leave(s));
  await pressLikeAFinger(tester, find.text(EndCopy.leave).first);
  await _wait(tester, 11);
  expect(said(BannerCopy.notSent), findsOneWidget);
  if (again) {
    s.networkBack();
    await tester.pump(_moment);
    await tester.pump(_moment);
    expect(said(BannerCopy.notSent), findsNothing);
  }
  return s;
}

Future<int> _leavesFrom(WidgetTester tester, ShellSetup s, int sent) async {
  s.networkBack();
  await _wait(tester, 5);
  s.networkBack();
  await _wait(tester, 25);
  return _leaves(s) - sent;
}

Future<void> _close(WidgetTester tester, ShellSetup s) async {
  await s.close(tester);
  await _wait(tester, 11);
}

/// The host has played again: this phone, a guest, goes to 02.
Future<void> _hostPlaysAgain(WidgetTester tester, ShellSetup s) async {
  s
    ..answerLobby(_code(s))
    ..answerTable(
      serverMyTable(code: _code(s), gameId: s.gameId, phase: 'results'),
    );
  s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));
  await s.settle(tester);
  // The change starts with the event's answer, inside that settle.
  await tester.pump(TableChanges.playAgain.length);
  expect(find.byType(EndBoardView), findsNothing);
  expect(s.screenOn(tester), AppScreen.table);
}

void main() {
  for (final again in [false, true]) {
    final state = again ? 'busy again' : 'shown lost';
    for (final (who, viewer) in [('the host', 'Ana'), ('a guest', 'Ben')]) {
      testWidgets('the end board, $who, a Leave told lost and $state: every '
          'live control but Leave and What happened ends it', (tester) async {
        final first = await _toldLost(tester, viewer, again: again);
        final controls = [
          for (final control in liveControls(tester))
            if (control.words != EndCopy.leave &&
                control.words != BannerCopy.tryAgain &&
                !_story.contains(control.words))
              control,
        ];
        await _close(tester, first);
        expect(controls, isNotEmpty);
        final went = <String>[];
        for (final control in controls) {
          final s = await _toldLost(tester, viewer, again: again);
          final sent = _leaves(s);
          await pressControl(tester, control);
          await tester.pump(_moment);
          final after = await _leavesFrom(tester, s, sent);
          if (after > 0) went.add('${control.words} ($after)');
          await _close(tester, s);
        }
        expect(went, isEmpty, reason: 'Leaves sent after a tap to stay');
      });

      testWidgets('the end board, $who, a Leave told lost and $state: reading '
          'What happened and going back does not end it', (tester) async {
        final s = await _toldLost(tester, viewer, again: again);
        final sent = _leaves(s);
        LiveControl story() =>
            liveControls(tester).firstWhere((c) => _story.contains(c.words));
        await pressControl(tester, story());
        await s.settle(tester);
        await pressControl(tester, story());
        await s.settle(tester);
        expect(await _leavesFrom(tester, s, sent), greaterThan(0));
        await _close(tester, s);
      });
    }

    testWidgets('the host\'s Play again on a Leave told lost and $state goes '
        'at that tap', (tester) async {
      final s = await _toldLost(tester, 'Ana', again: again);
      s
        ..answerLobby(_code(s))
        ..answerTable(
          serverMyTable(
            code: _code(s),
            isHost: true,
            gameId: s.gameId,
            phase: 'results',
          ),
        );
      await pressLikeAFinger(tester, find.text(EndCopy.playAgain).first);
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      await _close(tester, s);
    });
  }

  testWidgets('a lost Leave carried to 02 by the host\'s Play again is shown '
      'there, "Not sent." with Try again, and Try again sends it', (
    tester,
  ) async {
    final s = await _toldLost(tester, 'Ben');
    final sent = _leaves(s);
    await _hostPlaysAgain(tester, s);
    expect(said(BannerCopy.notSent), findsOneWidget);
    expect(find.text(BannerCopy.tryAgain), findsOneWidget);
    expect(_leaves(s), sent + 1, reason: 'the event heard, not the screen');
    s.http
      ..stopHolding(method: 'POST', path: _leave(s))
      ..answerEach(
        method: 'POST',
        path: _leave(s),
        answer: (_) => s
          ..answerTable(ContractSamples.map('http/lobby/my_table_none'))
          ..answerHome(),
      );
    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    await s.settle(tester);
    expect(_leaves(s), sent + 2);
    expect(s.screenOn(tester), AppScreen.join);
    await _close(tester, s);
  });

  testWidgets('carried to 02, a lost Leave goes by itself when the line is '
      'back, and a tap to stay ends it', (tester) async {
    for (final stays in [false, true]) {
      final s = await _toldLost(tester, 'Ben');
      await _hostPlaysAgain(tester, s);
      final sent = _leaves(s);
      if (stays) {
        await pressControl(tester, (words: TableCopy.share, nth: 0));
        await tester.pump();
        expect(said(BannerCopy.notSent), findsNothing);
      }
      expect(await _leavesFrom(tester, s, sent), stays ? 0 : greaterThan(0));
      await _close(tester, s);
    }
  });
}
