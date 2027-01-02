import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/app.dart';
import 'package:midnight_village/core/storage/refused_storage.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/storage/user_storage.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

// "Try again" on a screen that broke (`BrokenPart`): the player comes back at
// their own seat, so their sign-in is never lost by it.

void main() {
  late FlutterSecureStoragePlatform before;
  var reloads = 0;
  Future<void> reload() async => reloads++;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    before = FlutterSecureStoragePlatform.instance;
    reloads = 0;
  });
  tearDown(() {
    mindRefusedStorage(refuses: () => false, onWeb: false);
    FlutterSecureStoragePlatform.instance = before;
  });

  testWidgets('a page that keeps the sign-in is loaded again', (tester) async {
    mindRefusedStorage(refuses: () => false, onWeb: false);
    startOver(onWeb: true, reload: reload);
    await tester.pump();
    expect(reloads, 1);
    expect(find.byType(App), findsNothing);
  });

  testWidgets('a browser that keeps nothing starts the app over without a '
      'reload, and the player is still signed in', (tester) async {
    mindRefusedStorage(refuses: () => true);
    final tokens = TokenStorage();
    addTearDown(tokens.dispose);
    await tokens.saveTokens(accessToken: 'access', refreshToken: 'refresh');
    await UserStorage().saveUser(id: 7, displayName: 'Ana');

    ProviderContainer app() =>
        ProviderScope.containerOf(tester.element(find.byType(App)));
    Future<void> signedIn() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(
        app().read(authProvider),
        isA<AuthAuthenticated>().having((s) => s.user.id, 'player', 7),
      );
      expect(await app().read(tokenStorageProvider).accessToken, 'access');
    }

    startOver(onWeb: true, reload: reload);
    await signedIn();
    final broken = app();

    startOver(onWeb: true, reload: reload);
    await signedIn();
    expect(app(), isNot(same(broken)));
    expect(reloads, 0);
    await tester.pumpWidget(const ProviderScope(child: SizedBox()));
  });
}
