import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/said.dart';
import '../../../helpers/shell_setup.dart';
import '../../../helpers/table_setup.dart';

// A Leave or a Play again tapped on a line that has just died reaches the
// server when the next game is dealt. It says which game it was tapped at, in
// every copy, and the server's "dealt since" (409) takes the phone into the
// new game with no words.

/// Only a sign that the line is back sends a tap again.
const _signsOnly = HealTiming(
  firstRetry: Duration(hours: 1),
  maxRetry: Duration(hours: 1),
  tablePoll: Duration(hours: 1),
);

const _lastGame = '0b8f7c1e-1111-4c2d-9a6f-1e0b3c4d5e6f';
const _bensStay = '2024-03-07T21:25:38Z';

/// The game dealt while the tap was on its way.
const _newId = '4e9d2a70-2222-4c2d-9a6f-1e0b3c4d5e6f';
final _newGame = withValues(recordedMe('me_look_stage'), {'game_id': _newId});

String _leaveOf(String code) => '/lobbies/$code/leave/';
String _againOf(String code) => '/lobbies/$code/play-again/';

List<Object?> _bodies(MockHttpClient http, String path) => [
  for (final r in http.requests)
    if (r.method == 'POST' && r.path == path) r.data,
];

void _dealtSince(MockHttpClient http, String path) => http.answer(
  'POST',
  path,
  ContractSamples.map(
    path.endsWith('/leave/')
        ? 'http/lobby/leave_game_dealt'
        : 'http/lobby/play_again_game_dealt',
  ),
  status: 409,
);

/// The next game is on, with this phone's player in it.
void _dealt(MockHttpClient http, String code, {bool isHost = false}) => http
  ..answer(
    'GET',
    '/me/table/',
    serverMyTable(
      code: code,
      isHost: isHost,
      status: 'in_game',
      gameId: _newId,
    ),
  )
  ..answer('GET', '/onuw/games/$_newId/me/', _newGame);

void _noWords() {
  for (final words in [
    BannerCopy.notSent,
    BannerCopy.lobbyClosed,
    BannerCopy.cannotLeave,
    BannerCopy.cannotDeal,
  ]) {
    expect(said(words), findsNothing, reason: words);
  }
  expect(find.text(BannerCopy.tryAgain), findsNothing);
}

/// [viewer] on 02, [game] the last one they played there.
Future<TableSetup> _at02(
  WidgetTester tester, {
  String viewer = 'Ben',
  String? game,
  String status = 'waiting',
}) => TableSetup.pump(
  tester,
  lobby: v2Lobby('detail_auto_deck_5'),
  viewer: viewer,
  healTiming: _signsOnly,
  before: (s) => _tableSays(s, viewer: viewer, game: game, status: status),
);

void _tableSays(
  TableSetup s, {
  String viewer = 'Ben',
  String? game,
  String status = 'waiting',
}) => s.http.answer(
  'GET',
  '/me/table/',
  serverMyTable(
    code: s.code,
    isHost: viewer == 'Ana',
    status: status,
    gameId: game,
    phase: game == null ? 'night' : 'results',
  ),
);

Future<void> _tapLeave(WidgetTester tester) async {
  await pressLikeAFinger(tester, find.text(CommonCopy.leave).last);
  await tester.pump();
}

/// [viewer]'s end board; Ana hosts.
Future<ShellSetup> _atEnd(WidgetTester tester, String viewer) async {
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
  return s;
}

String _code(ShellSetup s) => s.me['lobby_code'] as String;

Map<String, Object?> _asMap(Object? body) =>
    (body as Map?)?.cast<String, Object?>() ?? const {};

/// The stages of the game a phone may wake into.
final _stages = <String, Map<String, dynamic>>{
  'look': recordedMe('me_look_stage'),
  'night': recordedMe('me_choose_prompt_seer'),
  'talk': recordedMe('me_discussion_choose_seer'),
  'vote': recordedMe('me_voting_unpicked'),
  'results': resultsMeFor(
    recordedResults('results'),
    viewer: 'Ben',
    host: 'Ana',
  ),
};

/// The next game is at [stage], and the server judges a Leave by the game it
/// names.
void _nowAt(MockHttpClient http, String code, String stage) {
  final me = withValues(_stages[stage]!, {
    'game_id': _newId,
    'lobby_code': code,
  });
  final over = stage == 'results';
  http
    ..answer(
      'GET',
      '/me/table/',
      serverMyTable(
        code: code,
        status: over ? 'finished' : 'in_game',
        gameId: _newId,
        phase: me['phase'] as String,
      ),
    )
    ..answer('GET', '/onuw/games/$_newId/me/', me)
    ..answer('GET', '/onuw/games/$_newId/results/', recordedResults('results'))
    ..answerEach(
      method: 'POST',
      path: _leaveOf(code),
      answer: (request) {
        if (_asMap(request.data)['after_game'] != _newId) {
          return _dealtSince(http, _leaveOf(code));
        }
        http
          ..answer('GET', '/me/table/', serverMyTable())
          ..answer(
            'POST',
            _leaveOf(code),
            ContractSamples.map('http/lobby/left'),
          );
      },
    );
}

/// The phone shows the game at [stage]; at its results one tap leaves.
Future<void> _showsTheGame(
  WidgetTester tester,
  TableSetup s,
  String stage,
) async {
  expect(find.byType(AtTableScreen), findsNothing);
  expect(find.byType(JoinView), findsNothing);
  expect(find.byType(TableShell), findsOneWidget);
  _noWords();
  if (stage != 'results') return;
  await _tapLeave(tester);
  await s.settle(tester);
  expect(_asMap(_bodies(s.http, _leaveOf(s.code)).last)['after_game'], _newId);
  expect(find.byType(JoinView), findsOneWidget);
}

void main() {
  group('on 02', () {
    for (final (what, game, status) in [
      ('no game yet: null', null, 'waiting'),
      ('after a game: that one', _lastGame, 'waiting'),
      ('the others play without this player: null', null, 'in_game'),
    ]) {
      testWidgets('a Leave names $what, and this stay', (tester) async {
        final s = await _at02(tester, game: game, status: status);
        s.http.answer(
          'POST',
          _leaveOf(s.code),
          ContractSamples.map('http/lobby/left'),
        );
        s.offTheTableOnceLeft(s.code);
        await _tapLeave(tester);
        await s.settle(tester);
        expect(_bodies(s.http, _leaveOf(s.code)), [
          {'after_game': game, 'joined_at': _bensStay},
        ]);
        expect(find.byType(JoinView), findsOneWidget);
        await s.close(tester);
      });
    }

    testWidgets('every later copy says what the first one did, though the '
        'phone has heard of a newer game since', (tester) async {
      final s = await _at02(tester);
      final leave = _leaveOf(s.code);
      s.http.answer('POST', leave, ContractSamples.map('http/lobby/left'));
      final line = s.http.hold(method: 'POST', path: leave);
      await _tapLeave(tester);
      _tableSays(s, game: _lastGame);
      s.container(tester).invalidate(myTableProvider);
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        s.container(tester).read(myTableProvider).value?.gameId,
        _lastGame,
      );
      for (var i = 0; i < 11; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(said(BannerCopy.notSent), findsOneWidget);
      while (line.length > 0) {
        line.lose();
      }
      for (var i = 0; i < 2; i++) {
        s.networkBack();
        await tester.pump(const Duration(milliseconds: 50));
        while (line.length > 0) {
          line.lose();
        }
        await tester.pump(const Duration(milliseconds: 50));
      }
      final bodies = _bodies(s.http, leave);
      expect(bodies.length, greaterThanOrEqualTo(3));
      expect(
        bodies,
        everyElement({'after_game': null, 'joined_at': _bensStay}),
      );
      await s.close(tester);
    });

    for (final viewer in ['Ben', 'Ana']) {
      testWidgets('$viewer\'s Leave lands when the next game is dealt: into '
          'the game, with no words', (tester) async {
        final s = await _at02(tester, viewer: viewer, game: _lastGame);
        final leave = _leaveOf(s.code);
        _dealtSince(s.http, leave);
        final line = s.http.hold(method: 'POST', path: leave);
        await _tapLeave(tester);
        if (viewer == 'Ana') {
          await s.settle(tester);
          expect(line.length, 0, reason: 'the host is asked first');
          await _tapLeave(tester);
          await s.settle(tester);
        }
        await _tapLeave(tester);
        _dealt(s.http, s.code, isHost: viewer == 'Ana');
        line.release();
        await s.settle(tester);
        _noWords();
        expect(find.byType(AtTableScreen), findsNothing);
        expect(find.byType(TableShell), findsOneWidget);
        s.networkBack();
        await s.settle(tester);
        expect(_bodies(s.http, leave), hasLength(1), reason: 'two taps, one');
        await s.close(tester);
      });
    }
  });

  group('on the end board', () {
    for (final (what, viewer, words, path) in [
      ('a guest\'s Leave', 'Ben', EndCopy.leave, _leaveOf),
      ('the host\'s Leave', 'Ana', EndCopy.leave, _leaveOf),
      ('a Play again', 'Ana', EndCopy.playAgain, _againOf),
    ]) {
      testWidgets('$what names its game in every copy, and one that lands '
          'when the next is dealt goes there with no words', (tester) async {
        final s = await _atEnd(tester, viewer);
        final at = path(_code(s));
        _dealtSince(s.http, at);
        final line = s.http.hold(method: 'POST', path: at);
        await pressLikeAFinger(tester, find.text(words).first);
        await tester.pump();
        for (var i = 0; i < 11; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(said(BannerCopy.notSent), findsOneWidget, reason: 'told lost');
        s.networkBack();
        await tester.pump(const Duration(milliseconds: 50));
        expect(line.length, greaterThan(0));
        _dealt(s.http, _code(s), isHost: viewer == 'Ana');
        line.releaseAll();
        await s.settle(tester);
        final bodies = _bodies(s.http, at);
        expect(bodies.length, greaterThanOrEqualTo(2));
        for (final sent in bodies) {
          expect(_asMap(sent), containsPair('after_game', s.gameId));
        }
        _noWords();
        expect(s.screenOn(tester), isNot(AppScreen.end));
        expect(s.screenOn(tester), isNot(AppScreen.table));
        await s.close(tester);
        await tester.pump(const Duration(seconds: 11));
      });
    }
  });

  testWidgets('a Leave in the running game names that game', (tester) async {
    final me = recordedMe('me_look_stage');
    final s = await ShellSetup.pump(tester, me, learned: Cue.values.toSet());
    await s.settle(tester);
    final leave = _leaveOf(_code(s));
    s.http.answer('POST', leave, ContractSamples.map('http/lobby/left'));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TableShell)),
    );
    unawaited(container.read(liveGameProvider(s.gameId).notifier).leaveTable());
    await s.settle(tester);
    expect(
      _asMap(_bodies(s.http, leave).single),
      containsPair('after_game', s.gameId),
    );
    await s.close(tester);
  });

  group('home with the phone in a pocket, a Leave on its way, and the next '
      'game is dealt', () {
    for (final stage in _stages.keys) {
      for (final (how, game, toldLost) in [
        ('lost', _lastGame, true),
        ('still going', _lastGame, false),
        ('for no game, lost', null, true),
      ]) {
        testWidgets('waking at its $stage, the Leave $how: the phone is in '
            'the game, and leaves by no old tap', (tester) async {
          final s = await _at02(tester, game: game);
          final leave = _leaveOf(s.code);
          s.http.answer('POST', leave, ContractSamples.map('http/lobby/left'));
          final line = s.http.hold(method: 'POST', path: leave);
          await _tapLeave(tester);
          if (toldLost) {
            await tester.pump(const Duration(seconds: 11));
            expect(said(BannerCopy.notSent), findsOneWidget);
          }
          _nowAt(s.http, s.code, stage);
          s.http.stopHolding(method: 'POST', path: leave);
          s.slept = const Duration(minutes: 20);
          while (line.length > 0) {
            line.lose();
          }
          for (final state in [
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(state);
          }
          s.networkBack();
          await s.settle(tester);
          s.networkBack();
          await s.settle(tester);
          for (final body in _bodies(s.http, leave)) {
            expect(_asMap(body)['after_game'], game);
          }
          await _showsTheGame(tester, s, stage);
          await s.close(tester);
        });
      }

      testWidgets('the page opened anew at its $stage: the phone is in the '
          'game, and sends no Leave', (tester) async {
        final s = await TableSetup.pump(
          tester,
          lobby: v2Lobby('detail_auto_deck_5'),
          viewer: 'Ben',
          healTiming: _signsOnly,
          before: (s) => _nowAt(s.http, s.code, stage),
        );
        await s.settle(tester);
        s.networkBack();
        await s.settle(tester);
        expect(_bodies(s.http, _leaveOf(s.code)), isEmpty);
        await _showsTheGame(tester, s, stage);
        await s.close(tester);
      });
    }
  });
}
