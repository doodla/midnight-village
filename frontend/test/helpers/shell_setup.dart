import 'text_scale.dart';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/router/back_policy.dart';
import 'package:midnight_village/core/router/routes.dart';
import 'package:midnight_village/core/storage/device_preferences.dart';
import 'package:midnight_village/core/wakelock/wakelock_service.dart';
import 'package:midnight_village/core/websocket/reopen_on_network_return.dart';
import 'package:midnight_village/core/websocket/websocket_channel.dart';
import 'package:midnight_village/design_system/feel/lost_fingers.dart';
import 'package:midnight_village/design_system/feel/upright.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/skin/card_back.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_choice.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/game/data/game_service.dart';
import 'package:midnight_village/features/game/presentation/card_back_provider.dart';
import 'package:midnight_village/features/game/presentation/game_socket.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:midnight_village/features/lobby/presentation/deal_heard.dart';
import 'package:midnight_village/features/lobby/data/home_service.dart';
import 'package:midnight_village/features/lobby/data/lobby_service.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart'
    show AppScreen;
import 'package:midnight_village/features/lobby/presentation/home_numbers.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:midnight_village/features/lobby/presentation/table_code.dart';
import 'package:midnight_village/features/settings/presentation/less_movement.dart';
import 'package:midnight_village/features/settings/presentation/settings_layer.dart';

import 'component_sheet.dart' show SheetLearned;
import 'contract/contract_samples.dart';
import 'contract/server_json.dart' show serverOnlineStats;
import 'fake_wakelock_service.dart';
import 'mock_http_client.dart';
import 'mock_websocket.dart';
import 'live_game_setup.dart'
    show sampleClockStart, stampedWith, stopwatchOf, tableOf, testHealTiming;

export 'live_game_setup.dart' show recordedMe, sampleClockStart, testHealTiming;

/// The rebuilt shell ([TableShell]) on one phone of a recorded game, in the
/// app's theme, every answer a recorded server payload: the strict HTTP mock
/// answers `/me/` and `/me/table/` with the sample the test puts the server
/// at, the game socket is a fake the test pushes events into.
///
/// The phone's own container is the [ProviderScope]'s, so unmounting the
/// shell (end of a test, or [close]) disposes it and every timer it armed.
class ShellSetup {
  ShellSetup._(this.me, this.http, this.ws, this.wakelock);

  /// The lobby's socket (02 and 03 listen to it).
  final lobbyWs = MockWebSocketChannel();

  /// The `/me/` the server starts at (a recorded `/me/`).
  final Map<String, dynamic> me;
  final MockHttpClient http;
  final MockWebSocketChannel ws;
  final FakeWakelockService wakelock;
  final _resumes = StreamController<int>.broadcast();
  final _connection = StreamController<WebSocketConnectionState>.broadcast();
  final _network = StreamController<void>.broadcast();

  /// How long the phone has slept: its wall clock moved, no timer ran.
  Duration slept = Duration.zero;

  /// How long the phone has been awake since the test began: its wall clock and
  /// its stopwatch moved alike.
  Duration waited = Duration.zero;

  /// The phone itself says it is on no network (the browser's word).
  bool noNetwork = false;
  var _resumeCount = 0;
  var _timing = testHealTiming;

  String get gameId => me['game_id'] as String;
  String get _base => '/onuw/games/$gameId';

  /// Pumps the shell for the phone of [me] (signed in as its `player_id`).
  /// [learned] is what this device was taught before ([Cue.values] for a
  /// player past their first game); [clock] is the phone's clock (the
  /// countdown reads it when no answer says the server's time); [textScale] the
  /// system's text size. [hold] holds the first `/me/` until released
  /// ([meReplies]). [sameDevice] keeps what this device stored in an
  /// earlier pump of the test (a restart). [entry] opens the game's link
  /// (`/game/<id>`, under a router whose `/` is [home]) instead of the
  /// shell; [userId] is the signed-in player when [me] does not say (a
  /// malformed `/me/`); [wakelock] is the platform's (one that refuses, for
  /// a test of that); [healTiming] is how it heals (the tests' fast one
  /// unless given); [before] changes the answers before the first frame.
  /// [appRoutes] opens the app's own routes at home (`HomeGate`, its back
  /// policy, the browser history the app keeps) instead of the shell alone.
  /// [upright] puts the app's own cover for a phone held sideways over it
  /// ([Upright], inside [LostFingers], as `App` does); [ownMovement] puts this
  /// phone's "Less movement" round it, as `App` does, over [disableAnimations].
  static Future<ShellSetup> pump(
    WidgetTester tester,
    Map<String, dynamic> me, {
    Set<Cue> learned = const {},
    DateTime? clock,
    double textScale = 1,
    bool holdMe = false,
    bool disableAnimations = false,
    bool sameDevice = false,

    /// A held answer times out after the app's own wait ([MockHttpClient]).
    bool timesOut = false,
    bool entry = false,
    bool appRoutes = false,
    bool upright = false,
    bool ownMovement = false,
    int? userId,
    FakeWakelockService? wakelock,
    HealTiming healTiming = testHealTiming,
    void Function(ShellSetup setup)? before,
  }) async {
    // This device's storage (learned cues, the stage its card was seen in):
    // empty, unless the test restarts the app on the same device.
    // ignore: invalid_use_of_visible_for_testing_member
    if (!sameDevice) SharedPreferences.setMockInitialValues({});
    // What this device kept of its local steps, read as `main` reads it.
    forgetRestoredLocalSteps();
    if (sameDevice) await restoreLocalSteps();
    final setup = ShellSetup._(
      me,
      MockHttpClient(timesOut: timesOut),
      MockWebSocketChannel(),
      wakelock ?? FakeWakelockService(),
    );
    setup._timing = healTiming;
    if (holdMe) {
      setup.meReplies = setup.http.hold(
        method: 'GET',
        path: '${setup._base}/me/',
      );
    }
    setup.answerMe(me);
    if (me['phase'] == 'results') setup.answerResults();
    before?.call(setup);
    await tester.pumpWidget(
      setup._app(
        learned: learned,
        clock: clock ?? sampleClockStart,
        textScale: textScale,
        disableAnimations: disableAnimations,
        entry: entry,
        appRoutes: appRoutes,
        upright: upright,
        ownMovement: ownMovement,
        userId: userId ?? me['player_id'] as int,
      ),
    );
    await tester.pump();
    await tester.pump();
    return setup;
  }

  /// The card back every game is shown with, or null for the real choice
  /// (`CardBack.forGame`, from the game's id). Only the screen gallery sets
  /// it (`test_screens/flutter_test_config.dart`): a test of the app never
  /// does, so it runs what players get.
  static CardBack? pinnedCardBack;

  /// The Werewolf portrait every game is shown with, or null for the real
  /// choice; only the screen gallery sets it (the lunge, as outside a game).
  static WerewolfPortrait? pinnedWerewolf;

  /// The dress every screen of the app is shown in (`DressScope`): only the
  /// paper-dress pictures (`test_screens/paper_dress_test.dart`) set it; a
  /// test of the app never does, so it runs what players get (the screens the
  /// owner chose dressed up are dressed by themselves).
  static Dress? pinnedDress;

  /// The first `/me/`, held ([pump]'s `holdMe`).
  HeldReplies? meReplies;

  /// The home screen of [pump]'s `entry` router.
  static const home = Key('home');
  GoRouter? _router;

  Widget _app({
    required Set<Cue> learned,
    required DateTime clock,
    required double textScale,
    required bool disableAnimations,
    required bool entry,
    required bool appRoutes,
    required bool upright,
    required bool ownMovement,
    required int userId,
  }) {
    final client = AuthenticatedClient.forTesting(dio: http.dio);
    return ProviderScope(
      overrides: [
        devicePreferencesProvider.overrideWithValue(DevicePreferences()),
        learnedCuesProvider.overrideWith(() => SheetLearned(learned)),
        authProvider.overrideWithValue(
          AuthState.authenticated(User(id: userId, displayName: 'P$userId')),
        ),
        authenticatedClientProvider.overrideWithValue(client),
        gameServiceProvider.overrideWithValue(GameService(client: client)),
        lobbyServiceProvider.overrideWithValue(LobbyService(client: client)),
        homeServiceProvider.overrideWithValue(
          HomeService(client: ApiClient(dio: http.dio)),
        ),
        lobbyWebSocketFactoryProvider.overrideWithValue((_) => lobbyWs),
        appOriginProvider.overrideWithValue(
          Uri.parse('https://midnight.example'),
        ),
        gameWebSocketProvider.overrideWith((ref, id) => null),
        gameWebSocketStreamProvider.overrideWith((ref, id) => ws.stream),
        gameConnectionStateProvider.overrideWith(
          (ref, id) => _connection.stream,
        ),
        appResumesProvider.overrideWith((ref) => _resumes.stream),
        healTimingProvider.overrideWith((ref) => _timing),
        networkReturnsProvider.overrideWithValue(_network.stream),
        noNetworkProvider.overrideWithValue(() => noNetwork),
        clockProvider.overrideWithValue(() => clock.add(waited + slept)),
        phoneStopwatchProvider.overrideWithValue(
          stopwatchOf(() => clock.add(waited)),
        ),
        wakelockServiceProvider.overrideWithValue(wakelock),
        // The screen gallery pins the back so its pictures are stable.
        if (pinnedCardBack case final back?)
          gameCardBackProvider.overrideWith((ref, id) => back),
        if (pinnedWerewolf case final wolf?)
          gameWerewolfPortraitProvider.overrideWith((ref, id) => wolf),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          Widget inApp(BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: ambientTextScaler(context, textScale),
              disableAnimations: disableAnimations,
            ),
            child: GroundScope(
              ground: GroundKind.night,
              child: switch (pinnedDress) {
                final dress? => DressScope(dress: dress, child: child!),
                null when upright => LostFingers(child: Upright(child: child!)),
                null => child!,
              },
            ),
          );
          Widget builder(BuildContext context, Widget? child) =>
              inApp(context, ownMovement ? LessMovement(child: child!) : child);
          if (appRoutes) {
            return MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: ref.watch(appThemeProvider),
              builder: builder,
              routerConfig: oneHistoryEntry(
                _router ??= GoRouter(routes: $appRoutes),
              ),
            );
          }
          if (!entry) {
            return MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ref.watch(appThemeProvider),
              builder: builder,
              // As home shows it: this phone's settings lie over every screen.
              home: const SettingsLayer(
                atTable: true,
                codePage: tableCodePage,
                child: TableShell(),
              ),
            );
          }
          return MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: ref.watch(appThemeProvider),
            builder: builder,
            routerConfig: _router ??= GoRouter(
              initialLocation: '/game/$gameId',
              routes: [
                GoRoute(
                  path: '/',
                  builder: (_, _) => const SizedBox(key: home),
                ),
                GoRoute(
                  path: '/game/:gameId',
                  builder: (_, _) => const TableShell(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// What the next `GET /me/` (and `/me/table/`) answer: the server is now
  /// at [me]. [serverDate] and [now] are the answer's stamps ([stampedWith]).
  void answerMe(
    Map<String, dynamic> me, {
    DateTime? serverDate,
    String? now,
    bool table = true,
  }) {
    http
        .when(method: 'GET', path: '$_base/me/')
        .thenReturn(
          Response<dynamic>(
            requestOptions: RequestOptions(path: '$_base/me/'),
            statusCode: 200,
            data: me,
            headers: stampedWith(date: serverDate, now: now),
          ),
        );
    // A guest's end board holds the table's lobby (`EndScreen`).
    if (me['phase'] == 'results') {
      answerLobby(me['lobby_code'] as String, sample: 'detail_in_game');
    }
    if (table) answerTable(tableOf(me));
  }

  /// What `GET /me/table/` answers.
  void answerTable(Map<String, dynamic> body) =>
      http.answer('GET', '/me/table/', body);

  /// The next tap without an answer stays on its way for good: a screen held
  /// between the tap and the answer, however long a check looks at it.
  void tapsStayOnTheirWay(WidgetTester tester) {
    _timing = HealTiming(
      afterDeadline: _timing.afterDeadline,
      poll: _timing.poll,
      firstRetry: _timing.firstRetry,
      maxRetry: _timing.maxRetry,
      lostAfter: const Duration(days: 1),
      repeatFor: _timing.repeatFor,
      tablePoll: _timing.tablePoll,
    );
    ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp).first),
    ).invalidate(healTimingProvider);
  }

  /// The deal to come is one this phone is there for ([DealHeard]), as when
  /// `game_started` reaches it at 02; else it is one it missed.
  void hearsTheDeal(WidgetTester tester, [String? of]) =>
      ProviderScope.containerOf(
        tester.element(find.byType(TableShell)),
      ).read(dealHeardProvider).add(of ?? gameId);

  /// What `GET /lobbies/<code>/` answers (02 and 03 read the lobby): the
  /// recorded table [sample] (`http/lobby/<sample>`), under
  /// [code].
  void answerLobby(String code, {String sample = 'settings_deck_chip'}) {
    final body = ContractSamples.map('http/lobby/$sample');
    body['code'] = code;
    http.answer('GET', '/lobbies/$code/', body);
  }

  /// The play-again answer for this phone's player (the one who tapped):
  /// the recorded table, waiting, under this game's code, hosted by them
  /// (the recorded host's seat and this phone's id trade places).
  Map<String, dynamic> playedAgain() {
    final body = ContractSamples.map('http/lobby/play_again');
    final viewer = me['player_id'] as int;
    final host = body['host'] as Map<String, dynamic>;
    final was = host['id'] as int;
    for (final player in (body['players'] as List).cast<Map>()) {
      final user = player['user'] as Map;
      user['id'] = switch (user['id']) {
        final id when id == was => viewer,
        final id when id == viewer => was,
        final id => id,
      };
    }
    body['code'] = me['lobby_code'];
    body['original_host_id'] = viewer;
    host['id'] = viewer;
    return body;
  }

  /// What 01's home numbers read: the players online, no finished game.
  void answerHome() => http
    ..answer('GET', '/stats/online/', serverOnlineStats())
    ..answer(
      'GET',
      '/onuw/me/recent-games/',
      ContractSamples.map('http/game/recent_games_none'),
    );

  /// The screen [tableScreenProvider] says this phone shows.
  AppScreen? screenOn(WidgetTester tester) {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TableShell)),
    );
    return container.read(tableScreenProvider).value?.screen;
  }

  /// The talk's ack of the night's results (`night-results/seen`): the
  /// talk sends it as it shows a night that told this phone something,
  /// open; answered as recorded.
  void answerNightResultsSeen() =>
      answerPost('/night-results/seen/', 'game/night_results_seen');

  /// `POST <base><endpoint>` answers the recorded sample [sample].
  void answerPost(String endpoint, String sample, {int status = 200}) =>
      http.answer(
        'POST',
        '$_base$endpoint',
        ContractSamples.load('http/$sample'),
        status: status,
      );

  /// `GET /me/` gives no readable answer (a 5xx: the network is down).
  void failMe() =>
      http.answer('GET', '$_base/me/', 'Server Error', status: 503);

  /// `GET /me/` is refused: the game is gone (404).
  void refuseMe() => http.answer(
    'GET',
    '$_base/me/',
    ContractSamples.load('http/game/me_not_found'),
    status: 404,
  );

  /// `POST <base><endpoint>` gives no readable answer (a 5xx).
  void failPost(String endpoint) =>
      http.answer('POST', '$_base$endpoint', 'Server Error', status: 503);

  /// `GET .../results/` answers [body] (the recorded `results` unless
  /// given).
  void answerResults([Map<String, dynamic>? body]) => http.answer(
    'GET',
    '$_base/results/',
    body ?? ContractSamples.load('http/game/results'),
  );

  /// `GET .../results/` gives no readable answer (a 5xx).
  void failResults() =>
      http.answer('GET', '$_base/results/', 'Server Error', status: 503);

  /// The app comes back to the foreground.
  void resume() => _resumes.add(++_resumeCount);

  void networkBack() => _network.add(null);

  /// The game's socket drops ([connected] false) or is back.
  void socket({required bool connected}) => _connection.add(
    connected
        ? WebSocketConnectionState.connected
        : WebSocketConnectionState.reconnecting,
  );

  int _count(String method, String path) =>
      http.requests.where((r) => r.method == method && r.path == path).length;

  /// Every `GET /me/` made so far.
  int get meFetches => _count('GET', '$_base/me/');

  /// Every POST to [endpoint] so far.
  int posts(String endpoint) => _count('POST', '$_base$endpoint');

  /// The body of the last request to [endpoint].
  dynamic lastBody(String endpoint) =>
      http.requests.lastWhere((r) => r.path == '$_base$endpoint').data;

  /// Lets answers, fetches and a screen change finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Unmounts the shell (its container and timers go with it).
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    // What was in flight when it went (a fetch) finishes into nothing.
    await tester.pump(const Duration(seconds: 1));
    await _resumes.close();
    await _connection.close();
    await _network.close();
  }
}

/// [name]'s row on 09, the name on its ballot slip.
Finder voteRow(String name) =>
    find.descendant(of: find.byType(VoteSlip), matching: find.text(name));
