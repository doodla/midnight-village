import 'package:dio/dio.dart';

import '../requests/player_request.dart';
import '../storage/token_claims.dart';
import '../storage/token_storage.dart';
import 'api_client.dart';
import 'sign_in_renewal.dart';

/// Dio interceptor that injects JWT bearer tokens and handles 401 responses
/// by refreshing the access token and retrying the original request.
///
/// Whoever sent the request gets what became of it: the retry's own answer or
/// failure, or no answer when the token could not be renewed. A 401 reaches
/// them only when the server refused the sign-in itself.
///
/// Extends [QueuedInterceptorsWrapper] so that concurrent requests queue up
/// while a token refresh is in progress — preventing parallel refresh calls.
/// A renewal that failed is the answer for every request sent before it began:
/// each of them trying again would keep the last waiting for all the tries. One
/// sent while it was out makes its own: the line may be back.
class AuthInterceptor extends QueuedInterceptorsWrapper {
  AuthInterceptor({
    required TokenStorage tokenStorage,
    required ApiClient unauthenticatedClient,
    required void Function() onAuthFailure,
    SignInRenewal? renewal,
    Future<Response<dynamic>> Function(RequestOptions)? retryFetch,
  }) : _tokenStorage = tokenStorage,
       _watched = renewal,
       _renewal =
           renewal ??
           SignInRenewal(
             tokenStorage: tokenStorage,
             client: unauthenticatedClient,
           ),
       _onAuthFailure = onAuthFailure,
       _retryFetch = retryFetch ?? ((opts) => Dio().fetch<dynamic>(opts));

  /// The [RequestOptions.extra] flag of a request nobody waits for: refused,
  /// it is only refused. Renewing the sign-in for it would keep a tap behind
  /// it waiting.
  static const noRenewal = 'noRenewal';

  /// The [RequestOptions.extra] key of a write's [Door]: asked before the
  /// write goes on from a wait here (the sign-in read, or renewed).
  static const door = 'door';

  final TokenStorage _tokenStorage;
  final SignInRenewal _renewal;

  /// The renewal that is told of each token sent, so it is renewed ahead.
  final SignInRenewal? _watched;

  /// How many renewals were begun, and which was the last that failed.
  var _begun = 0;
  var _failed = 0;
  Object _why = '';

  /// The [RequestOptions.extra] key of how many renewals had begun when the
  /// request was sent.
  static const _sentAfter = 'renewalsBegun';

  final void Function() _onAuthFailure;
  final Future<Response<dynamic>> Function(RequestOptions) _retryFetch;

  /// Signs [options] with the access token held in memory and passes it on
  /// at once: nothing waits here, so a tap's request leaves in the tap's own
  /// task ([TokenStorage.held]). Only a request made before storage was ever
  /// read waits for that one read.
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[_sentAfter] = _begun;
    void sign(String? accessToken) {
      if (_takenBack(options)) return handler.reject(_notWanted(options));
      if (accessToken != null) {
        options.headers['Authorization'] = 'Bearer $accessToken';
        _watched?.watch(accessToken);
      }
      handler.next(options);
    }

    final held = _tokenStorage.held;
    if (held != null) return sign(held.access);
    _tokenStorage.accessToken.then(
      sign,
      onError: (Object e, StackTrace stack) => handler.reject(
        DioException(requestOptions: options, error: e, stackTrace: stack),
      ),
    );
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (err.response?.statusCode != 401 ||
        err.requestOptions.extra[noRenewal] == true) {
      return handler.next(err);
    }

    // Check if the access token was already refreshed by a concurrent request.
    // QueuedInterceptorsWrapper serializes interceptor calls, so when this
    // handler runs for a second queued 401, the first handler may have already
    // updated storage with a new token.
    final currentAccessToken = await _tokenStorage.accessToken;
    final requestToken = err.requestOptions.headers['Authorization'] as String?;

    if (currentAccessToken != null &&
        requestToken != 'Bearer $currentAccessToken') {
      // Someone else's now (a new name's account, or the one a signed-out tab
      // follows): never sent as them.
      if (requestToken == null ||
          _isAnothers(currentAccessToken, requestToken.split(' ').last)) {
        return handler.next(_unanswered(err, 'another sign-in took its place'));
      }
      // Another request already refreshed the token — retry with the new one.
      err.requestOptions.headers['Authorization'] =
          'Bearer $currentAccessToken';
      try {
        final response = await _again(err.requestOptions);
        return handler.resolve(response);
      } on DioException catch (retryErr) {
        return handler.next(retryErr);
      }
    }

    final refreshToken = await _tokenStorage.refreshToken;
    final sentAfter = err.requestOptions.extra[_sentAfter] as int?;
    final told = sentAfter != null && sentAfter < _failed;
    if (refreshToken == null) {
      if (!told) _onAuthFailure();
      return handler.next(err);
    }
    if (told) return handler.next(_unanswered(err, _why));

    final HeldTokens renewed;
    _begun++;
    try {
      renewed = await _renewal.forRequest(refreshToken);
    } on DioException catch (renewal) {
      if (renewal.response?.statusCode == 401) {
        return _refused(err, handler, refreshToken);
      }
      _renewalFailed(renewal);
      return handler.next(_unanswered(err, renewal));
    } catch (unreadable) {
      _renewalFailed(unreadable);
      return handler.next(_unanswered(err, unreadable));
    }

    err.requestOptions.headers['Authorization'] = 'Bearer ${renewed.access}';
    try {
      return handler.resolve(await _again(err.requestOptions));
    } on DioException catch (retryErr) {
      if (retryErr.response?.statusCode == 401) {
        return _refused(err, handler, renewed.refresh!);
      }
      return handler.next(retryErr);
    } catch (unreadable) {
      return handler.next(_unanswered(err, unreadable));
    }
  }

  /// [_retryFetch], unless the player took the write back meanwhile.
  Future<Response<dynamic>> _again(RequestOptions options) =>
      _takenBack(options)
      ? Future.error(_notWanted(options))
      : _retryFetch(options);

  static bool _takenBack(RequestOptions options) =>
      switch (options.extra[door]) {
        final Door door => !door.wanted,
        _ => false,
      };

  static DioException _notWanted(RequestOptions options) => DioException(
    requestOptions: options,
    error: const NoLongerWanted(),
    message: 'Not sent: the player took it back',
  );

  /// Whether the two tokens are known to be two players'.
  static bool _isAnothers(String token, String other) {
    final (a, b) = (tokenOwner(token), tokenOwner(other));
    return a != null && b != null && a != b;
  }

  void _renewalFailed(Object why) {
    _failed = _begun;
    _why = why;
  }

  /// The server refused the sign-in with [refreshToken] itself: signed out,
  /// unless another has taken its place, the same player's renewed one too:
  /// the next request asks with that.
  Future<void> _refused(
    DioException err,
    ErrorInterceptorHandler handler,
    String refreshToken,
  ) async {
    if (await _tokenStorage.refreshToken != refreshToken) {
      return handler.next(_unanswered(err, 'another sign-in took its place'));
    }
    // The answer for those sent while it was out too: signed out once.
    _begun++;
    _renewalFailed(err);
    await _tokenStorage.deleteTokens();
    _onAuthFailure();
    handler.next(err);
  }

  /// [err]'s request, never answered because of [cause] (the sign-in could not
  /// be renewed for it): its caller may send it again. Its 401 would read as
  /// the server's own no.
  DioException _unanswered(DioException err, Object cause) => DioException(
    requestOptions: err.requestOptions,
    error: cause,
    message: 'Not answered: the sign-in could not be renewed',
  );
}
