import 'dart:async';
import 'dart:convert';

import '../../../core/config/env.dart';
import '../../../core/requests/player_request.dart';
import '../../../core/websocket/reconnecting_websocket.dart';
import '../data/stage_requests.dart';

/// The game socket offers actions on each connection, and a tap uses each
/// offer once. TapSending owns all timeouts, retries and replacement by a
/// newer tap. Its id is unique for the lifetime of this game socket.
class SocketActions {
  ReconnectingWebSocket? _channel;
  final _pending = <int, Completer<StageReply>>{};
  final _checked = <int>{};
  bool _playerChanged = false;
  int _offers = 0;

  bool get available => _channel != null && !_channel!.isClosed;

  /// The current connection's offer, numbered; null without one.
  int? get offer => available ? _offers : null;

  /// Never send as the former owner of this socket, even on a late offer.
  void playerChanged() {
    _playerChanged = true;
    disconnect();
  }

  void disconnect() {
    // A 401 or a change of player revokes the offer while the underlying
    // socket can remain open through results. Restore its ordinary heartbeat.
    _channel?.probeWhenQuiet = false;
    _channel = null;
    for (final id in _pending.keys.toList()) {
      cancel(id);
    }
  }

  void cancel(int id) {
    _end(id, const StageReply(ChooseAnswer.notSent));
  }

  void _end(int id, StageReply reply) {
    _checked.remove(id);
    _pending.remove(id)?.complete(reply);
  }

  /// It is known what became of the tap: its line needs no check for it.
  void settled(int id) {
    cancel(id);
    _channel?.endCheck(id);
  }

  /// The tap has had no answer in time: is its line alive?
  void check(int id) {
    if (!_pending.containsKey(id)) return;
    _checked.add(id);
    _channel?.checkSender(id);
  }

  /// The app is back. Hiding it ended the checks, and the line may have died
  /// since its last frame.
  void checkAgain() => _checked.toList().forEach(check);

  /// Whether [frame] is a new connection's offer: what has no answer yet can
  /// go over it.
  bool receive(
    Map<String, dynamic> frame,
    ReconnectingWebSocket? Function() channel,
  ) {
    if (!Env.gameSocketActions || _playerChanged) return false;
    if (frame['type'] == 'actions') {
      final before = _channel;
      _channel = frame['version'] == 1 ? channel() : null;
      if (before != null || !available) return false;
      _offers++;
      return true;
    }
    _replied(frame);
    return false;
  }

  void _replied(Map<String, dynamic> frame) {
    final id = frame['id'];
    if (id is! int) return;
    final pending = _pending.containsKey(id);
    final status = frame['status'];
    final body = frame['body'];
    // HTTP may already have completed the tap. A late private reply still
    // proves this connection carried its request. Never apply it again.
    if (frame['type'] == 'action_reply' &&
        status is int &&
        status >= 200 &&
        status <= 599 &&
        body is Map<String, dynamic>) {
      _channel?.actionReply(id, pending: pending);
    }
    if (!pending) return;
    // Only HTTP can renew an expired sign-in. Keep these sockets on
    // HTTP until a fresh connection offers actions again.
    if (status == 401) {
      disconnect();
      return;
    }
    if (status is! int || body is! Map<String, dynamic>) {
      cancel(id);
      return;
    }
    // Keep the completer reachable until parsing succeeds. A malformed
    // private answer must never claim success or block the outbox.
    try {
      _end(id, StageReply.fromResponse(status, body));
    } catch (_) {
      cancel(id);
    }
  }

  Future<StageReply> send(Door door, int id, StageRequest request, int? asked) {
    door.require(request.socketLabel);
    final reply = Completer<StageReply>();
    _pending[id] = reply;
    final message = jsonEncode({
      'type': 'action',
      'id': id,
      'kind': request.kind,
      'body': request.body(asked),
    });
    try {
      _channel!.send(message);
    } catch (_) {
      // The channel may already be closed before its stream says so.
      disconnect();
    }
    return reply.future;
  }
}
