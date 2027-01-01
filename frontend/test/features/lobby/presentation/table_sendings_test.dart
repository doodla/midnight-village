import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_exception.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/websocket/socket_health.dart';
import 'package:midnight_village/design_system/feel/control_taps.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/lobby/domain/meant_for.dart';
import 'package:midnight_village/features/lobby/domain/where_am_i.dart';
import 'package:midnight_village/features/lobby/presentation/join_flow.dart';
import 'package:midnight_village/features/lobby/presentation/table_sendings.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/contract/server_json.dart';
import '../../../helpers/sendings_phone.dart';

// Which of the table's own taps goes, how long, and what stops it
// (`TableSendings`), on a clock the test turns. The screens on the same:
// `table_taps_land_test.dart` (02), `end_board_taps_land_test.dart`.

void main() {
  setUpAll(() {
    registerFallbackValue(Door.forTest());
    registerFallbackValue(const MeantFor.unknownGame());
  });

  test('a Leave with no answer goes again on a growing backoff, for as long '
      'as it takes, and no timer outlives the app', () {
    onSendingsPhone((phone) {
      phone
        ..leave()
        ..pass(70);
      expect(phone.leaves, [0, 1, 3, 7, 15, 25, 35, 45, 55, 65]);
      expect(phone.ended, 'NetworkException');
      expect(
        phone.now,
        const TableSending(TableTap.leave, sendingsCode, lost: true),
      );
    });
  });

  test('nobody does anything for hours on a line that is gone: a Leave stops '
      'going by itself after an hour, and a sign brings one copy, for the '
      'same game', () {
    onSendingsPhone((phone) {
      phone
        ..leave()
        ..pass(3 * 60 * 60);
      expect(phone.leaves.last, inInclusiveRange(3500, 3610));
      expect(phone.clock.pendingTimers, isEmpty);
      expect(
        phone.now,
        const TableSending(TableTap.leave, sendingsCode, lost: true),
      );
      final sent = phone.leaves.length;
      phone.network.add(null);
      phone.pass(60 * 60);
      expect(phone.leaves, hasLength(sent + 1));
      expect(phone.meant.toSet(), hasLength(1));
      expect(phone.clock.pendingTimers, isEmpty);
    });
  });

  test('a phone that slept for hours between the tap and its answer sends one '
      'copy on waking, for the same game, and none by itself after', () {
    onSendingsPhone((phone) {
      phone.line = () => Completer<void>().future;
      phone
        ..leave()
        ..pass(3)
        ..slept = const Duration(hours: 5)
        ..line = (() => Future.error(noLine))
        ..resumes.add(1)
        ..pass(5 * 60);
      expect(phone.leaves.length, inInclusiveRange(2, 3));
      expect(phone.meant.toSet(), hasLength(1));
      expect(phone.now?.lost, isTrue);
    });
  });

  group('what a Leave says it is for', () {
    MyTable? at({String code = sendingsCode, String? game}) => MyTable.parse(
      serverMyTable(
        code: code,
        gameId: game,
        phase: game == null ? 'night' : 'results',
      ),
    );

    /// [table] is what `/me/table/` last said to this phone; null: it has
    /// not answered.
    void reads(SendingsPhone phone, MyTable? table) {
      when(() => phone.service.fetchMyTable()).thenAnswer(
        (_) =>
            table == null ? Completer<MyTable?>().future : Future.value(table),
      );
      phone.container.listen(myTableProvider, (_, _) {});
      phone.clock.flushMicrotasks();
    }

    for (final (what, table, meant) in [
      ('the finished game', at(game: 'g1'), const MeantFor.after('g1')),
      ('no game: none yet', at(), const MeantFor.after(null)),
      ('unknown: just reloaded', null, const MeantFor.unknownGame()),
      (
        'unknown: another table',
        at(code: 'OTHER1', game: 'g1'),
        const MeantFor.unknownGame(),
      ),
    ]) {
      test(what, () {
        onSendingsPhone((phone) {
          reads(phone, table);
          phone
            ..line = (() async {})
            ..leave();
          expect(phone.meant, [meant]);
        });
      });
    }

    test('unknown when nothing has asked where this phone sits', () {
      onSendingsPhone((phone) {
        phone.leave();
        expect(phone.meant, [const MeantFor.unknownGame()]);
      });
    });

    test('the same in every copy, whatever is read since; "Try again" is a '
        'new tap', () {
      onSendingsPhone((phone) {
        reads(phone, at());
        phone
          ..leave()
          ..pass(2);
        when(
          () => phone.service.fetchMyTable(),
        ).thenAnswer((_) async => at(game: 'g1'));
        phone.container.invalidate(myTableProvider);
        phone.pass(30);
        expect(phone.leaves.length, greaterThan(5));
        expect(phone.meant.toSet(), {const MeantFor.after(null)});
        final sent = phone.meant.length;
        phone
          ..line = (() async {})
          ..leave();
        expect(phone.meant.skip(sent), [const MeantFor.after('g1')]);
      });
    });

    test('the game the screen shows, whatever /me/table/ names', () {
      onSendingsPhone((phone) {
        reads(phone, at(game: 'g2'));
        phone
          ..line = (() async {})
          ..leave(gameId: 'g1');
        expect(phone.meant, [const MeantFor.after('g1')]);
      });
    });
  });

  test('a Start goes by itself for a minute after the tap, then no more', () {
    onSendingsPhone((phone) {
      final sent = <int>[];
      unawaited(
        phone.sendings
            .send<String>(TableTap.start, sendingsCode, (copy) {
              sent.add(phone.clock.elapsed.inSeconds);
              throw noLine;
            })
            .then((_) {}, onError: (_) {}),
      );
      phone.pass(200);
      expect(sent, [0, 1, 3, 7, 15, 25, 35, 45, 55]);
      expect(phone.now, isNull);
      phone.network.add(null);
      phone.pass(60);
      expect(sent, hasLength(9));
    });
  });

  test('a phone that slept through a game and wakes at the same waiting table '
      'does not deal again', () {
    onSendingsPhone((phone) {
      var sent = 0;
      unawaited(
        phone.sendings
            .send<String>(TableTap.start, sendingsCode, (copy) {
              sent++;
              return Completer<String>().future;
            })
            .then((_) {}, onError: (_) {}),
      );
      phone
        ..pass(1)
        ..slept = const Duration(minutes: 20)
        ..network.add(null)
        ..pass(30);
      expect(sent, 1);
    });
  });

  test('the first copy leaves in the tap itself, before anything is '
      'awaited', () {
    onSendingsPhone((phone) {
      unawaited(
        phone.sendings.leave(sendingsCode).then((_) {}, onError: (_) {}),
      );
      expect(phone.leaves, [0]);
    });
  });

  test('a new name for the same player stops nothing and sends nothing '
      'more', () {
    onSendingsPhone((phone) {
      phone.leave();
      (phone.container.read(authProvider.notifier) as TurnedAccount).rename(
        'Anna',
      );
      phone.pass(20);
      expect(phone.leaves, [0, 1, 3, 7, 15]);
    });
  });

  group('a Leave with no answer stops', () {
    void lostThen(void Function(SendingsPhone phone) happens) =>
        onSendingsPhone((phone) {
          phone
            ..leave()
            ..pass(20);
          expect(phone.now?.lost, isTrue);
          happens(phone);
          phone.clock.flushMicrotasks();
          final sent = phone.leaves.length;
          phone.network.add(null);
          phone.container.read(socketHealthProvider)
            ..report('lobby', up: true)
            ..spoke();
          phone.pass(60);
          expect(phone.leaves, hasLength(sent));
          expect(phone.now, isNull);
        });

    test('when this phone joins a table, the same one or another', () {
      lostThen((phone) {
        when(
          () => phone.service.joinLobby(any(), any()),
        ).thenAnswer((_) => Completer<Never>().future);
        unawaited(
          phone.container
              .read(joinFlowProvider.notifier)
              .join('Ben', sendingsCode),
        );
      });
    });

    test('when this phone starts a table', () {
      lostThen((phone) {
        when(
          () => phone.service.createTable(any()),
        ).thenAnswer((_) => Completer<Never>().future);
        unawaited(phone.container.read(joinFlowProvider.notifier).start('Ben'));
      });
    });

    test('when another player signs in: nothing is sent as them', () {
      lostThen(
        (phone) =>
            (phone.container.read(authProvider.notifier) as TurnedAccount)
                .become(2),
      );
    });

    test('when the table is known to be gone', () {
      lostThen((phone) => phone.sendings.tableGone(sendingsCode));
    });

    test('when the player goes on at the table', () {
      lostThen((phone) => phone.sendings.stays());
    });

    test('when they tap anything else, or answer with no control', () {
      lostThen((phone) => ControlTaps.instance.other());
    });
  });

  test('told lost once and going again since, a tap to stay ends it; one '
      'never told lost goes on', () {
    onSendingsPhone((phone) {
      phone.line = () => Completer<void>().future;
      phone.leave();
      phone.sendings.stays();
      ControlTaps.instance.other();
      expect(phone.now, const TableSending(TableTap.leave, sendingsCode));
      phone
        ..pass(11)
        ..network.add(null);
      phone.clock.flushMicrotasks();
      expect(phone.now?.lost, isFalse, reason: 'busy again');
      final sent = phone.leaves.length;
      ControlTaps.instance.other();
      phone
        ..network.add(null)
        ..pass(60);
      expect(phone.now, isNull);
      expect(phone.leaves, hasLength(sent));
    });
  });

  test('a tap is not sent once its phone slept past it, whatever it waited '
      'for; a Leave still is', () {
    for (final (tap, goes) in [
      (TableTap.start, false),
      (TableTap.playAgain, false),
      (TableTap.leave, true),
    ]) {
      onSendingsPhone((phone) {
        final waits = Completer<void>();
        final wanted = <bool>[];
        final left = <bool>[];
        unawaited(
          phone.sendings
              .send<String>(tap, sendingsCode, (copy) async {
                await waits.future;
                wanted.add(copy.wanted);
                copy.door.require('the write');
                left.add(true);
                return 'done';
              })
              .then((_) {}, onError: (_) {}),
        );
        phone
          ..pass(1)
          ..slept = const Duration(minutes: 20);
        waits.complete();
        phone.clock.flushMicrotasks();
        expect(wanted, [goes]);
        expect(left, goes ? [true] : isEmpty);
      });
    }
  });

  group('a refused copy of Play again reads where the phone sits, and by '
      'then', () {
    void refusedThen(
      void Function(SendingsPhone phone) meanwhile, {
      required int reads,
    }) => onSendingsPhone((phone) {
      final finished = MyTable.parse(
        serverMyTable(
          code: sendingsCode,
          isHost: true,
          status: 'finished',
          gameId: 'g',
          phase: 'results',
        ),
      );
      when(
        () => phone.service.fetchMyTable(),
      ).thenAnswer((_) async => finished);
      phone.container.listen(myTableProvider, (_, _) {});
      when(
        () => phone.service.playAgain(any(), any(), meant: any(named: 'meant')),
      ).thenThrow(noLine);
      unawaited(
        phone.sendings
            .playAgain(sendingsCode, gameId: 'g')
            .then((_) {}, onError: (_) {}),
      );
      phone.clock.flushMicrotasks();
      final where = Completer<MyTable?>();
      when(() => phone.service.fetchMyTable()).thenAnswer((_) => where.future);
      when(
        () => phone.service.playAgain(any(), any(), meant: any(named: 'meant')),
      ).thenThrow(const UnhandledHttpException(409, 'not finished'));
      phone.network.add(null);
      phone.clock.flushMicrotasks();
      meanwhile(phone);
      clearInteractions(phone.service);
      where.complete(
        MyTable.parse(serverMyTable(code: sendingsCode, isHost: true)),
      );
      phone.clock.flushMicrotasks();
      phone.container.read(myTableProvider);
      phone.clock.flushMicrotasks();
      reads == 0
          ? verifyNever(() => phone.service.fetchMyTable())
          : verify(() => phone.service.fetchMyTable()).called(reads);
    });

    test('another player is signed in: it is not their seat, theirs is '
        'read', () {
      refusedThen(
        (phone) =>
            (phone.container.read(authProvider.notifier) as TurnedAccount)
                .become(2),
        reads: 1,
      );
    });

    test('nobody is signed in: it is nobody\'s seat', () {
      refusedThen(
        (phone) =>
            (phone.container.read(authProvider.notifier) as TurnedAccount)
                .signOut(),
        reads: 1,
      );
    });

    test('nothing changed: that is the seat, with no further read', () {
      refusedThen((_) {}, reads: 0);
    });
  });

  test('the app coming back to the front sends a Leave that hangs once '
      'more', () {
    onSendingsPhone((phone) {
      phone.line = () => Completer<void>().future;
      phone
        ..leave()
        ..pass(3);
      phone.resumes.add(1);
      phone.clock.flushMicrotasks();
      expect(phone.leaves, [0, 3]);
    });
  });

  test('the table gone while a Leave is out: that is having left', () {
    onSendingsPhone((phone) {
      phone.line = () => Completer<void>().future;
      phone.leave();
      phone.sendings.tableGone(sendingsCode);
      phone.clock.flushMicrotasks();
      expect(phone.ended, 'true');
    });
  });

  test('a Leave the server failed (5xx) is lost at once and does not go by '
      'itself, until the line comes back', () {
    onSendingsPhone((phone) {
      phone
        ..line = (() => Future.error(const ServerException(503)))
        ..leave();
      expect(phone.ended, 'ServerException');
      phone.pass(60);
      expect(phone.leaves, [0]);
      phone.line = () async {};
      phone.network.add(null);
      phone.clock.flushMicrotasks();
      expect(phone.leaves, [0, 60]);
      expect(phone.now, isNull);
    });
  });

  test('a second tap while it goes is the same Leave; one after it is lost '
      'goes at once', () {
    onSendingsPhone((phone) {
      phone.line = () => Completer<void>().future;
      phone
        ..leave()
        ..leave();
      expect(phone.leaves, [0]);
      phone.pass(11);
      expect(phone.ended, 'NetworkException');
      phone
        ..line = (() async {})
        ..leave();
      expect(phone.leaves.last, 11);
      expect(phone.ended, 'true');
    });
  });

  test('"Try again" on a line still gone says "Not sent." at once, and it '
      'still goes by itself', () {
    onSendingsPhone((phone) {
      phone
        ..leave()
        ..pass(11)
        ..ended = null
        ..leave();
      expect(phone.ended, 'NetworkException');
      final sent = phone.leaves.length;
      phone.pass(2);
      expect(phone.leaves.length, greaterThan(sent));
    });
  });

  test('off the table by where the server says this phone sits: left, though '
      'every copy hangs', () {
    onSendingsPhone((phone) {
      when(
        () => phone.service.fetchMyTable(retryOnSilence: false),
      ).thenAnswer((_) async => null);
      phone
        ..line = (() => Completer<void>().future)
        ..leave()
        ..pass(2);
      expect(phone.ended, 'true');
      expect(phone.now, isNull);
    });
  });

  test('a heard event brings one more copy of a sending that hangs, not one '
      'per event', () {
    onSendingsPhone((phone) {
      phone.line = () => Completer<void>().future;
      phone
        ..leave()
        ..pass(3);
      final health = phone.container.read(socketHealthProvider);
      for (var i = 0; i < 20; i++) {
        health.spoke();
      }
      phone.clock.flushMicrotasks();
      expect(phone.leaves, [0, 3]);
    });
  });
}
