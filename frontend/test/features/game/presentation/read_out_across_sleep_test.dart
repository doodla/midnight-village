import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart'
    show myTableProvider;

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/shell_setup.dart';
import '../../../helpers/table_setup.dart';

// A read that was out as the phone was put away may never be answered (its
// connection died with the screen). Every read is single-flight, so what the
// app asks as it comes back joins that dead one: the phone must not sit on
// the old screen until the dead read's own wait (10 s) is over. The read is
// asked again as the app comes back (`AuthenticatedClient.askAgain`).

/// How long the phone may take once it is back (the reads asked then answer
/// at once here: this is frames, not network).
const _soon = Duration(milliseconds: 300);

AppScreen? _screen(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(TableShell)),
).read(tableScreenProvider).value?.screen;

Future<TableSetup> _atTheTable(WidgetTester tester) => TableSetup.pump(
  tester,
  lobby: v2Lobby('detail_auto_deck_5'),
  viewer: 'Ben',
  healTiming: const HealTiming(),
);

void _dealOnServer(TableSetup setup, Map<String, dynamic> me) {
  setup.serverAt({...setup.lobby!, 'status': 'in_game'});
  setup.http.answer(
    'GET',
    '/me/table/',
    serverMyTable(
      code: setup.code,
      status: 'in_game',
      gameId: me['game_id'] as String,
    ),
  );
  setup.answerGame(me);
}

void _gameStarted(TableSetup setup, Map<String, dynamic> me) => setup.event({
  ...ContractSamples.map('ws/lobby/game_started'),
  'game_id': me['game_id'],
});

/// [read] asks for [path] and the phone is put away before the answer, which
/// never comes; what is asked from now on is answered.
Future<void> _putAwayWhileReading(
  WidgetTester tester,
  TableSetup setup,
  String path,
  void Function(ProviderContainer container) read,
) async {
  final held = setup.http.hold(method: 'GET', path: path);
  read(setup.container(tester));
  await tester.pump(const Duration(milliseconds: 60));
  expect(held.length, 1, reason: 'the read is out');
  for (final state in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  setup
    ..slept = const Duration(minutes: 5)
    ..http.stopHolding(method: 'GET', path: path);
}

Future<void> _pickUp(WidgetTester tester) async {
  for (final state in const [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pump(_soon);
  await tester.pump();
}

void main() {
  testWidgets('dealt while the phone was away, where it sits still being '
      'read: in the game as it comes back', (tester) async {
    final setup = await _atTheTable(tester);
    await _putAwayWhileReading(
      tester,
      setup,
      '/me/table/',
      (container) => container.invalidate(myTableProvider),
    );
    _dealOnServer(setup, recordedMe('me_look_stage'));

    await _pickUp(tester);

    expect(_screen(tester), AppScreen.yourCard);
    await setup.close(tester);
  });

  testWidgets('dealt just after the phone came back, the lobby still being '
      'read: in the game on the deal', (tester) async {
    final setup = await _atTheTable(tester);
    await _putAwayWhileReading(
      tester,
      setup,
      '/lobbies/${setup.code}/',
      (c) => c.read(lobbyProvider(setup.code).notifier).refreshLobby().ignore(),
    );
    await _pickUp(tester);

    final dealt = recordedMe('me_look_stage');
    _dealOnServer(setup, dealt);
    _gameStarted(setup, dealt);
    await tester.pump(_soon);
    await tester.pump();

    expect(_screen(tester), AppScreen.yourCard);
    await setup.close(tester);
  });

  testWidgets('the day came while the phone was away, the game still being '
      'read: at the day as it comes back', (tester) async {
    final setup = await _atTheTable(tester);
    final dealt = recordedMe('me_look_stage');
    final game = dealt['game_id'] as String;
    _dealOnServer(setup, dealt);
    _gameStarted(setup, dealt);
    await setup.settle(tester);
    expect(_screen(tester), AppScreen.yourCard);
    await _putAwayWhileReading(
      tester,
      setup,
      '/onuw/games/$game/me/',
      (c) => c.read(liveGameProvider(game).notifier).refresh().ignore(),
    );
    setup.answerGame({...recordedMe('me_talk_ready'), 'game_id': game});

    await _pickUp(tester);

    expect(_screen(tester), AppScreen.talk);
    await setup.close(tester);
  });
}
