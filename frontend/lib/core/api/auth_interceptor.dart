import 'package:dio/dio.dart';

import '../requests/player_request.dart';
import '../storage/token_storage.dart';
import 'api_client.dart';

/// Dio interceptor that injects JWT bearer tokens and handles 401 responses
/// by refreshing the access token and retrying the original request.
///
/// Whoever sent the request gets what became of it: the retry's own answer or
/// failure, or no answer when the token could not be renewed. A 401 reaches
/// them only when the server refused the sign-in itself.
///
/// Extends [QueuedInterceptorsWrapper] so that concurrent requests queue up
/// while a token refresh is in progress — preventing parallel refresh calls.
class AuthInterceptor extends QueuedInterceptorsWrapper {
  AuthInterceptor({
    required TokenStorage tokenStorage,
    required ApiClient unauthenticatedClient,
    required void Function() onAuthFailure,
    Future<Response<dynamic>> Function(RequestOptions)? retryFetch,
  }) : _tokenStorage = tokenStorage,
       _unauthenticatedClient = unauthenticatedClient,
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
  final ApiClient _unauthenticatedClient;
  final void Function() _onAuthFailure;
  final Future<Response<dynamic>> Function(RequestOptions) _retryFetch;

  /// Signs [options] with the access token held in memory and passes it on
  /// at once: nothing waits here, so a tap's request leaves in the tap's own
  /// task ([TokenStorage.held]). Only a request made before storage was ever
  /// read waits for that one read.
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    void sign(String? accessToken) {
      if (_takenBack(options)) return handler.reject(_notWanted(options));
      if (accessToken != null) {
        options.headers['Authorization'] = 'Bearer $accessToken';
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
    if (refreshToken == null) {
      _onAuthFailure();
      return handler.next(err);
    }

    final String newAccess;
    try {
      newAccess = await _renew(refreshToken);
    } on DioException catch (renewal) {
      if (renewal.response?.statusCode == 401) return _refused(err, handler);
      return handler.next(_unanswered(err, renewal));
    } catch (unreadable) {
      return handler.next(_unanswered(err, unreadable));
    }

    err.requestOptions.headers['Authorization'] = 'Bearer $newAccess';
    try {
      return handler.resolve(await _again(err.requestOptions));
    } on DioException catch (retryErr) {
      if (retryErr.response?.statusCode == 401) return _refused(err, handler);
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

  Future<String> _renew(String refreshToken) async {
    final response = await _unauthenticatedClient.post<Map<String, dynamic>>(
      '/auth/token/refresh/',
      data: {'refresh': refreshToken},
    );

    // The refresh token is rotated: both come back.
    final data = response.data!;
    final access = data['access'] as String;
    await _tokenStorage.saveTokens(
      accessToken: access,
      refreshToken: data['refresh'] as String,
    );
    return access;
  }

  /// The server refused the saved sign-in itself: signed out.
  Future<void> _refused(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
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
