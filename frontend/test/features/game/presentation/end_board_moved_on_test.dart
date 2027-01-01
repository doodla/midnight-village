import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/death_mark.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';
import 'package:midnight_village/features/game/presentation/end/end_night.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/said.dart';
import '../../../helpers/shell_setup.dart';

// Play again tapped on an end board whose table moves on (the host plays
// again, a guest is still in What happened): the guest is at the table with
// that one tap, whichever of the tap, the news and the answer comes first.

/// Only the test's own events and signs move the phone: no poll, no backoff.
const _signsOnly = HealTiming(
  firstRetry: Duration(hours: 1),
  maxRetry: Duration(hours: 1),
  tablePoll: Duration(hours: 1),
);

String _code(ShellSetup s) => s.me['lobby_code'] as String;
String _again(ShellSetup s) => '/lobbies/${_code(s)}/again/';
String _leave(ShellSetup s) => '/lobbies/${_code(s)}/leave/';
String _playAgain(ShellSetup s) => '/lobbies/${_code(s)}/play-again/';

int _posts(ShellSetup s, String path) =>
    s.http.requests.where((r) => r.method == 'POST' && r.path == path).length;

/// [viewer]'s settled end board (Ana hosts), their mark on when [marked].
Future<ShellSetup> _atEnd(
  WidgetTester tester, {
  String viewer = 'Ben',
  bool marked = false,
}) async {
  final results = recordedResults('results');
  for (final p in (results['players'] as List).cast<Map<String, dynamic>>()) {
    if (p['display_name'] == viewer) p['again'] = marked;
  }
  final s = await ShellSetup.pump(
    tester,
    resultsMeFor(results, viewer: viewer, host: 'Ana'),
    learned: Cue.values.toSet(),
    healTiming: _signsOnly,
    timesOut: true,
    before: (s) => s.answerResults(results),
  );
  _refuses(s);
  s.http.answer('POST', _playAgain(s), s.playedAgain());
  await s.settle(tester);
  s.socket(connected: true);
  await s.settle(tester);
  expect(_marked().evaluate().isNotEmpty, marked);
  return s;
}

Finder _marked() => find.descendant(
  of: find.byType(EndFootBand),
  matching: find.byWidgetPredicate(
    (w) => w is InkStamp && w.label == EndCopy.againTag,
  ),
);

EndNight _night(WidgetTester tester) =>
    tester.widget<EndNightScope>(find.byType(EndNightScope)).notifier!;

Future<void> _openStory(WidgetTester tester, ShellSetup s) async {
  await pressLikeAFinger(tester, said(EndCopy.whatHappened).first);
  await s.settle(tester);
  expect(_night(tester).on, isTrue);
}

/// This phone's own Play again, marked or not, as a finger presses it.
Future<void> _tap(WidgetTester tester) => pressLikeAFinger(
  tester,
  _marked().evaluate().isNotEmpty
      ? _marked()
      : find.widgetWithText(PrimaryButton, EndCopy.playAgain),
);

/// The server refuses a mark, as it does once the table has moved on.
void _refuses(ShellSetup s) => s.http.answer(
  'POST',
  _again(s),
  ContractSamples.load('http/lobby/again_wrong_stage'),
  status: 409,
);

void _serverMovedOn(ShellSetup s, {bool isHost = false}) => s
  ..answerLobby(_code(s))
  ..answerTable(
    serverMyTable(
      code: _code(s),
      isHost: isHost,
      gameId: s.gameId,
      phase: 'results',
    ),
  );

/// [name] is the host now, as `/me/` and the game's socket say it.
void _hostIs(ShellSetup s, String name) {
  final players = (s.me['players'] as List).cast<Map<String, dynamic>>();
  int idOf(String who) =>
      players.firstWhere((p) => p['display_name'] == who)['player_id'] as int;
  final viewer = players.firstWhere(
    (p) => p['player_id'] == s.me['player_id'],
  )['display_name'];
  final results = recordedResults('results');
  s.answerMe(
    resultsMeFor(results, viewer: viewer as String, host: name),
    table: false,
  );
  s.ws.addServerEvent(
    GameEvents.hostChanged(
      hostId: idOf(name),
      hostName: name,
      originalHostId: idOf('Ana'),
    ),
  );
}

void _news(ShellSetup s) =>
    s.ws.addServerEvent(ContractSamples.map('ws/game/play_again'));

/// The host plays again and this phone hears it, still in What happened.
Future<void> _movesOnInStory(WidgetTester tester, ShellSetup s) async {
  _serverMovedOn(s);
  _news(s);
  await s.settle(tester);
  expect(s.screenOn(tester), AppScreen.end);
  expect(_night(tester).line, StoryCopy.newGame.fillIn(['Ana']));
}

/// This phone's mark set or cleared, stored before the host goes on.
Future<void> _says(
  WidgetTester tester,
  ShellSetup s, {
  bool again = true,
}) async {
  final sample = again ? 'http/lobby/again' : 'http/lobby/again_cleared';
  s.http.answer('POST', _again(s), ContractSamples.load(sample));
  await _tap(tester);
  await s.settle(tester);
  expect(_marked().evaluate().isNotEmpty, again);
}

/// The server has dealt the next game to this phone's player.
void _serverDealt(ShellSetup s) {
  final next = recordedMe('me_look_stage')
    ..['game_id'] = ContractSamples.map('ws/lobby/game_started')['game_id']
    ..['player_id'] = s.me['player_id']
    ..['lobby_code'] = _code(s);
  s.http.answer('GET', '/onuw/games/${next['game_id']}/me/', next);
  s.answerTable(
    serverMyTable(
      code: _code(s),
      status: 'in_game',
      gameId: next['game_id'] as String,
    ),
  );
}

Future<void> _toldLost(WidgetTester tester, {int seconds = 11}) async {
  await tester.pump(Duration(seconds: seconds));
  expect(said(BannerCopy.notSent), findsOneWidget);
}

void _saysNothing() {
  expect(said(BannerCopy.notSent), findsNothing);
  expect(find.text(BannerCopy.tryAgain), findsNothing);
}

void main() {
  for (final marked in [false, true]) {
    final who = marked ? 'marked' : 'unmarked';

    testWidgets('$who, in What happened, the news first: one tap is the '
        'table, and nothing is sent', (tester) async {
      final s = await _atEnd(tester, marked: marked);
      await _openStory(tester, s);
      await _movesOnInStory(tester, s);
      await _tap(tester);
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      expect(_posts(s, _again(s)), 0);
      _saysNothing();
      await s.close(tester);
    });

    testWidgets('$who, in What happened, the 409 first: the tap counts when '
        'the news comes', (tester) async {
      final s = await _atEnd(tester, marked: marked);
      await _openStory(tester, s);
      _serverMovedOn(s);
      s.http.hold(method: 'GET', path: '/me/table/');
      await _tap(tester);
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.end);
      _saysNothing();
      _news(s);
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      expect(_posts(s, _again(s)), 1);
      await s.close(tester);
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('$who, on the board, the 409 first: the table when the news '
        'comes', (tester) async {
      final s = await _atEnd(tester, marked: marked);
      _serverMovedOn(s);
      s.http.hold(method: 'GET', path: '/me/table/');
      await _tap(tester);
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.end);
      _news(s);
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      await s.close(tester);
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('$who, the next game dealt unheard: one tap in What happened '
        'is the new game, never held at the table', (tester) async {
      final s = await _atEnd(tester, marked: marked);
      await _openStory(tester, s);
      await _movesOnInStory(tester, s);
      _serverDealt(s);
      await _tap(tester);
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.yourCard);
      expect(_posts(s, _again(s)), 0);
      await s.close(tester);
    });

    testWidgets('$who, the next game dealt before the 409: the new game', (
      tester,
    ) async {
      final s = await _atEnd(tester, marked: marked);
      await _openStory(tester, s);
      _serverMovedOn(s);
      _serverDealt(s);
      await _tap(tester);
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.yourCard);
      _saysNothing();
      await s.close(tester);
    });
  }

  testWidgets(
    'a mark taken back in What happened, the news between the tap and its '
    '409: the table',
    (tester) async {
      final s = await _atEnd(tester, marked: true);
      await _openStory(tester, s);
      final held = s.http.hold(method: 'POST', path: _again(s));
      await _tap(tester);
      await _movesOnInStory(tester, s);
      held.releaseAll();
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      await s.close(tester);
    },
  );

  testWidgets('a second tap in What happened, its first from the board still '
      'out: the 409 is the second\'s too', (tester) async {
    final s = await _atEnd(tester);
    final held = s.http.hold(method: 'POST', path: _again(s));
    await _tap(tester);
    await _openStory(tester, s);
    await _tap(tester);
    await _movesOnInStory(tester, s);
    held.releaseAll();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.table);
    await s.close(tester);
  });

  testWidgets('What happened opened after the tap: its 409 does not end it, '
      'and one more tap does', (tester) async {
    final s = await _atEnd(tester);
    final held = s.http.hold(method: 'POST', path: _again(s));
    await _tap(tester);
    await _openStory(tester, s);
    await _movesOnInStory(tester, s);
    held.releaseAll();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.end);
    await _tap(tester);
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.table);
    expect(_posts(s, _again(s)), 1);
    await s.close(tester);
  });

  final hears = <String, void Function(ShellSetup)>{
    'its event': _news,
    'a read after sleep': (s) => s.resume(),
    'a read as the line is back': (s) => s
      ..socket(connected: false)
      ..socket(connected: true),
  };
  for (final MapEntry(key: how, value: hear) in hears.entries) {
    testWidgets('said in What happened, then the news by $how: the table, '
        'with no other tap', (tester) async {
      final s = await _atEnd(tester);
      await _openStory(tester, s);
      await _says(tester, s);
      expect(s.screenOn(tester), AppScreen.end);
      _serverMovedOn(s);
      hear(s);
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      expect(_posts(s, _again(s)), 1);
      await s.close(tester);
    });
  }

  for (final refused in [false, true]) {
    final answer = refused ? '409' : '200';

    testWidgets('a mark on its way in What happened, then the news: the '
        'table, and its $answer moves nothing more', (tester) async {
      final s = await _atEnd(tester);
      await _openStory(tester, s);
      if (!refused) {
        s.http.answer(
          'POST',
          _again(s),
          ContractSamples.load('http/lobby/again'),
        );
      }
      final held = s.http.hold(method: 'POST', path: _again(s));
      await _tap(tester);
      _serverMovedOn(s);
      _news(s);
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      held.releaseAll();
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      _saysNothing();
      await s.close(tester);
    });
  }

  testWidgets('said on the board, then What happened opened: the news does '
      'not end it, and one tap does', (tester) async {
    final s = await _atEnd(tester);
    await _says(tester, s);
    await _openStory(tester, s);
    await _movesOnInStory(tester, s);
    await _tap(tester);
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.table);
    expect(_posts(s, _again(s)), 1);
    await s.close(tester);
  });

  testWidgets('said and taken back in What happened: the news does not end '
      'it', (tester) async {
    final s = await _atEnd(tester);
    await _openStory(tester, s);
    await _says(tester, s);
    await _says(tester, s, again: false);
    await _movesOnInStory(tester, s);
    await s.close(tester);
  });

  testWidgets('told lost in What happened, but the server has the mark: the '
      'table once a read says both', (tester) async {
    final s = await _atEnd(tester);
    await _openStory(tester, s);
    final held = s.http.hold(method: 'POST', path: _again(s));
    await _tap(tester);
    held.lose();
    await s.settle(tester);
    expect(said(BannerCopy.notSent), findsOneWidget);
    final results = recordedResults('results');
    for (final p
        in (results['players'] as List).cast<Map<dynamic, dynamic>>()) {
      if (p['player_id'] == s.me['player_id']) p['again'] = true;
    }
    s.answerResults(results);
    _serverMovedOn(s);
    s.resume();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.table);
    expect(_posts(s, _again(s)), 1);
    await s.close(tester);
  });

  testWidgets('said in What happened, the deal right behind the news: the new '
      'game', (tester) async {
    final s = await _atEnd(tester);
    await _openStory(tester, s);
    await _says(tester, s);
    _serverMovedOn(s);
    _news(s);
    _serverDealt(s);
    s.lobbyWs.addServerEvent(ContractSamples.map('ws/lobby/game_started'));
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.yourCard);
    await s.close(tester);
  });

  testWidgets('said in What happened, then Leave on its way: the news moves '
      'nothing, and the Leave lands on 01', (tester) async {
    final s = await _atEnd(tester);
    await _openStory(tester, s);
    await _says(tester, s);
    s.http.answer('POST', _leave(s), ContractSamples.map('http/lobby/left'));
    final held = s.http.hold(method: 'POST', path: _leave(s));
    await pressLikeAFinger(tester, find.text(EndCopy.leave));
    await _movesOnInStory(tester, s);
    s
      ..answerHome()
      ..answerTable(serverMyTable());
    held.release();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.join);
    await s.close(tester);
  });

  testWidgets('a 409 for another reason ends nothing: the news finds the '
      'guest in What happened', (tester) async {
    final s = await _atEnd(tester);
    await _openStory(tester, s);
    s.http.answer(
      'POST',
      _again(s),
      {'detail': 'Not now.', 'code': 'not_now'},
      status: 409,
      offContract: true,
    );
    await _tap(tester);
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.end);
    _saysNothing();
    await _movesOnInStory(tester, s);
    await s.close(tester);
  });

  for (final fails in [true, false]) {
    testWidgets('a mark that ${fails ? 'fails' : 'never answers'}, then the '
        'news: Try again goes by itself, and nothing is sent', (tester) async {
      final s = await _atEnd(tester);
      await _openStory(tester, s);
      final held = s.http.hold(method: 'POST', path: _again(s));
      await _tap(tester);
      if (fails) held.lose();
      await _toldLost(tester, seconds: fails ? 1 : 11);
      await _movesOnInStory(tester, s);
      _saysNothing();
      await _tap(tester);
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      s.networkBack();
      s.resume();
      await s.settle(tester);
      expect(s.screenOn(tester), AppScreen.table);
      expect(_posts(s, _again(s)), 1);
      _saysNothing();
      await s.close(tester);
    });
  }

  testWidgets('the host role came to this phone after the news: its Play '
      'again is the table, and nothing is sent', (tester) async {
    final s = await _atEnd(tester);
    await _openStory(tester, s);
    await _movesOnInStory(tester, s);
    _hostIs(s, 'Ben');
    _serverMovedOn(s, isHost: true);
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.end);
    await _tap(tester);
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.table);
    expect(_posts(s, _playAgain(s)), 0);
    expect(_posts(s, _again(s)), 0);
    await s.close(tester);
  });

  testWidgets('a host\'s Play again told lost, then another host\'s: Try '
      'again goes by itself, and the lost one never goes', (tester) async {
    final s = await _atEnd(tester, viewer: 'Ana');
    s.http.hold(method: 'POST', path: _playAgain(s));
    await _tap(tester);
    await _toldLost(tester);
    await _openStory(tester, s);
    _hostIs(s, 'Ben');
    _serverMovedOn(s);
    _news(s);
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.end);
    _saysNothing();
    final sent = _posts(s, _playAgain(s));
    await _tap(tester);
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.table);
    s.networkBack();
    await s.settle(tester);
    expect(_posts(s, _playAgain(s)), sent);
    await s.close(tester);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('the table closed since the news: one tap is 01', (tester) async {
    final s = await _atEnd(tester);
    await _openStory(tester, s);
    await _movesOnInStory(tester, s);
    s
      ..answerHome()
      ..answerTable(serverMyTable());
    await _tap(tester);
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.join);
    expect(_posts(s, _again(s)), 0);
    await s.close(tester);
  });

  testWidgets('a Leave told lost, then the news: one tap on Play again is the '
      'table, and the Leave never goes', (tester) async {
    final s = await _atEnd(tester);
    await _openStory(tester, s);
    s.http
      ..answer('POST', _leave(s), ContractSamples.map('http/lobby/left'))
      ..hold(method: 'POST', path: _leave(s))
      ..hold(method: 'POST', path: _leave(s));
    await pressLikeAFinger(tester, find.text(EndCopy.leave));
    await _toldLost(tester);
    await _movesOnInStory(tester, s);
    expect(find.text(BannerCopy.tryAgain), findsOneWidget, reason: 'a Leave');
    final sent = _posts(s, _leave(s));
    await _tap(tester);
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.table);
    s.networkBack();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.table);
    expect(_posts(s, _leave(s)), sent);
    expect(_posts(s, _again(s)), 0);
    await s.close(tester);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('a Leave on its way, then the news: Play again changes nothing, '
      'and the Leave lands on 01', (tester) async {
    final s = await _atEnd(tester);
    await _openStory(tester, s);
    s.http.answer('POST', _leave(s), ContractSamples.map('http/lobby/left'));
    final held = s.http.hold(method: 'POST', path: _leave(s));
    await pressLikeAFinger(tester, find.text(EndCopy.leave));
    await _movesOnInStory(tester, s);
    await _tap(tester);
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.end);
    s
      ..answerHome()
      ..answerTable(serverMyTable());
    held.release();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.join);
    expect(_posts(s, _again(s)), 0);
    await s.close(tester);
  });

  testWidgets('a mark on its way, then Leave, then the mark\'s 409: the phone '
      'holds still, and the Leave lands on 01', (tester) async {
    final s = await _atEnd(tester);
    await _openStory(tester, s);
    s.http.answer('POST', _leave(s), ContractSamples.map('http/lobby/left'));
    final mark = s.http.hold(method: 'POST', path: _again(s));
    final leave = s.http.hold(method: 'POST', path: _leave(s));
    await _tap(tester);
    await pressLikeAFinger(tester, find.text(EndCopy.leave));
    await _movesOnInStory(tester, s);
    mark.releaseAll();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.end);
    s
      ..answerHome()
      ..answerTable(serverMyTable());
    leave.release();
    await s.settle(tester);
    expect(s.screenOn(tester), AppScreen.join);
    await s.close(tester);
  });
}
