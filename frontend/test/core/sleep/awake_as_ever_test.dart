import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/presentation/shell/asleep_cover.dart';
import 'package:midnight_village/features/game/presentation/shell/end_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../helpers/contract/server_json.dart';
import '../../helpers/forgotten_phone.dart';
import '../../helpers/live_game_setup.dart';
import '../../helpers/mock_http_client.dart';
import '../../helpers/outcome_samples.dart';

/// A server that puts no table to sleep: the app sends what it sent before a
/// table could sleep, pinned here request by request and line by line. Only
/// the address of a line it opens by itself says so.

/// How often each was sent since [from].
Map<String, int> _since(int from, List<String> sent) {
  final counts = <String, int>{};
  for (final one in sent.skip(from)) {
    counts[one] = (counts[one] ?? 0) + 1;
  }
  return counts;
}

/// The phone's evening: opened, a line dropped, no line for a while, away for
/// a minute and back, then left lying for an hour. What was sent in each.
Future<List<Map<String, int>>> _evening(ForgottenPhone phone) async {
  final told = <Map<String, int>>[];
  var asked = 0;
  var lines = 0;
  void note() {
    told.add({
      ..._since(asked, phone.asked),
      ..._since(lines, [for (final _ in phone.lines) 'line']),
    });
    asked = phone.asked.length;
    lines = phone.lines.length;
  }

  note();
  await phone.lines.last.channel.close();
  await phone.pass(const Duration(seconds: 5));
  note();
  phone.noNetwork = true;
  await phone.lines.last.channel.close();
  await phone.pass(const Duration(seconds: 20));
  phone.noNetwork = false;
  await phone.pass(const Duration(seconds: 5));
  note();
  phone.hide();
  await phone.pass(const Duration(minutes: 1));
  phone.comeBack();
  await phone.pass(const Duration(seconds: 5));
  note();
  await phone.pass(const Duration(hours: 1));
  note();
  return told;
}

/// Opened by a person: the first, and the one on coming back. Every other
/// line the app opened by itself. Nothing lies over the screen.
void _addresses(ForgottenPhone phone) {
  final persons = [
    for (final (i, line) in phone.lines.indexed)
      if (!line.byItself) i,
  ];
  expect(persons, [0, 13]);
  expect(
    find.descendant(
      of: find.byType(AsleepCover),
      matching: find.byType(GestureDetector),
    ),
    findsNothing,
  );
}

void main() {
  testWidgets('a waiting table', (tester) async {
    const code = 'K7QX4M';
    final phone = ForgottenPhone(tester, player: 1);
    phone.http
      ..answer('GET', '/me/table/', serverMyTable(code: code, isHost: true))
      ..answer(
        'GET',
        '/lobbies/$code/',
        serverLobby(
          code: code,
          seats: [(id: 1, name: 'Ana'), (id: 2, name: 'Bo')],
          hostId: 1,
        ),
      );
    await phone.start();
    expect(find.byType(AtTableView), findsOneWidget);
    final told = await _evening(phone);
    const table = 'GET /me/table/';
    const lobby = 'GET /lobbies/$code/';
    expect(told, [
      {table: 1, lobby: 2, 'line': 1},
      {lobby: 2, 'line': 1},
      {lobby: 12, table: 1, 'line': 11},
      {lobby: 1, table: 1, 'line': 1},
      {lobby: 4, 'line': 2},
    ]);
    _addresses(phone);
    expect(phone.wakelock.isEnabled, isTrue);
    await phone.close();
  });

  testWidgets('the end board', (tester) async {
    final me = recordedMe('me_results');
    final id = me['game_id'] as String;
    final phone = ForgottenPhone(tester, player: me['player_id'] as int);
    phone.http
      ..answer('GET', '/me/table/', tableOf(me))
      ..answer('GET', '/onuw/games/$id/me/', me)
      ..answer('GET', '/onuw/games/$id/results/', recordedResults('results'))
      ..answer(
        'GET',
        '/lobbies/${me['lobby_code']}/',
        serverLobby(
          code: me['lobby_code'] as String,
          seats: [(id: phone.player, name: 'Ana'), (id: 2, name: 'Bo')],
          hostId: phone.player,
          status: 'finished',
        ),
      );
    await phone.start();
    expect(find.byType(EndScreen), findsOneWidget);
    final told = await _evening(phone);
    const table = 'GET /me/table/';
    final game = 'GET /onuw/games/$id/me/';
    final results = 'GET /onuw/games/$id/results/';
    expect(told, [
      {table: 2, game: 2, results: 1, 'line': 1},
      {table: 2, game: 2, results: 2, 'line': 1},
      {table: 12, game: 12, results: 12, 'line': 11},
      {table: 1, game: 1, results: 1, 'line': 1},
      {table: 4, game: 4, results: 2, 'line': 2},
    ]);
    _addresses(phone);
    expect(phone.wakelock.isEnabled, isTrue);
    await phone.close();
  });
}
