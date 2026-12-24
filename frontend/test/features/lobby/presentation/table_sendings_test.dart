import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_exception.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/websocket/reopen_on_network_return.dart';
import 'package:midnight_village/core/websocket/socket_health.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/lobby/data/lobby_service.dart';
import 'package:midnight_village/features/lobby/presentation/join_flow.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:midnight_village/features/lobby/presentation/table_sendings.dart';
import 'package:mocktail/mocktail.dart';

// Which of the table's own taps goes, how long, and what stops it
// (`TableSendings`), on a clock the test turns. The screens on the same:
// `table_taps_land_test.dart` (02), `end_board_taps_land_test.dart`.

class _Service extends Mock implements LobbyService {}

class _Account extends AuthNotifier {
  @override
  AuthState build() => _as(1);

  static AuthState _as(int id) =>
      AuthState.authenticated(User(id: id, displayName: 'P$id'));

  void become(int id) => state = _as(id);
}

const _code = 'ABC123';
const _noLine = NetworkException('no line');

class _Phone {
  _Phone() {
    when(() => service.fetchMyTable()).thenThrow(_noLine);
    when(() => service.leaveLobby(any(), any())).thenAnswer((call) {
      leaves.add(clock.elapsed.inSeconds);
      return line();
    });
  }

  late FakeAsync clock;
  final service = _Service();
  final network = StreamController<void>.broadcast();

  /// How long the phone has slept: its clock moved, no timer ran.
  Duration slept = Duration.zero;

  /// When each Leave left the phone, in seconds.
  final leaves = <int>[];

  /// What the line does with a sending.
  Future<void> Function() line = () => Future.error(_noLine);

  late final container = ProviderContainer(
    overrides: [
      authProvider.overrideWith(_Account.new),
      lobbyServiceProvider.overrideWithValue(service),
      networkReturnsProvider.overrideWithValue(network.stream),
      appResumesProvider.overrideWith((ref) => const Stream.empty()),
      healTimingProvider.overrideWithValue(const HealTiming()),
      clockProvider.overrideWithValue(
        () => DateTime.utc(2024).add(clock.elapsed + slept),
      ),
    ],
  );

  TableSendings get sendings => container.read(tableSendingsProvider.notifier);
  TableSending? get now => container.read(tableSendingsProvider);

  /// How a tap ended: null while it is waited for.
  String? leave() {
    unawaited(
      sendings.leave(_code).then((left) => ended = '$left', onError: _fail),
    );
    clock.flushMicrotasks();
    return ended;
  }

  void _fail(Object error) => ended = '${error.runtimeType}';
  String? ended;

  void pass(int seconds) => clock.elapse(Duration(seconds: seconds));
}

/// [body] on a phone whose clock is the test's; nothing is left ticking after
/// the app is gone.
void _on(void Function(_Phone phone) body) => fakeAsync((clock) {
  final phone = _Phone()..clock = clock;
  body(phone);
  phone.container.dispose();
  clock.flushMicrotasks();
  expect(clock.pendingTimers, isEmpty, reason: 'no timer after dispose');
  final sent = phone.leaves.length;
  phone.network.add(null);
  clock.elapse(const Duration(minutes: 2));
  expect(phone.leaves, hasLength(sent), reason: 'nothing after dispose');
});

void main() {
  setUpAll(() => registerFallbackValue(Door.forTest()));

  test('a Leave with no answer goes again on a growing backoff, for as long '
      'as it takes, and no timer outlives the app', () {
    _on((phone) {
      phone
        ..leave()
        ..pass(70);
      expect(phone.leaves, [0, 1, 3, 7, 15, 25, 35, 45, 55, 65]);
      expect(phone.ended, 'NetworkException');
      expect(phone.now, const TableSending(TableTap.leave, _code, lost: true));
    });
  });

  test('a Start goes by itself for a minute after the tap, then no more', () {
    _on((phone) {
      final sent = <int>[];
      unawaited(
        phone.sendings
            .send<String>(TableTap.start, _code, (copy) {
              sent.add(phone.clock.elapsed.inSeconds);
              throw _noLine;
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
    _on((phone) {
      var sent = 0;
      unawaited(
        phone.sendings
            .send<String>(TableTap.start, _code, (copy) {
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
    _on((phone) {
      unawaited(phone.sendings.leave(_code).then((_) {}, onError: (_) {}));
      expect(phone.leaves, [0]);
    });
  });

  group('a Leave with no answer stops', () {
    void lostThen(void Function(_Phone phone) happens) => _on((phone) {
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
          phone.container.read(joinFlowProvider.notifier).join('Ben', _code),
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
            (phone.container.read(authProvider.notifier) as _Account).become(2),
      );
    });

    test('when the table is known to be gone', () {
      lostThen((phone) => phone.sendings.tableGone(_code));
    });

    test('when the player goes on at the table', () {
      lostThen((phone) => expect(phone.sendings.stays(), isTrue));
    });
  });

  test('the table gone while a Leave is out: that is having left', () {
    _on((phone) {
      phone.line = () => Completer<void>().future;
      phone.leave();
      phone.sendings.tableGone(_code);
      phone.clock.flushMicrotasks();
      expect(phone.ended, 'true');
    });
  });

  test('a Leave the server failed (5xx) is lost at once and does not go by '
      'itself, until the line comes back', () {
    _on((phone) {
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
    _on((phone) {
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
    _on((phone) {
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
    _on((phone) {
      when(() => phone.service.fetchMyTable()).thenAnswer((_) async => null);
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
    _on((phone) {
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
