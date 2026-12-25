import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/router/app_router.dart';
import 'package:midnight_village/core/router/routes.dart';
import 'package:midnight_village/core/wakelock/wakelock_service.dart';
import 'package:midnight_village/design_system/skin/skin_choice.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/game/presentation/game_socket.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/lobby/data/home_service.dart';
import 'package:midnight_village/features/lobby/presentation/home_gate.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';

import '../../helpers/contract/contract_samples.dart';
import '../../helpers/fake_wakelock_service.dart';
import '../../helpers/mock_http_client.dart';
import '../../helpers/mock_websocket.dart';
import '../../helpers/signed_in.dart';

/// Lets the router run and the screen it opens build. The game screen
/// animates for as long as it is open, so this does not wait for it to settle.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  group('Route resolution', () {
    test('/game/:gameId resolves to GameRoute(gameId: ...)', () {
      const route = GameRoute(gameId: '550e8400-uuid');
      expect(route.location, '/game/550e8400-uuid');
    });

    test('/ resolves to HomeRoute', () {
      const route = HomeRoute();
      expect(route.location, '/');
    });
  });

  group('Auth redirect guard', () {
    late MockHttpClient http;

    setUp(() {
      http = MockHttpClient()
        // Home (01 at no table) reads where the player sits, the online
        // count and the last game.
        ..answer(
          'GET',
          '/me/table/',
          ContractSamples.load('http/lobby/my_table_none'),
        )
        ..answer(
          'GET',
          '/stats/online/',
          ContractSamples.load('http/core/online_stats'),
        )
        ..answer(
          'GET',
          '/onuw/me/recent-games/',
          ContractSamples.load('http/game/recent_games_none'),
        );
    });

    /// Creates a [ProviderContainer] and pumps a [MaterialApp.router] backed
    /// by [appRouterProvider].
    ///
    /// Returns the [GoRouter] so callers can navigate and inspect state.
    /// The container is disposed via [addTearDown].
    Future<GoRouter> pumpRouterApp(
      WidgetTester tester, {
      required AuthState authState,
    }) async {
      final container = ProviderContainer(
        overrides: [
          accountOf(authState),
          authenticatedClientProvider.overrideWithValue(
            AuthenticatedClient.forTesting(dio: http.dio),
          ),
          homeServiceProvider.overrideWithValue(
            HomeService(client: ApiClient(dio: http.dio)),
          ),
          // The table's shell the game link opens: no real socket or
          // wakelock (it shows what `/me/table/` says: 01 here).
          gameWebSocketProvider.overrideWith((ref, gameId) => null),
          gameWebSocketStreamProvider.overrideWith(
            (ref, gameId) => MockWebSocketChannel().stream,
          ),
          wakelockServiceProvider.overrideWithValue(FakeWakelockService()),
        ],
      );
      addTearDown(container.dispose);

      final router = container.read(appRouterProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          // The app's theme: the game route's first frame is drawn from
          // the skin's primitives.
          child: MaterialApp.router(
            theme: container.read(appThemeProvider),
            routerConfig: router,
          ),
        ),
      );
      await _settle(tester);

      return router;
    }

    String location(GoRouter router) =>
        router.routerDelegate.currentConfiguration.uri.toString();

    testWidgets(
      'unauthenticated user navigating to /game/:id is redirected to /',
      (tester) async {
        final router = await pumpRouterApp(
          tester,
          authState: const AuthState.unauthenticated(),
        );

        router.go('/game/some-game-id');
        await tester.pumpAndSettle();

        expect(location(router), '/');
      },
    );

    testWidgets('a signed-in player at / stays there, and the router asks '
        'the server nothing (home shows where they sit)', (tester) async {
      final router = await pumpRouterApp(
        tester,
        authState: AuthState.authenticated(User(id: 1, displayName: 'Alice')),
      );

      expect(location(router), '/');
      expect(find.byType(TableShell), findsOneWidget);
      // The only reads are home's own (where am I, the numbers on 01).
      expect(
        http.requests.map((r) => r.path),
        isNot(contains('/onuw/me/current-game/')),
      );

      // Close home (01) and let its timers run out.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a game\'s link is home\'s gate: signed in at no table, '
        'the gate\'s own 01', (tester) async {
      final router = await pumpRouterApp(
        tester,
        authState: AuthState.authenticated(User(id: 1, displayName: 'Alice')),
      );

      router.go('/game/some-game-id');
      await _settle(tester);

      expect(location(router), '/game/some-game-id');
      expect(find.byType(HomeGate), findsOneWidget);
      // `/me/table/` names no table: 01, the gate's own (never the shell's).
      expect(find.byType(JoinScreen), findsOneWidget);
      expect(find.byType(TableShell), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('joining by a link goes on in the same page: home never '
        'starts again under the friend who joins', (tester) async {
      final router = await pumpRouterApp(
        tester,
        authState: AuthState.authenticated(User(id: 1, displayName: 'Alice')),
      );
      router.go('/join/V9YC2J');
      await _settle(tester);
      final gate = tester.element(find.byType(HomeGate));

      router.go('/');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(HomeGate, skipOffstage: false), findsOneWidget);
      expect(tester.element(find.byType(HomeGate)), same(gate));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('the /debug page (dev builds): Back returns to the app', (
      tester,
    ) async {
      final router = await pumpRouterApp(
        tester,
        authState: AuthState.authenticated(User(id: 1, displayName: 'Alice')),
      );
      router.go('/debug');
      await _settle(tester);
      expect(location(router), '/debug');

      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.navigation.name,
        SystemChannels.navigation.codec.encodeMethodCall(
          const MethodCall('popRoute'),
        ),
        (_) {},
      );
      await _settle(tester);
      expect(location(router), '/');
      expect(find.byType(HomeGate), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
