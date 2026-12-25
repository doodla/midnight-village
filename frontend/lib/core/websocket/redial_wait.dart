/// How long a line that is down waits before it is dialled again: [_first],
/// then twice as long each time, up to [_longest].
///
/// An opening alone does not begin it anew. A server that takes a line and
/// closes it at once (4004, no seat) would be dialled every [_first] for as
/// long as the page is up; the line must have brought a message or [_stood].
class RedialWait {
  RedialWait(this._first, this._longest) : _next = _first;

  final Duration _first;
  final Duration _longest;
  static const _stood = Duration(seconds: 3);

  Duration _next;
  DateTime? _openSince;

  void reset() => _next = _first;

  /// The next wait has been waited for already.
  void skip() => _next = Duration.zero;

  void opened(DateTime now) => _openSince = now;

  void brought() => _shorten();

  void closed(DateTime now) {
    final since = _openSince;
    _openSince = null;
    if (since != null && now.difference(since) >= _stood) _shorten();
  }

  void _shorten() {
    if (_next > _first) _next = _first;
  }

  /// The wait before the dialling now due.
  Duration take() {
    final wait = _next;
    final twice = wait * 2;
    _next = wait == Duration.zero
        ? _first
        : twice < _longest
        ? twice
        : _longest;
    return wait;
  }
}
