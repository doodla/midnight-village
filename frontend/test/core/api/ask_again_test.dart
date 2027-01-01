import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/api/ask_again_on_return.dart';
import 'package:midnight_village/core/api/auth_interceptor.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/websocket/reopen_on_network_return.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';

import '../../helpers/contract/contract_samples.dart';
import '../../helpers/contract/server_json.dart';
import '../../helpers/mock_http_client.dart';

// A read left out on a dead connection is asked again even if the app
// stays open. The first answer wins. This never repeats a write.

const _path = '/me/table/';
const _refresh = '/auth/token/refresh/';

void main() {
  late MockHttpClient http;
  late AuthenticatedClient client;
  late DateTime wall;

  setUp(() {
    http = MockHttpClient()..answer('GET', _path, serverMyTable());
    client = AuthenticatedClient.forTesting(dio: http.dio, now: () => wall);
    wall = DateTime.utc(2026, 11, 28, 20);
  });

  void failsFromNowOn() =>
      http.answer('GET', _path, 'Server Error', status: 503);

  void backAfter(Duration away) {
    wall = wall.add(away);
    client.askAgain();
  }

  for (final winner in [0, 1]) {
    test('one retry without a network signal, request ${winner + 1} wins', () {
      fakeAsync((time) {
        void advance(Duration by) {
          wall = wall.add(by);
          time.elapse(by);
        }

        const delay = AuthenticatedClient.healthyRead;
        const tick = Duration(milliseconds: 1);
        final held = http.hold(method: 'GET', path: _path);
        Object? answer;
        unawaited(
          client.get<Map<String, dynamic>>(_path).then<void>((response) {
            answer = response.data;
          }),
        );
        advance(delay - tick);
        expect(held.length, 1);
        advance(tick);
        expect(held.length, 2);
        expect(http.requests.last.uri.toString(), '$_path?again=2');

        advance(delay * 3);
        expect(held.length, 2);
        held.release(winner);
        time.elapse(Duration.zero);
        expect(answer, serverMyTable());
        held.releaseAll();
        time.elapse(Duration.zero);
      });
    });
  }

  test('a recovery request uses up the automatic second try', () {
    fakeAsync((time) {
      final held = http.hold(method: 'GET', path: _path);
      unawaited(client.get<Map<String, dynamic>>(_path));
      time.elapse(Duration.zero);
      backAfter(const Duration(minutes: 5));
      time.elapse(Duration.zero);
      expect(held.length, 2);

      wall = wall.add(AuthenticatedClient.timeout);
      time.elapse(AuthenticatedClient.timeout);
      expect(held.length, 2);
      held.releaseAll();
      time.elapse(Duration.zero);
    });
  });

  test('discarding a session cancels outstanding read retries', () {
    fakeAsync((time) {
      final held = http.hold(method: 'GET', path: _path);
      final owner = Provider((ref) => askAgainOnReturn(ref, client));
      final container = ProviderContainer(
        overrides: [
          networkReturnsProvider.overrideWithValue(const Stream.empty()),
        ],
      );
      unawaited(container.read(owner).get<Map<String, dynamic>>(_path));
      time.elapse(Duration.zero);
      container.dispose();
      time.elapse(AuthenticatedClient.timeout);
      expect(held.length, 1);
      held.releaseAll();
      time.elapse(Duration.zero);
    });
  });

  test('closing the client cancels the retry and lets the read finish', () {
    fakeAsync((time) {
      final held = http.hold(method: 'GET', path: _path);
      unawaited(client.get<Map<String, dynamic>>(_path));
      time.elapse(Duration.zero);
      client.close();
      time.elapse(AuthenticatedClient.timeout);
      expect(held.length, 1);
      held.releaseAll();
      time.elapse(Duration.zero);
    });
  });

  test('asked again, the newer answer is the read\'s', () async {
    http.hold(method: 'GET', path: _path);
    final read = client.get<Map<String, dynamic>>(_path);
    await pumpEventQueue();
    http.stopHolding(method: 'GET', path: _path);

    backAfter(const Duration(minutes: 5));

    expect((await read).data, serverMyTable());
  });

  test('each further asking has an address of its own (a browser holds a '
      'second read of the same one back); the first is as ever', () async {
    final held = http.hold(method: 'GET', path: _path);
    final read = client.get<Map<String, dynamic>>(_path);
    await pumpEventQueue();
    backAfter(const Duration(minutes: 5));
    await pumpEventQueue();
    backAfter(const Duration(minutes: 5));
    await pumpEventQueue();

    expect(
      [for (final r in http.requests) r.uri.toString()],
      [_path, '$_path?again=2', '$_path?again=3'],
    );
    held.releaseAll();
    await read;
  });

  test('the first asking still answers if it comes first', () async {
    final held = http.hold(method: 'GET', path: _path);
    final read = client.get<Map<String, dynamic>>(_path);
    await pumpEventQueue();
    backAfter(const Duration(minutes: 5));
    await pumpEventQueue();
    expect(held.length, 2);

    held.release();

    expect((await read).data, serverMyTable());
  });

  test('the older asking failing is no failure while the newer is out; the '
      'newer failing is', () async {
    failsFromNowOn();
    final held = http.hold(method: 'GET', path: _path);
    Object? failure;
    unawaited(
      client
          .get<Map<String, dynamic>>(_path)
          .then<void>(
            (_) {},
            onError: (Object e) {
              failure = e;
            },
          ),
    );
    await pumpEventQueue();
    backAfter(const Duration(minutes: 5));
    await pumpEventQueue();

    held.release();
    await pumpEventQueue();
    expect(failure, isNull);

    held.release();
    await pumpEventQueue();
    expect(failure, isA<DioException>());
  });

  test(
    'a read that has only just left is on its way: not asked again',
    () async {
      final held = http.hold(method: 'GET', path: _path);
      final read = client.get<Map<String, dynamic>>(_path);
      await pumpEventQueue();

      backAfter(const Duration(milliseconds: 500));
      await pumpEventQueue();

      expect(held.length, 1);
      held.release();
      await read;
    },
  );

  test('a read that has its answer is not asked again', () async {
    await client.get<Map<String, dynamic>>(_path);
    failsFromNowOn();
    await expectLater(client.get<Map<String, dynamic>>(_path), throwsException);

    backAfter(const Duration(minutes: 5));
    await pumpEventQueue();

    expect(http.requests, hasLength(2));
  });

  test('a write still out is never sent again', () async {
    const ready = '/onuw/games/g/ready/';
    http
        .when(method: 'POST', path: ready)
        .thenReturn(
          Response<dynamic>(
            requestOptions: RequestOptions(path: ready),
            statusCode: 200,
          ),
          offContract: true,
        );
    final held = http.hold(method: 'POST', path: ready);
    final write = client.post<dynamic>(Door.forTest(), ready);
    await pumpEventQueue();

    backAfter(const Duration(minutes: 5));
    await pumpEventQueue();

    expect(http.requests, hasLength(1));
    held.releaseAll();
    await write;
  });

  test('two reads asked again with a sign-in that has run out renew it '
      'once', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final tokens = TokenStorage();
    await tokens.saveTokens(accessToken: 'old', refreshToken: 'r');
    http
      ..dio.options.headers['Authorization'] = 'Bearer old'
      ..answer(
        'POST',
        _refresh,
        ContractSamples.map('http/auth/token_refreshed'),
      );
    final renewals = http.hold(method: 'POST', path: _refresh);
    final held = http.hold(method: 'GET', path: _path);
    final signedIn = AuthenticatedClient(
      baseUrl: '',
      dio: http.dio,
      now: () => wall,
      interceptor: AuthInterceptor(
        tokenStorage: tokens,
        unauthenticatedClient: ApiClient(dio: http.dio),
        onAuthFailure: () => fail('signed out'),
        retryFetch: (options) async => Response<dynamic>(
          requestOptions: options,
          statusCode: 200,
          data: serverMyTable(),
        ),
      ),
    );
    final reads = [
      for (var i = 0; i < 2; i++) signedIn.get<Map<String, dynamic>>(_path),
    ];
    await pumpEventQueue();
    http.answer(
      'GET',
      _path,
      ContractSamples.map('http/auth/token_expired'),
      status: 401,
    );
    wall = wall.add(const Duration(minutes: 5));
    signedIn.askAgain();
    await pumpEventQueue();
    expect(held.length, 4);

    held.release(2); // the first read's newer asking: it renews the sign-in
    await pumpEventQueue();
    expect(renewals.length, 1);
    held
      ..release() // its older asking, meanwhile
      ..release(1); // the second read's newer asking
    await pumpEventQueue();

    expect(renewals.length, 1);
    renewals.releaseAll();
    for (final read in reads) {
      expect((await read).data, serverMyTable());
    }
    expect(renewals.length, 0);
    held.releaseAll();
  });

  test('the network returns to an app that never left: a read out on the '
      'old one is asked again', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final returns = StreamController<void>.broadcast();
    addTearDown(returns.close);
    final asked = Provider((ref) => askAgainOnReturn(ref, client));
    final container = ProviderContainer(
      overrides: [networkReturnsProvider.overrideWithValue(returns.stream)],
    );
    addTearDown(container.dispose);
    final held = http.hold(method: 'GET', path: _path);
    final read = container.read(asked).get<Map<String, dynamic>>(_path);
    await pumpEventQueue();
    http.stopHolding(method: 'GET', path: _path);
    wall = wall.add(const Duration(seconds: 3));

    returns.add(null);

    expect((await read).data, serverMyTable());
    expect(held.length, 1);
    held.releaseAll();
  });

  test('the app\'s own client, over a real connection that never answers: '
      'asked again as the app comes back from hidden', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final firstCame = Completer<void>();
    server.listen((request) {
      if (!firstCame.isCompleted) return firstCame.complete();
      request.response
        ..headers.contentType = ContentType.json
        ..write('{"table": null}')
        ..close();
    });
    final overrides = HttpOverrides.current;
    HttpOverrides.global = _To(server.port);
    addTearDown(() => HttpOverrides.global = overrides);
    FlutterSecureStorage.setMockInitialValues({});
    final tokens = TokenStorage();
    final container = ProviderContainer(
      overrides: [
        tokenStorageProvider.overrideWithValue(tokens),
        clockProvider.overrideWithValue(() => wall),
      ],
    );
    addTearDown(container.dispose);
    final read = container
        .read(authenticatedClientProvider)
        .get<Map<String, dynamic>>(_path);
    await firstCame.future;

    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive, // a browser's `blur`, sent after hiding
    ]) {
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(state);
    }
    wall = wall.add(const Duration(minutes: 5));
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );

    final answer = await read.timeout(AuthenticatedClient.timeout ~/ 2);
    expect(answer.data, {'table': null});
  });
}

/// Every connection goes to the test's own server on [port].
class _To extends HttpOverrides {
  _To(this.port);

  final int port;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory = (_, _, _) =>
            Socket.startConnect(InternetAddress.loopbackIPv4, port);
}
