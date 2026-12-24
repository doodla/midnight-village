import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/healing/healing.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/requests/player_request.dart';
import '../../../core/requests/resending.dart';
import '../../../core/websocket/reopen_on_network_return.dart';
import '../../../core/websocket/socket_health.dart';
import '../../../design_system/copy/copy.dart';
import '../../../design_system/feel/control_taps.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../../game/domain/game_me.dart' show GamePhase;
import '../../game/domain/screen_table.dart';
import '../../game/presentation/table_screen.dart'
    show localStepsFor, localStepsProvider;
import '../domain/lobby_state.dart';
import '../domain/where_am_i.dart';
import 'lobby_notifier.dart' show lobbyServiceProvider;
import 'where_am_i_provider.dart';

/// The table's own taps: each leads this phone to another screen.
enum TableTap { start, playAgain, leave }

/// The table tap being sent: [lost], the player is told so and it still goes.
@immutable
class TableSending {
  const TableSending(this.tap, this.code, {this.lost = false});

  final TableTap tap;
  final String code;
  final bool lost;

  @override
  bool operator ==(Object other) =>
      other is TableSending &&
      other.tap == tap &&
      other.code == code &&
      other.lost == lost;

  @override
  int get hashCode => Object.hash(tap, code, lost);
}

/// One sending of a table tap, as the code that makes it sees it.
class TapCopy {
  TapCopy._(this._record, this.door, {required this.repeat});

  final _Record _record;
  final Door door;

  /// The app sends it again by itself: the table may have moved on since the
  /// tap.
  final bool repeat;

  /// No other sending of this tap can have reached the server.
  bool get alone => _record.sent == 1 && !_record.doubted;

  /// It may still be sent, whatever this copy waited for: the player has not
  /// gone elsewhere, stayed after all or changed what it was for, and the tap
  /// is not too old. The [door] asks it of every write.
  bool get wanted => door.wanted;
}

/// The table is no longer the one this was tapped on: it is not sent again by
/// itself, and the player is told it was not sent.
class TableChanged extends NoLongerWanted {
  const TableChanged();
}

/// Sends the table's own taps (Start, Play again, Leave) until the server has
/// them ([Resending]), whichever screen shows: one at a time, a new one in the
/// place of the one before.
///
/// - A second copy is safe: a Start on a running game and a Leave from a table
///   already left are refused, a Play again on a waiting table changes
///   nothing.
/// - Where `/me/table/` says this phone sits settles a tap with no answer
///   ([_judge]).
/// - Start and Play again go by themselves for [HealTiming.repeatFor] at
///   most, and only from the screen they were tapped on ([stop]); a Leave
///   goes until it is answered.
/// - A Leave after one with no answer reads `/me/table/` first, and does not
///   go when a game was dealt since the tap. A deal between that read and the
///   Leave, or a read slower than [HealTiming.doubtAfter], is not seen: the
///   server lets a guest leave a running game.
/// - A Leave the player has seen lost ends at their next tap on anything but
///   Leave or What happened ([ControlTaps]): they stay.
/// - All of it stops when this phone sits down at a table ([dropAll]), when
///   the table is gone ([tableGone]), and when another player signs in.
/// - A 5xx is not a line that dropped: the tap is lost at once, and goes
///   again when the line comes back or the player says so.
class TableSendings extends Notifier<TableSending?> {
  _Record? _now;

  /// Taps that ended with no answer: a copy may still have landed.
  final _doubted = <(TableTap, String)>{};

  /// The table this phone left last, by its own Leave.
  String? _left;

  /// Whether this phone's own Leave from table [code] is on its way or done.
  bool leaves(String code) =>
      _left == code || (_now?.tap == TableTap.leave && _now?.code == code);

  void hasLeft(String code) => _left = code;

  @override
  TableSending? build() {
    ref.onDispose(() => _now?.drop());
    return null;
  }

  /// A Leave is ending because the player stays: its screen frees its control.
  bool get staying => _staying;
  bool _staying = false;

  /// What a player may press without meaning to stay.
  static final _notStaying = {
    CommonCopy.leave,
    EndCopy.whatHappened,
    EndCopy.backToResult,
  };

  /// Leaves table [code]. False: the table moved on without it (a game was
  /// dealt). Throws the server's refusal, or the loss once it is lost.
  Future<bool> leave(String code) async {
    final service = ref.read(lobbyServiceProvider);
    final left = await send<bool>(TableTap.leave, code, (copy) async {
      if (!copy.alone) {
        if (await _readFirst(copy._record) case final left?) return left;
      }
      try {
        await service.leaveLobby(copy.door, code);
      } catch (e) {
        // The last to leave: an earlier copy closed the table.
        if (e is NotFoundException && !copy.alone) return true;
        if (serverAnswered(e) || e is NetworkException || e is NoLongerWanted) {
          rethrow;
        }
        final MyTable? where;
        try {
          where = await service.fetchMyTable();
        } catch (_) {
          throw e;
        }
        if (where?.lobbyCode == code) rethrow;
      }
      return true;
    });
    return left ?? false;
  }

  /// Takes table [code] back to waiting after [gameId]: its lobby, or null
  /// when the table has moved on already.
  Future<LobbyState?> playAgain(String code, {required String gameId}) {
    final service = ref.read(lobbyServiceProvider);
    return send<LobbyState>(TableTap.playAgain, code, (copy) async {
      try {
        return await service.playAgain(copy.door, code);
      } catch (e) {
        if (copy.alone || !serverAnswered(e) || e is NotFoundException) {
          rethrow;
        }
        final where = await service.fetchMyTable();
        if (where != null &&
            where.lobbyCode == code &&
            where.gameId == gameId &&
            where.status != TableStatus.waiting) {
          rethrow;
        }
        _seatRead(copy, where);
        return null;
      }
    });
  }

  /// Sends [tap] at table [code] now with [post], and again until it is
  /// answered. The same tap while it goes is that one; once lost, a new one.
  /// Null: the table moved on, or nothing is to be sent any more. [tapped]:
  /// when, for one that waited its turn since.
  Future<T?> send<T>(
    TableTap tap,
    String code,
    Future<T?> Function(TapCopy copy) post, {
    DateTime? tapped,
  }) async {
    var record = _now;
    if (record == null ||
        record.tap != tap ||
        record.code != code ||
        record.lost) {
      // Tried again by the player: told at once when that fails too.
      final again = record?.tap == tap && record?.code == code;
      final told = again && (record?.toldLost ?? false);
      _now = null;
      record?.drop();
      record = _begin(
        tap,
        code,
        post,
        onSign: again,
        toldBefore: told,
        tapped: tapped,
      );
    }
    record.waiting++;
    final _Reply reply;
    try {
      reply = await record.outcome;
    } finally {
      record.waiting--;
    }
    if (reply.error case final error?) throw error;
    return reply.value as T?;
  }

  /// [tap] is not sent again by itself: its screen is gone, or the player
  /// changed what it was for.
  void stop(TableTap tap) {
    if (_now case final record? when record.tap == tap) record.noMore();
  }

  /// The player goes on at the table: a Leave they have seen lost is not sent
  /// any more, though it may be going again since.
  void stays() {
    final record = _now;
    if (record == null || record.tap != TableTap.leave || !record.toldLost) {
      return;
    }
    _staying = true;
    try {
      record.drop();
    } finally {
      _staying = false;
    }
  }

  void _tapped(_Record leave, String? words) {
    final said = words?.replaceAll('\n', ' ');
    if (_notStaying.contains(said)) return;
    if (said == BannerCopy.tryAgain && leave.lost) return;
    stays();
  }

  /// A lost Leave is told on every screen but 03, whose line is the settings'.
  void _look(_Record record) {
    if (record.lost && !_onDeck) record.seenLost = true;
  }

  /// Asked of the screen table: 03 left open is not on show once the host
  /// role has moved.
  bool get _onDeck {
    if (!ref.read(myTableProvider.exists)) return false;
    final table = ref.read(myTableProvider).value;
    final local = localStepsFor(ref.read(localStepsProvider), table);
    return screenFor(TableView.fromMyTable(table), local: local) ==
        AppScreen.deck;
  }

  /// This phone sits down at a table: nothing of the one before is sent.
  void dropAll() {
    _now?.drop();
    _doubted.clear();
    _left = null;
  }

  /// The server says table [code] is gone (404).
  void tableGone(String code) {
    _left = code;
    if (_now case final record? when record.code == code) {
      record.settled(_Reply.of(record.tap == TableTap.leave ? true : null));
    }
  }

  _Record _begin(
    TableTap tap,
    String code,
    Future<Object?> Function(TapCopy copy) post, {
    required bool onSign,
    required bool toldBefore,
    DateTime? tapped,
  }) {
    final player = _player;
    final held = ref.read(myTableProvider.exists);
    late final _Record record;
    record = _Record(
      tap,
      code,
      before: held ? ref.read(myTableProvider).value : null,
      tapped: tapped ?? ref.read(clockProvider)(),
      doubted: _doubted.remove((tap, code)),
      toldBefore: toldBefore,
      noNetwork: ref.read(noNetworkProvider),
      timing: ref.read(healTimingProvider),
      post: () => _copy(record, player, post),
      onAnswer: (reply) => _answered(record),
      onLost: (lost) {
        _look(record);
        state = TableSending(tap, code, lost: lost);
      },
      onStuck: () => _askIfLeft(record),
      onEnd: () {
        if (record.sent > 0 && !record.isAnswered) _doubted.add((tap, code));
        if (_now != record) return;
        _now = null;
        if (ref.mounted) state = null;
      },
    );
    _now = record;
    record.holds([
      ref
          .read(networkReturnsProvider)
          .listen((_) => record.lineIsBack(sure: true))
          .cancel,
      ref
          .read(socketHealthProvider)
          .signs
          .listen(
            (sign) => switch (sign) {
              SocketSign.opened => record.lineIsBack(sure: false),
              SocketSign.spoke => record.heard(),
            },
          )
          .cancel,
      ref.listen(appResumesProvider, (_, next) {
        if (next.hasValue) record.lineIsBack(sure: false);
      }).close,
      ref.listen(authProvider, (_, _) {
        if (_player != player) dropAll();
      }).close,
      if (held)
        ref.listen(myTableProvider, (_, next) {
          if (next.isLoading || !next.hasValue) return;
          if (next.value != record.before) _judge(record, next.value);
          if (tap == TableTap.leave) _look(record);
        }).close,
      if (tap == TableTap.leave) ...[
        ControlTaps.instance.listen((words) => _tapped(record, words)),
        ref.listen(localStepsProvider, (_, _) => _look(record)).close,
      ] else
        Timer(ref.read(healTimingProvider).repeatFor, record.noMore).cancel,
    ]);
    state = TableSending(tap, code);
    record.start(onSign: onSign);
    return record;
  }

  Future<_Reply> _copy(
    _Record record,
    int? player,
    Future<Object?> Function(TapCopy copy) post,
  ) async {
    if (_player != player) return const _Reply.of(null);
    final repeat = record.sent > 1;
    try {
      if (_tooOld(record)) throw const TableChanged();
      final value = await playerRequest(
        (door) => post(TapCopy._(record, door, repeat: repeat)),
        wanted: () =>
            ref.mounted &&
            !record.isLast &&
            _player == player &&
            !_tooOld(record),
      );
      if (value == true) _left = record.code;
      // It landed after the player went on: where the phone sits is read.
      if (record.dropped && ref.mounted && _player == player) askWhere(ref);
      record.isAnswered = true;
      return _Reply.of(value);
    } on NoLongerWanted catch (e) {
      record.noMore();
      return _Reply.failed(e);
    } catch (e) {
      logger.d('${record.tap.name} not done ($e)');
      record
        ..lastError = e
        ..isAnswered = serverAnswered(e);
      return _Reply.failed(e);
    }
  }

  /// A phone that slept: its timers stood still, its clock did not.
  bool _tooOld(_Record record) =>
      record.tap != TableTap.leave &&
      ref.read(clockProvider)().difference(record.tapped) >
          ref.read(healTimingProvider).repeatFor;

  /// Nobody waits for it (told it was lost, or its screen is gone): where
  /// this phone sits now is read.
  void _answered(_Record record) {
    if (record.waiting == 0 && ref.mounted) askWhere(ref);
  }

  /// A Leave with no answer: did it get there anyway? Asked beside its
  /// sendings, so a read that hangs holds nothing up.
  void _askIfLeft(_Record record) {
    if (record.tap != TableTap.leave || record.askedOf == record.sent) return;
    record.askedOf = record.sent;
    unawaited(() async {
      try {
        final left = await _hasLeft(record);
        if (record.isOver || left == null) return;
        if (left) _left = record.code;
        final waited = record.waiting > 0;
        record.settled(_Reply.of(left));
        if (!waited && ref.mounted) askWhere(ref);
      } catch (e) {
        logger.d('Where this phone sits is not known ($e)');
      }
    }());
  }

  /// [_hasLeft] before another Leave goes. No line: that sending has failed.
  /// A read that hangs holds the Leave [HealTiming.doubtAfter] at most.
  Future<bool?> _readFirst(_Record leave) async {
    try {
      final atMost = ref.read(healTimingProvider).doubtAfter;
      return await _hasLeft(leave).timeout(atMost);
    } on NetworkException {
      rethrow;
    } catch (e) {
      logger.d('A Leave goes without knowing where this phone sits ($e)');
      return null;
    }
  }

  /// [_leftBy] as the server has it now; the one read a sending gets.
  Future<bool?> _hasLeft(_Record leave) async {
    leave.askedOf = leave.sent;
    return _leftBy(leave, await ref.read(lobbyServiceProvider).fetchMyTable());
  }

  /// What `/me/table/` saying [now] makes of a [leave] with no answer: true,
  /// off the table; false, in a game dealt since the tap; null, it still goes.
  bool? _leftBy(_Record leave, MyTable? now) {
    if (now?.lobbyCode != leave.code) return true;
    final playing = _isDealt(leave, now) && now?.gamePhase != GamePhase.results;
    return playing ? false : null;
  }

  bool _isDealt(_Record record, MyTable? now) =>
      now != null &&
      now.lobbyCode == record.code &&
      now.status == TableStatus.inGame &&
      now.gameId != null &&
      now.gameId != record.before?.gameId;

  /// What `/me/table/` now says means for a tap with no answer.
  void _judge(_Record record, MyTable? now) {
    final here = now?.lobbyCode == record.code;
    final dealt = _isDealt(record, now);
    switch (record.tap) {
      case TableTap.leave:
        if (_leftBy(record, now) case final left?) {
          if (left) _left = record.code;
          record.settled(_Reply.of(left));
        }
      case TableTap.start:
        if (!here || dealt) {
          record.settled(_Reply.of(dealt ? now?.gameId : null));
        }
      case TableTap.playAgain:
        if (!here || dealt || now?.status == TableStatus.waiting) {
          record.settled(const _Reply.of(null));
        }
    }
  }

  void _seatRead(TapCopy copy, MyTable? where) {
    if (!ref.mounted) return;
    if ((_player, where) case (final player?, final seat?) when copy.wanted) {
      seatFromServer(ref, player, seat);
    } else {
      askWhere(ref);
    }
  }

  int? get _player => switch (ref.read(authProvider)) {
    AuthAuthenticated(:final user) => user.id,
    _ => null,
  };
}

final tableSendingsProvider = NotifierProvider<TableSendings, TableSending?>(
  TableSendings.new,
);

class _Reply {
  const _Reply.of(this.value) : error = null;
  const _Reply.failed(Object this.error) : value = null;

  final Object? value;
  final Object? error;

  bool get answered => switch (error) {
    null => true,
    final error => serverAnswered(error),
  };
}

class _Record extends Resending<_Reply, _Reply> {
  _Record(
    this.tap,
    this.code, {
    required this.before,
    required this.tapped,
    required this.doubted,
    required bool toldBefore,
    required bool Function() noNetwork,
    required super.timing,
    required super.post,
    required super.onAnswer,
    required super.onLost,
    required super.onStuck,
    required void Function() onEnd,
  }) : _onEnd = onEnd,
       _toldBefore = toldBefore,
       _noNetwork = noNetwork;

  final TableTap tap;
  final String code;

  /// Where the phone sat at the tap.
  final MyTable? before;

  final DateTime tapped;

  /// An earlier tap for the same ended with no answer.
  final bool doubted;
  final bool _toldBefore;
  final bool Function() _noNetwork;
  final void Function() _onEnd;

  /// It was lost on a screen that shows it.
  bool seenLost = false;

  /// The player has seen this tap lost, now or before they tried it again.
  bool get toldLost => seenLost || _toldBefore;

  int waiting = 0;

  /// The sending after which where this phone sits was last asked.
  int askedOf = 0;

  /// Something else took its place.
  bool dropped = false;
  bool isOver = false;
  bool isAnswered = false;
  Object lastError = NetworkException.unanswered;
  List<void Function()> _held = const [];

  void holds(List<void Function()> held) => _held = held;

  void drop() {
    dropped = true;
    settled(const _Reply.of(null));
  }

  void settled(_Reply reply) {
    isAnswered = !dropped;
    settle(reply);
  }

  @override
  bool isAnswer(_Reply reply) => reply.answered;

  @override
  bool wasReached(_Reply reply) => reply.error is! NetworkException;

  @override
  bool goesAgain(_Reply reply) => reply.error is NetworkException;

  @override
  bool get offline => _noNetwork();

  @override
  _Reply get broken => _Reply.failed(lastError);

  @override
  _Reply outcomeOf(_Reply reply) => reply;

  @override
  _Reply get lostOutcome => _Reply.failed(lastError);

  @override
  void ended() {
    if (isOver) return;
    isOver = true;
    for (final release in _held) {
      release();
    }
    _onEnd();
  }
}
