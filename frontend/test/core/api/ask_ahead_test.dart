import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/api/auth_interceptor.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/storage/token_storage.dart';

import '../../helpers/contract/contract_samples.dart';
import '../../helpers/mock_http_client.dart';

const _path = '/onuw/games/g/ready/';

void main() {
  test('a browser asks first only when the server is on another origin', () {
    final server = Uri.parse('https://api.example/api');
    bool asks(String page) => browserAsksFirst(Uri.parse(page), server);

    expect(asks('https://app.example/'), isTrue);
    expect(asks('http://api.example/'), isTrue);
    expect(asks('https://api.example:8443/'), isTrue);
    expect(asks('https://api.example/join/ABC'), isFalse);
  });

  group('AuthenticatedClient.askAhead', () {
    late MockHttpClient http;
    late DateTime wall;
    late AuthenticatedClient client;

    setUp(() {
      http = MockHttpClient();
      wall = DateTime.utc(2026, 12, 24, 20);
      client = AuthenticatedClient.forTesting(
        dio: http.dio,
        now: () => wall,
        browserAsksFirst: true,
      );
      http.answer('OPTIONS', _path, null, offContract: true);
    });

    Future<void> askAfter(Duration time) async {
      wall = wall.add(time);
      client.askAhead(_path);
      await pumpEventQueue();
    }

    test('asks once while the browser remembers, then again', () async {
      await askAfter(Duration.zero);
      await askAfter(const Duration(minutes: 4));
      expect(http.requests.map((r) => r.method), ['OPTIONS']);

      await askAfter(const Duration(minutes: 1));
      expect(http.requests, hasLength(2));
    });

    test('two at once are one', () async {
      client
        ..askAhead(_path)
        ..askAhead(_path);
      await pumpEventQueue();
      expect(http.requests, hasLength(1));
    });

    test('one that failed is forgotten, and thrown to nobody', () async {
      http.answer('OPTIONS', _path, 'Server Error', status: 503);
      await askAfter(Duration.zero);
      await askAfter(Duration.zero);
      expect(http.requests, hasLength(2));
    });

    test('one refused for a sign-in that ran out renews nothing, so no tap '
        'waits behind it, and is not repeated', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final tokens = TokenStorage();
      await tokens.saveTokens(accessToken: 'old', refreshToken: 'r');
      http
        ..dio.options.headers['Authorization'] = 'Bearer old'
        ..answer(
          'OPTIONS',
          _path,
          ContractSamples.map('http/auth/token_expired'),
          status: 401,
          offContract: true,
        );
      client = AuthenticatedClient(
        baseUrl: '',
        dio: http.dio,
        now: () => wall,
        browserAsksFirst: true,
        interceptor: AuthInterceptor(
          tokenStorage: tokens,
          unauthenticatedClient: ApiClient(dio: http.dio),
          onAuthFailure: () => fail('signed out'),
        ),
      );

      await askAfter(Duration.zero);
      await askAfter(const Duration(minutes: 1));

      expect(http.requests.map((r) => r.method), ['OPTIONS']);
    });
  });
}
