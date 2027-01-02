import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/config/env.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/game_socket.dart';

import '../../../helpers/game_events.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/mock_websocket.dart';

// The line comes back to a phone that missed the end: its address says so
// (`at=`), the server sends the results on it, and the end board waits for no
// read (contract, section 8). When they do not come, the reads that brought
// them before go out as they did.

/// What the server does with `at` as a line opens.
enum _Server { sendsResults, losesResults, ignoresAt }

/// No retry and no poll falls due inside a test.
const _still = HealTiming(
  firstRetry: Duration(hours: 1),
  maxRetry: Duration(hours: 1),
  tablePoll: Duration(hours: 1),
);

/// The phone says it can send its taps on the line.
const _offer = {if (Env.gameSocketActions) 'actions': '1'};

void main() {
  late List<Uri> opened;
  late List<MockWebSocketChannel> channels;

  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    addTearDown(binding.reset);
    ReconnectingWebSocket.forgetTheBeat();
    opened = [];
    channels = [];
  });

  Future<LiveGameSetup> phone(String me, {HealTiming timing = _still}) async {
    final setup = LiveGameSetup.create(
      recordedMe(me),
      timing: timing,
      channels: (address) {
        opened.add(address);
        return (channels..add(MockWebSocketChannel())).last;
      },
    );
    addTearDown(setup.dispose);
    await setup.load();
    await setup.settle();
    return setup;
  }

  /// A phone that heard its own view of the results, and lost its line before
  /// the results themselves.
  Future<LiveGameSetup> withoutBoard({HealTiming timing = _still}) async {
    final setup = await phone('me_voting_picked', timing: timing);
    channels.last.addServerEvent(GameEvents.ownView(recordedMe('me_results')));
    await setup.settle();
    expect(setup.game.server.phase, GamePhase.results);
    expect(setup.game.outcome, isNull);
    return setup;
  }

  String mePath(LiveGameSetup s) => '/onuw/games/${s.gameId}/me/';
  String resultsPath(LiveGameSetup s) => '/onuw/games/${s.gameId}/results/';

  HeldReplies holdMe(LiveGameSetup s) =>
      s.http.hold(method: 'GET', path: mePath(s));
  HeldReplies holdResults(LiveGameSetup s) =>
      s.http.hold(method: 'GET', path: resultsPath(s));

  ({int me, int results, int table}) asked(LiveGameSetup s) => (
    me: s.meFetches,
    results: s.http.requests.where((r) => r.path == resultsPath(s)).length,
    table: s.tableFetches,
  );

  /// What was asked since [before].
  ({int me, int results, int table}) since(
    ({int me, int results, int table}) before,
    LiveGameSetup s,
  ) {
    final now = asked(s);
    return (
      me: now.me - before.me,
      results: now.results - before.results,
      table: now.table - before.table,
    );
  }

  /// A new line opens; nothing has been said on it yet.
  Future<void> opens(LiveGameSetup setup) async {
    setup.container
        .read(gameWebSocketProvider(setup.gameId))!
        .networkReturned();
    await setup.settle();
  }

  /// What the server says first on the line that just opened, its game at the
  /// results: what `at` asks for, then the beat.
  void serverSpeaks(_Server server) {
    final at = opened.last.queryParameters['at'];
    if (server != _Server.ignoresAt && at != 'results.0') {
      channels.last.addServerEvent(
        GameEvents.ownView(recordedMe('me_results')),
      );
      if (server == _Server.sendsResults) {
        channels.last.addServerEvent(GameEvents.gameResults());
      }
    }
    channels.last.addServerEvent(GameEvents.beat(phase: 'results'));
  }

  test('its own view of the results but no board: `none`, at every opening '
      'until the board is there', () async {
    final setup = await withoutBoard();
    setup.answerResults();
    holdMe(setup);
    await opens(setup);
    await opens(setup);
    expect(opened.map((o) => o.queryParameters), [
      {..._offer, 'at': 'none'}, // nothing loaded yet
      {..._offer, 'at': 'none'},
      {..._offer, 'at': 'none'},
    ]);
    serverSpeaks(_Server.sendsResults);
    await setup.settle();
    await opens(setup);
    expect(opened.last.queryParameters, {..._offer, 'at': 'results.0'});
  });

  for (final (name, held) in [
    ('its own view of the results', true),
    ('its own view of the vote', false),
  ]) {
    test('$name, the results on the line: the board stands before any read '
        'is answered, and none is made for it', () async {
      final setup = held
          ? await withoutBoard()
          : await phone('me_voting_picked');
      setup
        ..answerMe(recordedMe('me_results'))
        ..answerResults();
      final before = asked(setup);
      final reads = holdMe(setup);
      await opens(setup);
      serverSpeaks(_Server.sendsResults);
      expect(setup.game.server.phase, GamePhase.results);
      expect(setup.game.outcome, isNotNull);
      reads.releaseAll();
      await setup.settle();
      channels.last.addServerEvent(GameEvents.beat(phase: 'results'));
      await setup.settle();
      expect(since(before, setup), (me: 1, results: 0, table: 1));
    });
  }

  for (final server in [_Server.losesResults, _Server.ignoresAt]) {
    test('the results do not come (${server.name}): the first beat reads '
        'them, once', () async {
      final setup = await withoutBoard();
      setup
        ..answerMe(recordedMe('me_results'))
        ..answerResults();
      final before = asked(setup);
      final reads = holdMe(setup);
      await opens(setup);
      expect(since(before, setup), (me: 1, results: 0, table: 1));
      serverSpeaks(server);
      await setup.settle();
      expect(since(before, setup), (me: 1, results: 1, table: 1));
      expect(setup.game.outcome, isNotNull);
      reads.releaseAll();
      await setup.settle();
      expect(since(before, setup), (me: 1, results: 1, table: 1));
    });

    test('nor does a beat (${server.name}): `/me/` as it lands reads '
        'them', () async {
      final setup = await withoutBoard();
      setup
        ..answerMe(recordedMe('me_results'))
        ..answerResults();
      final before = asked(setup);
      await opens(setup);
      expect(since(before, setup), (me: 1, results: 1, table: 1));
      expect(setup.game.outcome, isNotNull);
    });
  }

  test('its own view of the vote and an older server: `/me/` once, then the '
      'results', () async {
    final setup = await phone('me_voting_picked');
    setup
      ..answerMe(recordedMe('me_results'))
      ..answerResults();
    final before = asked(setup);
    final reads = holdMe(setup);
    await opens(setup);
    channels.last.addServerEvent(GameEvents.beat(phase: 'results'));
    await setup.settle();
    expect(setup.game.outcome, isNull);
    setup.http.stopHolding(method: 'GET', path: mePath(setup));
    reads.releaseAll();
    await setup.settle();
    expect(setup.game.outcome, isNotNull);
    expect(since(before, setup), (me: 1, results: 1, table: 1));
  });

  for (final lost in [false, true]) {
    test('the seat says the game is over while `/me/` is out, and that read '
        '${lost ? 'fails' : 'is of the vote still'}: it is read again at '
        'once', () async {
      final setup = await phone('me_voting_picked');
      setup.answerTable(tableOf(recordedMe('me_results')));
      final before = asked(setup);
      final reads = holdMe(setup);
      await opens(setup);
      setup
        ..answerMe(recordedMe('me_results'))
        ..answerResults();
      setup.http.stopHolding(method: 'GET', path: mePath(setup));
      lost ? reads.lose() : reads.release();
      await setup.settle();
      expect(setup.game.outcome, isNotNull);
      expect(setup.game.fetchFailing, isFalse);
      expect(since(before, setup), (me: 2, results: 1, table: 1));
    });
  }

  test('a read of the results was failing: the line brings them, and it is '
      'not tried again', () async {
    final setup = await withoutBoard(
      timing: const HealTiming(
        firstRetry: Duration(milliseconds: 200),
        maxRetry: Duration(milliseconds: 200),
        tablePoll: Duration(hours: 1),
      ),
    );
    setup.failGet(resultsPath(setup));
    channels.last.addServerEvent(GameEvents.beat(phase: 'results'));
    await setup.settle();
    expect(setup.game.outcomeFailing, isTrue);
    setup.answerResults();
    holdMe(setup);
    final before = asked(setup);
    await opens(setup);
    serverSpeaks(_Server.sendsResults);
    await setup.wait(const Duration(milliseconds: 500));
    expect(setup.game.outcome, isNotNull);
    expect(setup.game.outcomeFailing, isFalse);
    expect(since(before, setup).results, 0);
  });

  test('a read of the results is out as they come on the line: the board '
      'stands at once, and that read failing is not tried again', () async {
    final setup = await withoutBoard(timing: testHealTiming);
    setup.failGet(resultsPath(setup));
    final results = holdResults(setup);
    holdMe(setup);
    channels.last.addServerEvent(GameEvents.beat(phase: 'results'));
    await setup.settle();
    expect(results.length, 1);
    final before = asked(setup);
    await opens(setup);
    serverSpeaks(_Server.sendsResults);
    expect(setup.game.outcome, isNotNull);
    results.lose();
    await setup.wait(const Duration(milliseconds: 100));
    expect(setup.game.outcomeFailing, isFalse);
    expect(since(before, setup).results, 0);
  });

  test('a read of the results is answered after they came on the line: a '
      'mark heard since stays', () async {
    final setup = await withoutBoard();
    setup.answerResults();
    final results = holdResults(setup);
    holdMe(setup);
    channels.last.addServerEvent(GameEvents.beat(phase: 'results'));
    await setup.settle();
    expect(results.length, 1);
    await opens(setup);
    serverSpeaks(_Server.sendsResults);
    channels.last.addServerEvent(
      GameEvents.againMark(playerId: 27, again: true),
    );
    expect(setup.game.outcome!.marks.again, {27});
    results.release();
    await setup.settle();
    expect(setup.game.outcome!.marks.again, {27});
  });

  test('the board was there already: the same address and reads as ever, its '
      'marks among them', () async {
    final setup = await phone('me_results');
    expect(setup.game.outcome, isNotNull);
    final before = asked(setup);
    await opens(setup);
    expect(opened.last.queryParameters, {..._offer, 'at': 'results.0'});
    serverSpeaks(_Server.sendsResults);
    await setup.settle();
    expect(since(before, setup), (me: 1, results: 1, table: 1));
  });

  test('the middle of the night: its stage, and no results asked', () async {
    final setup = await phone('me_choose_prompt_seer');
    final before = asked(setup);
    await opens(setup);
    expect(opened.last.queryParameters, {..._offer, 'at': 'night.2'});
    channels.last.addServerEvent(GameEvents.beat(phase: 'night', window: 2));
    await setup.settle();
    expect(since(before, setup), (me: 1, results: 0, table: 1));
  });
}
