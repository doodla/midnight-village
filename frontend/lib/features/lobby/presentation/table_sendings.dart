import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/healing/healing.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/sleep/table_sleep_provider.dart';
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
import '../domain/meant_for.dart';
import '../domain/table_sending.dart';
import '../domain/where_am_i.dart';
import 'lobby_notifier.dart' show lobbyProvider, lobbyServiceProvider;
import 'meant_now.dart';
import 'tap_record.dart';
import 'where_am_i_provider.dart';

export '../domain/table_sending.dart';

/// One sending of a table tap, as the code that makes it sees it.
class TapCopy {
  TapCopy._(this._record, this.door, {required this.repeat});

  final TapRecord _record;
  final Door door;

  /// The app sends it again by itself: the table may have moved on since the
  /// tap.
  final bool repeat;

  /// What the tap was on: every copy of it carries the same.
  MeantFor get meant => _record.meant;

  /// No other sending of this tap can have reached the server.
  bool get alone => _record.sent == 1 && !_record.doubted;

  /// It may still be sent, whatever this copy waited for: the player has not
  /// gone elsewhere, stayed after all or changed what it was for, and the tap
  /// is not too old. The [door] asks it of every write.
  bool get wanted => door.wanted;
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
///   most, and only from the screen they were tapped on ([stop]).
/// - A Leave after one with no answer reads `/me/table/` first, and does not
///   go when a game was dealt since the tap. A deal between that read and the
///   Leave, or a read slower than [HealTiming.doubtAfter], is not seen: the
///   server lets a guest leave a running game.
/// - What a tap was for is taken once, in the tap ([MeantFor]), and every
///   copy carries it: the server refuses one the table has dealt since, and
///   the phone goes where it sits, with no words. A Leave that said "in no
///   game" at a table whose game is over goes once more, for that game
///   ([_learnsGame]); one too old for that is only told ([LeaveTooOld]).
/// - A Leave nobody has answered for [HealTiming.doorStopsAfter] stops going
///   by itself; a sign that the line is back still sends one copy.
/// - A Leave the player has seen lost ends at their next tap on anything but
///   Leave or What happened ([ControlTaps]): they stay.
/// - All of it stops when this phone sits down at a table ([dropAll]), when
///   the table is gone ([tableGone]) or falls asleep (`TableSleep`: hours
///   later the tap is not meant any more), and when another player signs in.
/// - A 5xx is not a line that dropped: the tap is lost at once, and goes
///   again when the line comes back or the player says so.
class TableSendings extends Notifier<TableSending?> {
  TapRecord? _now;

  /// Taps that ended with no answer: a copy may still have landed.
  final _doubted = <(TableTap, String)>{};

  /// The stay the server last said is over, whatever the lobby held says.
  String? _overStay;

  @override
  TableSending? build() {
    ref.onDispose(() => _now?.drop());
    final sleep = ref.watch(tableSleepProvider);
    void slept() {
      if (sleep.asleep) _now?.noMore();
    }

    sleep.addListener(slept);
    ref.onDispose(() => sleep.removeListener(slept));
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

  /// Leaves table [code], tapped on game [gameId] when its screen shows one.
  /// False: the table moved on without it (a game was dealt). Throws the
  /// server's refusal, or the loss once it is lost.
  Future<bool> leave(String code, {String? gameId}) async {
    final service = ref.read(lobbyServiceProvider);
    final left = await send<bool>(TableTap.leave, code, (copy) async {
      if (!copy.alone) {
        if (await _readFirst(copy._record) case final left?) return left;
      }
      final sent = copy.meant;
      try {
        try {
          await service.leaveLobby(copy.door, code, meant: sent);
        } catch (e) {
          if (!_dealtSince(e) || !await _learnsGame(copy, sent)) {
            rethrow;
          }
          await service.leaveLobby(copy.door, code, meant: copy.meant);
        }
      } catch (e) {
        if (_dealtSince(e)) return false;
        if (_stayIsOver(e, sent)) return _leftSince(code, sent, e);
        // The last to leave: an earlier copy closed the table.
        if (e is NotFoundException && !copy.alone) return true;
        if (serverAnswered(e) ||
            e is NetworkException ||
            e is NoLongerWanted ||
            e is LeaveTooOld) {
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
    }, gameId: gameId);
    return left ?? false;
  }

  /// A Leave refused as [sent] says "in no game" and the table names one:
  /// whether it goes once more, for the game `/me/table/` names. Not while
  /// that one is played: it was dealt since the tap. A tap older than
  /// [HealTiming.repeatFor] may be from before that game (the phone slept,
  /// say): on 02 it is told as not sent ([LeaveTooOld]), and the next one
  /// names the game.
  Future<bool> _learnsGame(TapCopy copy, MeantFor sent) async {
    if (!sent.inNoGame) return false;
    final leave = copy._record;
    final now = await ref.read(lobbyServiceProvider).fetchMyTable();
    final game = now?.gameId;
    if (game == null || now?.lobbyCode != leave.code || _isPlaying(now)) {
      return false;
    }
    if (_olderThan(leave, ref.read(healTimingProvider).repeatFor)) {
      _seatRead(copy, now);
      if (_onABoard(now)) return false;
      throw const LeaveTooOld();
    }
    leave.learns(game);
    return true;
  }

  static bool _stayIsOver(Object error, MeantFor sent) =>
      sent.joinedAt != null &&
      error is ValidationException &&
      error.code == 'not_in_lobby';

  /// A Leave refused with [error] for the stay it names. False when the
  /// player sits at [code] all the same, in a later stay: the lobby is read
  /// for that one, and no tap names the old one again.
  Future<bool> _leftSince(String code, MeantFor sent, Object error) async {
    _overStay = sent.joinedAt;
    final MyTable? where;
    try {
      where = await ref.read(lobbyServiceProvider).fetchMyTable();
    } catch (_) {
      throw error;
    }
    if (where?.lobbyCode != code) return true;
    if (ref.mounted && ref.read(lobbyProvider(code).exists)) {
      unawaited(ref.read(lobbyProvider(code).notifier).refreshLobby());
    }
    return false;
  }

  /// Takes table [code] back to waiting after [gameId]: its lobby, or null
  /// when the table has moved on already.
  Future<LobbyState?> playAgain(String code, {required String gameId}) {
    final service = ref.read(lobbyServiceProvider);
    return send<LobbyState>(TableTap.playAgain, code, (copy) async {
      try {
        return await service.playAgain(copy.door, code, meant: copy.meant);
      } catch (e) {
        if (_dealtSince(e)) {
          if (ref.mounted) askWhere(ref);
          return null;
        }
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
    }, gameId: gameId);
  }

  static bool _dealtSince(Object error) =>
      error is UnhandledHttpException && error.code == 'game_dealt';

  /// Sends [tap] at table [code] now with [post], and again until it is
  /// answered. The same tap while it goes is that one; once lost, or on the
  /// board of a later game, a new one.
  /// Null: the table moved on, or nothing is to be sent any more. [tapped]:
  /// when, for one that waited its turn since. [gameId]: [meantNow]'s.
  Future<T?> send<T>(
    TableTap tap,
    String code,
    Future<T?> Function(TapCopy copy) post, {
    DateTime? tapped,
    String? gameId,
  }) async {
    var record = _now;
    if (record == null ||
        record.tap != tap ||
        record.code != code ||
        record.lost ||
        record.meant.isBefore(gameId)) {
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
        gameId: gameId,
      );
    }
    record.waiting++;
    final TapReply reply;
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

  void _tapped(TapRecord leave, String? words) {
    final said = words?.replaceAll('\n', ' ');
    if (_notStaying.contains(said)) return;
    if (said == BannerCopy.tryAgain && leave.lost) return;
    stays();
  }

  /// A lost Leave is told on every screen but 03, whose line is the settings'.
  void _look(TapRecord record) {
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
  }

  /// The server says table [code] is gone (404).
  void tableGone(String code) {
    if (_now case final record? when record.code == code) {
      record.settled(TapReply.of(record.tap == TableTap.leave ? true : null));
    }
  }

  TapRecord _begin(
    TableTap tap,
    String code,
    Future<Object?> Function(TapCopy copy) post, {
    required bool onSign,
    required bool toldBefore,
    DateTime? tapped,
    String? gameId,
  }) {
    final player = _player;
    final held = ref.read(myTableProvider.exists);
    late final TapRecord record;
    record = TapRecord(
      tap,
      code,
      meant: meantNow(
        ref,
        code,
        player: player,
        gameId: gameId,
        overStay: _overStay,
      ),
      before: held ? ref.read(myTableProvider).value : null,
      tapped: tapped ?? ref.read(clockProvider)(),
      doubted: _doubted.remove((tap, code)),
      toldBefore: toldBefore,
      noNetwork: ref.read(noNetworkProvider),
      timing: ref.read(healTimingProvider),
      forgotten: () =>
          _olderThan(record, ref.read(healTimingProvider).doorStopsAfter),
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

  Future<TapReply> _copy(
    TapRecord record,
    int? player,
    Future<Object?> Function(TapCopy copy) post,
  ) async {
    if (_player != player) return const TapReply.of(null);
    // Lost for good, and still told: the line coming back sends no copy.
    if (record.lastError case final LeaveTooOld old) {
      return TapReply.failed(old);
    }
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
      // It landed after the player went on: where the phone sits is read.
      if (record.dropped && ref.mounted && _player == player) askWhere(ref);
      record.isAnswered = true;
      return TapReply.of(value);
    } on NoLongerWanted catch (e) {
      record.noMore();
      return TapReply.failed(e);
    } catch (e) {
      logger.d('${record.tap.name} not done ($e)');
      record
        ..lastError = e
        ..isAnswered = serverAnswered(e);
      return TapReply.failed(e);
    }
  }

  /// By the clock, not a timer: a phone that slept has timers that stood
  /// still.
  bool _olderThan(TapRecord record, Duration age) =>
      ref.read(clockProvider)().difference(record.tapped) > age;

  bool _tooOld(TapRecord record) =>
      record.tap != TableTap.leave &&
      _olderThan(record, ref.read(healTimingProvider).repeatFor);

  /// Nobody waits for it (told it was lost, or its screen is gone): where
  /// this phone sits now is read.
  void _answered(TapRecord record) {
    if (record.waiting == 0 && ref.mounted) askWhere(ref);
  }

  /// A Leave with no answer: did it get there anyway? Asked beside its
  /// sendings, so a read that hangs holds nothing up.
  void _askIfLeft(TapRecord record) {
    if (record.tap != TableTap.leave || record.askedOf == record.sent) return;
    record.askedOf = record.sent;
    unawaited(() async {
      try {
        final left = await _hasLeft(record);
        if (record.isOver || left == null) return;
        final waited = record.waiting > 0;
        record.settled(TapReply.of(left));
        if (!waited && ref.mounted) askWhere(ref);
      } catch (e) {
        logger.d('Where this phone sits is not known ($e)');
      }
    }());
  }

  /// [_hasLeft] before another Leave goes. No line: that sending has failed.
  /// A read that hangs holds the Leave [HealTiming.doubtAfter] at most.
  Future<bool?> _readFirst(TapRecord leave) async {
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
  Future<bool?> _hasLeft(TapRecord leave) async {
    leave.askedOf = leave.sent;
    return _leftBy(leave, await ref.read(lobbyServiceProvider).fetchMyTable());
  }

  /// What `/me/table/` saying [now] makes of a [leave] with no answer: true,
  /// off the table; false, in a game dealt since the tap; null, it still goes
  /// (or, too old to go, is still told).
  bool? _leftBy(TapRecord leave, MyTable? now) {
    if (now?.lobbyCode != leave.code) return true;
    if (_isDealt(leave, now) && _isPlaying(now)) return false;
    return leave.lastError is LeaveTooOld && _onABoard(now) ? false : null;
  }

  /// The phone shows a game's own board, not 02: the server names a game to
  /// its players alone.
  static bool _onABoard(MyTable? now) =>
      now?.gameId != null && now?.status != TableStatus.waiting;

  static bool _isPlaying(MyTable? now) =>
      now?.status == TableStatus.inGame && now?.gamePhase != GamePhase.results;

  bool _isDealt(TapRecord record, MyTable? now) =>
      now != null &&
      now.lobbyCode == record.code &&
      now.status == TableStatus.inGame &&
      now.gameId != null &&
      now.gameId != record.before?.gameId;

  /// What `/me/table/` now says means for a tap with no answer.
  void _judge(TapRecord record, MyTable? now) {
    final here = now?.lobbyCode == record.code;
    final dealt = _isDealt(record, now);
    switch (record.tap) {
      case TableTap.leave:
        if (_leftBy(record, now) case final left?) {
          record.settled(TapReply.of(left));
        }
      case TableTap.start:
        if (!here || dealt) {
          record.settled(TapReply.of(dealt ? now?.gameId : null));
        }
      case TableTap.playAgain:
        if (!here || dealt || now?.status == TableStatus.waiting) {
          record.settled(const TapReply.of(null));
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
