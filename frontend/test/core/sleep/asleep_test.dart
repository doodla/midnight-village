import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/sleep/table_sleep.dart';
import 'package:midnight_village/design_system/primitives/notice.dart';
import 'package:midnight_village/features/game/presentation/shell/end_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../integration_test/helpers/server_bodies.dart';
import '../../helpers/finger.dart';
import '../../helpers/forgotten_phone.dart';
import '../../helpers/live_game_setup.dart';
import '../../helpers/mock_http_client.dart';
import '../../helpers/sleeping_table.dart';

/// A table that sleeps (the server says so; faked here): a phone forgotten at
/// it sends nothing and opens no line until someone is back at it.

void main() {
  testWidgets('coming back to the page wakes by itself, after five hours at a '
      'waiting table with no request and no line', (tester) async {
    final phone = ForgottenPhone(tester, player: 1)..answerTable();
    await phone.open();
    expect(find.byType(AtTableView), findsOneWidget);
    expect(phone.wakelock.isEnabled, isTrue);

    phone.tableSleeps();
    await phone.expectQuietFor(fiveHours);

    phone.hide();
    await phone.expectQuietFor(const Duration(minutes: 5));
    final (had, before) = (phone.lines.length, phone.asked.length);
    phone.comeBack();
    await phone.pass(const Duration(seconds: 3));
    expect(phone.lines.skip(had).map((l) => l.name), ['lobby']);
    expect(phone.asked.skip(before), contains('GET /lobbies/$sleepyCode/'));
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
    await phone.expectQuietFor(fiveHours);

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
      await phone.expectQuietFor(fiveHours);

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
    await phone.expectQuietFor(fiveHours);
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
    await phone.expectQuietFor(fiveHours);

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
      ..http.answer('GET', '/lobbies/$sleepyCode/', {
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

  testWidgets('a running game never sleeps', (tester) async {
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
    await phone.expectQuietFor(fiveHours);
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
