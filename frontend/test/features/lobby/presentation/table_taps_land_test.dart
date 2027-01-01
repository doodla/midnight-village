import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/live_game_setup.dart' show recordedMe;
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/said.dart';
import '../../../helpers/table_setup.dart';

// 02's own taps on a line that drops: a Leave or a Start with no answer goes
// again by itself until the server has it (`TableSendings`), once, nobody
// tapping; and what stops each of them. Recorded answers; the line is what
// the test says it is.

/// Backoff out of the way: only a sign that the line is back sends again.
const _signsOnly = HealTiming(
  firstRetry: Duration(hours: 1),
  maxRetry: Duration(hours: 1),
);

enum _Sign { network, socket, backoff }

const _second = Duration(seconds: 1);

String _start(TableSetup s) => '/onuw/lobbies/${s.code}/start/';
String _leave(TableSetup s) => '/lobbies/${s.code}/leave/';

/// The host, Ana, at her table of five; the deal answers.
Future<TableSetup> _host(
  WidgetTester tester, {
  HealTiming timing = const HealTiming(),
}) async {
  final s = await TableSetup.pump(
    tester,
    lobby: v2Lobby('detail_auto_deck_5'),
    viewer: 'Ana',
    healTiming: timing,
  );
  s.http.answer(
    'POST',
    _start(s),
    ContractSamples.map('http/game/started_with_look'),
    status: 201,
  );
  s.http.answer('POST', _leave(s), ContractSamples.map('http/lobby/left'));
  s.answerGame(recordedMe('me_look_stage'));
  return s;
}

/// A guest, Ben, at the same table; a leave answers.
Future<TableSetup> _guest(
  WidgetTester tester, {
  HealTiming timing = const HealTiming(),
}) async {
  final s = await TableSetup.pump(
    tester,
    lobby: v2Lobby('detail_auto_deck_5'),
    viewer: 'Ben',
    healTiming: timing,
  );
  s.http.answer('POST', _leave(s), ContractSamples.map('http/lobby/left'));
  return s;
}

Future<void> _tapStart(WidgetTester tester) async {
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await tester.pump();
}

Future<void> _tapLeave(WidgetTester tester) async {
  await tester.ensureVisible(find.text(CommonCopy.leave).last);
  await tester.pump();
  await pressLikeAFinger(tester, find.text(CommonCopy.leave).last);
  await tester.pump();
}

Future<void> _wait(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds; i++) {
    await tester.pump(_second);
  }
}

/// The table as [change] leaves it: what the next read of the lobby says.
Map<String, dynamic> _table(Map<String, Object?> change) =>
    withValues(v2Lobby('detail_auto_deck_5'), change);

/// The table with its last guest gone.
Map<String, dynamic> _oneFewer() {
  final body = v2Lobby('detail_auto_deck_5');
  (body['players'] as List).removeLast();
  return body;
}

/// `/me/table/` and the lobby as the server has them once it has dealt.
void _dealt(TableSetup s, {bool isHost = true}) {
  s.http
    ..answer('GET', '/lobbies/${s.code}/', _table({'status': 'in_game'}))
    ..answer(
      'GET',
      '/me/table/',
      serverMyTable(
        code: s.code,
        status: 'in_game',
        isHost: isHost,
        gameId: recordedMe('me_look_stage')['game_id'] as String,
        phase: 'night',
      ),
    );
}

void main() {
  for (final hangs in [true, false]) {
    for (final sign in _Sign.values) {
      final how = hangs ? 'hangs' : 'fails at once';
      final back = switch (sign) {
        _Sign.network => 'the network returns',
        _Sign.socket => 'the socket opens again',
        _Sign.backoff => 'nothing says the line is back',
      };

      Future<void> lost(
        WidgetTester tester,
        TableSetup s,
        String path,
        Future<void> Function() tap,
      ) async {
        final line = s.http.hold(method: 'POST', path: path);
        await tap();
        await tester.pump(const Duration(milliseconds: 50));
        expect(line.length, 1, reason: 'the first one left on the tap');
        if (!hangs) line.lose();
        s.http.stopHolding(method: 'POST', path: path);
        if (path == _start(s)) {
          s.http.answerEach(
            method: 'POST',
            path: path,
            answer: (_) => _dealt(s),
          );
        }
        await tester.pump(const Duration(milliseconds: 50));
        switch (sign) {
          case _Sign.network:
            expect(s.count('POST', path), 1);
            s.networkBack();
            await tester.pump(const Duration(milliseconds: 50));
          case _Sign.socket:
            // Reconnect can now finish within the tap itself. Drop the line
            // with the first sending outstanding or waiting to retry.
            await s.dropLobbySocket();
            await _wait(tester, 4);
          case _Sign.backoff:
            await _wait(tester, hangs ? 12 : 2);
        }
        await s.settle(tester);
        expect(s.count('POST', path), 2, reason: 'once more, and landed');
        await _wait(tester, 12);
        expect(s.count('POST', path), 2, reason: 'nothing after it landed');
        expect(said(BannerCopy.notSent), findsNothing);
      }

      final timing = sign == _Sign.backoff ? const HealTiming() : _signsOnly;

      testWidgets('a Leave whose first sending $how lands by itself when '
          '$back', (tester) async {
        final s = await _guest(tester, timing: timing);
        // The server takes the one that gets there, not the one lost.
        await lost(tester, s, _leave(s), () async {
          await _tapLeave(tester);
          s.offTheTableOnceLeft(s.code);
        });
        expect(find.text(JoinCopy.startTable), findsOneWidget);
        await s.close(tester);
      });

      testWidgets('a Start whose first sending $how lands by itself when '
          '$back', (tester) async {
        final s = await _host(tester, timing: timing);
        await lost(tester, s, _start(s), () => _tapStart(tester));
        expect(find.byType(AtTableScreen), findsNothing);
        expect(find.byType(TableShell), findsOneWidget);
        await s.close(tester);
      });
    }
  }

  testWidgets('on a healthy line a Leave is one request and a Start is one, '
      'with no read before either', (tester) async {
    final s = await _guest(tester);
    s.offTheTableOnceLeft(s.code);
    final asked = s.count('GET', '/me/table/');
    await _tapLeave(tester);
    expect(s.count('POST', _leave(s)), 1, reason: 'in the tap itself');
    expect(s.count('GET', '/me/table/'), asked);
    await s.settle(tester);
    await _wait(tester, 15);
    expect(s.count('POST', _leave(s)), 1);
    await s.close(tester);

    final h = await _host(tester);
    final reads = h.count('GET', '/lobbies/${h.code}/');
    await _tapStart(tester);
    await h.settle(tester);
    expect(h.count('POST', _start(h)), 1);
    expect(h.count('GET', '/lobbies/${h.code}/'), reads);
    await h.close(tester);
  });

  testWidgets('"Not sent." after ten seconds, still going: the line back, '
      'the button is busy again and the Leave lands with no tap', (
    tester,
  ) async {
    final s = await _guest(tester);
    final line = s.http.hold(method: 'POST', path: _leave(s));
    await _tapLeave(tester);
    await _wait(tester, 9);
    expect(said(BannerCopy.notSent), findsNothing);
    await _wait(tester, 2);
    expect(said(BannerCopy.notSent), findsOneWidget);
    expect(find.text(BannerCopy.tryAgain), findsOneWidget);
    await _wait(tester, 20);
    expect(said(BannerCopy.notSent), findsOneWidget);

    s.networkBack();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
    expect(said(BannerCopy.notSent), findsNothing);
    s.offTheTableOnceLeft(s.code);
    s.http.answer('GET', '/me/table/', {'table': null});
    line.release(line.length - 1);
    await s.settle(tester);
    expect(find.text(JoinCopy.startTable), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a Leave nothing answers goes at most every ten seconds, never '
      'in a storm', (tester) async {
    final s = await _guest(tester);
    s.http.hold(method: 'POST', path: _leave(s));
    await _tapLeave(tester);
    await _wait(tester, 120);
    expect(s.count('POST', _leave(s)), inInclusiveRange(6, 12));
    await s.close(tester);
  });

  testWidgets('a hanging "where do I sit" does not hold the player once the '
      'line is back', (tester) async {
    final s = await _guest(tester, timing: _signsOnly);
    final line = s.http.hold(method: 'POST', path: _leave(s));
    final where = s.http.hold(method: 'GET', path: '/me/table/');
    await _tapLeave(tester);
    line.lose();
    await _wait(tester, 3);
    expect(where.length, greaterThan(0), reason: 'asked, and hanging');
    s.http.stopHolding(method: 'POST', path: _leave(s));
    s.offTheTableOnceLeft(s.code);
    s.networkBack();
    await _wait(tester, 2);
    expect(s.count('POST', _leave(s)), 2);
    await tester.pump(const Duration(milliseconds: 50));
    where.release(where.length - 1);
    await s.settle(tester);
    expect(find.text(JoinCopy.startTable), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('news on the table\'s socket sends a Leave that hangs once '
      'more', (tester) async {
    final s = await _guest(tester, timing: _signsOnly);
    s.http.hold(method: 'POST', path: _leave(s));
    await _tapLeave(tester);
    await _wait(tester, 3);
    expect(s.count('POST', _leave(s)), 1);
    s.event(ContractSamples.map('ws/lobby/lobby_update_joined'));
    await _wait(tester, 1);
    expect(s.count('POST', _leave(s)), 2);
    await s.close(tester);
  });

  group('a Start the server took, its answer lost:', () {
    testWidgets('a new tap on Start after "Not sent." is refused, and goes '
        'to that game', (tester) async {
      final s = await _host(tester, timing: _signsOnly);
      s.http.hold(method: 'POST', path: _start(s));
      await _tapStart(tester);
      await _wait(tester, 11);
      expect(said(BannerCopy.notSent), findsOneWidget);
      _dealt(s);
      s.http
        ..stopHolding(method: 'POST', path: _start(s))
        ..answer(
          'POST',
          _start(s),
          ContractSamples.map('http/game/start_not_waiting'),
          status: 400,
        );
      await _tapStart(tester);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(s.count('POST', _start(s)), 2);
      final lobby = s.container(tester).read(lobbyProvider(s.code)).value;
      expect(lobby?.dealRefused, isNull);
      await s.settle(tester);
      expect(find.byType(TableShell), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('the next sending reads the table, finds the game on and '
        'goes there; no second deal is asked for', (tester) async {
      final s = await _host(tester, timing: _signsOnly);
      final line = s.http.hold(method: 'POST', path: _start(s));
      await _tapStart(tester);
      _dealt(s);
      line.lose();
      await tester.pump();
      s.networkBack();
      await s.settle(tester);
      expect(s.count('POST', _start(s)), 1);
      expect(find.byType(AtTableScreen), findsNothing);
      expect(said(BannerCopy.notSent), findsNothing);
      await s.close(tester);
    });

    testWidgets('a copy refused because the game is on is settled by reading '
        'where the phone sits, not by the words', (tester) async {
      final s = await _host(tester, timing: _signsOnly);
      final line = s.http.hold(method: 'POST', path: _start(s));
      await _tapStart(tester);
      line.lose();
      await tester.pump();
      // The first copy lands between this one's read and its sending.
      s.http
        ..stopHolding(method: 'POST', path: _start(s))
        ..answer(
          'POST',
          _start(s),
          ContractSamples.map('http/game/start_not_waiting'),
          status: 400,
        )
        ..answerEach(method: 'POST', path: _start(s), answer: (_) => _dealt(s));
      s.networkBack();
      await s.settle(tester);
      expect(s.count('POST', _start(s)), 2);
      expect(find.byType(AtTableScreen), findsNothing);
      expect(find.text(BannerCopy.lobbyClosed), findsNothing);
      await s.close(tester);
    });
  });

  group('a Start with no answer deals nothing the host did not mean:', () {
    /// The deal is lost, the table is [body] when the line is back.
    Future<TableSetup> changed(
      WidgetTester tester,
      Map<String, dynamic> body,
    ) async {
      final s = await _host(tester, timing: _signsOnly);
      final line = s.http.hold(method: 'POST', path: _start(s));
      await _tapStart(tester);
      line.lose();
      await tester.pump();
      s.http.stopHolding(method: 'POST', path: _start(s));
      s.serverAt(body);
      s.networkBack();
      await s.settle(tester);
      return s;
    }

    testWidgets('a player left meanwhile: not dealt; "Not sent." over the '
        'table as it is now, and Try again deals that', (tester) async {
      final s = await changed(tester, _oneFewer());
      expect(s.count('POST', _start(s)), 1);
      expect(find.byType(AtTableScreen), findsOneWidget);
      expect(said(BannerCopy.notSent), findsOneWidget);
      s.networkBack();
      await _wait(tester, 20);
      expect(s.count('POST', _start(s)), 1, reason: 'never by itself');
      await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
      await s.settle(tester);
      expect(s.count('POST', _start(s)), 2);
      expect(find.byType(AtTableScreen), findsNothing);
      await s.close(tester);
    });

    testWidgets('the settings changed meanwhile: not dealt', (tester) async {
      final settings =
          v2Lobby('detail_auto_deck_5')['settings'] as Map<String, dynamic>;
      final s = await changed(
        tester,
        _table({
          'settings': {...settings, 'discussion_seconds': 60},
        }),
      );
      expect(s.count('POST', _start(s)), 1);
      expect(said(BannerCopy.notSent), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('another player is the host by now: not dealt, and nothing is '
        'said on what is now a guest\'s phone', (tester) async {
      final s = await changed(
        tester,
        _table({
          'host': {'id': 42, 'display_name': 'Ben'},
        }),
      );
      expect(s.count('POST', _start(s)), 1);
      expect(said(BannerCopy.notSent), findsNothing);
      await s.close(tester);
    });

    testWidgets('the host opens the deck: nothing more goes by itself', (
      tester,
    ) async {
      final s = await _host(tester);
      final line = s.http.hold(method: 'POST', path: _start(s));
      await _tapStart(tester);
      line.lose();
      await tester.pump();
      await pressLikeAFinger(tester, find.text(TableCopy.editDeck));
      await s.settle(tester);
      expect(find.byType(AtTableScreen), findsNothing);
      final sent = s.count('POST', _start(s));
      s.networkBack();
      await _wait(tester, 30);
      expect(s.count('POST', _start(s)), sent);
      await s.close(tester);
    });

    testWidgets('the host opens the deck while a copy is reading the table: '
        'that copy is not sent either', (tester) async {
      final s = await _host(tester, timing: _signsOnly);
      final line = s.http.hold(method: 'POST', path: _start(s));
      await _tapStart(tester);
      line.lose();
      await tester.pump();
      s.http.stopHolding(method: 'POST', path: _start(s));
      final read = s.http.hold(method: 'GET', path: '/lobbies/${s.code}/');
      s.networkBack();
      await tester.pump();
      expect(read.length, greaterThan(0), reason: 'the copy reads first');
      await pressLikeAFinger(tester, find.text(TableCopy.editDeck));
      await s.settle(tester);
      s.http.stopHolding(method: 'GET', path: '/lobbies/${s.code}/');
      for (var i = 0; i < read.length; i++) {
        read.release(i);
      }
      await s.settle(tester);
      expect(s.count('POST', _start(s)), 1);
      expect(find.byType(TableShell), findsOneWidget);
      await _wait(tester, 10);
      await s.close(tester);
    });

    testWidgets('a minute after the tap nothing more goes: "Not sent." '
        'stands', (tester) async {
      final s = await _host(tester);
      s.http.hold(method: 'POST', path: _start(s));
      await _tapStart(tester);
      await _wait(tester, 75);
      final sent = s.count('POST', _start(s));
      expect(sent, greaterThan(3));
      s.http.stopHolding(method: 'POST', path: _start(s));
      s.networkBack();
      await _wait(tester, 30);
      expect(s.count('POST', _start(s)), sent);
      expect(said(BannerCopy.notSent), findsOneWidget);
      await s.close(tester);
    });
  });

  group('a Leave with no answer stops', () {
    testWidgets('when the host deals: the phone is in the game and nothing '
        'takes it out', (tester) async {
      final s = await _guest(tester);
      final line = s.http.hold(method: 'POST', path: _leave(s));
      await _tapLeave(tester);
      line.lose();
      await tester.pump();
      s.answerGame(recordedMe('me_look_stage'));
      _dealt(s, isHost: false);
      s.event({
        ...ContractSamples.map('ws/lobby/game_started'),
        'game_id': recordedMe('me_look_stage')['game_id'],
      });

      await s.settle(tester);
      expect(find.byType(AtTableScreen), findsNothing);
      final sent = s.count('POST', _leave(s));
      s.networkBack();
      await _wait(tester, 30);
      expect(s.count('POST', _leave(s)), sent);
      await s.close(tester);
    });

    testWidgets('when the host goes on with the table: Start after a lost '
        'Leave means staying', (tester) async {
      final s = await _host(tester);
      final line = s.http.hold(method: 'POST', path: _leave(s));
      await _tapLeave(tester);
      await s.settle(tester);
      await _tapLeave(tester);
      expect(line.length, 1);
      await _wait(tester, 11);
      expect(said(BannerCopy.notSent), findsOneWidget);
      await _tapStart(tester);
      await s.settle(tester);
      final sent = s.count('POST', _leave(s));
      s.networkBack();
      await _wait(tester, 30);
      expect(s.count('POST', _leave(s)), sent);
      expect(s.count('POST', _start(s)), 1);
      await s.close(tester);
    });
  });
}
