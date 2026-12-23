import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';

import '../../helpers/contract/server_json.dart';
import '../../helpers/mock_http_client.dart';

// A read left out on a dead connection is asked again as the app comes back
// (`AuthenticatedClient.askAgain`, `askAgainOnReturn`): the first answer is
// everyone's, a write is never sent twice.

const _path = '/me/table/';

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

  List<bool> cancelled() => [
    for (final request in http.requests) request.cancelToken!.isCancelled,
  ];

  test('asked again, the newer answer is the read\'s and the dead asking is '
      'cancelled', () async {
    http.hold(method: 'GET', path: _path);
    final read = client.get<Map<String, dynamic>>(_path);
    await pumpEventQueue();
    http.stopHolding(method: 'GET', path: _path);

    backAfter(const Duration(minutes: 5));

    expect((await read).data, serverMyTable());
    expect(cancelled(), [true, false]);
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
    expect(cancelled(), [false, true]);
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
    wall = wall.add(const Duration(minutes: 5));

    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(state);
    }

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
