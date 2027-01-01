import 'dart:async';
import 'dart:math';

import 'field_queue.dart';

/// Delivery owns the retry policy. The queue owns the reports, including
/// while requests are in flight. Nothing here waits on a game action.
class FieldDelivery {
  FieldDelivery({required this.queue, required this.post});

  final FieldQueue queue;
  final Future<int> Function(String body) post;
  final _sending = <String>{};
  Timer? _retry;
  int _failures = 0;

  bool enqueue(String summary) {
    final (key, body) = queue.append(summary);
    unawaited(_send(key, body));
    return true;
  }

  /// Also recover a page closed offline or before its reply arrived.
  void restore() {
    _retry?.cancel();
    _retry = null;
    queue.restore();
    unawaited(_drain());
  }

  // Bound replay traffic on reconnect. A fresh pagehide can always start
  // its own keepalive request without waiting behind this backlog.
  Future<void> _drain() async {
    for (final key in queue.keys) {
      final body = queue.read(key);
      if (body == null || _sending.contains(key)) continue;
      if (!await _send(key, body)) break;
    }
  }

  Future<bool> _send(String key, String body) async {
    _sending.add(key);
    int? status;
    try {
      status = await post(body);
    } catch (_) {
      // Offline, an interrupted response or a browser keepalive limit.
    } finally {
      _sending.remove(key);
    }
    if (status == 204 || status == 400 || status == 413) {
      // 400 and 413 are terminal rejections of this exact immutable body.
      queue.remove(key);
      _failures = 0;
      return true;
    }
    if (!queue.defer(key)) return true;
    if (_retry == null) {
      final seconds = min(300, 2 << min(_failures++, 8));
      _retry = Timer(Duration(seconds: seconds), restore);
    }
    return false;
  }
}
