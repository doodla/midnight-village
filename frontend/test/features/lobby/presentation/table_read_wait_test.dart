import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/storage/device_preferences.dart';
import 'package:midnight_village/core/websocket/reopen_on_network_return.dart';
import 'package:midnight_village/design_system/skin/skin_choice.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/lobby/data/lobby_service.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/domain/where_am_i.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/contract/from_sample.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/mock_websocket.dart';
import '../../../helpers/timer_control.dart';

// After a while without network a read has failed again and again, and waits
// up to 10 s for its next try. The network's return, the app's, and a lobby
// that says the table moved on each end that wait. A read that is out is
// never sent a second time.

class _Service extends Mock implements LobbyService {}

const _code = 'K7QX4M';
final _table = FromSample.myTable(serverMyTable(code: _code));
final _refProvider = Provider<Ref>((ref) => ref);

class _Phone {
  _Phone() {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    when(service.fetchMyTable).thenAnswer((_) => _ask(tables));
    when(() => service.fetchLobby(_code)).thenAnswer((_) => _ask(lobbies));
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWithValue(
          AuthState.authenticated(User(id: 1, displayName: 'Ana')),
        ),
        lobbyServiceProvider.overrideWithValue(service),
        lobbyWebSocketFactoryProvider.overrideWithValue(
          (_) => MockWebSocketChannel(),
        ),
        devicePreferencesProvider.overrideWithValue(DevicePreferences()),
        networkReturnsProvider.overrideWithValue(network.stream),
        appResumesProvider.overrideWith((ref) => resumes.stream),
      ],
    )..listen(_refProvider, (_, _) {});
  }

  final service = _Service();
  final network = StreamController<void>.broadcast(sync: true);
  final resumes = StreamController<int>.broadcast(sync: true);
  final tables = <Completer<MyTable?>>[];
  final lobbies = <Completer<LobbyState>>[];
  late final ProviderContainer container;

  Ref get ref => container.read(_refProvider);

  static Future<T> _ask<T>(List<Completer<T>> reads) =>
      (reads..add(Completer<T>())).last.future;

  /// [reads] fail until the wait for the next try is the longest there is, and
  /// that wait has only begun.
  void failsForAMinute(TimerControl control, List<Completer<Object?>> reads) {
    control.advanceBy(Duration.zero);
    for (var i = 0; i < 8; i++) {
      final asked = reads.length;
      reads.last.completeError(TimeoutException('no network'));
      if (i == 7) break;
      control.advanceBy(const Duration(seconds: 10));
      expect(reads, hasLength(asked + 1));
    }
    control.advanceBy(const Duration(seconds: 1));
  }
}

void main() {
  late _Phone phone;
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    phone = _Phone();
  });

  final returns = <String, void Function(_Phone)>{
    'the network returns': (p) => p.network.add(null),
    'the app comes back': (p) => p.resumes.add(1),
  };

  for (final MapEntry(key: what, value: comes) in returns.entries) {
    testWithTimerControl('$what: a table read that waits for its next try is '
        'sent now, once', (control) {
      phone.container.listen(myTableProvider, (_, _) {});
      phone.failsForAMinute(control, phone.tables);
      final asked = phone.tables.length;
      comes(phone);
      control.advanceBy(const Duration(milliseconds: 1));
      expect(phone.tables, hasLength(asked + 1));
      comes(phone);
      control.advanceBy(const Duration(seconds: 9));
      expect(phone.tables, hasLength(asked + 1), reason: 'it is out');
      phone.tables.last.complete(_table);
      control.advanceBy(const Duration(seconds: 1));
      expect(phone.container.read(myTableProvider).value, _table);
      expect(phone.tables, hasLength(asked + 1));
      phone.container.dispose();
    });

    testWithTimerControl('$what: so is the lobby\'s first read', (control) {
      phone.container.listen(lobbyProvider(_code), (_, _) {});
      phone.failsForAMinute(control, phone.lobbies);
      final asked = phone.lobbies.length;
      comes(phone);
      control.advanceBy(const Duration(milliseconds: 1));
      expect(phone.lobbies, hasLength(asked + 1));
      phone.container.dispose();
    });
  }

  final reads =
      <
        String,
        (void Function(_Phone), List<Completer<Object?>> Function(_Phone))
      >{
        'the table read': (
          (p) => p.container.listen(myTableProvider, (_, _) {}),
          (p) => p.tables,
        ),
        'the lobby\'s first read': (
          (p) => p.container.listen(lobbyProvider(_code), (_, _) {}),
          (p) => p.lobbies,
        ),
      };

  for (final MapEntry(key: what, value: comes) in returns.entries) {
    for (final MapEntry(key: read, value: (start, of)) in reads.entries) {
      /// The read now out fails, and the next goes out within [wait].
      void failsAndAsksWithin(TimerControl control, int wait) {
        final asked = of(phone).length;
        of(phone).last.completeError(TimeoutException('not up yet'));
        control.advanceBy(Duration(milliseconds: wait));
        expect(of(phone), hasLength(asked + 1), reason: 'within $wait ms');
      }

      testWithTimerControl('$what before the line works: $read is tried from '
          'the shortest wait again', (control) {
        start(phone);
        phone.failsForAMinute(control, of(phone));
        comes(phone);
        control.advanceBy(const Duration(milliseconds: 1));
        failsAndAsksWithin(control, 200);
        failsAndAsksWithin(control, 400);
        failsAndAsksWithin(control, 800);
        phone.container.dispose();
      });

      testWithTimerControl('$what while $read is out, and it then fails: '
          'tried from the shortest wait again', (control) {
        start(phone);
        phone.failsForAMinute(control, of(phone));
        control.advanceBy(const Duration(seconds: 9));
        final asked = of(phone).length;
        comes(phone);
        control.advanceBy(const Duration(seconds: 3));
        expect(of(phone), hasLength(asked), reason: 'it is out');
        failsAndAsksWithin(control, 200);
        failsAndAsksWithin(control, 200);
        failsAndAsksWithin(control, 400);
        phone.container.dispose();
      });
    }
  }

  testWithTimerControl('a lobby says the table is in a game while the table '
      'read waits for its next try: sent now', (control) {
    phone.container.listen(myTableProvider, (_, _) {});
    phone.failsForAMinute(control, phone.tables);
    final asked = phone.tables.length;
    void ask() => askWhere(
      phone.ref,
      settledBy: (t) => t == null || t.status != TableStatus.waiting,
    );
    ask();
    control.advanceBy(const Duration(milliseconds: 1));
    expect(phone.tables, hasLength(asked + 1));
    ask();
    phone.network.add(null);
    control.advanceBy(const Duration(seconds: 5));
    expect(phone.tables, hasLength(asked + 1), reason: 'it is out');
    phone.container.dispose();
  });

  testWithTimerControl('the first table read is out as the network returns '
      'and a lobby asks: neither sends a second', (control) {
    phone.container.listen(myTableProvider, (_, _) {});
    control.advanceBy(Duration.zero);
    phone.network.add(null);
    askWhere(phone.ref, settledBy: (_) => true);
    control.advanceBy(const Duration(seconds: 5));
    expect(phone.tables, hasLength(1));
    phone.container.dispose();
  });
}
