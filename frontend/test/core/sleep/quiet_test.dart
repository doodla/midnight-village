import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/sleep/table_sleep.dart';
import 'package:midnight_village/core/sleep/table_sleep_provider.dart';
import 'package:midnight_village/features/lobby/domain/meant_for.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/sendings_phone.dart';

/// What a table falling asleep does to a tap still on its way, and the rules
/// of who is believed (`TableSleep`).

class _Line implements SleepingLine {
  final told = <String>[];

  @override
  void standStill() => told.add('stand still');

  @override
  void dialForPerson() => told.add('dial');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    registerFallbackValue(Door.forTest());
    registerFallbackValue(const MeantFor.unknownGame());
  });

  test('a Leave with no answer ends as the table falls asleep: its '
      'control is free, and no copy goes, asleep or woken', () {
    onSendingsPhone((phone) {
      phone
        ..leave()
        ..pass(20);
      final sent = phone.leaves.length;
      expect(sent, greaterThan(1));
      final sleep = phone.container.read(tableSleepProvider)..saidByLine();
      phone.pass(5 * 60 * 60);
      expect(phone.leaves, hasLength(sent));
      expect(phone.now, isNull);
      expect(phone.ended, 'NetworkException');
      sleep.wake();
      phone
        ..network.add(null)
        ..pass(60);
      expect(phone.leaves, hasLength(sent));
    });
  });

  group('who is believed', () {
    late DateTime now;
    late TableSleep sleep;
    late _Line line;
    setUp(() {
      now = DateTime.utc(2024);
      sleep = TableSleep(now: () => now);
      line = _Line();
      sleep.add(line);
    });
    tearDown(() => sleep.dispose());

    void later() => now = now.add(const Duration(minutes: 1));
    const table = {'table': <String, Object?>{}, 'asleep': true};

    test('a line that is up is believed before a read', () {
      later();
      sleep
        ..lineOpened(line)
        ..heard('/me/table/', table);
      expect(sleep.asleep, isFalse);
      sleep
        ..lineClosed(line)
        ..heard('/me/table/', table);
      expect(sleep.asleep, isTrue);
      expect(line.told, ['stand still']);
    });

    test('someone who has just come is not told by an old answer', () {
      sleep.heard('/me/table/', table);
      expect(sleep.asleep, isFalse);
    });

    test("another table's sleep, or a running game's, is not this phone's", () {
      later();
      sleep
        ..heard('/lobbies/K7QX4M/', {'asleep': true})
        ..heard('/onuw/games/1/me/', {'asleep': true, 'phase': 'discussion'})
        ..heard('/me/table/', {
          'table': {'status': 'in_game'},
          'asleep': true,
        });
      expect(sleep.asleep, isFalse);
      sleep.gameRuns = true;
      expect(sleep.saidByLine(), isFalse);
      expect(sleep.asleep, isFalse);
    });

    test('a game that starts wakes the phone', () {
      sleep.saidByLine();
      sleep.gameRuns = true;
      expect(sleep.quiet, isFalse);
      expect(line.told, ['stand still', 'dial']);
    });

    test('what waited is let go once, by the tap', () async {
      sleep.saidByLine();
      var gone = 0;
      unawaited(sleep.awake.then((_) => gone++));
      await pumpEventQueue();
      expect(gone, 0);
      sleep
        ..wake()
        ..wake();
      await pumpEventQueue();
      expect(gone, 1);
    });
  });
}
