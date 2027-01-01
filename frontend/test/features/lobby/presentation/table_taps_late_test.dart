import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/live_controls.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/said.dart';
import '../../../helpers/shell_setup.dart';
import '../../../helpers/table_setup.dart';

// A Start or a Play again never happens long after its tap: a phone that
// sleeps while one of them waits for something (the lobby read before it, the
// settings before it, where the phone sits) sends nothing when it wakes. And a
// Leave that goes again takes nobody out of a game dealt since the tap.

const _signsOnly = HealTiming(
  firstRetry: Duration(hours: 1),
  maxRetry: Duration(hours: 1),
);
const _moment = Duration(milliseconds: 50);
const _second = Duration(seconds: 1);
const _table = '/me/table/';
const _asleep = Duration(minutes: 20);

String _start(TableSetup s) => '/onuw/lobbies/${s.code}/start/';

Future<TableSetup> _host(WidgetTester tester) async {
  final s = await TableSetup.pump(
    tester,
    lobby: v2Lobby('detail_auto_deck_5'),
    viewer: 'Ana',
    healTiming: _signsOnly,
  );
  s.http.answer(
    'POST',
    _start(s),
    ContractSamples.map('http/game/started_with_look'),
    status: 201,
  );
  s.answerGame(recordedMe('me_look_stage'));
  return s;
}

Future<void> _tapStart(WidgetTester tester) async {
  await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
  await tester.pump();
}

String _leave(TableSetup s) => '/lobbies/${s.code}/leave/';

/// Ben (a guest) on 02, his Leave told lost, and the line good again though
/// nothing has said so yet.
Future<TableSetup> _leaveLost(WidgetTester tester) async {
  final s = await TableSetup.pump(
    tester,
    lobby: v2Lobby('detail_auto_deck_5'),
    viewer: 'Ben',
    healTiming: _signsOnly,
  );
  s
    ..answerGame(recordedMe('me_look_stage'))
    ..http.answer('POST', _leave(s), ContractSamples.map('http/lobby/left'))
    ..http.hold(method: 'POST', path: _leave(s));
  await pressLikeAFinger(tester, find.text(CommonCopy.leave).last);
  for (var i = 0; i < 11; i++) {
    await tester.pump(_second);
  }
  expect(said(BannerCopy.notSent), findsOneWidget);
  s
    ..http.stopHolding(method: 'POST', path: _leave(s))
    ..offTheTableOnceLeft(s.code);
  return s;
}

/// The host has dealt with Ben in the game, and his phone heard nothing.
void _dealtWithBen(TableSetup s) => s.http
  ..answer(
    'GET',
    '/lobbies/${s.code}/',
    withValues(v2Lobby('detail_auto_deck_5'), {'status': 'in_game'}),
  )
  ..answer(
    'GET',
    _table,
    serverMyTable(
      code: s.code,
      status: 'in_game',
      gameId: recordedMe('me_look_stage')['game_id'] as String,
      phase: 'night',
    ),
  );

void _releaseAll(HeldReplies held) {
  for (var i = held.length - 1; i >= 0; i--) {
    held.release(i);
  }
}

void main() {
  testWidgets('asleep while the next copy of a Start reads the lobby: '
      'nothing is dealt on waking', (tester) async {
    final s = await _host(tester);
    final line = s.http.hold(method: 'POST', path: _start(s));
    await _tapStart(tester);
    line.lose();
    await tester.pump(_moment);
    s.http.stopHolding(method: 'POST', path: _start(s));
    final lobby = '/lobbies/${s.code}/';
    final read = s.http.hold(method: 'GET', path: lobby);
    s.networkBack();
    await tester.pump(_moment);
    expect(read.length, 1, reason: 'the copy reads first');

    s.slept = _asleep;
    s.http.stopHolding(method: 'GET', path: lobby);
    _releaseAll(read);
    await s.settle(tester);
    expect(s.count('POST', _start(s)), 1, reason: 'the tap\'s own');
    expect(find.byType(AtTableScreen), findsOneWidget);
    expect(said(BannerCopy.notSent), findsOneWidget);

    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    await s.settle(tester);
    expect(s.count('POST', _start(s)), 2, reason: 'a new tap is a new time');
    expect(find.byType(AtTableScreen), findsNothing);
    await s.close(tester);
  });

  testWidgets('asleep while a Start waits for the settings before it: '
      'nothing is dealt on waking', (tester) async {
    final s = await _host(tester);
    final body = v2Lobby('detail_auto_deck_5');
    s.answerPatch(body);
    final patch = s.http.hold(method: 'PATCH', path: '/lobbies/${s.code}/');
    final lobby = s.container(tester).read(lobbyProvider(s.code).notifier);
    unawaited(lobby.setLength('discussion_seconds', 60));
    await tester.pump(_moment);
    patch.lose();
    await tester.pump(_moment);
    expect(said(BannerCopy.notSent), findsOneWidget);
    await _tapStart(tester);
    expect(patch.length, 1, reason: 'the change again, the deal behind it');
    expect(s.count('POST', _start(s)), 0);

    s.slept = _asleep;
    s.http.stopHolding(method: 'PATCH', path: '/lobbies/${s.code}/');
    _releaseAll(patch);
    await s.settle(tester);
    expect(s.count('POST', _start(s)), 0);
    expect(find.byType(AtTableScreen), findsOneWidget);
    expect(said(BannerCopy.notSent), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('asleep while a refused copy of a Play again reads where the '
      'phone sits: nothing more is sent on waking', (tester) async {
    final results = recordedResults('results');
    final s = await ShellSetup.pump(
      tester,
      resultsMeFor(results, viewer: 'Ana', host: 'Ana'),
      learned: Cue.values.toSet(),
      healTiming: _signsOnly,
      timesOut: true,
      before: (s) => s.answerResults(results),
    );
    await s.settle(tester);
    final code = s.me['lobby_code'] as String;
    final path = '/lobbies/$code/play-again/';
    int sent() => s.http.requests.where((r) => r.path == path).length;
    s.http.answer('POST', path, s.playedAgain());
    final line = s.http.hold(method: 'POST', path: path);
    await pressLikeAFinger(tester, find.text(EndCopy.playAgain).first);
    await tester.pump(_moment);
    line.lose();
    await tester.pump(_moment);
    s.http
      ..stopHolding(method: 'POST', path: path)
      ..answer(
        'POST',
        path,
        ContractSamples.map('http/lobby/play_again_not_finished'),
        status: 409,
      );
    s
      ..answerLobby(code)
      ..answerTable(
        serverMyTable(
          code: code,
          isHost: true,
          gameId: s.gameId,
          phase: 'results',
        ),
      );
    final where = s.http.hold(method: 'GET', path: '/me/table/');
    s.networkBack();
    await tester.pump(_moment);
    expect(sent(), 2);
    expect(where.length, greaterThan(0), reason: 'refused: where is it?');

    s.slept = _asleep;
    s.http.stopHolding(method: 'GET', path: '/me/table/');
    _releaseAll(where);
    await s.settle(tester);
    s.networkBack();
    await s.settle(tester);
    expect(sent(), 2);
    expect(s.screenOn(tester), AppScreen.table, reason: 'as the server says');
    await s.close(tester);
  });

  group('a lost Leave from 02 reads where the phone sits before it goes '
      'again:', () {
    for (final how in ['by itself', 'by Try again']) {
      testWidgets('a game was dealt meanwhile, sent $how: no Leave, and the '
          'phone is in the game', (tester) async {
        final s = await _leaveLost(tester);
        final sent = s.count('POST', _leave(s));
        _dealtWithBen(s);
        how == 'by itself'
            ? s.networkBack()
            : await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
        await s.settle(tester);
        expect(s.count('POST', _leave(s)), sent);
        expect(find.byType(TableShell), findsOneWidget);
        expect(find.byType(AtTableScreen), findsNothing);
        expect(find.text(JoinCopy.startTable), findsNothing);
        await s.close(tester);
      });
    }

    testWidgets('a read that finds no line is that copy failed; the next one '
        'reads again and leaves', (tester) async {
      final s = await _leaveLost(tester);
      final sent = s.count('POST', _leave(s));
      final read = s.http.hold(method: 'GET', path: _table);
      s.networkBack();
      await tester.pump(_moment);
      expect(read.length, 1);
      read.lose();
      s.http.stopHolding(method: 'GET', path: _table);
      await tester.pump(_moment);
      expect(s.count('POST', _leave(s)), sent);
      expect(said(BannerCopy.notSent), findsOneWidget);
      s.networkBack();
      await s.settle(tester);
      expect(s.count('POST', _leave(s)), sent + 1);
      expect(find.text(JoinCopy.startTable), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('a read that hangs holds the Leave two seconds, then it goes, '
        'with no second read', (tester) async {
      final s = await _leaveLost(tester);
      final sent = s.count('POST', _leave(s));
      final read = s.http.hold(method: 'GET', path: _table);
      final line = s.http.hold(method: 'POST', path: _leave(s));
      s.networkBack();
      await tester.pump(const Duration(milliseconds: 1900));
      expect(s.count('POST', _leave(s)), sent);
      await tester.pump(const Duration(milliseconds: 200));
      expect(s.count('POST', _leave(s)), sent + 1);
      expect(read.length, 1);
      s.http.stopHolding(method: 'GET', path: _table);
      line.releaseAll();
      await s.settle(tester);
      expect(find.text(JoinCopy.startTable), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('a tap to stay while it reads: no Leave goes', (tester) async {
      final s = await _leaveLost(tester);
      final sent = s.count('POST', _leave(s));
      final read = s.http.hold(method: 'GET', path: _table);
      s.networkBack();
      await tester.pump(_moment);
      await pressControl(tester, (words: TableCopy.share, nth: 0));
      s.http.stopHolding(method: 'GET', path: _table);
      _releaseAll(read);
      await s.settle(tester);
      expect(s.count('POST', _leave(s)), sent);
      expect(find.byType(AtTableScreen), findsOneWidget);
      await s.close(tester);
    });
  });
}
