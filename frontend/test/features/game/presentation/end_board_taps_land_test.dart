import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/said.dart';
import '../../../helpers/shell_setup.dart';

// The end board's Play again and Leave on a line that drops: with no answer
// they go again by themselves until the server has them (`TableSendings`),
// once, nobody tapping; and what stops them. Recorded answers; the line is
// what the test says it is.

/// Backoff out of the way: only a sign that the line is back sends again.
const _signsOnly = HealTiming(
  firstRetry: Duration(hours: 1),
  maxRetry: Duration(hours: 1),
);

enum _Sign { network, socket, backoff }

const _second = Duration(seconds: 1);
const _moment = Duration(milliseconds: 50);

String _again(ShellSetup s) => '/lobbies/${s.me['lobby_code']}/play-again/';
String _leave(ShellSetup s) => '/lobbies/${s.me['lobby_code']}/leave/';

int _posts(ShellSetup s, String path) =>
    s.http.requests.where((r) => r.method == 'POST' && r.path == path).length;

/// [viewer]'s settled end board; Ana hosts.
Future<ShellSetup> _board(
  WidgetTester tester, {
  required String viewer,
  HealTiming timing = const HealTiming(),
}) async {
  final results = recordedResults('results');
  final s = await ShellSetup.pump(
    tester,
    resultsMeFor(results, viewer: viewer, host: 'Ana'),
    learned: Cue.values.toSet(),
    healTiming: timing,
    timesOut: true,
    before: (s) => s.answerResults(results),
  );
  await s.settle(tester);
  s.socket(connected: true);
  await tester.pump();
  s.http
    ..answer('POST', _again(s), s.playedAgain())
    ..answer('POST', _leave(s), ContractSamples.map('http/lobby/left'));
  return s;
}

/// The server has the table waiting for its next deal.
void _reopened(ShellSetup s, {bool host = true}) {
  s
    ..answerLobby(s.me['lobby_code'] as String)
    ..answerTable(
      serverMyTable(
        code: s.me['lobby_code'] as String,
        isHost: host,
        gameId: s.gameId,
        phase: 'results',
      ),
    );
}

/// The server has this phone at no table.
void _offTheTable(ShellSetup s) => s
  ..answerTable(ContractSamples.map('http/lobby/my_table_none'))
  ..answerHome();

Future<void> _tap(WidgetTester tester, String words) async {
  await pressLikeAFinger(tester, find.text(words).first);
  await tester.pump();
}

Future<void> _wait(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds; i++) {
    await tester.pump(_second);
  }
}

void main() {
  for (final (tap, words, viewer, path, moved, screen) in [
    (
      'Play again',
      EndCopy.playAgain,
      'Ana',
      _again,
      (ShellSetup s) => _reopened(s),
      AppScreen.table,
    ),
    ('Leave', EndCopy.leave, 'Ben', _leave, _offTheTable, AppScreen.join),
  ]) {
    for (final hangs in [true, false]) {
      for (final sign in _Sign.values) {
        final how = hangs ? 'hangs' : 'fails at once';
        final back = switch (sign) {
          _Sign.network => 'the network returns',
          _Sign.socket => 'the socket opens again',
          _Sign.backoff => 'nothing says the line is back',
        };
        testWidgets('a $tap whose first sending $how lands by itself when '
            '$back', (tester) async {
          final s = await _board(
            tester,
            viewer: viewer,
            timing: sign == _Sign.backoff ? const HealTiming() : _signsOnly,
          );
          final at = path(s);
          if (sign == _Sign.socket) {
            s.socket(connected: false);
            await tester.pump();
          }
          final line = s.http.hold(method: 'POST', path: at);
          await _tap(tester, words);
          await tester.pump(_moment);
          expect(line.length, 1, reason: 'the first one left on the tap');
          if (!hangs) line.lose();
          s.http
            ..stopHolding(method: 'POST', path: at)
            ..answerEach(method: 'POST', path: at, answer: (_) => moved(s));
          await tester.pump(_moment);
          switch (sign) {
            case _Sign.network:
              expect(_posts(s, at), 1);
              s.networkBack();
            case _Sign.socket:
              await _wait(tester, 3);
              expect(_posts(s, at), 1);
              s.socket(connected: true);
            case _Sign.backoff:
              await _wait(tester, hangs ? 12 : 2);
          }
          await s.settle(tester);
          expect(_posts(s, at), 2, reason: 'once more, and landed');
          expect(s.screenOn(tester), screen);
          await _wait(tester, 12);
          expect(_posts(s, at), 2, reason: 'nothing after it landed');
          expect(said(BannerCopy.notSent), findsNothing);
          await s.close(tester);
        });
      }
    }
  }

  testWidgets('a Play again nothing answered for ten seconds: "Not sent." and '
      'Try again; the line back, it is busy again and lands with no tap', (
    tester,
  ) async {
    final s = await _board(tester, viewer: 'Ana', timing: _signsOnly);
    s.http.hold(method: 'POST', path: _again(s));
    await _tap(tester, EndCopy.playAgain);
    await _wait(tester, 9);
    expect(said(BannerCopy.notSent), findsNothing);
    await _wait(tester, 2);
    expect(said(BannerCopy.notSent), findsOneWidget);
    expect(find.text(BannerCopy.tryAgain), findsOneWidget);

    s.networkBack();
    await tester.pump(_moment);
    await tester.pump(_moment);
    expect(said(BannerCopy.notSent), findsNothing);
    expect(
      tester.widget<PrimaryButton>(find.byType(PrimaryButton).last).busy,
      isTrue,
    );
    s.http.stopHolding(method: 'POST', path: _again(s));
    _reopened(s);
    s.networkBack();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.table);
    await _wait(tester, 10);
    await s.close(tester);
  });

  testWidgets('a Play again the server took, its answer lost, and the next '
      'game dealt: the copy is refused, the table read, and the phone is in '
      'that game without a word', (tester) async {
    final s = await _board(tester, viewer: 'Ana', timing: _signsOnly);
    final line = s.http.hold(method: 'POST', path: _again(s));
    await _tap(tester, EndCopy.playAgain);
    line.lose();
    await tester.pump(_moment);
    final next = withValues(recordedMe('me_look_stage'), {
      'game_id': '00000000-0000-4000-a000-000000000099',
    });
    s.http
      ..stopHolding(method: 'POST', path: _again(s))
      ..answer(
        'POST',
        _again(s),
        ContractSamples.map('http/lobby/play_again_not_finished'),
        status: 409,
      )
      ..answer('GET', '/onuw/games/${next['game_id']}/me/', next);
    s.answerTable(
      serverMyTable(
        code: s.me['lobby_code'] as String,
        status: 'in_game',
        isHost: true,
        gameId: next['game_id'] as String,
      ),
    );
    s.networkBack();
    await s.settle(tester);
    expect(_posts(s, _again(s)), 2);
    expect(s.screenOn(tester), isNot(AppScreen.end));
    expect(said(BannerCopy.notSent), findsNothing);
    await s.close(tester);
  });

  for (final (what, hangs, sent) in [
    ('the read before the copy finds no table', false, 1),
    ('that read hangs and the copy finds no table', true, 2),
  ]) {
    testWidgets(
      'the last to leave, whose first Leave closed the table with its '
      'answer lost: $what, and nothing is said',
      (tester) async {
        final s = await _board(tester, viewer: 'Ben', timing: _signsOnly);
        final line = s.http.hold(method: 'POST', path: _leave(s));
        await _tap(tester, EndCopy.leave);
        line.lose();
        await tester.pump(_moment);
        s.http
          ..stopHolding(method: 'POST', path: _leave(s))
          ..answer(
            'POST',
            _leave(s),
            ContractSamples.load('http/lobby/leave_not_found'),
            status: 404,
          );
        _offTheTable(s);
        final read = s.http.hold(method: 'GET', path: '/me/table/');
        if (!hangs) s.http.stopHolding(method: 'GET', path: '/me/table/');
        s.networkBack();
        await _wait(tester, 3);
        read.releaseAll();
        await s.settle(tester);
        expect(_posts(s, _leave(s)), sent);
        expect(s.screenOn(tester), AppScreen.join);
        expect(find.text(BannerCopy.tableClosed), findsNothing);
        expect(said(BannerCopy.notSent), findsNothing);
        await s.close(tester);
      },
    );
  }

  testWidgets('the next game was dealt with this player in it while their '
      'Leave was lost: no Leave goes, and the phone is in that game', (
    tester,
  ) async {
    final s = await _board(tester, viewer: 'Ben', timing: _signsOnly);
    final at = _leave(s);
    s.http.hold(method: 'POST', path: at);
    await _tap(tester, EndCopy.leave);
    await _wait(tester, 11);
    expect(said(BannerCopy.notSent), findsOneWidget);
    final sent = _posts(s, at);
    s.http
      ..stopHolding(method: 'POST', path: at)
      ..answerEach(method: 'POST', path: at, answer: (_) => _offTheTable(s));
    final dealt = withValues(recordedMe('me_look_stage'), {
      'game_id': 'the-next-game',
    });
    s
      ..answerLobby(s.me['lobby_code'] as String)
      ..answerTable(
        serverMyTable(
          code: s.me['lobby_code'] as String,
          status: 'in_game',
          gameId: 'the-next-game',
          phase: 'night',
        ),
      )
      ..http.answer('GET', '/onuw/games/the-next-game/me/', dealt);
    s.networkBack();
    await s.settle(tester);
    expect(_posts(s, at), sent);
    expect(s.screenOn(tester), AppScreen.yourCard);
    await s.close(tester);
    await _wait(tester, 11);
  });

  testWidgets('the table moved on by itself: the Play again stops', (
    tester,
  ) async {
    final s = await _board(tester, viewer: 'Ana');
    final line = s.http.hold(method: 'POST', path: _again(s));
    await _tap(tester, EndCopy.playAgain);
    line.lose();
    await tester.pump(_moment);
    _reopened(s);
    s.resume();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.table);
    final sent = _posts(s, _again(s));
    s.networkBack();
    await _wait(tester, 30);
    expect(_posts(s, _again(s)), sent);
    await s.close(tester);
  });

  testWidgets('a minute after the tap no Play again goes by itself: "Not '
      'sent." stands, and Try again still sends it', (tester) async {
    final s = await _board(tester, viewer: 'Ana');
    s.http.hold(method: 'POST', path: _again(s));
    await _tap(tester, EndCopy.playAgain);
    await _wait(tester, 75);
    final sent = _posts(s, _again(s));
    expect(sent, greaterThan(3));
    s.http.stopHolding(method: 'POST', path: _again(s));
    s.networkBack();
    await _wait(tester, 30);
    expect(_posts(s, _again(s)), sent);
    expect(said(BannerCopy.notSent), findsOneWidget);
    _reopened(s);
    await _tap(tester, BannerCopy.tryAgain);
    await s.settle(tester);
    expect(_posts(s, _again(s)), sent + 1);
    expect(s.screenOn(tester), AppScreen.table);
    await s.close(tester);
  });

  testWidgets('on a healthy line Play again is one request, and Leave is '
      'one', (tester) async {
    for (final (viewer, words, path, moved) in [
      ('Ana', EndCopy.playAgain, _again, (ShellSetup s) => _reopened(s)),
      ('Ben', EndCopy.leave, _leave, _offTheTable),
    ]) {
      final s = await _board(tester, viewer: viewer);
      s.http.answerEach(method: 'POST', path: path(s), answer: (_) => moved(s));
      await _tap(tester, words);
      await s.settle(tester);
      await _wait(tester, 15);
      expect(_posts(s, path(s)), 1);
      await s.close(tester);
    }
  });
}
