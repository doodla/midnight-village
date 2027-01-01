import 'dart:convert';
import 'dart:math';

import 'perf.dart';

/// One key per batch. A tab acknowledging an older upload must never
/// overwrite a new report from another tab.
abstract interface class FieldStore {
  Iterable<String> keys();
  String? read(String key);
  void write(String key, String body);
  void remove(String key);
}

/// Synchronous journal for the last turn a closing page gets. Only
/// sanitized summaries reach this boundary. Keys never identify a user.
class FieldQueue {
  FieldQueue({
    required String endpoint,
    required this.store,
    DateTime Function()? now,
  }) : _prefix = 'mv.field.1:$endpoint:',
       _now = now ?? DateTime.now;

  final FieldStore store;
  final String _prefix;
  final DateTime Function() _now;
  final _pending = <String, String>{};
  final _memoryOnly = <String>{};

  List<String> get keys => _pending.keys.toList();
  String? read(String key) => _pending[key];

  // Rotate a failed batch so it cannot starve later reports.
  bool defer(String key) {
    final body = _pending.remove(key);
    if (body == null) return false;
    _pending[key] = body;
    return true;
  }

  static const capacity = 16;
  static const lifetime = Duration(hours: 24);

  // Milliseconds in the key sort in creation order. The random part belongs
  // to one report only. It is never a browser, player or session identifier.
  (String, String) append(String summary) {
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final data = jsonDecode(summary) as Map<String, dynamic>;
    data['delivery_id'] = id;
    final body = jsonEncode(data);
    final key = '$_prefix${_now().millisecondsSinceEpoch}:$id';
    // Storage may be blocked or full. Still send and retry in this tab.
    _pending[key] = body;
    _memoryOnly.add(key);
    restore();
    return (key, body);
  }

  bool _expired(String key) {
    final time = int.tryParse(key.substring(_prefix.length).split(':').first);
    final now = _now().millisecondsSinceEpoch;
    return time == null || time > now || now - time >= lifetime.inMilliseconds;
  }

  void remove(String key) {
    _pending.remove(key);
    _memoryOnly.remove(key);
    quietly(() => store.remove(key));
  }

  void restore() {
    quietly(() {
      final saved = store.keys().where((k) => k.startsWith(_prefix)).toSet();
      // A different tab may already have received the acknowledgement.
      _pending.removeWhere(
        (k, _) => !_memoryOnly.contains(k) && !saved.contains(k),
      );
      for (final key in saved.difference(_pending.keys.toSet())) {
        final body = store.read(key);
        if (body == null) continue;
        final id = key.split(':').last;
        if (body.length > 8192 ||
            !RegExp(r'^[0-9a-f]{32}$').hasMatch(id) ||
            quietly(() => jsonDecode(body)['delivery_id'] == id) != true) {
          remove(key);
          continue;
        }
        _pending[key] = body;
      }
    });
    for (final key in _pending.keys.where(_expired).toList()) {
      remove(key);
    }
    final ordered = _pending.keys.toList()..sort();
    for (final key in ordered.take(max(0, ordered.length - capacity))) {
      remove(key);
    }
    // Free quota before trying to save. Storage failure leaves a batch
    // in memory and the next restore will attempt to persist it again.
    for (final key in _memoryOnly.toList()) {
      quietly(() {
        store.write(key, _pending[key]!);
        _memoryOnly.remove(key);
      });
    }
  }
}
