import 'dart:async';

import 'package:dio/dio.dart';

/// One read (a GET) that can be asked again while its answer is out: the first
/// answer to come is the read's, whichever asking it belongs to. Only the
/// newest asking can fail the read: an older one may be out on a dead
/// connection, so waiting for it would hold back whoever tries again.
///
/// The askings not needed any more are left to end by themselves, never
/// cancelled: a cancelled request frees its place in `AuthInterceptor`'s
/// queue while it is still renewing the sign-in, and a second renewal starts.
class RepeatableRead<T> {
  RepeatableRead(this._send, this._now);

  /// Sends the read's asking of this number (the first is 1).
  final Future<Response<T>> Function(int asking) _send;
  final DateTime Function() _now;
  final _answer = Completer<Response<T>>();
  int _asked = 0;
  late DateTime _askedAt;

  Future<Response<T>> get answer => _answer.future;

  Duration get outFor => _now().difference(_askedAt);

  Timer? _retry;

  void start(Duration healthyRead) {
    ask();
    _retry = Timer(healthyRead, ask);
  }

  void stopRetry() => _retry?.cancel();

  void ask() {
    // An earlier reconnect consumes the one automatic retry too.
    stopRetry();
    if (_answer.isCompleted) return;
    _askedAt = _now();
    final asking = ++_asked;
    _send(asking).then(
      (response) {
        if (!_answer.isCompleted) _answer.complete(response);
      },
      onError: (Object error, StackTrace stack) {
        if (asking != _asked || _answer.isCompleted) return;
        _answer.completeError(error, stack);
      },
    );
  }
}
