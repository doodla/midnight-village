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

class _Sender extends Mock implements ErrorInterceptorHandler {}

void main() {
  setUpAll(
    () => registerFallbackValue(DioException(requestOptions: RequestOptions())),
  );

  late MockHttpClient http;
  late TokenStorage tokens;
  late int signedOut;
  late AuthInterceptor ann;

  /// What a request sent again after a renewal meets.
  late Future<Response<dynamic>> Function(RequestOptions) again;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'ann-access',
      'refresh_token': 'ann-refresh',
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

  Future<void> bobIsSaved() =>
      tokens.saveTokens(accessToken: 'bob-access', refreshToken: 'bob-refresh');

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
          headers: {'Authorization': 'Bearer ann-access'},
        ),
      ),
      sender,
    );
    final told = verify(() => sender.next(captureAny())).captured.single;
    expect((told as DioException).response, isNull, reason: 'not answered');
    expect(await tokens.accessToken, 'bob-access');
    expect(await tokens.refreshToken, 'bob-refresh');
    expect(
      await const FlutterSecureStorage().read(key: 'refresh_token'),
      'bob-refresh',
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
}
