import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/village/friend_house.dart';
import 'package:midnight_village/design_system/village/village_scope.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart' show serverMyTable;
import '../../../helpers/live_game_setup.dart' show tableOf;
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/shell_setup.dart';

/// Who is home on the hill, through the real shell: the lobby's list at the
/// nightfall, who the talk says has left at the dawn.
Future<List<HouseLight>> _homes(WidgetTester tester) async {
  for (var i = 0; i < 60 && find.byType(SkyStage).evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 5));
  }
  return tester.widget<SkyStage>(find.byType(SkyStage)).homes;
}

/// The recorded table with [count] of its players, the phones of [dropped]
/// (by seat) away.
void _lobby(ShellSetup s, int count, {Set<int> dropped = const {}}) {
  final code = s.me['lobby_code'] as String;
  final body = ContractSamples.map('http/lobby/settings_deck_chip');
  body['code'] = code;
  final players = (body['players'] as List).cast<Map<String, dynamic>>();
  body['players'] = [
    for (final (seat, player) in players.take(count).indexed)
      {...player, 'connected': !dropped.contains(seat)},
  ];
  s.http.answer('GET', '/lobbies/$code/', body);
}

/// The talk after `me_choose_prompt_seer`, where the friend in seat 2 has
/// left; and the players' ids, by seat.
(Map<String, dynamic>, List<int>) _talkWithoutTheThird() {
  final talk = recordedMe('me_discussion_choose_seer');
  final ids = [
    for (final player in (talk['players'] as List).cast<Map>())
      player['player_id'] as int,
  ];
  final progress = talk['progress'] as Map<String, dynamic>;
  talk['progress'] = {
    ...progress,
    'needed': ids.length - 1,
    'pending': [
      for (final id in progress['pending'] as List)
        if (id != ids[2]) id,
    ],
    'gone': [ids[2]],
  };
  return (talk, ids);
}

void main() {
  testWidgets('a friend who drops at 02 has an ember as night falls, and the '
      'shell is not built again for it', (tester) async {
    final s = await ShellSetup.pump(tester, recordedMe('me_look_stage'));
    await s.settle(tester);
    final seats = (s.me['players'] as List).length;
    _lobby(s, seats);
    s.answerTable(
      serverMyTable(
        code: s.me['lobby_code'] as String,
        isHost: true,
        gameId: s.gameId,
        phase: 'results',
      ),
    );
    s.resume();
    await s.settle(tester);
    await s.settle(tester);
    expect(find.byType(AtTableScreen), findsOneWidget);

    final built = tester.widget(find.byType(VillageScope));
    _lobby(s, seats, dropped: {1});
    s.resume();
    await s.settle(tester);
    expect(tester.widget(find.byType(VillageScope)), same(built));

    s
      ..hearsTheDeal(tester)
      ..answerMe(recordedMe('me_look_stage'))
      ..resume();
    final expected = [
      for (var seat = 0; seat < seats; seat++)
        seat == 1 ? HouseLight.dimmed : HouseLight.lit,
    ];
    expect(await _homes(tester), expected);
    // The game's own answer is in by now, and changes nothing on the hill.
    await tester.pump(const Duration(milliseconds: 200));
    expect(await _homes(tester), expected);
    await s.close(tester);
  });

  testWidgets('a friend whose phone is away at the talk keeps a low light at '
      'the dawn, never an empty house', (tester) async {
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_seer'),
      before: (s) => s.answerNightResultsSeen(),
    );
    await s.settle(tester);
    expect(find.byType(NightBoard), findsOneWidget);
    final (talk, ids) = _talkWithoutTheThird();
    s
      ..answerMe(talk)
      ..resume();
    expect(await _homes(tester), [
      for (final id in ids) id == ids[2] ? HouseLight.dimmed : HouseLight.lit,
    ]);
    await s.close(tester);
  });

  testWidgets('a game this phone comes to without the lobby starts with '
      'everybody home, whoever left the last one', (tester) async {
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_seer'),
      before: (s) => s.answerNightResultsSeen(),
    );
    await s.settle(tester);
    final (talk, ids) = _talkWithoutTheThird();
    s
      ..answerMe(talk)
      ..resume();
    await s.settle(tester);
    List<HouseLight> homes() =>
        tester.widget<VillageScope>(find.byType(VillageScope)).homes;
    expect(homes()[2], HouseLight.dimmed);

    final next = {...recordedMe('me_look_stage'), 'game_id': 'the-next-game'};
    s.http.answer('GET', '/onuw/games/the-next-game/me/', next);
    s
      ..answerTable(tableOf(next))
      ..resume();
    await s.settle(tester);
    await s.settle(tester);
    expect(homes(), List.filled(ids.length, HouseLight.lit));
    await s.close(tester);
  });

  testWidgets('play again on a slow line: the last game\'s friends come home, '
      'and the next nightfall has nothing of them', (tester) async {
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_seer'),
      before: (s) => s.answerNightResultsSeen(),
    );
    await s.settle(tester);
    final (talk, _) = _talkWithoutTheThird();
    s
      ..answerMe(talk)
      ..resume();
    await s.settle(tester);
    List<HouseLight> homes() =>
        tester.widget<VillageScope>(find.byType(VillageScope)).homes;
    expect(homes()[2], HouseLight.dimmed);

    final code = s.me['lobby_code'] as String;
    _lobby(s, homes().length);
    s.http.hold(method: 'GET', path: '/lobbies/$code/');
    s
      ..answerTable(
        serverMyTable(
          code: code,
          isHost: true,
          gameId: s.gameId,
          phase: 'results',
        ),
      )
      ..resume();
    await s.settle(tester);
    await s.settle(tester);
    expect(find.byType(AtTableScreen), findsOneWidget);
    expect(homes()[2], HouseLight.dimmed);

    final next = {...recordedMe('me_look_stage'), 'game_id': 'the-next-game'};
    s.http.answer('GET', '/onuw/games/the-next-game/me/', next);
    // Neither the lobby nor the next game's own answer is in as it is dealt.
    final held = s.http.hold(
      method: 'GET',
      path: '/onuw/games/the-next-game/me/',
    );
    s
      ..hearsTheDeal(tester, 'the-next-game')
      ..answerTable(tableOf(next))
      ..resume();
    await s.settle(tester);
    expect(homes(), isEmpty);
    held.releaseAll();
    await s.settle(tester);
    expect(homes(), everyElement(HouseLight.lit));
    await s.close(tester);
  });
}
