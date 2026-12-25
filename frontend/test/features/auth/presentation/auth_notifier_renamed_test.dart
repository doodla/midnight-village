import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/storage/user_storage.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/mock_http_client.dart';

// A name the server has changed is this phone's from then on: signed in,
// saved, and the same account.

class _Storage extends Mock implements FlutterSecureStorage {
  _Storage() {
    when(
      () => read(key: any(named: 'key')),
    ).thenAnswer((i) async => values[i.namedArguments[#key]]);
    when(
      () => write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((i) async {
      if (full) throw Exception('No room');
      values[i.namedArguments[#key] as String] =
          i.namedArguments[#value] as String?;
    });
    when(() => delete(key: any(named: 'key'))).thenAnswer((i) async {
      values.remove(i.namedArguments[#key]);
    });
  }

  final values = <String, String?>{
    'access_token': 'saved-access',
    'refresh_token': 'saved-refresh',
    'user_id': '900',
    'display_name': 'Ann',
  };
  bool full = false;
}

void main() {
  late _Storage storage;
  late MockHttpClient http;
  late ProviderContainer container;

  setUp(() async {
    storage = _Storage();
    http = MockHttpClient();
    container = ProviderContainer(
      overrides: [
        tokenStorageProvider.overrideWithValue(TokenStorage(storage: storage)),
        userStorageProvider.overrideWithValue(UserStorage(storage: storage)),
        apiClientProvider.overrideWithValue(ApiClient(dio: http.dio)),
      ],
    );
    addTearDown(container.dispose);
    container.listen(authProvider, (_, _) {});
    for (
      var turn = 0;
      turn < 1000 && container.read(authProvider) is! AuthAuthenticated;
      turn++
    ) {
      await Future<void>.delayed(Duration.zero);
    }
  });

  AuthNotifier account() => container.read(authProvider.notifier);
  AuthState as(String name) =>
      AuthState.authenticated(User(id: 900, displayName: name));

  test('the player has the new name, here and at the next start; the account '
      'is the same', () async {
    await account().renamed(900, 'Anna');

    expect(container.read(authProvider), as('Anna'));
    expect(storage.values, {
      'access_token': 'saved-access',
      'refresh_token': 'saved-refresh',
      'user_id': '900',
      'display_name': 'Anna',
    });
  });

  test('a yes for a player no longer signed in changes nothing', () async {
    await account().renamed(901, 'Anna');

    expect(container.read(authProvider), as('Ann'));
    expect(storage.values['display_name'], 'Ann');
  });

  test('a name that cannot be saved here is still the player\'s, and the '
      'saved account stays', () async {
    storage.full = true;

    await account().renamed(900, 'Anna');

    expect(container.read(authProvider), as('Anna'));
    expect(storage.values, {
      'access_token': 'saved-access',
      'refresh_token': 'saved-refresh',
      'user_id': '900',
      'display_name': 'Ann',
    });
  });

  test('a renamed player who starts again at 01 with the new name keeps '
      'their account', () async {
    await account().renamed(900, 'Anna');

    expect(
      await account().createGuest(Door.forTest(), displayName: 'Anna'),
      isTrue,
    );

    expect(container.read(authProvider), as('Anna'));
    expect(http.requests.where((r) => r.path == '/auth/guest/'), isEmpty);
  });
}
