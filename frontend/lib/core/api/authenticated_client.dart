import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../config/env.dart';
import '../requests/player_request.dart';
import 'auth_interceptor.dart';
import 'in_this_task.dart';
import '../update/stale_page_interceptor.dart';
import 'logging_interceptor.dart';
import 'repeatable_read.dart';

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
  }) : _now = now,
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
  }) : _dio = dio,
       _now = now;

  final Dio _dio;
  final DateTime Function() _now;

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
    final read = RepeatableRead<T>(
      (cancel) => inThisTask(() => _dio.get<T>(path, cancelToken: cancel)),
      _now,
    );
    _readsOut.add(read);
    read.ask();
    return read.answer.whenComplete(() => _readsOut.remove(read));
  }

  /// Every read out for longer than [healthyRead] is asked again, beside the
  /// first asking ([RepeatableRead]): whoever waits for it gets the first
  /// answer. For when the connection it left on may be dead (the phone slept,
  /// and the network does not say so): it would else be waited for until
  /// [timeout], and every newer read of the same thing behind it. By the wall
  /// clock: a phone's timers may not run while it sleeps. Never a write: the
  /// server may have taken it.
  void askAgain() {
    for (final read in [..._readsOut]) {
      if (read.outFor > healthyRead) read.ask();
    }
  }

  /// The writes take the [Door] (`core/requests/player_request.dart`): the
  /// one door every request a player's tap makes goes through.
  Future<Response<T>> post<T>(Door door, String path, {Object? data}) {
    door.require('POST $path');
    return inThisTask(() => _dio.post<T>(path, data: data));
  }

  Future<Response<T>> patch<T>(Door door, String path, {Object? data}) {
    door.require('PATCH $path');
    return inThisTask(() => _dio.patch<T>(path, data: data));
  }

  Future<Response<T>> delete<T>(Door door, String path, {Object? data}) {
    door.require('DELETE $path');
    return inThisTask(() => _dio.delete<T>(path, data: data));
  }
}
