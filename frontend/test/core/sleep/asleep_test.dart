import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/sleep/table_sleep.dart';
import 'package:midnight_village/core/sleep/table_sleep_provider.dart';
import 'package:midnight_village/design_system/primitives/notice.dart';
import 'package:midnight_village/features/game/presentation/shell/asleep_cover.dart';
import 'package:midnight_village/features/game/presentation/shell/end_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../integration_test/helpers/server_bodies.dart';
import '../../helpers/contract/server_json.dart';
import '../../helpers/finger.dart';
import '../../helpers/forgotten_phone.dart';
import '../../helpers/live_game_setup.dart';
import '../../helpers/mock_http_client.dart';
import '../../helpers/outcome_samples.dart';

/// A table that sleeps (the server says so; faked here): a phone forgotten at
/// it sends nothing and opens no line until someone is back at it.

const _code = 'K7QX4M';
const _hours = Duration(hours: 5);

Map<String, dynamic> _asleep(Map<String, dynamic> body, bool asleep) =>
    asleep ? {...body, 'asleep': true} : body;

extension on ForgottenPhone {
  TableSleep get sleep => ProviderScope.containerOf(
    tester.element(find.byType(AsleepCover)),
  ).read(tableSleepProvider);

  /// The server's bodies at the waiting table, saying whether it sleeps.
  void answerTable({bool asleep = false}) {
    http
      ..answer(
        'GET',
        '/me/table/',
        _asleep(serverMyTable(code: _code, isHost: true), asleep),
        offContract: asleep,
      )
      ..answer(
        'GET',
        '/lobbies/$_code/',
        _asleep(
          serverLobby(
            code: _code,
            seats: [(id: player, name: 'Ana'), (id: 2, name: 'Bo')],
            hostId: player,
          ),
          asleep,
        ),
        offContract: asleep,
      );
  }

  /// At [me]'s game.
  void answerGame(Map<String, dynamic> me, {bool asleep = false}) {
    final id = me['game_id'] as String;
    http
      ..answer(
        'GET',
        '/me/table/',
        _asleep(tableOf(me), asleep),
        offContract: asleep,
      )
      ..answer(
        'GET',
        '/onuw/games/$id/me/',
        _asleep(me, asleep),
        offContract: asleep,
      )
      ..answer('GET', '/onuw/games/$id/results/', recordedResults('results'))
      ..answer(
        'GET',
        '/lobbies/${me['lobby_code']}/',
        serverLobby(
          code: me['lobby_code'] as String,
          seats: [(id: player, name: 'Ana'), (id: 2, name: 'Bo')],
          hostId: player,
          status: me['phase'] == 'results' ? 'finished' : 'in_game',
        ),
      );
  }

  Future<void> open({Future<void>? unseen}) => start(
    client: (ref, http) => AuthenticatedClient.forTesting(
      dio: http.dio,
      now: tester.binding.clock.now,
      sleep: ref.watch(tableSleepProvider),
    ),
    overrides: [unseenUntilProvider.overrideWithValue(unseen)],
  );

  /// The server puts the table to sleep: every line is closed, and one the
  /// app dials by itself is taken and closed again.
  void tableSleeps() {
    closesWith = (address) =>
        address.queryParameters['auto'] == '1' ? 4011 : null;
    for (final line in [...up]) {
      unawaited(line.channel.close(4011));
    }
  }

  Future<void> expectQuietFor(Duration time) async {
    final (before, had, seen) = (asked.length, lines.length, looks);
    await pass(time);
    expect(asked.skip(before), isEmpty);
    expect(lines.skip(had).map((l) => l.address), isEmpty);
    expect(looks, seen);
    expect(up, isEmpty);
    expect(wakelock.isEnabled, isFalse);
  }
}

void main() {
  testWidgets('forgotten at a waiting table for five hours: no request and no '
      'line after it is told; back in sight it wakes by itself', (
    tester,
  ) async {
    final phone = ForgottenPhone(tester, player: 1)..answerTable();
    await phone.open();
    expect(find.byType(AtTableView), findsOneWidget);
    expect(phone.wakelock.isEnabled, isTrue);

    phone.tableSleeps();
    await phone.expectQuietFor(_hours);

    phone.hide();
    await phone.expectQuietFor(const Duration(minutes: 5));
    final (had, before) = (phone.lines.length, phone.asked.length);
    phone.comeBack();
    await phone.pass(const Duration(seconds: 3));
    expect(phone.lines.skip(had).map((l) => l.name), ['lobby']);
    expect(phone.asked.skip(before), contains('GET /lobbies/$_code/'));
    expect(phone.sleep.asleep, isFalse);
    expect(phone.wakelock.isEnabled, isTrue);
    await phone.close();
  });

  testWidgets('from the end board: the same, and a tap wakes it, pressing '
      'nothing underneath', (tester) async {
    final me = recordedMe('me_results');
    final phone = ForgottenPhone(tester, player: me['player_id'] as int)
      ..answerGame(me);
    await phone.open();
    expect(find.byType(EndScreen), findsOneWidget);
    await phone.pass(const Duration(seconds: 30));

    phone.tableSleeps();
    await phone.expectQuietFor(_hours);

    final had = phone.lines.length;
    await pressAtLikeAFinger(tester, tester.getCenter(find.byType(EndScreen)));
    await phone.pass(const Duration(seconds: 3));
    expect(phone.lines.length, greaterThan(had));
    expect(phone.lines.skip(had).where((l) => l.byItself), isEmpty);
    expect(phone.sleep.asleep, isFalse);
    expect(phone.asked.where((r) => !r.startsWith('GET')), isEmpty);
    await phone.close();
  });

  for (final (place, me) in [
    ('a waiting table', null),
    ('the end board', recordedMe('me_results')),
  ]) {
    testWidgets('a page that loads itself again at $place while it sleeps: '
        'told by its first reads, then nothing for five hours; seen, it '
        'wakes', (tester) async {
      final phone =
          ForgottenPhone(
              tester,
              player: me == null ? 1 : me['player_id'] as int,
            )
            ..closesWith = (address) =>
                address.queryParameters['auto'] == '1' ? 4011 : null;
      me == null
          ? phone.answerTable(asleep: true)
          : phone.answerGame(me, asleep: true);
      final seen = Completer<void>();
      await phone.open(unseen: seen.future);
      expect(phone.lines.where((l) => !l.byItself), isEmpty);
      await phone.expectQuietFor(_hours);

      me == null ? phone.answerTable() : phone.answerGame(me);
      final had = phone.lines.length;
      seen.complete();
      await phone.pass(const Duration(seconds: 3));
      expect(phone.lines.skip(had), isNotEmpty);
      expect(phone.lines.skip(had).where((l) => l.byItself), isEmpty);
      expect(phone.sleep.asleep, isFalse);
      expect(find.byType(me == null ? AtTableView : EndScreen), findsOneWidget);
      await phone.close();
    });
  }

  testWidgets('a phone whose lines never open is told by what it reads', (
    tester,
  ) async {
    final phone = ForgottenPhone(tester, player: 1)
      ..answerTable()
      ..noNetwork = true;
    await phone.open();
    await phone.pass(const Duration(minutes: 1));
    phone.answerTable(asleep: true);
    await phone.pass(const Duration(seconds: 20));
    await phone.expectQuietFor(_hours);
    await phone.close();
  });

  testWidgets('no line opens for a tap: it sleeps on, and the next tap tries '
      'again', (tester) async {
    final phone = ForgottenPhone(tester, player: 1)..answerTable();
    await phone.open();
    phone.tableSleeps();
    await phone.pass(const Duration(minutes: 1));

    phone
      ..answerTable(asleep: true)
      ..noNetwork = true;
    final had = phone.lines.length;
    await pressAtLikeAFinger(tester, const Offset(100, 300));
    await phone.pass(TableSleep.wishLasts + const Duration(seconds: 1));
    expect(phone.lines.length, greaterThan(had));
    expect(phone.lines.skip(had).where((l) => l.byItself), isEmpty);
    expect(phone.sleep.asleep, isTrue);
    await phone.expectQuietFor(_hours);

    phone
      ..answerTable()
      ..noNetwork = false;
    await pressAtLikeAFinger(tester, const Offset(100, 300));
    await phone.pass(const Duration(seconds: 2));
    expect(phone.sleep.asleep, isFalse);
    expect(phone.up, isNotEmpty);
    await phone.close();
  });

  testWidgets('a table that closed while it slept is shown closed, as any', (
    tester,
  ) async {
    final phone = ForgottenPhone(tester, player: 1)..answerTable();
    await phone.open();
    phone.tableSleeps();
    await phone.pass(const Duration(hours: 1));

    phone
      ..noNetwork = true
      ..http.answer('GET', '/me/table/', {'table': null})
      ..http.answer('GET', '/lobbies/$_code/', {
        'error': {'status_code': 404, 'detail': 'Not found'},
      }, status: 404)
      ..http.answer('GET', '/stats/online/', ServerBodies.onlineStats)
      ..http.answer(
        'GET',
        '/onuw/me/recent-games/',
        ServerBodies.recentGamesNone,
      );
    phone
      ..hide()
      ..comeBack();
    await phone.pass(const Duration(seconds: 10));
    expect(find.byType(AtTableView), findsNothing);
    await phone.close();
  });

  testWidgets('a running game never sleeps, whatever arrives', (tester) async {
    final me = recordedMe('me_discussion_choose_seer');
    final phone = ForgottenPhone(tester, player: me['player_id'] as int)
      ..answerGame(me)
      ..http.answer(
        'POST',
        '/onuw/games/${me['game_id']}/night-results/seen/',
        recordedMe('night_results_seen_in_talk'),
      );
    await phone.open();
    expect(find.byType(TalkScreen), findsOneWidget);
    final (had, before) = (phone.lines.length, phone.asked.length);

    phone.answerGame(me, asleep: true);
    for (final line in [...phone.up]) {
      unawaited(line.channel.close(4011));
    }
    await phone.pass(const Duration(seconds: 10));
    expect(phone.lines.length, greaterThan(had));
    expect(phone.asked.length, greaterThan(before));
    expect(phone.up, isNotEmpty);
    expect(phone.sleep.asleep, isFalse);
    expect(phone.wakelock.isEnabled, isTrue);
    await phone.close();
  });

  testWidgets('no timer runs on in a phone asleep', (tester) async {
    final phone = ForgottenPhone(tester, player: 1)..answerTable();
    await phone.counted(() async {
      await phone.open();
      await phone.pass(const Duration(minutes: 1));
      phone.tableSleeps();
      await phone.pass(const Duration(minutes: 1));
      expect(phone.turning, isEmpty);
      await phone.close();
    });
  });

  testWidgets('back on a network where no line opens but reads do: awake at '
      'the table, and in the game a friend starts', (tester) async {
    final me = recordedMe('me_discussion_choose_seer');
    final phone = ForgottenPhone(tester, player: me['player_id'] as int)
      ..answerTable();
    await phone.open();
    phone.tableSleeps();
    await phone.pass(const Duration(hours: 1));

    phone.noNetwork = true;
    await pressAtLikeAFinger(tester, const Offset(100, 300));
    await phone.pass(const Duration(minutes: 2));
    expect(phone.sleep.asleep, isFalse);
    expect(find.byType(AtTableView), findsOneWidget);

    phone
      ..answerGame(me)
      ..http.answer(
        'POST',
        '/onuw/games/${me['game_id']}/night-results/seen/',
        recordedMe('night_results_seen_in_talk'),
      );
    await phone.pass(const Duration(minutes: 2));
    expect(find.byType(TalkScreen), findsOneWidget);
    expect(phone.sleep.asleep, isFalse);
    await phone.close();
  });

  testWidgets('a tap with no network at all: the page says so as it does '
      'today, until it sleeps on', (tester) async {
    final phone = ForgottenPhone(tester, player: 1)..answerTable();
    await phone.open();
    phone.tableSleeps();
    await phone.pass(const Duration(hours: 1));
    expect(find.byType(LostSign), findsNothing);

    phone
      ..noNetwork = true
      ..noAnswers = true;
    await pressAtLikeAFinger(tester, const Offset(100, 300));
    await phone.pass(const Duration(seconds: 5));
    expect(find.byType(LostSign), findsWidgets);
    expect(phone.sleep.asleep, isFalse);
    await phone.pass(TableSleep.wishLasts);
    expect(phone.sleep.asleep, isTrue);
    await phone.expectQuietFor(_hours);
    await phone.close();
  });

  testWidgets('a Leave that never arrived before the table fell asleep: the '
      'player sees they still sit there', (tester) async {
    final phone = ForgottenPhone(tester, player: 1)..answerTable();
    await phone.open();
    phone.noAnswers = true;
    tester.widget<AtTableView>(find.byType(AtTableView)).onLeave!();
    await phone.pass(const Duration(seconds: 20));
    expect(find.byType(AtTableView), findsOneWidget);
    phone.tableSleeps();
    await phone.pass(const Duration(hours: 1));

    phone.noAnswers = false;
    await pressAtLikeAFinger(tester, const Offset(100, 300));
    await phone.pass(const Duration(seconds: 5));
    final table = tester.widget<AtTableView>(find.byType(AtTableView));
    expect(table.leaving, isFalse);
    expect(phone.asked.where((r) => r.startsWith('POST')), isEmpty);
    expect(table.leaveFailure, isNotNull);
    await phone.close();
  });
}
