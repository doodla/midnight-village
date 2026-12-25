import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_exception.dart';
import '../../../core/healing/healing.dart';
import '../../../core/logging/app_logger.dart';
import '../domain/lobby_state.dart';
import 'join_flow.dart';
import 'lobby_notifier.dart';

/// How the asking at a table's door goes.
enum DoorAsking {
  /// The table is asked, again and again.
  on,

  /// So it is, but no answer came twice in a row.
  lost,

  /// The page was left open too long, every phone at the table has gone
  /// ([HealTiming.doorTableAsleep]) or the server says the table sleeps
  /// ([LobbyState.asleep]): one tap asks again.
  stopped,
}

/// Asks the table (its code) this friend waits at, until it can seat them,
/// only while its page is on the screen (never while hidden, at once on
/// return) and never twice at a time. While the game runs, the table's
/// status is read ([HealTiming.doorPoll]); from its end the seat itself is
/// asked for ([JoinFlow.knock]), quickly at first
/// ([HealTiming.doorOpening]).
class DoorWatch extends Notifier<DoorAsking> {
  DoorWatch(this.code);

  final String code;

  Timer? _next;
  var _asking = false;

  /// Asked for again while an answer was still out: at once when it is in.
  var _soon = false;
  var _hidden = false;
  var _missed = 0;

  /// Someone has just come to the page or tapped it, and the table has not
  /// been found since: their knock may wake it, the page's own may not.
  var _touched = true;

  /// When the page was opened, came back or was tapped, and when the game
  /// was first seen over.
  late Duration _since;
  Duration? _over;

  /// When the table's status was last read.
  Duration? _looked;

  /// Since when, no game running, no phone at the table was there.
  Duration? _asleep;

  HealTiming get _timing => ref.read(healTimingProvider);
  Duration get _now => ref.read(phoneStopwatchProvider)();

  @override
  DoorAsking build() {
    _since = _now;
    final listener = AppLifecycleListener(
      onHide: () {
        _hidden = true;
        _next?.cancel();
      },
      onResume: again,
    );
    ref.onDispose(() {
      listener.dispose();
      _next?.cancel();
    });
    _next = Timer(Duration.zero, _ask);
    return DoorAsking.on;
  }

  /// Asks now (the page is back, or the player tapped).
  void again() {
    _hidden = false;
    _touched = true;
    _since = _now;
    _over = _looked = _asleep = null;
    _soon = _asking;
    if (state == DoorAsking.stopped) state = DoorAsking.on;
    unawaited(_ask());
  }

  /// Within [HealTiming.doorOpeningFor] of the game's end, also while every
  /// phone there is locked: the host may come back and deal at once.
  bool get _opening {
    final over = _over;
    return over != null && _now - over < _timing.doorOpeningFor;
  }

  bool get _longAsleep {
    final asleep = _asleep;
    return asleep != null && _now - asleep >= _timing.doorTableAsleep;
  }

  Future<void> _ask() async {
    if (_asking || _hidden) return;
    _next?.cancel();
    _asking = true;
    final began = _now;
    try {
      if (await _seatedOrGone()) return;
      _missed = 0;
    } catch (e) {
      logger.d('No answer at the door ($e)');
      _missed++;
    } finally {
      _asking = false;
    }
    if (!ref.mounted) return;
    if (_soon && !_hidden) {
      _soon = false;
      return _ask();
    }
    final waited = _now - _since;
    if (waited >= _timing.doorStopsAfter ||
        // Seen gone just now, never by an old look.
        _longAsleep && _looked! >= began) {
      state = DoorAsking.stopped;
      return;
    }
    // Said only when it changes: the same word again would wake the page.
    final now = _missed > 1 ? DoorAsking.lost : DoorAsking.on;
    if (now != state) state = now;
    if (_hidden) return;
    _next = Timer(
      _opening
          ? _timing.doorOpening
          : waited < _timing.doorSlowAfter
          ? _timing.doorPoll
          : _timing.doorSlowPoll,
      _ask,
    );
  }

  /// One asking; true: nothing more to ask.
  Future<bool> _seatedOrGone() async {
    final flow = ref.read(joinFlowProvider.notifier);
    final looked = _looked;
    if (!_opening ||
        _longAsleep ||
        looked == null ||
        _now - looked >= _timing.doorLooks) {
      final LobbyState table;
      try {
        table = await ref.read(lobbyServiceProvider).fetchLobby(code);
      } on NotFoundException {
        if (ref.mounted) flow.doorGone();
        return true;
      }
      if (!ref.mounted) return true;
      _looked = _now;
      final touched = _touched;
      _touched = false;
      if (table.asleep && !touched) {
        state = DoorAsking.stopped;
        return true;
      }
      if (table.status == 'in_game') {
        _over = _asleep = null;
        return false;
      }
      _asleep = table.players.any((p) => p.connected && !p.practice)
          ? null
          : _asleep ?? _now;
      _over ??= _now;
      if (_hidden) return false;
    }
    return flow.knock();
  }
}

final doorWatchProvider = NotifierProvider.autoDispose
    .family<DoorWatch, DoorAsking, String>(DoorWatch.new);
