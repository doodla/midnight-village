import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/api/auth_interceptor.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/contract/contract_samples.dart';
import '../../helpers/mock_http_client.dart';

// The saved tokens are always one account's. Ann's sign-in is being renewed
// (her hour is over) when a new name's account is saved in its place: what
// the server then says about Ann changes nothing of the new account's.

const _renew = '/auth/token/refresh/';

/// A token that says whose it is, as the server's do.
String _of(String user, String which) {
  String part(Object value) =>
      base64Url.encode(utf8.encode(json.encode(value))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'user_id': user, 'n': which})}.s';
}

class _Sender extends Mock implements ErrorInterceptorHandler {}

void main() {
  setUpAll(
    () => registerFallbackValue(DioException(requestOptions: RequestOptions())),
  );
  setUpAll(
    () => registerFallbackValue(
      Response<dynamic>(requestOptions: RequestOptions()),
    ),
  );

  late MockHttpClient http;
  late TokenStorage tokens;
  late int signedOut;
  late AuthInterceptor ann;

  /// What a request sent again after a renewal meets.
  late Future<Response<dynamic>> Function(RequestOptions) again;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': _of('ann', 'access'),
      'refresh_token': _of('ann', 'refresh'),
    });
    http = MockHttpClient();
    tokens = TokenStorage(otherTabWrites: const Stream.empty());
    await tokens.accessToken;
    signedOut = 0;
    again = (o) async => Response<dynamic>(requestOptions: o, statusCode: 200);
    ann = AuthInterceptor(
      tokenStorage: tokens,
      unauthenticatedClient: ApiClient(dio: http.dio),
      onAuthFailure: () => signedOut++,
      retryFetch: (o) => again(o),
    );
  });

  tearDown(() => tokens.dispose());

  Future<void> bobIsSaved() => tokens.saveTokens(
    accessToken: _of('bob', 'access'),
    refreshToken: _of('bob', 'refresh'),
  );

  DioException refused(RequestOptions o) => DioException.badResponse(
    statusCode: 401,
    requestOptions: o,
    response: Response<dynamic>(requestOptions: o, statusCode: 401),
  );

  /// Ann's read of where she sits is refused (her hour is over), and what the
  /// server says after that of her sign-in leaves Bob's alone.
  Future<void> annIsRefusedAndBobStays() async {
    final sender = _Sender();
    await ann.onError(
      refused(
        RequestOptions(
          path: '/me/table/',
          headers: {'Authorization': 'Bearer ${_of('ann', 'access')}'},
        ),
      ),
      sender,
    );
    final told = verify(() => sender.next(captureAny())).captured.single;
    expect((told as DioException).response, isNull, reason: 'not answered');
    expect(await tokens.accessToken, _of('bob', 'access'));
    expect(await tokens.refreshToken, _of('bob', 'refresh'));
    expect(
      await const FlutterSecureStorage().read(key: 'refresh_token'),
      _of('bob', 'refresh'),
    );
    expect(signedOut, 0);
  }

  for (final renewed in [true, false]) {
    test('Ann\'s renewal ${renewed ? 'answered' : 'refused'} after Bob is '
        'saved: Bob\'s tokens stay', () async {
      http.answer(
        'POST',
        _renew,
        ContractSamples.load(
          'http/auth/${renewed ? 'token_refreshed' : 'token_refresh_refused'}',
        ),
        status: renewed ? 200 : 401,
      );
      final held = http.hold(method: 'POST', path: _renew);
      final checked = annIsRefusedAndBobStays();
      while (held.length == 0) {
        await Future<void>.delayed(Duration.zero);
      }
      await bobIsSaved();
      held.releaseAll();
      await checked;
    });
  }

  test('Ann renewed, and refused on the read sent again, after Bob is saved: '
      'Bob\'s tokens stay', () async {
    http.answer(
      'POST',
      _renew,
      ContractSamples.load('http/auth/token_refreshed'),
    );
    again = (o) async {
      await bobIsSaved();
      throw refused(o);
    };
    await annIsRefusedAndBobStays();
  });

  test('a read of Ann\'s refused only after Bob is saved is not sent again as '
      'Bob', () async {
    await bobIsSaved();
    var sent = 0;
    again = (o) async {
      sent++;
      return Response<dynamic>(requestOptions: o, statusCode: 200);
    };
    await annIsRefusedAndBobStays();
    expect(sent, 0);
    expect(http.requests, isEmpty);
  });

  test('two tabs renew the same player at once: the later one\'s request goes '
      'through as well', () async {
    http.answer('POST', _renew, {
      'access': _of('ann', 'access 3'),
      'refresh': _of('ann', 'refresh 3'),
    }, offContract: true);
    final held = http.hold(method: 'POST', path: _renew);
    final sender = _Sender();
    final tap = ann.onError(
      refused(
        RequestOptions(
          path: '/lobbies/K7QX4M/leave/',
          headers: {'Authorization': 'Bearer ${_of('ann', 'access')}'},
        ),
      ),
      sender,
    );
    while (held.length == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    await tokens.saveTokens(
      accessToken: _of('ann', 'access 2'),
      refreshToken: _of('ann', 'refresh 2'),
    );
    held.releaseAll();
    await tap;

    verify(() => sender.resolve(any())).called(1);
    expect(await tokens.refreshToken, _of('ann', 'refresh 3'));
    expect(signedOut, 0);
  });

  test('an old renewal of Ann\'s refused after another tab renewed her: she '
      'stays signed in', () async {
    http.answer(
      'POST',
      _renew,
      ContractSamples.load('http/auth/token_refresh_refused'),
      status: 401,
    );
    final held = http.hold(method: 'POST', path: _renew);
    final sender = _Sender();
    final read = ann.onError(
      refused(
        RequestOptions(
          path: '/me/table/',
          headers: {'Authorization': 'Bearer ${_of('ann', 'access')}'},
        ),
      ),
      sender,
    );
    while (held.length == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    await tokens.saveTokens(
      accessToken: _of('ann', 'access 2'),
      refreshToken: _of('ann', 'refresh 2'),
    );
    held.releaseAll();
    await read;

    verify(() => sender.next(any())).called(1);
    expect(await tokens.refreshToken, _of('ann', 'refresh 2'));
    expect(signedOut, 0);
  });
}
