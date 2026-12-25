import 'dart:async';

import 'package:flutter/foundation.dart';

/// A line the app keeps open to its table, as [TableSleep] sees it.
abstract interface class SleepingLine {
  /// Closes and stays closed: no dialling until [dialForPerson].
  void standStill();

  /// Someone is at the phone: opens now, unless it is open or just opening.
  void dialForPerson();
}

/// A table nobody has touched for long sleeps: the server says so, and from
/// then on this phone sends nothing and opens no line until someone is at it.
///
/// THE one place that knows. Nothing that sends has a switch of its own: the
/// two HTTP clients hold their reads at [awake], the lines stand still, and
/// whatever retries or polls above them waits there with its request.
///
/// It is told by a line closed with `CloseCode.asleep`, or by an `asleep` in
/// what a phone without a line reads ([heard]). A running game never sleeps,
/// whatever comes.
///
/// It wakes for a person: a tap, the app coming back into sight ([wake]).
/// Their line's address has no `auto=1` ([personOpens]), which is what wakes
/// the table; the phone counts as awake once it is open. When none opens for
/// [wishLasts] it sleeps on, and the next tap tries again.
class TableSleep extends ChangeNotifier {
  TableSleep({
    DateTime Function() now = DateTime.now,
    bool openedUnseen = false,
  }) : _now = now,
       _unseen = openedUnseen,
       _personAt = openedUnseen ? null : now();

  /// How long someone's wish to be at the table outlasts lines that fail to
  /// open: after hours asleep the first is refused, for a sign-in that ran
  /// out meanwhile.
  static const wishLasts = Duration(seconds: 20);

  final DateTime Function() _now;

  /// The page was loaded with nobody looking, and nobody has looked since.
  bool _unseen;
  DateTime? _personAt;

  final _lines = <SleepingLine>{};
  final _open = <SleepingLine>{};
  Timer? _wish;

  /// Set while nothing may be sent; completes as someone comes.
  Completer<void>? _gate;
  bool _waking = false;

  /// Nothing is sent.
  bool get quiet => _gate != null;

  /// Asleep, or still being woken: what is on the screen may be old.
  bool get asleep => quiet || _waking;

  /// Completes once something may be sent again.
  Future<void> get awake => _gate?.future ?? Future.value();

  /// Whether a line opened for the first time now is a person's doing.
  bool get personOpens => !_unseen;

  bool get gameRuns => _gameRuns;
  bool _gameRuns = false;
  set gameRuns(bool runs) {
    _gameRuns = runs;
    if (runs && asleep) wake();
  }

  void add(SleepingLine line) => _lines.add(line);

  void remove(SleepingLine line) {
    _lines.remove(line);
    _open.remove(line);
  }

  void lineOpened(SleepingLine line) {
    _open.add(line);
    if (_waking) _awake();
  }

  void lineClosed(SleepingLine line) => _open.remove(line);

  /// The server closed a line with `CloseCode.asleep`. False: not believed,
  /// the line was only lost.
  bool saidByLine() {
    if (_gameRuns) return false;
    _fallAsleep();
    return true;
  }

  /// The server answered a read of [path] with [body].
  ///
  /// Its `asleep` counts only for a phone with no line, which would have been
  /// told, and with nobody just come to it: their line is about to wake the
  /// table this read still found asleep. A table's door says it of someone
  /// else's table: not read here.
  void heard(String path, Object? body) {
    if (body is! Map) return;
    final bool says;
    if (path == '/me/table/') {
      final table = body['table'];
      if (table == null) return notThere();
      says =
          (body['asleep'] == true || table is Map && table['asleep'] == true) &&
          !(table is Map && table['status'] == 'in_game');
    } else if (path.startsWith('/onuw/games/') && path.endsWith('/me/')) {
      says = body['asleep'] == true && body['phase'] == 'results';
    } else {
      return;
    }
    final at = _personAt;
    final justCame = at != null && _now().difference(at) < wishLasts;
    if (says && !_gameRuns && !asleep && _open.isEmpty && !justCame) {
      _fallAsleep();
    }
  }

  /// The server knows no such table (any more): there is nothing to wake, and
  /// the screen says so as for any table that closed.
  void notThere() {
    if (_waking) _awake();
  }

  /// Someone is at the phone.
  void wake() {
    _unseen = false;
    _personAt = _now();
    if (!asleep) return;
    final gate = _gate;
    _gate = null;
    _waking = _lines.isNotEmpty;
    _wish?.cancel();
    _wish = _waking ? Timer(wishLasts, _fallAsleep) : null;
    if (gate != null) {
      notifyListeners();
      gate.complete();
    }
    for (final line in [..._lines]) {
      line.dialForPerson();
    }
  }

  void _fallAsleep() {
    _wish?.cancel();
    _waking = false;
    if (quiet) return;
    _gate = Completer();
    for (final line in [..._lines]) {
      line.standStill();
    }
    notifyListeners();
  }

  void _awake() {
    _wish?.cancel();
    _waking = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _wish?.cancel();
    super.dispose();
  }
}
