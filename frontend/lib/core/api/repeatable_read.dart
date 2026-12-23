import 'dart:async';

import 'package:dio/dio.dart';

/// One read (a GET) that can be asked again while its answer is out: the first
/// answer to come is the read's, whichever asking it belongs to, and the
/// other askings are cancelled. Only the newest asking can fail the read: an
/// older one that fails has already been asked again.
class RepeatableRead<T> {
  RepeatableRead(this._send, this._now);

  final Future<Response<T>> Function(CancelToken asking) _send;
  final DateTime Function() _now;
  final _answer = Completer<Response<T>>();
  final _asked = <CancelToken>[];
  late DateTime _askedAt;

  Future<Response<T>> get answer => _answer.future;

  Duration get outFor => _now().difference(_askedAt);

  void ask() {
    _askedAt = _now();
    final asking = CancelToken();
    _asked.add(asking);
    _send(asking).then(
      (response) => _end(asking, () => _answer.complete(response)),
      onError: (Object error, StackTrace stack) {
        if (asking != _asked.last) return;
        _end(asking, () => _answer.completeError(error, stack));
      },
    );
  }

  void _end(CancelToken asking, void Function() end) {
    if (_answer.isCompleted) return;
    end();
    for (final other in _asked) {
      if (other != asking) other.cancel();
    }
  }
}
