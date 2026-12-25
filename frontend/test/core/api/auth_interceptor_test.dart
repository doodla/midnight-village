import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/api/auth_interceptor.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/contract/contract_samples.dart';
import '../../helpers/mock_http_client.dart';

class MockTokenStorage extends Mock implements TokenStorage {}

class MockRequestInterceptorHandler extends Mock
    implements RequestInterceptorHandler {}

class MockErrorInterceptorHandler extends Mock
    implements ErrorInterceptorHandler {}

/// The server's answer to a refresh: a new access token and a rotated
/// refresh token.
final _refreshed = ContractSamples.map('http/auth/token_refreshed');

void main() {
  late MockTokenStorage mockStorage;
  late MockHttpClient http;
  late int authFailureCount;

  setUpAll(() {
    // Mocktail requires fallback values for any non-primitive types used with
    // any() or captureAny() matchers.
    registerFallbackValue(RequestOptions(path: ''));
    registerFallbackValue(
      DioException(requestOptions: RequestOptions(path: '')),
    );
    registerFallbackValue(
      Response<dynamic>(requestOptions: RequestOptions(path: '')),
    );
  });

  setUp(() {
    mockStorage = MockTokenStorage();
    http = MockHttpClient();
    authFailureCount = 0;

    // Default stubs — individual tests override as needed.
    when(() => mockStorage.accessToken).thenAnswer((_) async => null);
    when(() => mockStorage.refreshToken).thenAnswer((_) async => null);
    when(() => mockStorage.deleteTokens()).thenAnswer((_) async {});
    when(
      () => mockStorage.saveTokens(
        accessToken: any(named: 'accessToken'),
        refreshToken: any(named: 'refreshToken'),
      ),
    ).thenAnswer((_) async {});
  });

  AuthInterceptor buildInterceptor({
    Future<Response<dynamic>> Function(RequestOptions)? retryFetch,
  }) => AuthInterceptor(
    tokenStorage: mockStorage,
    unauthenticatedClient: ApiClient(dio: http.dio),
    onAuthFailure: () => authFailureCount++,
    retryFetch: retryFetch,
  );

  DioException make401({Map<String, dynamic>? headers}) => DioException(
    requestOptions: RequestOptions(
      path: '/api/resource/',
      headers: headers ?? {},
    ),
    response: Response(
      requestOptions: RequestOptions(path: '/api/resource/'),
      statusCode: 401,
    ),
    type: DioExceptionType.badResponse,
  );

  group('AuthInterceptor', () {
    group('onRequest', () {
      test('signs with the token held in memory, before returning', () {
        when(
          () => mockStorage.held,
        ).thenReturn((access: 'my_access_token', refresh: 'my_refresh'));

        final options = RequestOptions(path: '/api/resource/');
        final handler = MockRequestInterceptorHandler();

        // Not awaited: the request is passed on in the same call.
        buildInterceptor().onRequest(options, handler);

        final captured =
            verify(() => handler.next(captureAny())).captured.single
                as RequestOptions;
        expect(captured.headers['Authorization'], 'Bearer my_access_token');
        verifyNever(() => mockStorage.accessToken);
      });

      test('no Authorization header when no token is held', () {
        when(() => mockStorage.held).thenReturn((access: null, refresh: null));

        final options = RequestOptions(path: '/api/resource/');
        final handler = MockRequestInterceptorHandler();

        buildInterceptor().onRequest(options, handler);

        final captured =
            verify(() => handler.next(captureAny())).captured.single
                as RequestOptions;
        expect(captured.headers.containsKey('Authorization'), false);
      });

      test('before storage was ever read, waits for that one read', () async {
        when(() => mockStorage.held).thenReturn(null);
        when(
          () => mockStorage.accessToken,
        ).thenAnswer((_) async => 'my_access_token');

        final options = RequestOptions(path: '/api/resource/');
        final handler = MockRequestInterceptorHandler();

        buildInterceptor().onRequest(options, handler);
        await pumpEventQueue();

        final captured =
            verify(() => handler.next(captureAny())).captured.single
                as RequestOptions;
        expect(captured.headers['Authorization'], 'Bearer my_access_token');
      });

      test('a write its player took back while storage was read does not '
          'leave', () async {
        when(() => mockStorage.held).thenReturn(null);
        final read = Completer<String?>();
        when(() => mockStorage.accessToken).thenAnswer((_) => read.future);
        final handler = MockRequestInterceptorHandler();
        var wanted = true;

        buildInterceptor().onRequest(
          RequestOptions(
            path: '/api/resource/',
            extra: {AuthInterceptor.door: Door.forTest(() => wanted)},
          ),
          handler,
        );
        wanted = false;
        read.complete('my_access_token');
        await pumpEventQueue();

        verifyNever(() => handler.next(any()));
        final refusal =
            verify(() => handler.reject(captureAny())).captured.single
                as DioException;
        expect(refusal.error, isA<NoLongerWanted>());
      });

      test('a storage that cannot be read refuses the request', () async {
        when(() => mockStorage.held).thenReturn(null);
        when(
          () => mockStorage.accessToken,
        ).thenAnswer((_) async => throw StateError('no storage'));
        registerFallbackValue(DioException(requestOptions: RequestOptions()));

        final handler = MockRequestInterceptorHandler();
        buildInterceptor().onRequest(RequestOptions(path: '/x/'), handler);
        await pumpEventQueue();

        verify(() => handler.reject(any())).called(1);
        verifyNever(() => handler.next(any()));
      });
    });

    group('onError', () {
      test('a write its player took back while the sign-in was renewed is '
          'not sent again', () async {
        when(
          () => mockStorage.accessToken,
        ).thenAnswer((_) async => 'old_access');
        when(
          () => mockStorage.refreshToken,
        ).thenAnswer((_) async => 'old_refresh');
        http.answer('POST', '/auth/token/refresh/', _refreshed);
        final renewal = http.hold(method: 'POST', path: '/auth/token/refresh/');
        var wanted = true;
        var retried = 0;
        final err = make401(headers: {'Authorization': 'Bearer old_access'});
        err.requestOptions.extra[AuthInterceptor.door] = Door.forTest(
          () => wanted,
        );
        final handler = MockErrorInterceptorHandler();
        final done = buildInterceptor(
          retryFetch: (options) async {
            retried++;
            return Response(requestOptions: options, statusCode: 200);
          },
        ).onError(err, handler);
        await pumpEventQueue();
        wanted = false;
        renewal.release();
        await done;

        expect(retried, 0);
        final refusal =
            verify(() => handler.next(captureAny())).captured.single
                as DioException;
        expect(refusal.error, isA<NoLongerWanted>());
        expect(authFailureCount, 0);
      });

      test('passes through non-401 errors unchanged', () async {
        final err = DioException(
          requestOptions: RequestOptions(path: '/api/resource/'),
          response: Response(
            requestOptions: RequestOptions(path: '/api/resource/'),
            statusCode: 403,
          ),
          type: DioExceptionType.badResponse,
        );
        final handler = MockErrorInterceptorHandler();

        await buildInterceptor().onError(err, handler);

        verify(() => handler.next(err)).called(1);
        expect(http.requests, isEmpty);
      });

      test(
        'calls refresh and retries on 401 when refresh token present',
        () async {
          when(
            () => mockStorage.accessToken,
          ).thenAnswer((_) async => 'old_access');
          when(
            () => mockStorage.refreshToken,
          ).thenAnswer((_) async => 'my_refresh');
          http.answer('POST', '/auth/token/refresh/', _refreshed);

          final handler = MockErrorInterceptorHandler();
          var retryCalled = false;
          RequestOptions? retryOptions;

          final interceptor = buildInterceptor(
            retryFetch: (opts) async {
              retryCalled = true;
              retryOptions = opts;
              return Response(
                requestOptions: opts,
                statusCode: 200,
                data: <String, dynamic>{},
              );
            },
          );

          await interceptor.onError(
            make401(headers: {'Authorization': 'Bearer old_access'}),
            handler,
          );

          // Refresh was called with the refresh token
          expect(http.requests.single.path, '/auth/token/refresh/');
          expect(http.requests.single.data, {'refresh': 'my_refresh'});

          // The new (rotated) tokens were saved
          verify(
            () => mockStorage.saveTokens(
              accessToken: _refreshed['access'] as String,
              refreshToken: _refreshed['refresh'] as String,
            ),
          ).called(1);

          // Original request was retried with new token
          expect(retryCalled, true);
          expect(
            retryOptions?.headers['Authorization'],
            'Bearer ${_refreshed['access']}',
          );

          // Success was resolved
          verify(() => handler.resolve(any())).called(1);
          expect(authFailureCount, 0);
        },
      );

      test(
        'detects token already refreshed by concurrent request and retries without refresh',
        () async {
          // Storage now has a *newer* token than what the failing request used —
          // this simulates QueuedInterceptorsWrapper serializing a second 401
          // after the first already completed a refresh.
          when(
            () => mockStorage.accessToken,
          ).thenAnswer((_) async => 'new_token');

          final handler = MockErrorInterceptorHandler();
          var retryCalled = false;
          RequestOptions? retryOptions;

          final interceptor = buildInterceptor(
            retryFetch: (opts) async {
              retryCalled = true;
              retryOptions = opts;
              return Response(
                requestOptions: opts,
                statusCode: 200,
                data: <String, dynamic>{},
              );
            },
          );

          // Request had the OLD token when it failed
          await interceptor.onError(
            make401(headers: {'Authorization': 'Bearer old_token'}),
            handler,
          );

          // Refresh must NOT be called again
          expect(http.requests, isEmpty);

          // Retry was performed with the current (new) token
          expect(retryCalled, true);
          expect(retryOptions?.headers['Authorization'], 'Bearer new_token');

          verify(() => handler.resolve(any())).called(1);
          expect(authFailureCount, 0);
        },
      );

      test(
        'calls onAuthFailure and rejects when no refresh token stored',
        () async {
          when(() => mockStorage.accessToken).thenAnswer((_) async => null);
          when(() => mockStorage.refreshToken).thenAnswer((_) async => null);

          final handler = MockErrorInterceptorHandler();

          await buildInterceptor().onError(make401(), handler);

          expect(authFailureCount, 1);
          verify(() => handler.next(any())).called(1);
          expect(http.requests, isEmpty);
        },
      );

      test(
        'clears tokens, calls onAuthFailure and rejects when refresh returns 401',
        () async {
          when(
            () => mockStorage.accessToken,
          ).thenAnswer((_) async => 'old_access');
          when(
            () => mockStorage.refreshToken,
          ).thenAnswer((_) async => 'my_refresh');
          http.answer(
            'POST',
            '/auth/token/refresh/',
            ContractSamples.load('http/auth/token_refresh_refused'),
            status: 401,
          );

          final handler = MockErrorInterceptorHandler();

          await buildInterceptor().onError(
            make401(headers: {'Authorization': 'Bearer old_access'}),
            handler,
          );

          verify(() => mockStorage.deleteTokens()).called(1);
          expect(authFailureCount, 1);
          verify(() => handler.next(any())).called(1);
        },
      );

      group('what became of the request reaches its sender', () {
        Future<DioException> passedOn({
          Future<Response<dynamic>> Function(RequestOptions)? retryFetch,
        }) async {
          when(
            () => mockStorage.accessToken,
          ).thenAnswer((_) async => 'old_access');
          when(
            () => mockStorage.refreshToken,
          ).thenAnswer((_) async => 'my_refresh');
          final handler = MockErrorInterceptorHandler();
          await buildInterceptor(retryFetch: retryFetch).onError(
            make401(headers: {'Authorization': 'Bearer old_access'}),
            handler,
          );
          return verify(() => handler.next(captureAny())).captured.single
              as DioException;
        }

        for (final status in [400, 429, 503]) {
          test(
            'a renewal answered $status: no answer, and still signed in',
            () async {
              http.answer(
                'POST',
                '/auth/token/refresh/',
                'No',
                status: status,
                offContract: true,
              );

              final error = await passedOn();

              expect(error.response, isNull);
              expect(error.requestOptions.path, '/api/resource/');
              expect(authFailureCount, 0);
              verifyNever(() => mockStorage.deleteTokens());
            },
          );
        }

        test('a renewal answered by a page that is not the server\'s: no '
            'answer, and still signed in', () async {
          http.answer(
            'POST',
            '/auth/token/refresh/',
            const <String, dynamic>{},
            offContract: true,
          );

          expect((await passedOn()).response, isNull);
          expect(authFailureCount, 0);
        });

        test('renewed: the failure of the request sent again', () async {
          http.answer('POST', '/auth/token/refresh/', _refreshed);
          final late = DioException.badResponse(
            statusCode: 409,
            requestOptions: RequestOptions(path: '/api/resource/'),
            response: Response(
              requestOptions: RequestOptions(path: '/api/resource/'),
              statusCode: 409,
            ),
          );

          expect(await passedOn(retryFetch: (_) async => throw late), late);
          expect(authFailureCount, 0);
        });

        test('renewed, and refused again: signed out', () async {
          http.answer('POST', '/auth/token/refresh/', _refreshed);
          when(
            () => mockStorage.saveTokens(
              accessToken: any(named: 'accessToken'),
              refreshToken: any(named: 'refreshToken'),
            ),
          ).thenAnswer((call) async {
            final saved = call.namedArguments[#refreshToken] as String;
            when(() => mockStorage.refreshToken).thenAnswer((_) async => saved);
          });

          final error = await passedOn(
            retryFetch: (_) async => throw make401(),
          );

          expect(error.response?.statusCode, 401);
          expect(authFailureCount, 1);
        });
      });
    });
  });
}
