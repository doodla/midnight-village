import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/storage/device_preferences.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/features/game/presentation/shell/end_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';
import 'package:midnight_village/features/lobby/presentation/last_seat.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/shell_setup.dart';
import '../../../helpers/table_setup.dart';

// A phone at 02 whose connection was down as the game was dealt comes back
// while the game is at any stage: it goes from the table straight to that
// stage. No nightfall and no "your card" on the way, whichever tells it: the
// server on its new sockets (`game_started`, then the game's own `me`), or its
// reads (a server that says nothing at opening). The same for an app opened
// anew at the 02 this device kept: from the opening straight to the stage.

typedef _Json = Map<String, dynamic>;

/// An app just opened, and the reads it waits for.
typedef _Opening = ({
  TableSetup setup,
  HeldReplies table,
  HeldReplies view,
  HeldReplies lobby,
});

/// What is on the screen, one name for each thing a player would see.
enum _Seen {
  opening,
  table,
  cardFrame,
  nightfall,
  dawn,
  card,
  night,
  talk,
  vote,
  end,
}

Set<_Seen> _seen(WidgetTester tester) => {
  for (final (what, type) in const [
    (_Seen.opening, OpeningWait),
    (_Seen.table, AtTableScreen),
    (_Seen.cardFrame, CardWait),
    (_Seen.card, YourCardScreen),
    (_Seen.night, NightScreen),
    (_Seen.night, GameWait),
    (_Seen.talk, TalkWait),
    (_Seen.talk, TalkScreen),
    (_Seen.vote, VoteWait),
    (_Seen.vote, VoteScreen),
    (_Seen.end, EndScreen),
  ])
    if (find.byType(type).evaluate().isNotEmpty) what,
  for (final stage in tester.widgetList<SkyStage>(find.byType(SkyStage)))
    if (stage.turn == SkyTurn.nightfall)
      _Seen.nightfall
    else if (stage.turn == SkyTurn.dawn)
      _Seen.dawn,
};

/// Draws [span] frame by frame; all that was seen.
Future<Set<_Seen>> _watch(WidgetTester tester, Duration span) async {
  const frame = Duration(milliseconds: 50);
  final seen = <_Seen>{};
  for (var at = Duration.zero; at < span; at += frame) {
    await tester.pump(frame);
    seen.addAll(_seen(tester));
  }
  return seen;
}

/// The table of five with Ben's id the player's of [me].
_Json _tableOf(_Json me) {
  final lobby = v2Lobby('detail_auto_deck_5');
  final ben = memberId(lobby, 'Ben');
  final id = me['player_id'] as int;
  for (final member in (lobby['players'] as List).cast<_Json>()) {
    final user = member['user'] as _Json;
    if (user['id'] == ben) {
      user['id'] = id;
    } else if (user['id'] == id) {
      user['id'] = ben;
    }
  }
  final host = lobby['host'] as _Json;
  if (host['id'] == id) host['id'] = ben;
  return lobby;
}

/// The stages a phone can come back to, and all it may see of each.
final _stages = <String, (_Json Function(), String, Set<_Seen>)>{
  'the look': (
    () => recordedMe('me_look_stage'),
    'night',
    {_Seen.table, _Seen.cardFrame, _Seen.nightfall, _Seen.card},
  ),
  'the night, first turn': (
    () => recordedMe('me_choose_prompt_seer'),
    'night',
    {_Seen.table, _Seen.night},
  ),
  'the night, second turn': (
    () => recordedMe('me_window_2_doppelganger_acted'),
    'night',
    {_Seen.table, _Seen.night},
  ),
  'the talk': (
    () => recordedMe('me_discussion_choose_villager'),
    'discussion',
    {_Seen.table, _Seen.talk},
  ),
  'the vote': (
    () => recordedMe('me_voting_unpicked'),
    'voting',
    {_Seen.table, _Seen.vote},
  ),
  'the results': (
    () => resultsMeFor(recordedResults('results'), viewer: 'Ben', host: 'Ana'),
    'results',
    {_Seen.table, _Seen.end},
  ),
};

const _lands = {
  'the look': _Seen.card,
  'the night, first turn': _Seen.night,
  'the night, second turn': _Seen.night,
  'the talk': _Seen.talk,
  'the vote': _Seen.vote,
  'the results': _Seen.end,
};

void main() {
  /// Ben's phone at 02, its connection down as the game was dealt and played
  /// on to [me] ([phase]), its socket now trying again.
  Future<TableSetup> away(WidgetTester tester, _Json me, String phase) async {
    final setup = await TableSetup.pump(
      tester,
      lobby: _tableOf(me),
      viewer: 'Ben',
      healTiming: const HealTiming(),
    );
    expect(_seen(tester), {_Seen.table});
    me['lobby_code'] = setup.code;
    final status = phase == 'results' ? 'finished' : 'in_game';
    final gameId = me['game_id'] as String;
    setup.serverAt({...setup.lobby!, 'status': status});
    setup.http.answer(
      'GET',
      '/me/table/',
      serverMyTable(
        code: setup.code,
        status: status,
        gameId: gameId,
        phase: phase,
      ),
    );
    setup.answerGame(me);
    if (phase == 'results') {
      setup.http.answer(
        'GET',
        '/onuw/games/$gameId/results/',
        recordedResults('results'),
      );
    }
    // A reconnect may read immediately. Install the new server state first.
    await setup.dropLobbySocket();
    return setup;
  }

  void toldAtOpening(TableSetup setup, _Json me) => setup
    ..event({
      ...ContractSamples.map('ws/lobby/game_started'),
      'game_id': me['game_id'],
    })
    ..event(ContractSamples.map('ws/lobby/beat'));

  const trip = Duration(milliseconds: 100);

  for (final MapEntry(key: stage, value: (sample, phase, allowed))
      in _stages.entries) {
    group('back at $stage', () {
      testWidgets('told by its sockets, every read hanging', (tester) async {
        final me = sample();
        final setup = await away(tester, me, phase);
        final gameId = me['game_id'] as String;
        final reads = [
          for (final path in [
            '/lobbies/${setup.code}/',
            '/me/table/',
            '/onuw/games/$gameId/me/',
          ])
            setup.http.hold(method: 'GET', path: path),
        ];
        await _watch(tester, const Duration(seconds: 1));

        toldAtOpening(setup, me);
        final seen = await _watch(tester, trip * 2);
        setup.gameWs.addServerEvent(GameEvents.ownView(me));
        seen.addAll(await _watch(tester, const Duration(seconds: 3)));

        expect(seen.difference(allowed), isEmpty);
        expect(_seen(tester), {_lands[stage]});
        for (final read in reads) {
          read.releaseAll();
        }
        await setup.close(tester);
      });

      testWidgets('told by its reads alone', (tester) async {
        final me = sample();
        final setup = await away(tester, me, phase);
        final gameId = me['game_id'] as String;
        final table = setup.http.hold(method: 'GET', path: '/me/table/');
        final view = setup.http.hold(
          method: 'GET',
          path: '/onuw/games/$gameId/me/',
        );
        final seen = await _watch(tester, const Duration(milliseconds: 1100));
        table.releaseAll();
        seen.addAll(await _watch(tester, trip));
        view.releaseAll();
        seen.addAll(await _watch(tester, const Duration(seconds: 3)));

        expect(seen.difference(allowed), isEmpty);
        expect(_seen(tester), {_lands[stage]});
        await setup.close(tester);
      });
    });
  }

  /// The app opened anew on a device whose kept seat is the waiting table of
  /// Ben, its game now at [me] ([phase]). `/me/table/`, the lobby and the
  /// game's `/me/` are held. [seatRead]: the first `/me/table/` answers other
  /// than where the phone sits now.
  Future<_Opening> openedAnew(
    WidgetTester tester,
    _Json me,
    String phase, {
    void Function(TableSetup setup)? seatRead,
  }) async {
    final lobby = _tableOf(me);
    final code = lobby['code'] as String;
    final gameId = me['game_id'] as String;
    me['lobby_code'] = code;
    final status = phase == 'results' ? 'finished' : 'in_game';
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await DevicePreferences().setFlag(
      '${LastSeat.prefix}${me['player_id']}:$code',
    );
    await LastSeat.restore(DevicePreferences());
    addTearDown(LastSeat.forget);
    late final HeldReplies table, view, read;
    final setup = await TableSetup.pump(
      tester,
      lobby: lobby,
      viewer: 'Ben',
      healTiming: const HealTiming(),
      settle: false,
      before: (s) {
        s
          ..serverAt({...lobby, 'status': status})
          ..answerGame(me);
        s.http.answer(
          'GET',
          '/me/table/',
          serverMyTable(
            code: code,
            status: status,
            gameId: gameId,
            phase: phase,
          ),
        );
        s.http.answer(
          'GET',
          '/onuw/games/$gameId/results/',
          recordedResults('results'),
        );
        seatRead?.call(s);
        table = s.http.hold(method: 'GET', path: '/me/table/');
        view = s.http.hold(method: 'GET', path: '/onuw/games/$gameId/me/');
        read = s.http.hold(method: 'GET', path: '/lobbies/$code/');
      },
    );
    return (setup: setup, table: table, view: view, lobby: read);
  }

  int tableAsks(TableSetup setup) =>
      setup.http.requests.where((r) => r.path == '/me/table/').length;

  final fromTheOpening = <String, Set<_Seen>>{
    'the look': {_Seen.opening, _Seen.night, _Seen.card},
    'the night, first turn': {_Seen.opening, _Seen.night},
    'the night, second turn': {_Seen.opening, _Seen.night},
    'the talk': {_Seen.opening, _Seen.talk},
    'the vote': {_Seen.opening, _Seen.vote},
    'the results': {_Seen.opening, _Seen.end},
  };

  for (final MapEntry(key: stage, value: (sample, phase, _))
      in _stages.entries) {
    group('opened anew at a kept 02 seat, the game at $stage', () {
      for (final lands in ['before the word', 'after the word', 'never']) {
        testWidgets('its lobby read lands $lands: straight to the stage, where '
            'it sits asked twice in all', (tester) async {
          final me = sample();
          final (:setup, :table, :view, :lobby) = await openedAnew(
            tester,
            me,
            phase,
          );
          final seen = await _watch(tester, trip);
          if (lands == 'before the word') lobby.releaseAll();
          seen.addAll(await _watch(tester, trip));
          toldAtOpening(setup, me);
          seen.addAll(await _watch(tester, trip));
          if (lands == 'after the word') lobby.releaseAll();
          seen.addAll(await _watch(tester, trip * 2));
          expect(seen, {_Seen.opening});

          // The seat endpoint recovers for subsequent reads too.
          setup.http.stopHolding(method: 'GET', path: '/me/table/');
          table.releaseAll();
          seen.addAll(await _watch(tester, trip * 2));
          view.releaseAll();
          seen.addAll(await _watch(tester, const Duration(seconds: 3)));

          expect(seen.difference(fromTheOpening[stage]!), isEmpty);
          expect(_seen(tester), {_lands[stage]});
          // As the app opens, and as the game's socket does.
          expect(tableAsks(setup), 2);
          lobby.releaseAll();
          await setup.close(tester);
        });
      }

      for (final fails in [true, false]) {
        testWidgets('told while where it sits is being read, which then '
            '${fails ? 'fails' : 'hangs'}: the word and the lobby are enough', (
          tester,
        ) async {
          final me = sample();
          final (:setup, :table, :view, :lobby) = await openedAnew(
            tester,
            me,
            phase,
            seatRead: (s) =>
                s.http.answer('GET', '/me/table/', 'Server Error', status: 503),
          );
          final seen = await _watch(tester, trip);
          toldAtOpening(setup, me);
          seen.addAll(await _watch(tester, trip));
          if (fails) table.releaseAll();
          seen.addAll(await _watch(tester, trip));
          lobby.releaseAll();
          seen.addAll(await _watch(tester, trip));
          expect(seen, {_Seen.opening});
          view.releaseAll();
          seen.addAll(await _watch(tester, const Duration(seconds: 3)));

          expect(seen.difference(fromTheOpening[stage]!), isEmpty);
          expect(_seen(tester), {_lands[stage]});
          table.releaseAll();
          await setup.close(tester);
        });
      }

      testWidgets('where it sits cannot be read: the word is enough', (
        tester,
      ) async {
        final me = sample();
        final (:setup, :table, :view, :lobby) = await openedAnew(
          tester,
          me,
          phase,
          seatRead: (s) =>
              s.http.answer('GET', '/me/table/', 'Server Error', status: 503),
        );
        table.releaseAll();
        lobby.releaseAll();
        final seen = await _watch(tester, trip * 2);
        toldAtOpening(setup, me);
        seen.addAll(await _watch(tester, trip * 2));
        expect(seen, {_Seen.opening});
        view.releaseAll();
        seen.addAll(await _watch(tester, const Duration(seconds: 3)));

        expect(seen.difference(fromTheOpening[stage]!), isEmpty);
        expect(_seen(tester), {_lands[stage]});
        await setup.close(tester);
      });
    });
  }

  testWidgets('opened anew, the seat read before the deal: it is asked once '
      'more, and the game is there', (tester) async {
    final me = recordedMe('me_look_stage');
    final (:setup, :table, :view, :lobby) = await openedAnew(
      tester,
      me,
      'night',
      seatRead: (s) =>
          s.http.answer('GET', '/me/table/', serverMyTable(code: s.code)),
    );
    final named = serverMyTable(
      code: setup.code,
      status: 'in_game',
      gameId: me['game_id'] as String,
    );
    toldAtOpening(setup, me);
    await _watch(tester, trip);
    setup.http.answer('GET', '/me/table/', named);
    table.releaseAll();
    lobby.releaseAll();
    view.releaseAll();
    await _watch(tester, trip);
    expect(table.length, 1);
    table.releaseAll();
    view.releaseAll();
    await _watch(tester, trip);
    view.releaseAll();
    await _watch(tester, const Duration(seconds: 3));
    expect(_seen(tester), {_Seen.card});
    await setup.close(tester);
  });

  testWidgets('told of a game that cannot be read: the night waits, with '
      '"Try again", and no card is promised', (tester) async {
    final me = recordedMe('me_voting_unpicked');
    final setup = await away(tester, me, 'night');
    setup.http.answer(
      'GET',
      '/onuw/games/${me['game_id']}/me/',
      'Server Error',
      status: 503,
    );
    await _watch(tester, const Duration(seconds: 1));
    toldAtOpening(setup, me);
    final seen = await _watch(tester, const Duration(seconds: 1));

    expect(seen.difference({_Seen.table, _Seen.night}), isEmpty);
    expect(_seen(tester), {_Seen.night});
    expect(find.text(BannerCopy.tryAgain), findsOneWidget);

    setup.gameWs.addServerEvent(GameEvents.ownView(me));
    await _watch(tester, const Duration(seconds: 1));
    expect(_seen(tester), {_Seen.vote});
    await setup.close(tester);
  });

  testWidgets('a deal heard on a connection in use: the night falls at once, '
      'its /me/ still out', (tester) async {
    final me = recordedMe('me_look_stage');
    final setup = await away(tester, me, 'night');
    setup.http.hold(method: 'GET', path: '/me/table/');
    final view = setup.http.hold(
      method: 'GET',
      path: '/onuw/games/${me['game_id']}/me/',
    );
    setup.serverAt({...setup.lobby!, 'status': 'waiting'});
    setup.answerGame(me);
    await _watch(tester, const Duration(milliseconds: 1500));
    setup.event(ContractSamples.map('ws/lobby/beat'));
    await tester.pump();
    setup.event({
      ...ContractSamples.map('ws/lobby/game_started'),
      'game_id': me['game_id'],
    });
    final seen = await _watch(tester, const Duration(milliseconds: 200));

    expect(seen, containsAll([_Seen.cardFrame, _Seen.nightfall]));
    view.releaseAll();
    await _watch(tester, const Duration(seconds: 3));
    expect(_seen(tester), {_Seen.card});
    await setup.close(tester);
  });

  testWidgets('from the end of the game before, play again and the deal both '
      'missed: the end board stays until the vote is there', (tester) async {
    final results = recordedResults('results');
    final s = await ShellSetup.pump(
      tester,
      resultsMeFor(results, viewer: 'Ben', host: 'Ana'),
      healTiming: const HealTiming(),
      before: (s) => s.answerResults(results),
    );
    await s.settle(tester);
    expect(_seen(tester), {_Seen.end});
    final code = s.me['lobby_code'] as String;
    const next = '00000000-0000-4000-a000-0000000000aa';
    s.socket(connected: false);
    await tester.pump();
    s.answerLobby(code);
    s.answerTable(serverMyTable(code: code, status: 'in_game', gameId: next));
    s.http.answer('GET', '/onuw/games/$next/me/', {
      ...recordedMe('me_voting_unpicked'),
      'game_id': next,
      'lobby_code': code,
      'player_id': s.me['player_id'],
    });
    final view = s.http.hold(method: 'GET', path: '/onuw/games/$next/me/');
    s.socket(connected: true);
    final seen = await _watch(tester, const Duration(milliseconds: 500));
    expect(view.length, 1);
    expect(seen, {_Seen.end});

    view.releaseAll();
    seen.addAll(await _watch(tester, const Duration(seconds: 3)));
    expect(seen, {_Seen.end, _Seen.vote});
    expect(_seen(tester), {_Seen.vote});
    await s.close(tester);
  });
}
