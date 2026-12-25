import 'dart:async';

import 'package:dio/dio.dart';

import '../logging/app_logger.dart';
import '../storage/token_claims.dart';
import '../storage/token_storage.dart';
import 'api_client.dart';

/// Renews the sign-in: for a request the server refused ([forRequest]), and
/// ahead of its end while nobody waits for it ([watch], [look]), so that a
/// tap in the middle of an evening makes one trip, not three (refused, renewed,
/// sent again).
///
/// Renewed ahead, it is out of every request's way: they go on with the token
/// they have, which still works. One that fails says nothing and changes
/// nothing, a refusal too: the next request the server refuses finds out for
/// itself.
///
/// Only a token that signed a request is renewed by the timer: one renewal
/// after the last use, then silence. A forgotten tab would else wake the
/// server every hour for ever.
class SignInRenewal {
  SignInRenewal({
    required TokenStorage tokenStorage,
    required ApiClient client,
    DateTime Function() now = DateTime.now,
    bool Function()? quiet,
  }) : _quiet = quiet,
       _tokenStorage = tokenStorage,
       _client = client,
       _now = now;

  final TokenStorage _tokenStorage;
  final ApiClient _client;
  final DateTime Function() _now;

  /// Whether nothing may be sent now (the table sleeps): whoever ends that
  /// calls [look].
  final bool Function()? _quiet;

  /// How long before its end a token is renewed.
  static const ahead = Duration(minutes: 10);

  /// How long after a failed try ahead the next one is made, while the token
  /// still works.
  static const tryAgain = Duration(minutes: 1);

  /// Never in the task of the request that brought the token: that one leaves
  /// first.
  static const _afterTheRequest = Duration(seconds: 2);

  /// How long a refused request waits for a renewal already on its way: one
  /// out for longer has most likely lost its connection (the phone slept).
  static const _healthy = Duration(seconds: 2);

  Future<HeldTokens>? _underWay;
  Timer? _timer;
  String? _watched;
  String? _refused;
  DateTime? _renewedAt;

  /// [access] signs a request: it is renewed before its end.
  void watch(String? access) {
    if (access == null || access == _watched) return;
    _watched = access;
    _lookIn(_untilDue(access));
  }

  /// Renews the sign-in if it is about to end or has ended. Also for when the
  /// app is back (a phone's timers do not run while it sleeps), or on a
  /// network again.
  void look() {
    _timer?.cancel();
    if (_quiet?.call() ?? false) return;
    final held = _tokenStorage.held;
    final (access, refresh) = (held?.access, held?.refresh);
    if (access == null || refresh == null) return;
    final due = _untilDue(access);
    if (due == null) return;
    if (due > Duration.zero) {
      if (access == _watched) _lookIn(due);
      return;
    }
    if (_underWay != null || refresh == _refused || _justRenewed) return;
    unawaited(_renewAhead(access, refresh));
  }

  void dispose() => _timer?.cancel();

  /// A token just made that already seems to end: this phone's clock is
  /// wrong, and the next would seem so too.
  bool get _justRenewed {
    final at = _renewedAt;
    return at != null && _now().difference(at).abs() < ahead;
  }

  Duration? _untilDue(String access) =>
      accessTokenExpiry(access)?.subtract(ahead).difference(_now());

  void _lookIn(Duration? wait) {
    _timer?.cancel();
    if (wait == null) return;
    _timer = Timer(wait > _afterTheRequest ? wait : _afterTheRequest, look);
  }

  Future<void> _renewAhead(String access, String refresh) async {
    try {
      await _renew(refresh);
    } catch (e) {
      logger.d('The sign-in was not renewed ahead of its end');
      if (e is DioException && e.response?.statusCode == 401) {
        _refused = refresh;
      } else if (accessTokenExpiry(access)?.isAfter(_now()) ?? false) {
        _lookIn(tryAgain);
      }
    }
  }

  /// The sign-in renewed for a request the server refused: by the renewal
  /// already on its way, else by its own. Throws what became of its own.
  Future<HeldTokens> forRequest(String refreshToken) async {
    final underWay = _underWay;
    if (underWay != null) {
      try {
        return await underWay.timeout(_healthy);
      } catch (_) {
        logger.d('The renewal on its way did not come: asking for one');
      }
    }
    return _renew(refreshToken);
  }

  Future<HeldTokens> _renew(String refreshToken) {
    final renewal = _ask(refreshToken);
    _underWay = renewal;
    return renewal.whenComplete(() {
      if (_underWay == renewal) _underWay = null;
    });
  }

  Future<HeldTokens> _ask(String refreshToken) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/auth/token/refresh/',
      data: {'refresh': refreshToken},
    );

    // The refresh token is rotated: both come back.
    final data = response.data!;
    final access = data['access'] as String;
    final refresh = data['refresh'] as String;
    if (!await _tokenStorage.isStill(refreshToken)) {
      throw StateError('Another sign-in took this one\'s place');
    }
    await _tokenStorage.saveTokens(accessToken: access, refreshToken: refresh);
    _renewedAt = _now();
    return (access: access, refresh: refresh);
  }
}
