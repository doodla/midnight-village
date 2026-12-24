import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/storage/user_storage.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/mock_http_client.dart';

// A new account the server made and this device could not save. Whoever's
// tokens are left is who is signed in, and the next try is sent.

class _Storage extends Mock implements FlutterSecureStorage {
  _Storage(this.values) {
    when(
      () => read(key: any(named: 'key')),
    ).thenAnswer((i) async => values[i.namedArguments[#key]]);
    when(
      () => write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((i) async {
      final key = i.namedArguments[#key] as String;
      if (key == full) throw Exception('No room');
      values[key] = i.namedArguments[#value] as String?;
    });
    when(() => delete(key: any(named: 'key'))).thenAnswer((i) async {
      values.remove(i.namedArguments[#key]);
    });
  }

  final Map<String, String?> values;

  /// The key that cannot be written.
  String? full;
}

void main() {
  for (final (full, stillAnn) in [
    ('access_token', true),
    ('refresh_token', false),
    ('user_id', false),
  ]) {
    test('the new account\'s $full cannot be saved: '
        '${stillAnn ? 'still signed in as before' : 'signed out'}, and the '
        'next try is sent and works', () async {
      final http = MockHttpClient()
        ..answer(
          'POST',
          '/auth/guest/',
          ContractSamples.map('http/auth/guest_created'),
          status: 201,
        );
      final storage = _Storage({
        'access_token': 'saved-access',
        'refresh_token': 'saved-refresh',
        'user_id': '900',
        'display_name': 'Ann',
      });
      final container = ProviderContainer(
        overrides: [
          tokenStorageProvider.overrideWithValue(
            TokenStorage(storage: storage),
          ),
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
      Future<bool> make() => container
          .read(authProvider.notifier)
          .createGuest(Door.forTest(), displayName: 'Ana');

      storage.full = full;
      await expectLater(make(), throwsA(isA<GuestNotMade>()));
      expect(
        container.read(authProvider),
        stillAnn ? isA<AuthAuthenticated>() : isA<AuthError>(),
      );

      storage.full = null;
      expect(await make(), isTrue);
      expect(http.requests, hasLength(2));
      expect(storage.values['display_name'], 'Ana');
    });
  }
}
