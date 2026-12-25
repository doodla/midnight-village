import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/sleep/table_sleep.dart';
import 'package:midnight_village/core/sleep/table_sleep_provider.dart';
import 'package:midnight_village/features/lobby/domain/meant_for.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/finger.dart';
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
      expect(sleep.asleep, isFalse);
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

    test('woken with no line: awake for good once a read does not say it '
        'sleeps, and a table still asleep takes it back', () {
      fakeAsync((clock) {
        sleep.saidByLine();
        sleep
          ..wake()
          ..heard('/me/table/', {'table': <String, Object?>{}});
        clock.elapse(const Duration(hours: 1));
        expect(sleep.asleep, isFalse);
        sleep.saidByLine();
        sleep
          ..wake()
          ..heard('/me/table/', table);
        expect(sleep.asleep, isFalse);
        clock.elapse(TableSleep.wishLasts);
        expect(sleep.asleep, isTrue);
        expect(clock.pendingTimers, isEmpty);
      });
    });

    test('a game that starts as the phone wakes keeps it awake', () {
      fakeAsync((clock) {
        sleep.saidByLine();
        sleep.wake();
        sleep.gameRuns = true;
        clock.elapse(const Duration(hours: 1));
        expect(sleep.asleep, isFalse);
        sleep.wake();
        clock.elapse(const Duration(hours: 1));
        expect(sleep.asleep, isFalse);
      });
    });

    test('off the table it is awake; one line giving way to the next is '
        'not off the table', () async {
      sleep.saidByLine();
      final next = _Line();
      sleep
        ..remove(line)
        ..add(next);
      await pumpEventQueue();
      expect(sleep.asleep, isTrue);
      sleep.remove(next);
      await pumpEventQueue();
      expect(sleep.asleep, isFalse);
    });
  });

  for (final spoken in [false, true]) {
    testWidgets("${spoken ? "a screen reader's press" : 'a tap'} anywhere in "
        'the app wakes, before what it presses acts', (tester) async {
      final found = <bool>[];
      late TableSleep sleep;
      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, _) {
              sleep = ref.watch(tableSleepProvider);
              return Semantics(
                button: true,
                label: 'send',
                textDirection: TextDirection.ltr,
                onTap: () => found.add(sleep.asleep),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => found.add(sleep.asleep),
                  child: const SizedBox.expand(),
                ),
              );
            },
          ),
        ),
      );
      sleep.saidByLine();
      if (spoken) {
        tester.platformDispatcher.onSemanticsActionEvent!(
          SemanticsActionEvent(
            type: SemanticsAction.tap,
            nodeId: tester.getSemantics(find.bySemanticsLabel('send')).id,
            viewId: tester.view.viewId,
          ),
        );
      } else {
        await pressAtLikeAFinger(tester, const Offset(100, 100));
      }
      await tester.pump();
      expect(found, [false]);
      expect(sleep.asleep, isFalse);
    });
  }
}
