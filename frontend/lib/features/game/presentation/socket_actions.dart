import 'dart:async';
import 'dart:convert';

import '../../../core/config/env.dart';
import '../../../core/requests/player_request.dart';
import '../../../core/websocket/reconnecting_websocket.dart';
import '../data/stage_requests.dart';

/// The game socket offers actions on each connection. Only the first send
/// uses that offer. TapSending owns all timeouts, retries and replacement by
/// a newer tap. Its id is unique for the lifetime of this game socket.
class SocketActions {
  ReconnectingWebSocket? _channel;
  final _pending = <int, Completer<StageReply>>{};
  bool _playerChanged = false;

  bool get available => _channel != null && !_channel!.isClosed;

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
    _pending.remove(id)?.complete(const StageReply(ChooseAnswer.notSent));
  }

  void receive(
    Map<String, dynamic> frame,
    ReconnectingWebSocket? Function() channel,
  ) {
    if (!Env.gameSocketActions || _playerChanged) return;
    if (frame['type'] == 'actions') {
      _channel = frame['version'] == 1 ? channel() : null;
      return;
    }
    final id = frame['id'];
    if (id is! int || !_pending.containsKey(id)) return;
    final status = frame['status'];
    final body = frame['body'];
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
      final reply = StageReply.fromResponse(status, body);
      _pending.remove(id)!.complete(reply);
    } catch (_) {
      cancel(id);
    }
  }

  Future<StageReply> send(Door door, int id, StageRequest request, int? asked) {
    door.require('game socket ${request.kind}');
    final reply = _pending[id] = Completer<StageReply>();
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
