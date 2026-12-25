import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/app.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/storage/device_preferences.dart';
import 'package:midnight_village/core/storage/tab_storage.dart';
import 'package:midnight_village/core/storage/tab_storage_provider.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/wakelock/wakelock_service.dart';
import 'package:midnight_village/core/websocket/open_socket.dart';
import 'package:midnight_village/core/websocket/reconnecting_websocket.dart';
import 'package:midnight_village/design_system/skin/skin_choice.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/game/presentation/new_build_provider.dart';
import 'package:midnight_village/features/lobby/data/home_service.dart';
import 'package:midnight_village/features/lobby/presentation/home_numbers.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_wakelock_service.dart';
import 'mock_http_client.dart';
import 'mock_websocket.dart';

class _NoTokens extends Mock implements TokenStorage {
  @override
  Future<String?> get accessToken async => null;
}

class _SignedIn extends AuthNotifier {
  _SignedIn(this.id);

  final int id;

  @override
  AuthState build() =>
      AuthState.authenticated(User(id: id, displayName: 'Ana'));
}

/// One line the app opened: its address, and the server's end of it.
class DialledLine {
  DialledLine(this.address, this.channel);

  final Uri address;
  final MockWebSocketChannel channel;

  bool get byItself => address.queryParameters['auto'] == '1';

  /// The table's or the game's, and `auto` when nobody asked for it.
  String get name =>
      '${address.pathSegments[1]}${byItself ? ' (by itself)' : ''}';
}

/// The whole app of one phone, with the app's own lines, retries, polls and
/// real waits, left alone for hours of a test's clock. What it sends is
/// counted: requests ([asked]), lines ([lines]), looks at the live build.
class ForgottenPhone {
  ForgottenPhone(this.tester, {required this.player});

  final WidgetTester tester;
  final int player;
  final http = MockHttpClient();
  final lines = <DialledLine>[];
  final wakelock = FakeWakelockService();
  var looks = 0;

  /// What the server does with a line as it opens: null, it stays open.
  int? Function(Uri address) closesWith = (_) => null;

  /// No line opens.
  var noNetwork = false;

  /// No request arrives either.
  var noAnswers = false;

  /// The timers now running in the app: what turns by itself.
  final timers = <Timer>{};

  /// Runs [body] with every timer it starts in [timers].
  Future<void> counted(Future<void> Function() body) => runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, after, fires) {
        late final Timer timer;
        timer = parent.createTimer(zone, after, () {
          timers.remove(timer);
          fires();
        });
        timers.add(timer);
        return timer;
      },
      createPeriodicTimer: (self, parent, zone, every, fires) {
        final timer = parent.createPeriodicTimer(zone, every, fires);
        timers.add(timer);
        return timer;
      },
    ),
  );

  Iterable<Timer> get turning => timers.where((t) => t.isActive);

  List<String> get asked => [
    for (final r in http.requests) '${r.method} ${r.path}',
  ];

  int get sent => asked.length + lines.length + looks;

  /// The lines that are up.
  Iterable<DialledLine> get up => lines.where((l) => !l.channel.isClosed);

  MockWebSocketChannel _dial(Uri address) {
    final channel = MockWebSocketChannel(
      opens: noNetwork ? Future<void>.error('no network') : null,
    );
    lines.add(DialledLine(address, channel));
    if (noNetwork) return channel;
    if (closesWith(address) case final code?) {
      Timer(const Duration(milliseconds: 50), () => channel.close(code));
    }
    return channel;
  }

  /// Opens the app; [client] and [overrides] are a test's own.
  Future<void> start({
    AuthenticatedClient Function(Ref ref, MockHttpClient http)? client,
    List<Override> overrides = const [],
  }) async {
    ReconnectingWebSocket.forgetTheBeat();
    http.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (request, handler) => noAnswers
            ? handler.reject(
                DioException.connectionError(
                  requestOptions: request,
                  reason: 'no network',
                ),
              )
            : handler.next(request),
      ),
    );
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    forgetRestoredLocalSteps();
    await restoreLocalSteps();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tokenStorageProvider.overrideWithValue(_NoTokens()),
          authProvider.overrideWith(() => _SignedIn(player)),
          apiClientProvider.overrideWithValue(ApiClient(dio: http.dio)),
          authenticatedClientProvider.overrideWith(
            (ref) =>
                client?.call(ref, http) ??
                AuthenticatedClient.forTesting(dio: http.dio),
          ),
          homeServiceProvider.overrideWithValue(
            HomeService(client: ApiClient(dio: http.dio)),
          ),
          devicePreferencesProvider.overrideWithValue(DevicePreferences()),
          tabStorageProvider.overrideWithValue(MemoryTabStorage()),
          webSocketChannelsProvider.overrideWithValue(_dial),
          buildIdProvider.overrideWithValue('0123abc'),
          liveBuildFetchProvider.overrideWithValue(() async {
            looks++;
            return '0123abc';
          }),
          appOriginProvider.overrideWithValue(
            Uri.parse('https://midnight.example'),
          ),
          clockProvider.overrideWithValue(tester.binding.clock.now),
          wakelockServiceProvider.overrideWithValue(wakelock),
          ...overrides,
        ],
        child: const App(),
      ),
    );
    await pass(const Duration(seconds: 3));
  }

  /// Time passes: a second at a time, after two minutes ten.
  Future<void> pass(Duration time) async {
    for (var s = 0; s < time.inSeconds;) {
      final step = s < 120 ? 1 : 10;
      await tester.pump(Duration(seconds: step));
      s += step;
    }
  }

  void _to(AppLifecycleState state) =>
      tester.binding.handleAppLifecycleStateChanged(state);

  void hide() {
    _to(AppLifecycleState.inactive);
    _to(AppLifecycleState.hidden);
  }

  void comeBack() {
    _to(AppLifecycleState.inactive);
    _to(AppLifecycleState.resumed);
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
    ReconnectingWebSocket.forgetTheBeat();
    forgetRestoredLocalSteps();
  }
}
