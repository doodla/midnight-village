import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/storage/refused_storage.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/storage/user_storage.dart';
import 'package:midnight_village/features/game/presentation/new_build_provider.dart';

/// A browser that refuses every look at its storage.
class _Refuses extends FlutterSecureStoragePlatform {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('refused');
}

void main() {
  late FlutterSecureStoragePlatform before;

  setUp(() {
    before = FlutterSecureStoragePlatform.instance;
    FlutterSecureStoragePlatform.instance = _Refuses();
  });
  tearDown(() {
    mindRefusedStorage(refuses: () => false);
    FlutterSecureStoragePlatform.instance = before;
  });

  Future<void> signIn(TokenStorage tokens, UserStorage users) async {
    expect(await tokens.hasTokens, isFalse);
    await tokens.saveTokens(accessToken: 'access', refreshToken: 'refresh');
    await users.saveUser(id: 7, displayName: 'Ana');
  }

  test('a browser that keeps nothing still signs a player in, for this visit, '
      'and is never reloaded by the app', () async {
    mindRefusedStorage(refuses: () => true);
    final tokens = TokenStorage();
    addTearDown(tokens.dispose);
    final users = UserStorage();
    await signIn(tokens, users);
    expect(await tokens.saved, (access: 'access', refresh: 'refresh'));
    expect((await users.getUser())?.displayName, 'Ana');

    await tokens.deleteTokens();
    expect(await tokens.saved, (access: null, refresh: null));

    final container = ProviderContainer(
      overrides: [buildIdProvider.overrideWithValue('old')],
    );
    addTearDown(container.dispose);
    expect(container.read(newBuildProvider), isNull);
  });

  test('a storage that fails without refusing keeps its place: an account may '
      'be saved there', () async {
    mindRefusedStorage(refuses: () => false);
    final tokens = TokenStorage();
    addTearDown(tokens.dispose);
    await expectLater(tokens.hasTokens, throwsStateError);
    expect(storageRefused, isFalse);
  });
}
