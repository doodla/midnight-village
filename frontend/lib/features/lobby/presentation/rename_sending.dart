import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/healing/healing.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/requests/line_signs.dart';
import '../../../core/requests/player_request.dart';
import '../../../core/requests/resending.dart';
import '../../../core/websocket/reopen_on_network_return.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../domain/lobby_state.dart';
import 'lobby_notifier.dart';

enum RenameStep {
  idle,
  sending,

  /// No answer: the player is told, and it still goes.
  lost,
  renamed,

  /// The server said no: the table is dealt or gone, or the player is.
  refused,
}

/// What became of the name asked for last.
@immutable
class Renaming {
  const Renaming(this.step, [this.name]);

  final RenameStep step;
  final String? name;

  @override
  bool operator ==(Object other) =>
      other is Renaming && other.step == step && other.name == name;

  @override
  int get hashCode => Object.hash(step, name);
}

/// Sends the name this player asked for at a table until the server has it
/// ([Resending]), for as long as the sheet that asks is open. A second copy is
/// safe: the same name again is a yes at any time. What a sending brings is
/// the lobby's to show (`LobbyNotifier.rename`), after the sheet closed too.
/// A lobby that comes with the new name is as good as the answer.
class RenameSending extends Notifier<Renaming> {
  RenameSending(this.code);

  final String code;
  _Sending? _now;

  @override
  Renaming build() {
    ref.onDispose(() => _now?.drop());
    ref.listen(authProvider.select(_playerOf), (_, _) {
      _now?.drop();
      _now = null;
      state = const Renaming(RenameStep.idle);
    });
    ref.listen(lobbyProvider(code), (was, now) {
      final asked = _now;
      final me = _player;
      if (asked == null || me == null) return;
      if (now.value?.nameOf(me) != asked.name) return;
      if (was?.value?.nameOf(me) == asked.name) return;
      ref.read(authProvider.notifier).renamed(me, asked.name);
      asked.drop();
      _ended(asked, RenameStep.renamed);
    });
    return const Renaming(RenameStep.idle);
  }

  /// Asks for [name]: the one on its way already, now; another, in its place.
  void send(String name) {
    if (_now case final now? when now.name == name) {
      if (now.lost) now.tryAgain();
      return;
    }
    _now?.drop();
    final player = _player;
    late final _Sending sending;
    sending = _Sending(
      name,
      noNetwork: ref.read(noNetworkProvider),
      timing: ref.read(healTimingProvider),
      post: () => _copy(sending, player),
      onAnswer: (refusal) => _ended(
        sending,
        refusal == null ? RenameStep.renamed : RenameStep.refused,
      ),
      onLost: (lost) =>
          state = Renaming(lost ? RenameStep.lost : RenameStep.sending, name),
    );
    _now = sending;
    sending.holds(tellOfTheLine(ref, sending));
    state = Renaming(RenameStep.sending, name);
    sending.start();
  }

  void _ended(_Sending sending, RenameStep step) {
    if (_now != sending) return;
    _now = null;
    state = Renaming(step, sending.name);
  }

  /// One sending: null when the name is changed, else what went wrong.
  Future<Object?> _copy(_Sending sending, int? player) async {
    try {
      await playerRequest(
        (door) =>
            ref.read(lobbyProvider(code).notifier).rename(door, sending.name),
        wanted: () => ref.mounted && !sending.isLast && _player == player,
      );
      return null;
    } catch (e) {
      logger.d('Not renamed ($e)');
      return e;
    }
  }

  int? get _player => _playerOf(ref.read(authProvider));

  static int? _playerOf(AuthState auth) => switch (auth) {
    AuthAuthenticated(:final user) => user.id,
    _ => null,
  };
}

final renameSendingProvider = NotifierProvider.autoDispose
    .family<RenameSending, Renaming, String>(RenameSending.new);

class _Sending extends Resending<Object?, void> {
  _Sending(
    this.name, {
    required bool Function() noNetwork,
    required super.timing,
    required super.post,
    required super.onAnswer,
    required super.onLost,
  }) : _noNetwork = noNetwork,
       super(onStuck: _nothing);

  final String name;
  final bool Function() _noNetwork;
  List<void Function()> _held = const [];

  static void _nothing() {}

  void holds(List<void Function()> held) => _held = held;

  void drop() => settle(null);

  @override
  bool isAnswer(Object? reply) => reply == null || serverAnswered(reply);

  @override
  bool wasReached(Object? reply) => reply is! NetworkException;

  @override
  bool goesAgain(Object? reply) => reply is NetworkException;

  @override
  bool get offline => _noNetwork();

  @override
  Object? get broken => NetworkException.unanswered;

  @override
  void outcomeOf(Object? reply) {}

  @override
  void get lostOutcome {}

  @override
  void ended() {
    for (final release in _held) {
      release();
    }
  }
}
