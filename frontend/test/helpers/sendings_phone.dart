import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_exception.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/websocket/reopen_on_network_return.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/lobby/data/lobby_service.dart';
import 'package:midnight_village/features/lobby/domain/meant_for.dart';
import 'package:midnight_village/features/lobby/domain/where_am_i.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:midnight_village/features/lobby/presentation/table_sendings.dart';
import 'package:mocktail/mocktail.dart';

import 'contract/server_json.dart';

/// `TableSendings` on a phone whose clock, line and server the test turns.
class _Service extends Mock implements LobbyService {}

class TurnedAccount extends AuthNotifier {
  @override
  AuthState build() => _as(1);

  static AuthState _as(int id) =>
      AuthState.authenticated(User(id: id, displayName: 'P$id'));

  void become(int id) => state = _as(id);
  void rename(String name) =>
      state = AuthState.authenticated(User(id: 1, displayName: name));
  void signOut() => state = const AuthState.unauthenticated();
}

const sendingsCode = 'ABC123';
const noLine = NetworkException('no line');

class SendingsPhone {
  SendingsPhone() {
    when(
      () => service.fetchMyTable(retryOnSilence: false),
    ).thenAnswer((_) async => MyTable.parse(serverMyTable(code: sendingsCode)));
    when(
      () => service.fetchMyTable(),
    ).thenAnswer((_) async => MyTable.parse(serverMyTable(code: sendingsCode)));
    when(
      () => service.leaveLobby(any(), any(), meant: any(named: 'meant')),
    ).thenAnswer((call) {
      leaves.add(clock.elapsed.inSeconds);
      meant.add(call.namedArguments[#meant] as MeantFor);
      return line();
    });
  }

  late FakeAsync clock;
  final service = _Service();
  final network = StreamController<void>.broadcast();
  final resumes = StreamController<int>.broadcast();

  /// How long the phone has slept: its clock moved, no timer ran.
  Duration slept = Duration.zero;

  /// When each Leave left the phone, in seconds.
  final leaves = <int>[];

  final meant = <MeantFor>[];

  Future<void> Function() line = () => Future.error(noLine);

  late final container = ProviderContainer(
    overrides: [
      authProvider.overrideWith(TurnedAccount.new),
      lobbyServiceProvider.overrideWithValue(service),
      networkReturnsProvider.overrideWithValue(network.stream),
      appResumesProvider.overrideWith((ref) => resumes.stream),
      healTimingProvider.overrideWithValue(const HealTiming()),
      clockProvider.overrideWithValue(
        () => DateTime.utc(2024).add(clock.elapsed + slept),
      ),
    ],
  );

  TableSendings get sendings => container.read(tableSendingsProvider.notifier);
  TableSending? get now => container.read(tableSendingsProvider);

  /// How a tap ended: null while it is waited for.
  String? leave({String? gameId}) {
    ended = null;
    unawaited(
      sendings
          .leave(sendingsCode, gameId: gameId)
          .then((left) => ended = '$left', onError: _fail),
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
void onSendingsPhone(void Function(SendingsPhone phone) body) =>
    fakeAsync((clock) {
      final phone = SendingsPhone()..clock = clock;
      body(phone);
      phone.container.dispose();
      clock.flushMicrotasks();
      expect(clock.pendingTimers, isEmpty, reason: 'no timer after dispose');
      final sent = phone.leaves.length;
      phone.network.add(null);
      clock.elapse(const Duration(minutes: 2));
      expect(phone.leaves, hasLength(sent), reason: 'nothing after dispose');
    });
