import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_exception.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/websocket/reopen_on_network_return.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:midnight_village/features/lobby/presentation/rename_sending.dart';

import '../../../helpers/contract/server_json.dart';

// How long a new name is asked for, and what ends it (`RenameSending`), on a
// clock the test turns. The sheet over it: `rename_sheet_test.dart`.

const _code = 'ABC123';
const _noLine = NetworkException('no line');

LobbyState _table(String name) => LobbyState.fromJson(
  serverLobby(code: _code, seats: [(id: 1, name: name), (id: 2, name: 'Ben')]),
);

class _Account extends AuthNotifier {
  @override
  AuthState build() => _as(1);

  static AuthState _as(int id) =>
      AuthState.authenticated(User(id: id, displayName: 'P$id'));

  void become(int id) => state = _as(id);
}

class _Lobby extends LobbyNotifier {
  _Lobby(this.phone);

  final _Phone phone;

  @override
  Future<LobbyState> build(String code) async => _table('Ana');

  @override
  Future<void> rename(Door door, String name) {
    phone.sent.add((phone.clock.elapsed.inSeconds, name));
    return phone.line();
  }

  void hears(String name) => state = AsyncData(_table(name));
}

class _Phone {
  late FakeAsync clock;
  final network = StreamController<void>.broadcast();
  final sent = <(int, String)>[];
  Future<void> Function() line = () => Future.error(_noLine);

  late final container = ProviderContainer(
    overrides: [
      authProvider.overrideWith(_Account.new),
      lobbyProvider(_code).overrideWith(() => _Lobby(this)),
      networkReturnsProvider.overrideWithValue(network.stream),
      appResumesProvider.overrideWith((ref) => const Stream.empty()),
      healTimingProvider.overrideWithValue(const HealTiming()),
      clockProvider.overrideWithValue(
        () => DateTime.utc(2024).add(clock.elapsed),
      ),
    ],
  );

  /// The sheet: what is asked lives as long as it is open.
  late final sheet = container.listen(renameSendingProvider(_code), (_, _) {});

  _Account get account => container.read(authProvider.notifier) as _Account;
  _Lobby get lobby => container.read(lobbyProvider(_code).notifier) as _Lobby;
  Renaming get now => sheet.read();

  void ask(String name) {
    container.read(renameSendingProvider(_code).notifier).send(name);
    clock.flushMicrotasks();
  }

  void pass(int seconds) => clock.elapse(Duration(seconds: seconds));
}

/// [body] on a phone at the table with the sheet open; nothing ticks, and
/// nothing is sent, once the app is gone.
void _on(void Function(_Phone phone) body) => fakeAsync((clock) {
  final phone = _Phone()..clock = clock;
  phone.sheet;
  clock.flushMicrotasks();
  body(phone);
  phone.container.dispose();
  clock.flushMicrotasks();
  expect(clock.pendingTimers, isEmpty, reason: 'no timer after dispose');
});

void main() {
  test('a name with no answer goes again until the server has it', () {
    _on((phone) {
      phone.ask('Anna');
      expect(phone.sent, [(0, 'Anna')], reason: 'in the tap itself');
      phone.pass(30);
      expect(phone.now, const Renaming(RenameStep.lost, 'Anna'));
      expect([for (final s in phone.sent) s.$1], [0, 1, 3, 7, 15, 25]);

      phone
        ..line = Future<void>.value
        ..pass(10);
      expect(phone.now, const Renaming(RenameStep.renamed, 'Anna'));
      final copies = phone.sent.length;
      phone.pass(120);
      expect(phone.sent, hasLength(copies));
    });
  });

  test('the phone on a network again sends it at once', () {
    _on((phone) {
      phone
        ..ask('Anna')
        ..pass(16)
        ..line = Future<void>.value
        ..network.add(null)
        ..pass(0);
      expect(phone.sent.last.$1, 16);
      expect(phone.now.step, RenameStep.renamed);
    });
  });

  test('a refusal is the end of it', () {
    _on((phone) {
      phone
        ..line = (() => Future.error(
          const UnhandledHttpException(409, 'dealt', code: 'lobby_in_game'),
        ))
        ..ask('Anna')
        ..pass(120);
      expect(phone.now, const Renaming(RenameStep.refused, 'Anna'));
      expect(phone.sent, hasLength(1));
    });
  });

  test('another name takes the lost one\'s place', () {
    _on((phone) {
      phone
        ..ask('Anna')
        ..pass(16)
        ..ask('Annie');
      final before = phone.sent.length;
      phone.pass(60);
      expect(phone.sent.skip(before).map((s) => s.$2).toSet(), {'Annie'});
      expect(phone.now, const Renaming(RenameStep.lost, 'Annie'));
    });
  });

  test('another name while one is on its way goes when that one has ended: '
      'answered, not a name, told by the table, or lost', () {
    for (final (how, ends)
        in <(String, void Function(_Phone, Completer<void>))>[
          ('answered', (_, line) => line.complete()),
          (
            'not a name',
            (_, line) => line.completeError(const ValidationException({})),
          ),
          ('told', (phone, _) => phone.lobby.hears('Anna')),
          ('lost', (phone, _) => phone.pass(60)),
        ]) {
      _on((phone) {
        final first = Completer<void>();
        phone
          ..line = (() => first.future)
          ..ask('Anna')
          ..ask('Annie')
          ..ask('Anne');
        expect(phone.sent, [(0, 'Anna')], reason: how);
        expect(phone.now, const Renaming(RenameStep.sending, 'Anne'));
        phone.line = Future<void>.value;
        ends(phone, first);
        phone.pass(0);
        expect(phone.sent.last.$2, 'Anne', reason: how);
        expect(phone.sent.map((s) => s.$2), isNot(contains('Annie')));
        expect(phone.now, const Renaming(RenameStep.renamed, 'Anne'));
      });
    }
  });

  test('the first name again, while another waits for it: the other is not '
      'sent', () {
    _on((phone) {
      final first = Completer<void>();
      phone
        ..line = (() => first.future)
        ..ask('Anna')
        ..ask('Annie')
        ..ask('Anna');
      expect(phone.now, const Renaming(RenameStep.sending, 'Anna'));
      first.complete();
      phone.pass(60);
      expect(phone.now, const Renaming(RenameStep.renamed, 'Anna'));
      expect(phone.sent, [(0, 'Anna')]);
    });
  });

  test('refused at this table: the name waiting behind is not sent', () {
    _on((phone) {
      final first = Completer<void>();
      phone
        ..line = (() => first.future)
        ..ask('Anna')
        ..ask('Annie');
      first.completeError(const ForbiddenException());
      phone.pass(60);
      expect(phone.now.step, RenameStep.refused);
      expect(phone.sent, hasLength(1));
    });
  });

  test('the table saying the new name is as good as the answer', () {
    _on((phone) {
      phone
        ..ask('Anna')
        ..pass(16)
        ..lobby.hears('Anna')
        ..pass(0);
      expect(phone.now, const Renaming(RenameStep.renamed, 'Anna'));
      final copies = phone.sent.length;
      phone.pass(60);
      expect(phone.sent, hasLength(copies));
    });
  });

  test('the sheet closed, or another player signed in: no more is sent', () {
    for (final happens in <void Function(_Phone)>[
      (phone) => phone.sheet.close(),
      (phone) => phone.account.become(2),
    ]) {
      _on((phone) {
        phone
          ..ask('Anna')
          ..pass(16);
        happens(phone);
        phone.pass(1);
        final copies = phone.sent.length;
        phone
          ..network.add(null)
          ..pass(60);
        expect(phone.sent, hasLength(copies));
      });
    }
  });
}
