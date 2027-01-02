import 'dart:async';
import 'dart:convert';

/// One timer for the sending path. In the ballot silence prompts a quiet
/// check ([watch]). In every stage a tap without an answer prompts one
/// ([missing]), and peer activity alone can no longer restart that timer.
final class SenderPings {
  SenderPings(this._send, this._drop);

  static const _reply = Duration(milliseconds: 900);
  static const _quiet = Duration(milliseconds: 500);
  static Duration get patience => _quiet + _reply;
  final void Function(String) _send;
  final void Function() _drop;

  Timer? _timer;
  int? _probe; // null while idle, 0 for quiet, otherwise the tap's id
  int? _latest; // newest socket tap that had no answer in time
  int _outstanding = 0;

  void watch(Duration due) {
    if (_latest != null) return;
    stop();
    final delay = due - _reply;
    if (delay <= Duration.zero) {
      _ping(0, due);
    } else {
      _timer = Timer(delay, () => _ping(0, _reply));
    }
  }

  /// Never extend an unanswered check. If it predates this tap, a reply
  /// to it will prompt one fresh check for the latest tap.
  void missing(int id) {
    if (id <= (_latest ?? 0)) return;
    _latest = id;
    if (_probe == null) _ping(id, _reply);
  }

  void _ping(int id, Duration due) {
    _probe = id;
    _outstanding++;
    _timer?.cancel();
    _timer = Timer(due, _drop);
    try {
      _send('{"type":"ping"}');
    } catch (_) {
      _drop();
    }
  }

  /// A private answer can arrive after HTTP won. Only the ids we are
  /// checking or a newer, known send on this connection prove the sender.
  bool answered(int id, {required bool pending}) {
    final latest = _latest;
    if (latest == null || id <= 0) return false;
    if (id != _probe && id != latest && !(pending && id > latest)) return false;
    _confirmed(id);
    return true;
  }

  /// [id] was answered on another road: what is out for it, or for an older
  /// tap, is waited for no longer. True if a check ended.
  bool settled(int id) {
    final latest = _latest;
    if (latest == null || latest > id) return false;
    stop();
    return true;
  }

  void _confirmed(int id) {
    final latest = _latest;
    if (latest != null && latest > id) {
      _ping(latest, _reply);
    } else {
      stop();
    }
  }

  /// Null for ordinary frames. Only an exact pong is evidence. No ids on
  /// these private replies, so account for earlier pings first, in order.
  bool? pong(dynamic event) {
    if (event is! String || event.length > 64 || !event.contains('"pong"')) {
      return null;
    }
    try {
      final frame = jsonDecode(event);
      if (frame is! Map || frame['type'] != 'pong') return null;
      if (frame.length != 1 || _outstanding == 0) return false;
      _outstanding--;
      final probe = _probe;
      if (probe == null || _outstanding != 0) return false;
      _confirmed(probe);
      return true;
    } on FormatException {
      return null;
    }
  }

  /// A pause can leave old replies in transit on the same physical socket.
  void stop({bool closed = false}) {
    _timer?.cancel();
    _timer = null;
    _latest = _probe = null;
    if (closed) _outstanding = 0;
  }
}
