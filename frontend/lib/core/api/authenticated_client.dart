import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../config/env.dart';
import '../requests/player_request.dart';
import '../sleep/table_sleep.dart';
import 'auth_interceptor.dart';
import 'in_this_task.dart';
import '../update/stale_page_interceptor.dart';
import 'logging_interceptor.dart';
import 'repeatable_read.dart';

/// Whether a browser showing [page] asks [server] for permission before the
/// first request to each address: it does when they are on different origins.
bool browserAsksFirst(Uri page, Uri server) => page.origin != server.origin;

/// Authenticated HTTP client that injects JWT tokens on every request.
///
/// Every request leaves in the task that made it ([inThisTask]; the token
/// is held in memory, `TokenStorage.held`): a tap's request is not held
/// back behind the frames the app draws meanwhile.
///
/// Wraps [Dio] with an [AuthInterceptor] attached. Use this client for all
/// endpoints that require authentication. Unauthenticated endpoints (e.g. guest
/// registration, token refresh) should use the plain [ApiClient] instead.
class AuthenticatedClient {
  AuthenticatedClient({
    required String baseUrl,
    required AuthInterceptor interceptor,
    Dio? dio,
    DateTime Function() now = DateTime.now,
    bool browserAsksFirst = false,
    TableSleep? sleep,
  }) : _sleep = sleep,
       _now = now,
       _browserAsksFirst = browserAsksFirst,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: baseUrl,
               connectTimeout: timeout,
               receiveTimeout: timeout,
               headers: {
                 'Content-Type': 'application/json',
                 'Accept': 'application/json',
               },
             ),
           ) {
    _dio.httpClientAdapter = LeavesHere(_dio.httpClientAdapter);
    _dio.interceptors.add(interceptor);
    if (dio == null) {
      _dio.interceptors.add(StalePageInterceptor());
      if (Env.isDev) _dio.interceptors.add(LoggingInterceptor());
    }
  }

  /// Test-only constructor that accepts a pre-configured [Dio] without
  /// requiring an [AuthInterceptor]. The caller is responsible for
  /// setting up any interceptors on [dio].
  @visibleForTesting
  AuthenticatedClient.forTesting({
    required Dio dio,
    DateTime Function() now = DateTime.now,
    bool browserAsksFirst = false,
    TableSleep? sleep,
  }) : _sleep = sleep,
       _dio = dio,
       _now = now,
       _browserAsksFirst = browserAsksFirst;

  final Dio _dio;
  final DateTime Function() _now;
  final bool _browserAsksFirst;

  /// While the table sleeps nothing leaves: a read waits here until it wakes
  /// ([_held], one per address however often it is asked for), a write is
  /// refused as if there were no network, never kept for then: what was
  /// tapped hours ago is not meant any more.
  final TableSleep? _sleep;
  final _held = <(String, Type), Future<Response<Object?>>>{};

  /// Lets requests under way finish, then closes every connection instead of
  /// keeping it for the next request (a kept one arms an idle timer).
  void close() => _dio.close();

  /// How long a request waits to connect, and for its answer.
  static const timeout = Duration(seconds: 10);

  /// Longer than a healthy read is out (half a second is usual on a phone):
  /// one out for longer has most likely lost its connection.
  static const healthyRead = Duration(seconds: 2);

  final _readsOut = <RepeatableRead<Object?>>{};

  Future<Response<T>> get<T>(String path) {
    if (_sleep case final sleep? when sleep.asleep) {
      if (_held[(path, T)] case final Future<Response<T>> held) return held;
      final held = sleep.awake.then<Response<T>>((_) {
        _held.remove((path, T));
        return get<T>(path);
      });
      _held[(path, T)] = held;
      return held;
    }
    return _readNow(path);
  }

  Future<Response<T>> _readNow<T>(String path) async {
    final read = RepeatableRead<T>(
      (asking) => inThisTask(
        () => _dio.get<T>(
          path,
          queryParameters: asking == 1 ? null : {'again': asking},
        ),
      ),
      _now,
    );
    _readsOut.add(read);
    read.ask();
    try {
      final answer = await read.answer;
      _sleep?.heard(path, answer.data);
      return answer;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) _sleep?.notThere();
      rethrow;
    } finally {
      _readsOut.remove(read);
    }
  }

  /// Every read out for longer than [healthyRead] is asked again, beside the
  /// first asking ([RepeatableRead]): whoever waits for it gets the first
  /// answer. A further asking has an address of its own (`?again=2`, which the
  /// server ignores): Chrome holds a second read of one address back until the
  /// first ends. For when the connection it left on may be dead (the phone slept,
  /// and the network does not say so): it would else be waited for until
  /// [timeout], and every newer read of the same thing behind it. By the wall
  /// clock: a phone's timers may not run while it sleeps. Never a write: the
  /// server may have taken it.
  void askAgain() {
    if (_sleep?.asleep ?? false) return;
    for (final read in [..._readsOut]) {
      if (read.outFor > healthyRead) read.ask();
    }
  }

  /// How long an address asked for ahead is not asked for again: within what
  /// every browser remembers (Safari the least, 10 minutes).
  static const askedAheadFor = Duration(minutes: 5);

  final _askedAhead = <String, DateTime>{};

  /// Has the browser's question about [path] out of the way before a tap
  /// needs it. A browser on another origin than the server's asks it for
  /// permission before the first request to each address, a whole trip, and
  /// remembers the answer: an `OPTIONS` now, which does nothing on the
  /// server, leaves the tap one trip. Nothing waits for it, and one that fails
  /// is only asked again next time. Refused for a sign-in that ran out, it has
  /// done its work (the browser had its permission first) and renews nothing.
  void askAhead(String path) {
    if (!_browserAsksFirst || (_sleep?.asleep ?? false)) return;
    final asked = _askedAhead[path];
    if (asked != null && _now().difference(asked) < askedAheadFor) return;
    _askedAhead[path] = _now();
    unawaited(
      _dio
          .request<Object?>(
            path,
            options: Options(
              method: 'OPTIONS',
              extra: {AuthInterceptor.noRenewal: true},
            ),
          )
          .then<void>(
            (_) {},
            onError: (Object e) {
              if (e is DioException && e.response?.statusCode == 401) return;
              _askedAhead.remove(path);
            },
          ),
    );
  }

  static Options _through(Door door) =>
      Options(extra: {AuthInterceptor.door: door});

  /// The writes take the [Door] (`core/requests/player_request.dart`): the
  /// one door every request a player's tap makes goes through.
  Future<Response<T>> post<T>(Door door, String path, {Object? data}) {
    door.require('POST $path');
    return _write(
      path,
      () => _dio.post<T>(path, data: data, options: _through(door)),
    );
  }

  Future<Response<T>> patch<T>(Door door, String path, {Object? data}) {
    door.require('PATCH $path');
    return _write(
      path,
      () => _dio.patch<T>(path, data: data, options: _through(door)),
    );
  }

  Future<Response<T>> delete<T>(Door door, String path, {Object? data}) {
    door.require('DELETE $path');
    return _write(
      path,
      () => _dio.delete<T>(path, data: data, options: _through(door)),
    );
  }

  Future<Response<T>> _write<T>(
    String path,
    Future<Response<T>> Function() send,
  ) {
    if (_sleep?.asleep ?? false) {
      return Future.error(
        DioException.connectionError(
          requestOptions: RequestOptions(path: path),
          reason: 'the table sleeps',
        ),
      );
    }
    return inThisTask(send);
  }
}
